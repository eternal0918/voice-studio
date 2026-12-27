"""官方 Fun-CosyVoice3-0.5B-2512 Base 的 VoiceStudio 离线适配器。

服务负责授权、参考选择、取消和单 GPU 任务队列。
该子进程只开放参考 TTS；零样本音色不是训练检查点。
"""
from __future__ import annotations

import argparse
from collections import OrderedDict
import importlib.metadata
import json
import math
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "runtimes" / "cosyvoice3" / "src"
MODEL = ROOT / "models" / "cosyvoice3"
REVISION = "29e01c4e8d000f4bcd70751be16fa94bf3d85a18"
MODEL_SIZES = {
    "cosyvoice3.yaml": 6934,
    "llm.pt": 2024669519,
    "flow.pt": 1329116148,
    "hift.pt": 83202622,
    "campplus.onnx": 28303423,
    "speech_tokenizer_v3.onnx": 969451503,
    "CosyVoice-BlankEN/config.json": 659,
    "CosyVoice-BlankEN/generation_config.json": 242,
    "CosyVoice-BlankEN/merges.txt": 1402109,
    "CosyVoice-BlankEN/model.safetensors": 988097824,
    "CosyVoice-BlankEN/tokenizer_config.json": 1287,
    "CosyVoice-BlankEN/vocab.json": 2776833,
}
PREFIX = "You are a helpful assistant.<|endofprompt|>"

def step(message: str) -> None:
    print("VS: " + message, flush=True)

def enforce_offline() -> None:
    os.environ.update(
        CUDA_VISIBLE_DEVICES="0", HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
        HF_DATASETS_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1",
        TOKENIZERS_PARALLELISM="false", OMP_NUM_THREADS="3",
        MKL_NUM_THREADS="3", OPENBLAS_NUM_THREADS="3",
    )
    def offline(event, args):
        if event == "socket.connect" and isinstance(args[1], tuple):
            if args[1][0] not in ("127.0.0.1", "::1", "localhost"):
                raise PermissionError("CosyVoice3 离线运行禁止外部网络连接")
        elif event == "socket.getaddrinfo" and args[0] not in (
            None, "127.0.0.1", "::1", "localhost"
        ):
            raise PermissionError("CosyVoice3 离线运行禁止外部 DNS 查询")
    sys.addaudithook(offline)

def check_assets() -> dict:
    missing = []
    for name, size in MODEL_SIZES.items():
        file = MODEL / name
        if not file.is_file() or file.stat().st_size != size:
            missing.append(name)
    for file in (
        SOURCE / "cosyvoice" / "cli" / "cosyvoice.py",
        SOURCE / "third_party" / "Matcha-TTS" / "matcha" / "models" / "components" / "flow_matching.py",
    ):
        if not file.is_file():
            missing.append(str(file))
    if missing:
        raise RuntimeError("CosyVoice3 Base 资源未完整安装：" + ", ".join(missing))
    versions = {}
    for package in (
        "torch", "torchaudio", "transformers", "hyperpyyaml", "modelscope",
        "onnxruntime", "openai-whisper", "numpy", "soundfile", "conformer",
        "diffusers", "pyworld", "x-transformers",
    ):
        try:
            versions[package] = importlib.metadata.version(package)
        except importlib.metadata.PackageNotFoundError:
            missing.append(package)
    if missing:
        raise RuntimeError("CosyVoice3 隔离环境缺依赖：" + ", ".join(missing))
    return {"model_revision": REVISION, "assets_present": True, "packages": versions,
            "reference_verified": False, "training_verified": False}

def setup_imports() -> None:
    # 上游示例要求将官方 Matcha-TTS 子模块加入 sys.path。
    sys.path[:0] = [str(SOURCE), str(SOURCE / "third_party" / "Matcha-TTS"),
                    str(ROOT / "backend")]
    os.chdir(SOURCE)

def normalized_prompt(prompt: str) -> str:
    if not isinstance(prompt, str) or not prompt.strip():
        raise ValueError("参考录音缺少已校对转写")
    if "<|" in prompt or "|>" in prompt:
        raise ValueError("参考转写不支持模型内部控制标记")
    return PREFIX + prompt

def checkpoint_llm(assets: dict | None) -> Path | None:
    if assets is None:
        return None
    if not isinstance(assets, dict) or assets.get("kind") != "checkpoint_dir":
        raise ValueError("CosyVoice3 训练资产格式错误")
    directory = Path(assets.get("path", "")).resolve(strict=True)
    if directory == MODEL or MODEL in directory.parents or SOURCE in directory.parents:
        raise ValueError("训练资产不能指向官方 Base 模型")
    manifest = directory / "training.json"
    path = directory / "llm.pt"
    if not manifest.is_file() or not path.is_file() or path.stat().st_size < 1024 ** 3:
        raise ValueError("CosyVoice3 训练 checkpoint 资源不完整")
    meta = json.loads(manifest.read_text("utf8"))
    if (meta.get("method") != "cosyvoice3-lm-partial-layers"
        or meta.get("base_model_revision") != REVISION
        or meta.get("source_commit") != "06becc8476ae40d1cb9afe8143e7311e650a301c"
        or not isinstance(meta.get("steps"), int) or meta["steps"] <= 0
        or meta.get("initial_trainable_sha256") == meta.get("final_trainable_sha256")
        or meta.get("llm_sha256") == "69f43bd545131c30e98947fb360ea8b4dc9916d8e83dded7757c7ea4f5a24970"
        or not isinstance(meta.get("llm_sha256"), str)
        or len(meta["llm_sha256"]) != 64):
        raise ValueError("CosyVoice3 训练 checkpoint 证据无效")
    return path


