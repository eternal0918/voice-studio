"""VoiceStudio 独立 TTS 工作进程的共享契约，无额外依赖。

现有 GPT-SoVITS 操作、工作进程及数据库格式不变。新引擎从 stdin 读取一个 JSON 对象；
所有日志以 VS: 开头，成功时恰好输出一个 RESULT: JSON 对象后以状态码 0 退出。
非零退出、缺少 RESULT、取消、无效输出或资源保护中止均为失败，不属于可用资源。
父进程负责授权、任务和音色目录、GPU 预算、进程树取消以及结果提交。

TTS 任务：
    {type:"tts", engine, cap:<CUDA 分配字节数>, out:<绝对 WAV 路径>,
     weights:null|legacy_pair|trained_asset, lines:[
       {text, path:<已授权参考 WAV>, prompt:<已核验转写>,
        speed, pause, tone?, ref?}
     ]}
RESULT: {"marks":[每个原逻辑段的起始秒数],
         "rate":<实际 WAV 采样率>}
使用 longform.render_lines 和同一已加载引擎，采用有限值、已规范化的单声道
float32 或 int16 PCM。保留原逻辑段和标记，不额外附加段尾停顿，
不擅自更改语速、引擎、设备或模型。允许原生输出采样率（GPT 32k，Qwen/Cosy 适用 24k）；
父进程验证实际 PCM16 单声道 WAV，并使用真实采样率。

训练（新适配器在独立验证前不可用）：
    {type:"train", engine, cap, out_dir:<独立待处理目录>, epochs,
     items:[{id,path,text,tone}], preview:{text,path,prompt,speed,pause,tone},
     preview_out:<out_dir 下的绝对 WAV 路径>}
RESULT: {"assets":{"kind":"checkpoint_dir","path":<检查点目录>,
                   "speaker":"voice_studio" (Qwen)},
         "preview":{"path":<preview_out>,"marks":[0.0],"rate":<实际采样率>},
         "training":{"method":<真实训练方法>,"steps":<实际更新次数>,
                     "trainable_parameters":<实际参数数>,
                     "initial_trainable_sha256":<摘要>,
                     "final_trainable_sha256":<不同摘要>,
                     "peak_cuda_bytes":<实测分配字节数>}}
父进程在提交版本前检查预期的检查点文件，并验证独立进程可以加载这些确切资源，
输出有效的独立留出参考预览。禁止把仅参考克隆声称为训练。
"""
from __future__ import annotations

import hashlib
import json
import math
import re
import sys
import wave
from datetime import datetime, timezone
from functools import lru_cache
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_ENGINE = "v2Pro"
LEGACY = ("v2Pro", "v2")
SPECS = {
    "v2Pro": {
        "label": "GPT-SoVITS v2Pro",
        "python": "runtimes/py/Scripts/python.exe",
        "worker": "backend/worker.py",
        "model": "models/v2Pro",
    },
    "v2": {
        "label": "GPT-SoVITS v2",
        "python": "runtimes/py/Scripts/python.exe",
        "worker": "backend/worker.py",
        "model": "models/gsv-v2final-pretrained",
    },
    "qwen3-tts": {
        "label": "Qwen3-TTS 0.6B-Base",
        "python": "runtimes/qwen-tts/venv/Scripts/python.exe",
        "worker": "backend/engines/qwen_engine.py",
        "model": "models/qwen3-tts",
        "revision": "5d83992436eae1d760afd27aff78a71d676296fc",
    },
    "cosyvoice3": {
        "label": "Fun-CosyVoice3 0.5B",
        "python": "runtimes/cosyvoice3/venv/Scripts/python.exe",
        "worker": "backend/engines/cosy_engine.py",
        "model": "models/cosyvoice3",
        "revision": "29e01c4e8d000f4bcd70751be16fa94bf3d85a18",
    },
}


# 与独立适配器维护者确认过的固定版本官方基础模型资源。
# 严格检查大权重文件长度，防止将中断的下载
# 误判为已安装；其他必需文件必须非空。
MODEL_FILES = {
    "qwen3-tts": {
        "config.json": 0,
        "generation_config.json": 0,
        "merges.txt": 0,
        "model.safetensors": 1829344272,
        "preprocessor_config.json": 0,
        "tokenizer_config.json": 0,
        "vocab.json": 0,
        "speech_tokenizer/config.json": 0,
        "speech_tokenizer/configuration.json": 0,
        "speech_tokenizer/model.safetensors": 682293092,
        "speech_tokenizer/preprocessor_config.json": 0,
    },
    "cosyvoice3": {
        "cosyvoice3.yaml": 0,
        "llm.pt": 2024669519,
        "flow.pt": 1329116148,
        "hift.pt": 83202622,
        "campplus.onnx": 28303423,
        "speech_tokenizer_v3.onnx": 969451503,
        "CosyVoice-BlankEN/config.json": 0,
        "CosyVoice-BlankEN/generation_config.json": 0,
        "CosyVoice-BlankEN/merges.txt": 0,
        "CosyVoice-BlankEN/model.safetensors": 988097824,
        "CosyVoice-BlankEN/tokenizer_config.json": 0,
        "CosyVoice-BlankEN/vocab.json": 0,
    },
}


# 约定的部分层训练格式。
# 各适配器实际本地训练并重新加载检查点推理成功前不公开。
TRAINING_METHODS = {
    "qwen3-tts": {
        "key": "qwen-official-sft-partial-layers",
        "label": "Qwen 官方 SFT 格式部分层微调（非全参数 SFT）",
        "speaker": "voice_studio",
        "speaker_id": 3000,
        "requires_reference": False,
    },
    "cosyvoice3": {
        "key": "cosyvoice3-lm-partial-layers",
        "label": "CosyVoice3 LM 部分层与解码器微调（非全参数训练）",
        "requires_reference": True,
        "source_commit": "06becc8476ae40d1cb9afe8143e7311e650a301c",
        "base_llm_sha256": "69f43bd545131c30e98947fb360ea8b4dc9916d8e83dded7757c7ea4f5a24970",
    },
}


def spec_for(key):
    try:
        return SPECS[key]
    except (KeyError, TypeError) as exc:
        raise ValueError("不支持此引擎") from exc


def _paths(key, root):
    spec = spec_for(key)
    return root / spec["python"], root / spec["worker"], root / spec["model"]


def _new_install_complete(key, root):
    py, entry, model = _paths(key, root)
    if not py.is_file() or not entry.is_file() or not model.is_dir():
        return False
    packages = py.parents[1] / "Lib/site-packages"
    try:
        for name, expected in MODEL_FILES[key].items():
            path = model / name
            if not path.is_file() or path.stat().st_size <= 0:
                return False
            if expected and path.stat().st_size != expected:
                return False
        if not (packages / "torch/__init__.py").is_file():
            return False
        if key == "qwen3-tts":
            return (
                (model / ".voice-studio-ready.json").is_file()
                and (root / "runtimes/qwen-tts/.ready.json").is_file()
            )
        if key == "cosyvoice3":
            return (
                (packages / "onnxruntime/__init__.py").is_file()
                and (root / "runtimes/cosyvoice3/src/cosyvoice").is_dir()
            )
    except OSError:
        return False
    return False


def worker_command(task, *, root=ROOT, legacy_python=sys.executable,
                   verification=False, verification_scope=None):
    """在不向服务加载第二套模型栈的情况下选择工作进程。

    通用 CUDA 检查与 CPU ASR 仍明确使用原有进程，不用于认证新引擎就绪。
    公开调度受能力门控约束。仅可信 Python 调用方可显式传入 verification=True
    （不是 JSON 任务字段），使用同样的进程树和资源保护执行独立就绪冒烟测试。
    Studio 不传入该选项，且必须额外授权每条音色、任务和资源路径。
    """
    root = Path(root)
    kind = task.get("type")
    if kind in ("check", "asr"):
        return [str(legacy_python), "-u", str(root / "backend/worker.py")]
    if kind not in ("tts", "train"):
        raise ValueError("未知模型任务类型")
    key = task.get("engine", DEFAULT_ENGINE)
    py, entry, model = _paths(key, root)
    if key in LEGACY:
        return [str(legacy_python), "-u", str(entry)]
    if verification is True:
        if not _new_install_complete(key, root):
            raise ValueError(f"{spec_for(key)['label']} 本地运行环境或模型未安装完整")
        _validate_verification_task(task, verification_scope)
        return [str(py), "-u", str(entry)]
    if verification is not False:
        raise ValueError("验证开关必须是受信任调用方的布尔参数")
    if kind == "train":
        require_engine(key, training=True, root=root)
    else:
        require_engine(key, root=root)
        if task.get("weights") is not None:
            require_engine(key, training=True, root=root)
            validate_checkpoint(key, task["weights"])
    return [str(py), "-u", str(entry)]