def run_training_job(job: dict) -> dict:
    # 调度器仅使用 CPU。训练和强制重新加载预览各自使用子进程，
    # 前者必须退出后，后者才能加载模型。
    import subprocess
    def child(script: Path, payload: dict) -> dict:
        process = subprocess.Popen(
            [sys.executable, "-u", str(script)], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            encoding="utf-8", errors="replace",
            env={**os.environ, "PYTHONUTF8": "1"},
        )
        result = None
        last = ""
        try:
            assert process.stdin is not None and process.stdout is not None
            process.stdin.write(json.dumps(payload, ensure_ascii=False) + "\n")
            process.stdin.close()
            for line in process.stdout:
                line = line.strip()
                if line.startswith("RESULT:"):
                    if result is not None:
                        raise RuntimeError("CosyVoice3 子阶段返回重复结果")
                    result = json.loads(line[7:])
                elif line:
                    last = line
                    print(line, flush=True)
            if process.wait() or not isinstance(result, dict):
                raise RuntimeError("CosyVoice3 子阶段失败：" + last[-500:])
            return result
        finally:
            if process.poll() is None:
                process.kill()
            process.wait()
            if process.stdout is not None:
                process.stdout.close()
    trained = child(Path(__file__).with_name("cosy_train.py").resolve(), job)
    weights = trained["assets"]
    checkpoint_llm(weights)
    preview_out = str(Path(job["preview_out"]).resolve())
    step("训练进程已退出 · 启动新的 CUDA 进程重载独立 checkpoint")
    preview = child(Path(__file__).resolve(), {
        "type": "tts", "engine": "cosyvoice3", "cap": job["cap"],
        "out": preview_out, "lines": [job["preview"]], "weights": weights,
    })
    if not Path(preview_out).is_file():
        raise RuntimeError("训练 checkpoint 独立试听未生成")
    return {
        "assets": weights, "training": trained["training"],
        "preview": {"path": preview_out, **preview},
    }


def load_cosyvoice3_half_resident(model_dir, torch, *, checkpoint=None):
    """遵循上游严格加载器语义，先在 CPU 暂存权重。

    上游 fp16 仅启用 autocast；常驻 FP32 LLM 和 DiT 权重及其 FP16
    autocast 副本可能超出笔记本的 8GiB 显存预算。
    LLM 和 DiT 使用 FP16（已选定的官方推理精度），保留 HiFT 声码器
    FP32 以兼容 FFT，并保证所有合成计算模块位于 CUDA。
    不修改磁盘上的供应商文件或权重。
    """
    from cosyvoice.cli.cosyvoice import AutoModel, CosyVoice3
    from cosyvoice.cli.model import CosyVoice3Model
    original_load = CosyVoice3Model.load

    def load(self, llm_model, flow_model, hift_model):
        for module, path, dtype, is_hift in (
            (self.llm, checkpoint or llm_model, torch.float16, False),
            (self.flow, flow_model, torch.float16, False),
            (self.hift, hift_model, torch.float32, True),
        ):
            state = torch.load(path, map_location="cpu", weights_only=True)
            if is_hift:
                state = {key.replace("generator.", ""): value for key, value in state.items()}
            module.load_state_dict(state, strict=True)
            del state
            # 在 CPU 上转换精度，避免 GPU 短时间重复保存完整 FP32 权重。
            module.to(dtype=dtype)
            module.to(self.device).eval()
    CosyVoice3Model.load = load
    try:
        model = AutoModel(model_dir=str(model_dir), fp16=True,
                          load_trt=False, load_vllm=False)
    finally:
        CosyVoice3Model.load = original_load
    if not isinstance(model, CosyVoice3):
        raise RuntimeError("加载的不是官方 CosyVoice3 模型")
    for name, module, dtype in (
        ("LLM", model.model.llm, torch.float16),
        ("DiT", model.model.flow, torch.float16),
        ("HiFT", model.model.hift, torch.float32),
    ):
        params = list(module.parameters())
        if not params or any(p.device.type != "cuda" for p in params):
            raise RuntimeError(f"{name} 未在 CUDA 上加载")
        if any(p.is_floating_point() and p.dtype != dtype for p in params):
            raise RuntimeError(f"{name} 实际权重精度错误")
        size = sum(p.numel() * p.element_size() for p in params)
        step(f"{name} CUDA resident {dtype} · parameters={size/2**30:.3f} GiB")
    torch.cuda.empty_cache()
    step(f"载入后 CUDA allocated={torch.cuda.memory_allocated()/2**30:.3f} GiB "
         f"reserved={torch.cuda.memory_reserved()/2**30:.3f} GiB")
    return model