def validate_synthesis(task, result):
    """只读取生成 WAV 的文件头，返回已校验的历史元数据。"""
    if not isinstance(result, dict) or set(result) != {"marks", "rate"}:
        raise ValueError("合成结果协议不符")
    rate, marks = result["rate"], result["marks"]
    if type(rate) is not int or rate <= 0 or not isinstance(marks, list):
        raise ValueError("合成采样率或原段落时间标记无效")
    if len(marks) != len(task["lines"]) or not marks:
        raise ValueError("合成原段落标记数量不符")
    path = Path(task["out"])
    try:
        with wave.open(str(path), "rb") as f:
            frames = f.getnframes()
            if f.getframerate() != rate or f.getnchannels() != 1 or f.getsampwidth() != 2 or frames <= 0:
                raise ValueError("引擎输出不是有效的单声道 PCM16 WAV，或采样率不符")
            f.setpos(frames - 1)
            if len(f.readframes(1)) != 2:
                raise ValueError("引擎输出 WAV 被截断")
    except (wave.Error, EOFError, OSError) as exc:
        raise ValueError("引擎输出 WAV 无法读取") from exc
    duration = frames / rate
    prev = -1.0
    for mark in marks:
        if type(mark) not in (float, int) or not math.isfinite(mark) or not 0 <= mark < duration or mark <= prev:
            raise ValueError("合成原段落时间标记无效")
        prev = mark
    if marks[0] != 0:
        raise ValueError("首段标记必须为零")
    return {"marks": marks, "rate": rate}


def _absolute_path(value, *, directory=False, scope=None):
    """解析本地输入；Studio 额外执行所有权校验。"""
    if not isinstance(value, str) or not Path(value).is_absolute():
        raise ValueError("训练资产必须是本机绝对路径")
    path = Path(value)
    if str(path).startswith(("\\", "//")):
        raise ValueError("训练资产必须使用本机目录")
    try:
        path = path.resolve(strict=True)
        if directory and not path.is_dir():
            raise ValueError("训练资产目录不存在")
        if not directory and not path.is_file():
            raise ValueError("训练输出文件不存在")
        if scope is not None and not path.is_relative_to(Path(scope).resolve(strict=True)):
            raise ValueError("训练资产不在当前隔离任务目录中")
    except OSError as exc:
        raise ValueError("训练资产路径无效") from exc
    return path


def _planned_output(value, scope, *, directory=False):
    if not isinstance(value, str) or not Path(value).is_absolute() or str(value).startswith(("\\", "//")):
        raise ValueError("验证产物必须使用本机绝对路径")
    path = Path(value).resolve()
    if not path.is_relative_to(scope):
        raise ValueError("验证产物不在当前隔离目录中")
    if path.exists() and (path.is_dir() != directory):
        raise ValueError("验证产物路径类型不符")
    return path


def _validate_verification_task(task, scope):
    key, kind = task.get("engine"), task["type"]
    # 显式指定输出根目录以支持跨目录测试。常用参考
    # 冒烟测试调用方可使用现有输出父目录；输入测试数据
    # 只读，也可位于其他已授权的本地目录。
    if scope is None:
        if kind == "train":
            scope = task.get("out_dir")
        else:
            out = task.get("out")
            if not isinstance(out, str) or not Path(out).is_absolute():
                raise ValueError("验证输出路径无效")
            scope = str(Path(out).parent)
    scope = _absolute_path(str(scope), directory=True)
    if kind == "train":
        if key not in TRAINING_METHODS or task.get("weights") is not None:
            raise ValueError("新引擎训练方法未实现或不能从非验证权重恢复")
        out_dir = _planned_output(task.get("out_dir"), scope, directory=True)
        _planned_output(task.get("preview_out"), out_dir)
        items, preview = task.get("items"), task.get("preview")
        if not isinstance(items, list) or not items or not isinstance(preview, dict):
            raise ValueError("验证训练必须提供真实材料和留出试听")
        for item in [*items, preview]:
            _absolute_path(item.get("path"))
    elif kind == "tts":
        _planned_output(task.get("out"), scope)
        if task.get("weights") is not None:
            validate_checkpoint(key, task["weights"], scope=scope)
        lines = task.get("lines")
        if not isinstance(lines, list) or not lines:
            raise ValueError("验证合成缺少文稿")
        for line in lines:
            if task.get("weights") is None or line.get("path") is not None:
                _absolute_path(line.get("path"))
    else:
        raise ValueError("未知模型验证类型")


@lru_cache(maxsize=8)
def _file_sha_cached(path, size, mtime_ns):
    digest = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(8 * 1024**2), b""):
            digest.update(chunk)
    st = Path(path).stat()
    if st.st_size != size or st.st_mtime_ns != mtime_ns:
        raise ValueError("训练权重在校验时变化，拒绝加载")
    return digest.hexdigest()


def _file_sha(path):
    st = path.stat()
    return _file_sha_cached(str(path), st.st_size, st.st_mtime_ns)


def _cosy_checkpoint_metadata(path):
    # 检查点仅存放新近优化的完整语言模型；flow、
    # HiFT 和语音分词器继续使用固定版本只读官方基础模型。
    for name in ("llm.pt", "training.json"):
        f = path / name
        try:
            if not f.resolve(strict=True).is_relative_to(path) or not f.is_file() or f.stat().st_size <= 0:
                raise ValueError("CosyVoice3 checkpoint 文件不完整或越界：" + name)
        except OSError as exc:
            raise ValueError("CosyVoice3 checkpoint 文件缺失：" + name) from exc
    try:
        meta = json.loads((path / "training.json").read_text(encoding="utf-8"))
        meta = _training_metadata("cosyvoice3", meta)
        if _file_sha(path / "llm.pt") != meta["llm_sha256"].lower():
            raise ValueError("CosyVoice3 训练 LM 权重内容与训练证据不符")
    except OSError as exc:
        raise ValueError("CosyVoice3 训练权重无法校验") from exc
    return meta


def validate_checkpoint(key, asset, *, scope=None):
    """验证真实训练资源，而非仅参考克隆或基础模型。

    创建资源或将资源绑定版本时，父进程提供应用所属音色及待处理范围。
    保存的文件不得经符号链接或目录联接逃逸。
    GPU 重新加载属于单独的强制验收；仅检查文件名无法证明训练。
    """
    if key not in TRAINING_METHODS:
        raise ValueError(f"{spec_for(key)['label']} 训练资产格式尚未验证")
    if not isinstance(asset, dict) or set(asset) - {"kind", "path", "speaker"}:
        raise ValueError("训练资产协议不符")
    if asset.get("kind") != "checkpoint_dir":
        raise ValueError("指定训练资产不是可加载的 checkpoint 目录")
    path = _absolute_path(asset.get("path"), directory=True, scope=scope)
    if scope is not None and path == Path(scope).resolve(strict=True):
        raise ValueError("训练 checkpoint 必须位于独立产物子目录")
    spec = TRAINING_METHODS[key]
    if key == "cosyvoice3":
        if "speaker" in asset:
            raise ValueError("CosyVoice3 训练版本使用真实逐段参考，不接受虚构说话人ID")
        _cosy_checkpoint_metadata(path)
        return {"kind": "checkpoint_dir", "path": str(path)}
    speaker = asset.get("speaker", spec["speaker"])
    if speaker != spec["speaker"]:
        raise ValueError("训练说话人标识与已验证格式不符")
    for name, base_size in MODEL_FILES[key].items():
        file = path / name
        try:
            # 训练后的 model.safetensors 与原始基础模型不同；
            # 语音分词器仍为固定版本的未修改原件。
            expected = 0 if name == "model.safetensors" else base_size
            if not file.resolve(strict=True).is_relative_to(path) or not file.is_file():
                raise ValueError("训练 checkpoint 文件不完整或越界：" + name)
            size = file.stat().st_size
            if size <= 0 or (expected and size != expected):
                raise ValueError("训练 checkpoint 文件无效：" + name)
        except OSError as exc:
            raise ValueError("训练 checkpoint 文件缺失：" + name) from exc
    try:
        config = json.loads((path / "config.json").read_text(encoding="utf-8"))
        spk = config.get("talker_config", {}).get("spk_id", {})
        if config.get("tts_model_type") != "custom_voice" or spk.get(speaker) != spec["speaker_id"]:
            raise ValueError("checkpoint 不是本次训练产生的 CustomVoice 说话人格式")
    except (OSError, AttributeError, TypeError, ValueError) as exc:
        raise ValueError("checkpoint 配置不符，不能退回 Base 或参考克隆") from exc
    return {"kind": "checkpoint_dir", "path": str(path), "speaker": speaker}