def run(job: dict) -> dict:
    if job.get("engine") != "cosyvoice3" or job.get("type") != "tts":
        raise ValueError("CosyVoice3 当前仅支持已验证的参考语音合成；训练未开放")
    checkpoint = checkpoint_llm(job.get("weights"))
    check_assets()
    setup_imports()
    import numpy as np
    import soundfile as sf
    import torch
    import onnxruntime
    from longform import render_lines

    torch.set_num_threads(3)
    torch.set_num_interop_threads(1)
    if not torch.cuda.is_available():
        raise RuntimeError("CosyVoice3 CUDA 不可用，不会静默回退 CPU")
    cap = job["cap"]
    if not isinstance(cap, int) or cap <= 0:
        raise ValueError("显存预算无效")
    total = torch.cuda.get_device_properties(0).total_memory
    torch.cuda.set_per_process_memory_fraction(min(1.0, cap / total), 0)
    torch.cuda.reset_peak_memory_stats(0)
    step(f"CosyVoice3 Base · CUDA {torch.version.cuda} · {torch.cuda.get_device_name(0)}")
    if "CUDAExecutionProvider" not in onnxruntime.get_available_providers():
        # 上游 Windows 依赖使用 onnxruntime CPU 处理参考音频的
        # 分词和嵌入；实际 LLM、flow、vocoder 均在 CUDA 上运行。
        step("参考特征提取使用官方 Windows ONNX CPU provider；合成模型使用 CUDA")
    model = load_cosyvoice3_half_resident(MODEL, torch, checkpoint=checkpoint)
    if model.model.device.type != "cuda":
        raise RuntimeError("CosyVoice3 未在指定 CUDA 模型上加载")
    step(f"官方 Base 模型已载入 · {model.sample_rate} Hz")
    if checkpoint is not None:
        step("已严格重载独立训练 LLM checkpoint；仍使用逐段参考音色和转写")
    references: OrderedDict[tuple[str, str], str] = OrderedDict()
    serial = 0

    def infer(line: dict, chunk: str):
        nonlocal serial
        if "<|" in chunk or "|>" in chunk:
            raise ValueError("文稿不支持模型内部控制标记")
        source = Path(line["path"]).resolve(strict=True)
        if not source.is_file():
            raise ValueError("参考录音不存在")
        prompt = normalized_prompt(line["prompt"])
        key = (str(source), prompt)
        if key not in references:
            info = sf.info(source)
            if info.samplerate < 16000 or not 0 < info.duration <= 30:
                raise ValueError("CosyVoice3 参考录音需不超过30秒且采样率至少16kHz")
            # 仅缓存有界的单任务参考特征；不得将音频、说话人缓存
            # 或任何权重持久化为训练版本。
            if len(references) >= 2:
                _, old = references.popitem(last=False)
                model.frontend.spk2info.pop(old, None)
            serial += 1
            spk = f"voicestudio-ref-{serial}"
            if not model.add_zero_shot_spk(prompt, str(source), spk):
                raise RuntimeError("提取参考音色失败")
            references[key] = spk
            step("参考音色与转写特征已缓存（仅本任务）")
        else:
            references.move_to_end(key)
        speed = float(line["speed"])
        if not math.isfinite(speed) or not .6 <= speed <= 1.6:
            raise ValueError("语速无效")
        # CosyVoice3 原生文本规范化支持多语言文本。
        # 官方示例采用此模式，无需外部文本服务或下载。
        for output in model.inference_zero_shot(
            chunk, "", "", zero_shot_spk_id=references[key],
            stream=False, speed=speed, text_frontend=False
        ):
            samples = output["tts_speech"].detach().float().cpu().numpy().reshape(-1)
            if not samples.size or not np.isfinite(samples).all():
                raise ValueError("CosyVoice3 生成了无效音频")
            yield int(model.sample_rate), np.clip(samples, -1.0, 1.0)

    with torch.inference_mode():
        result = render_lines(job["lines"], job["out"], infer, step)
    peak = torch.cuda.max_memory_allocated(0)
    reserved = torch.cuda.max_memory_reserved(0)
    step(f"CosyVoice3 显存峰值 allocated={peak/2**30:.3f} GiB reserved={reserved/2**30:.3f} GiB")
    return result

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    enforce_offline()
    if args.check:
        print(json.dumps(check_assets(), ensure_ascii=False), flush=True)
        return
    job = json.loads(sys.stdin.buffer.readline())
    result = run_training_job(job) if job.get("type") == "train" else run(job)
    print("RESULT:" + json.dumps(result, ensure_ascii=False), flush=True)

if __name__ == "__main__":
    main()