def _digest(value):
    return isinstance(value, str) and re.fullmatch(r"[0-9a-fA-F]{64}", value) is not None


def _training_metadata(key, training, cap=None):
    if not isinstance(training, dict) or key not in TRAINING_METHODS:
        raise ValueError("真实训练证据缺失")
    if training.get("method") != TRAINING_METHODS[key]["key"]:
        raise ValueError("训练方法未验证或与标识不符")
    for field in ("steps", "trainable_parameters", "peak_cuda_bytes"):
        if type(training.get(field)) is not int or training[field] <= 0:
            raise ValueError("真实训练证据缺失：" + field)
    before = training.get("initial_trainable_sha256")
    after = training.get("final_trainable_sha256")
    if not _digest(before) or not _digest(after) or before.lower() == after.lower():
        raise ValueError("未取得真实优化参数变化证据")
    if isinstance(cap, int) and cap > 0 and training["peak_cuda_bytes"] > cap:
        raise ValueError("真实训练峰值超出保留的 CUDA 分配预算")
    if key == "cosyvoice3":
        spec = TRAINING_METHODS[key]
        if (
            training.get("base_model_revision") != SPECS[key]["revision"]
            or training.get("source_commit") != spec["source_commit"]
            or not _digest(training.get("llm_sha256"))
            or training["llm_sha256"].lower() == spec["base_llm_sha256"]
        ):
            raise ValueError("CosyVoice3 训练证据缺失，或 LM 未改变/不是已核对的官方 Base")
    return dict(training)


def validate_training(task, result):
    """从一次真实训练结果中返回规范化的资源、预览和训练数据。

    此操作并不认证训练能力。提交版本前，父进程必须通过第二个独立进程
    对训练后检查点执行 TTS。
    """
    key = task.get("engine")
    if task.get("type") != "train" or key not in TRAINING_METHODS:
        raise ValueError("未验证的新引擎训练任务")
    if not isinstance(result, dict) or set(result) != {"assets", "preview", "training"}:
        raise ValueError("训练结果协议不符")
    scope = _absolute_path(task.get("out_dir"), directory=True)
    asset = validate_checkpoint(key, result["assets"], scope=scope)
    preview = result["preview"]
    if not isinstance(preview, dict) or set(preview) != {"path", "marks", "rate"}:
        raise ValueError("训练试听结果协议不符")
    out = _absolute_path(task.get("preview_out"), scope=scope)
    if _absolute_path(preview.get("path"), scope=scope) != out:
        raise ValueError("试听路径与当前训练任务不符")
    line = task.get("preview")
    if not isinstance(line, dict) or not isinstance(task.get("items"), list):
        raise ValueError("训练任务缺少留出的试听参考")
    reference = _absolute_path(line.get("path"))
    for item in task["items"]:
        if _absolute_path(item.get("path")) == reference:
            raise ValueError("训练和留出试听使用了相同录音")
    metadata = validate_synthesis({"out": str(out), "lines": [line]},
                                  {"marks": preview["marks"], "rate": preview["rate"]})
    training = _training_metadata(key, result["training"], task.get("cap"))
    if key == "cosyvoice3":
        checkpoint_meta = _cosy_checkpoint_metadata(Path(asset["path"]))
        fields = ("method", "steps", "trainable_parameters", "peak_cuda_bytes",
                  "initial_trainable_sha256", "final_trainable_sha256",
                  "base_model_revision", "source_commit", "llm_sha256")
        if any(checkpoint_meta.get(field) != training.get(field) for field in fields):
            raise ValueError("CosyVoice3 checkpoint training.json 与任务返回证据不一致")
    return {"assets": asset, "preview": {"path": str(out), **metadata}, "training": training}


def _marker(key, root):
    return root / "runtimes/engine-ready" / (key + ".json")


def _training_marker(key, root):
    return root / "runtimes/engine-ready" / (key + ".training.json")


def _read_marker(path):
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return value if isinstance(value, dict) else {}


def _write_marker(target, payload):
    target.parent.mkdir(parents=True, exist_ok=True)
    temp = target.with_suffix(".tmp")
    temp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    temp.replace(target)
    return payload


def _fingerprint(key, root, *, training=False):
    """低成本本地过期检测，不是加密级模型审计。

    共享推理代码、运行时和模型资源改变会使两类证据失效。
    纯训练模块只额外影响训练证据，因此完成独立训练器不会使
    已验证的基础模型推理能力失效。
    """
    py, entry, model = _paths(key, root)
    if key not in LEGACY and not _new_install_complete(key, root):
        return None
    if not py.is_file() or not entry.is_file() or not model.is_dir():
        return None
    digest = hashlib.sha256()
    try:
        adapter_sources = sorted(entry.parent.glob(entry.stem.split("_")[0] + "_*.py"))
        adapter_sources = [
            path for path in adapter_sources
            if not any(word in path.stem for word in ("download", "setup", "smoke", "test"))
            and (training or "train" not in path.stem)
        ]
        for path in dict.fromkeys([entry, root / "backend/longform.py", *adapter_sources]):
            digest.update(str(path.relative_to(root)).encode("utf-8"))
            digest.update(path.read_bytes())
        if training:
            digest.update(json.dumps(TRAINING_METHODS.get(key, {}), sort_keys=True).encode("utf-8"))
        packages = py.parents[1] / "Lib/site-packages"
        runtime_metadata = sorted(packages.glob("*.dist-info/METADATA"))
        runtime_config = py.parents[1] / "pyvenv.cfg"
        if key == "cosyvoice3":
            # 已检出的适配器源码属于推理运行环境。
            source = root / "runtimes/cosyvoice3/src/cosyvoice"
            runtime_metadata.extend(sorted(source.rglob("*.py")))
        for path in [py, runtime_config, *runtime_metadata, *sorted(model.rglob("*"))]:
            if not path.is_file() or ".cache" in path.relative_to(root).parts or ".git" in path.relative_to(root).parts:
                continue
            st = path.stat()
            digest.update(str(path.relative_to(root)).encode("utf-8"))
            digest.update(f"{st.st_size}:{st.st_mtime_ns}".encode())
    except OSError:
        return None
    return digest.hexdigest()


def mark_reference_verified(key, task, result, *, device, root=ROOT):
    """仅在固定本地模型完成受控真实 GPU 冒烟测试后调用。

    目录或下载本身不是证据。调用方须验证实际适配器日志、CUDA 使用、
    预期上游版本及未发生回退；随后保存与当前本地资源和工作进程关联的来源信息。
    该标记绝不授权训练。
    """
    if key in LEGACY or task.get("engine") != key or task.get("type") != "tts" or task.get("weights") is not None:
        raise ValueError("只允许新引擎本机 Base 参考合成验证")
    if not isinstance(device, str) or not device.startswith("cuda"):
        raise ValueError("未核实实际 CUDA 设备")
    root = Path(root)
    fingerprint = _fingerprint(key, root)
    if not fingerprint:
        raise ValueError("本地模型或运行时不完整")
    validated = validate_synthesis(task, result)
    target = _marker(key, root)
    payload = {
        "key": key,
        "reference": True,
        "device": device,
        "sampleRate": validated["rate"],
        "fingerprint": fingerprint,
        "verifiedAt": datetime.now(timezone.utc).isoformat(),
    }
    return _write_marker(target, payload)


def mark_training_verified(key, train_task, train_result, verify_task, verify_result,
                           *, device, training_device, trained_tone_reference=False, root=ROOT):
    """仅在实际优化和独立 CUDA 重新加载后调用。

    调用方根据可信进程日志确认实际优化步骤、参数变化证据及设备，
    而非目录或标志。已验证合成须准确加载刚训练的检查点，
    并产生独立有效的输出。不得用于仅参考克隆。
    """
    if key not in TRAINING_METHODS or train_task.get("engine") != key:
        raise ValueError("训练方法尚未验证")
    required_reference = TRAINING_METHODS[key]["requires_reference"]
    if type(trained_tone_reference) is not bool or trained_tone_reference != required_reference:
        raise ValueError("训练版真实参考/语气能力未按实际模式验证")
    if any(not isinstance(d, str) or not d.startswith("cuda") for d in (device, training_device)):
        raise ValueError("未核实实际训练和独立试听 CUDA 设备")
    root = Path(root)
    trained = validate_training(train_task, train_result)
    if verify_task.get("engine") != key or verify_task.get("type") != "tts":
        raise ValueError("独立试听引擎与训练结果不一致")
    loaded = validate_checkpoint(key, verify_task.get("weights"))
    if loaded != trained["assets"]:
        raise ValueError("独立试听未使用刚训练的 checkpoint")
    if required_reference:
        # 调用方已独立确认适配器实际使用了逐段参考，
        # 而非仅接受未使用的字段。
        lines = verify_task.get("lines")
        if not isinstance(lines, list) or not lines:
            raise ValueError("训练版逐段参考能力未验证")
        for line in lines:
            if any(not isinstance(line.get(k), str) or not line[k].strip() for k in ("path", "prompt", "ref", "tone")):
                raise ValueError("独立训练版试听缺少真实逐段参考及语气")
            _absolute_path(line["path"])
    fresh = _absolute_path(verify_task.get("out"))
    if fresh == Path(trained["preview"]["path"]):
        raise ValueError("独立试听必须生成不同于训练内试听文件的新输出")
    verified = validate_synthesis(verify_task, verify_result)
    if verified["rate"] != trained["preview"]["rate"]:
        raise ValueError("独立试听采样率与训练试听不一致")
    fingerprint = _fingerprint(key, root)
    reference = _read_marker(_marker(key, root))
    if not fingerprint or not _reference_verified(key, reference, fingerprint):
        raise ValueError("请先验证当前本地 Base 参考合成能力")
    training_fingerprint = _fingerprint(key, root, training=True)
    if not training_fingerprint:
        raise ValueError("训练运行环境或方法文件已变化")
    if verified["rate"] != reference["sampleRate"]:
        raise ValueError("训练资产的实际采样率与该引擎参考合成不一致")
    meta = trained["training"]
    payload = {
        "key": key,
        "training": True,
        "trainedToneReference": trained_tone_reference,
        "device": device,
        "trainingDevice": training_device,
        "sampleRate": verified["rate"],
        "fingerprint": fingerprint,
        "trainingFingerprint": training_fingerprint,
        "verifiedAt": datetime.now(timezone.utc).isoformat(),
        "trainingEvidence": meta,
        "verificationWavSha256": hashlib.sha256(fresh.read_bytes()).hexdigest(),
    }
    return _write_marker(_training_marker(key, root), payload)


def _reference_verified(key, evidence, fingerprint):
    return (
        bool(fingerprint) and evidence.get("key") == key
        and evidence.get("reference") is True
        and str(evidence.get("device", "")).startswith("cuda")
        and type(evidence.get("sampleRate")) is int
        and evidence["sampleRate"] > 0
        and evidence.get("fingerprint") == fingerprint
    )


def _training_verified(key, evidence, fingerprint, training_fingerprint, rate):
    if key not in TRAINING_METHODS or not fingerprint or not training_fingerprint:
        return False
    if (evidence.get("key") != key or evidence.get("training") is not True
        or evidence.get("trainedToneReference") is not TRAINING_METHODS[key]["requires_reference"]
        or evidence.get("fingerprint") != fingerprint
        or evidence.get("trainingFingerprint") != training_fingerprint
        or evidence.get("sampleRate") != rate
        or not str(evidence.get("device", "")).startswith("cuda")
        or not str(evidence.get("trainingDevice", "")).startswith("cuda")
        or not _digest(evidence.get("verificationWavSha256"))):
        return False
    try:
        _training_metadata(key, evidence.get("trainingEvidence"))
    except ValueError:
        return False
    return True


def engine_catalog(root=ROOT):
    """状态 API 引擎目录，仅经验证的推理引擎可选。

    key/id 为同一个持久化键，不是可互换的引擎别名。
    inference/reference 均表示当前可用的参考合成能力。
    保留 v2/v2Pro 原有能力。新适配器必须具备当前真实 GPU 参考合成标记；
    训练由真实优化验证和独立留出检查点重新合成分别门控。
    """
    root = Path(root)
    rows = []
    for key, spec in SPECS.items():
        py, entry, model = _paths(key, root)
        installed = py.is_file() and entry.is_file() and model.is_dir()
        ready = training = False
        training_method = None
        training_method_label = None
        rate = None
        reason = "运行环境或模型文件未安装完整"
        training_reason = "本机完整训练与同引擎试听尚未验证"
        if key in LEGACY:
            shared = root / "models/gsv-v2final-pretrained"
            g = root / "runtimes/GPT-SoVITS-main/GPT_SoVITS"
            weight = model / ("s2Gv2Pro.pth" if key == "v2Pro" else "s2G2333k.pth")
            installed = installed and g.is_dir() and weight.is_file() and any(shared.glob("*.ckpt"))
            installed = installed and all((root / "models" / name).is_dir() for name in ("chinese-roberta-wwm-ext-large", "chinese-hubert-base"))
            ready = installed
            rate = 32000 if ready else None
            disc = model / ("s2Dv2Pro.pth" if key == "v2Pro" else "s2D2333k.pth")
            training = ready and disc.is_file() and any((root / "models/sv").glob("*.ckpt"))
            reason = "" if ready else reason
            training_reason = "" if training else "既有训练依赖或权重缺失"
        else:
            installed = _new_install_complete(key, root)
        if key not in LEGACY and installed:
            reason = "本地安装文件齐全，等待本机实际 CUDA 合成验证"
            evidence = _read_marker(_marker(key, root))
            fingerprint = _fingerprint(key, root) if evidence else None
            if _reference_verified(key, evidence, fingerprint):
                ready = True
                rate = evidence["sampleRate"]
                reason = ""
                training_evidence = _read_marker(_training_marker(key, root))
                training_fingerprint = (
                    _fingerprint(key, root, training=True) if training_evidence else None
                )
                training = _training_verified(key, training_evidence,
                                               fingerprint, training_fingerprint, rate)
                if training:
                    training_method = TRAINING_METHODS[key]["key"]
                    training_method_label = TRAINING_METHODS[key]["label"]
                    training_reason = ""
        training_verified = bool(training and key != "v2")
        if key == "v2" and training:
            verification_reason = "既有训练入口，本机 v2 训练尚未单独验证"
        elif key == "v2Pro" and training:
            verification_reason = "本机 v2Pro 工程样本一轮训练已验证；不代表真人音色质量"
        elif training_verified:
            verification_reason = "本机实际优化和独立 checkpoint 试听已验证；真人质量仍需验收"
        else:
            verification_reason = training_reason
        rows.append({
            "key": key,
            "id": key,
            "label": spec["label"],
            "installed": bool(installed),
            "ready": bool(ready),
            "inference": bool(ready),
            "reference": bool(ready),
            "training": bool(training),
            "trainingVerified": training_verified,
            "trainingVerificationReason": verification_reason,
            "reason": reason,
            "trainingReason": training_reason,
            "trainingMethod": training_method,
            "trainingMethodLabel": training_method_label,
            "trainedToneReference": key in LEGACY or (
                bool(training) and TRAINING_METHODS.get(key, {}).get("requires_reference") is True
            ),
            "trainingResume": key in LEGACY,
            "speedControl": "postprocess" if key == "qwen3-tts" else "native",
            "sampleRate": rate,
        })
    return rows


def require_engine(key, *, training=False, root=ROOT):
    spec_for(key)
    row = next(item for item in engine_catalog(root) if item["key"] == key)
    field = "training" if training else "inference"
    if not row[field]:
        why = row["trainingReason" if training else "reason"]
        raise ValueError(f"{row['label']} 暂不可用：{why}")
    return row
