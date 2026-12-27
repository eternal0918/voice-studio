"""Qwen3-TTS 0.6B 离线 GPU 工作进程，使用其独立 Python 运行。"""
import json
import math
import os
import subprocess
import sys
import uuid
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[1]
ROOT = BACKEND.parent
BASE = ROOT / "models" / "qwen3-tts"
RUNTIME = ROOT / "runtimes" / "qwen-tts"
FFMPEG = ROOT / "runtimes" / "GPT-SoVITS-main" / "ffmpeg.exe"
REQUIRED = (
    "config.json", "generation_config.json", "merges.txt",
    "model.safetensors", "preprocessor_config.json", "tokenizer_config.json",
    "vocab.json", "speech_tokenizer/config.json",
    "speech_tokenizer/configuration.json", "speech_tokenizer/model.safetensors",
    "speech_tokenizer/preprocessor_config.json",
)
SPEAKER = "voice_studio"
sys.path.insert(0, str(BACKEND))
os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"


def log(text):
    print("VS: " + str(text), flush=True)


def _local_file(value):
    if not value:
        raise ValueError("缺少本机授权参考录音")
    path = Path(value)
    if not path.is_absolute() or not path.is_file():
        raise ValueError("参考录音不存在或不是本机文件")
    return path.resolve(strict=True)


def _checkpoint(assets):
    if assets is None or assets == []:
        path, speaker = BASE, None
        if not (BASE / ".voice-studio-ready.json").is_file():
            raise ValueError("Qwen3-TTS 基座未完整安装/验真")
        if (BASE / "model.safetensors").stat().st_size != 1829344272:
            raise ValueError("Qwen3-TTS 基座权重不完整")
    elif isinstance(assets, dict) and assets.get("kind") == "checkpoint_dir":
        path = Path(assets["path"])
        if not path.is_absolute():
            raise ValueError("Qwen训练版本路径必须为本机绝对路径")
        path = path.resolve(strict=True)
        speaker = assets.get("speaker", SPEAKER)
        if speaker != SPEAKER:
            raise ValueError("Qwen训练版本音色标识无效")
    else:
        raise ValueError("不是可用的Qwen3-TTS权重版本")
    for name in REQUIRED:
        entry = path / name
        if not entry.is_file() or not entry.stat().st_size:
            raise ValueError(f"Qwen权重缺少 {name}")
        if path not in entry.resolve().parents:
            raise ValueError("Qwen权重文件链接超出权重目录")
    if (path / "speech_tokenizer/model.safetensors").stat().st_size != 682293092:
        raise ValueError("Qwen音频Tokenizer不完整")
    config = json.loads((path / "config.json").read_text(encoding="utf-8"))
    kind = "custom_voice" if speaker else "base"
    if config.get("tts_model_type") != kind:
        raise ValueError("Qwen权重类型与音色版本不匹配")
    if speaker and config.get("talker_config", {}).get("spk_id", {}).get(speaker) != 3000:
        raise ValueError("Qwen训练音色标识损坏")
    return path, speaker


def configure_cuda(cap):
    import torch

    if not torch.cuda.is_available():
        raise RuntimeError("Qwen3-TTS 需要 NVIDIA CUDA GPU，不允许静默切换 CPU")
    total = torch.cuda.get_device_properties(0).total_memory
    if not isinstance(cap, (int, float)) or cap <= 0:
        raise ValueError("GPU 显存预算无效")
    torch.cuda.set_device(0)
    torch.cuda.set_per_process_memory_fraction(min(1.0, cap / total), 0)
    torch.cuda.reset_peak_memory_stats(0)
    torch.manual_seed(42)
    torch.set_num_threads(4)
    dtype = torch.bfloat16 if torch.cuda.is_bf16_supported() else torch.float16
    log(f"Qwen3-TTS · CUDA:0 · {torch.cuda.get_device_name(0)} · {dtype} · SDPA · 预算 {cap/2**30:.2f} GiB")
    return torch, dtype


def _mono(samples):
    import numpy as np

    result = np.asarray(samples, dtype=np.float32)
    if result.ndim == 2 and 1 in result.shape:
        result = result.reshape(-1)
    if result.ndim != 1 or not result.size or not np.isfinite(result).all():
        raise ValueError("Qwen返回无效/非单声道音频")
    result = result.clip(-1.0, 1.0)
    if not result.any():
        raise ValueError("Qwen返回静音")
    return result


def _tempo(samples, rate, speed):
    import numpy as np

    if not isinstance(speed, (int, float)) or not .6 <= speed <= 1.6:
        raise ValueError("语速必须为0.6～1.6")
    if abs(speed - 1.0) < 1e-6:
        return samples
    if not FFMPEG.is_file():
        raise RuntimeError("Qwen语速后处理需要项目现有FFmpeg")
    cmd = [
        str(FFMPEG), "-hide_banner", "-loglevel", "error", "-nostdin",
        "-f", "f32le", "-ar", str(rate), "-ac", "1", "-i", "pipe:0",
        "-af", f"atempo={speed:g}", "-f", "f32le", "-ac", "1", "pipe:1",
    ]
    completed = subprocess.run(
        cmd, input=samples.astype("<f4", copy=False).tobytes(),
        stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0), check=False,
    )
    if completed.returncode or len(completed.stdout) % 4:
        raise RuntimeError("Qwen语速后处理失败")
    return _mono(np.frombuffer(completed.stdout, dtype="<f4"))


def synthesize(job):
    from longform import render_lines

    path, speaker = _checkpoint(job.get("weights"))
    lines = job.get("lines") or []
    if not lines:
        raise ValueError("文稿不可为空")
    if speaker is not None and any(x.get("tone", "自然") != "自然" for x in lines):
        raise ValueError("Qwen 0.6B已训练版本仅自然语气，不支持逐段参考或指令语气")
    # 在加载模型前检查参考音频。CustomVoice 明确不声称支持
    # 参考条件控制：训练产物仅要求支持自然语气。
    if speaker is None:
        for line in lines:
            _local_file(line.get("path"))
            if not isinstance(line.get("prompt"), str) or not line["prompt"].strip():
                raise ValueError("Qwen参考克隆需要已校对参考文本")
    out = Path(job["out"])
    if not out.is_absolute():
        raise ValueError("输出路径必须为本机绝对路径")
    out.parent.mkdir(parents=True, exist_ok=True)
    torch, dtype = configure_cuda(job["cap"])
    from qwen_tts import Qwen3TTSModel

    model = Qwen3TTSModel.from_pretrained(
        str(path), device_map="cuda:0", dtype=dtype,
        attn_implementation="sdpa", local_files_only=True,
    )
    if model.device.type != "cuda":
        raise RuntimeError("Qwen模型未在GPU上加载")
    log("Qwen权重已加载 · " + ("训练版自然语气" if speaker else "参考档案 · 逐段参考"))
    ref_key, ref_prompt = None, None

    def infer(line, chunk):
        nonlocal ref_key, ref_prompt
        if speaker:
            wavs, rate = model.generate_custom_voice(
                text=chunk, language="Auto", speaker=speaker, max_new_tokens=2048
            )
        else:
            key = (str(_local_file(line["path"])), line["prompt"])
            if key != ref_key:
                ref_prompt = None  # GPU 上仅保留一个参考提示。
                ref_prompt = model.create_voice_clone_prompt(
                    ref_audio=key[0], ref_text=key[1], x_vector_only_mode=False
                )
                ref_key = key
            wavs, rate = model.generate_voice_clone(
                text=chunk, language="Auto", voice_clone_prompt=ref_prompt,
                max_new_tokens=2048,
            )
        if len(wavs) != 1 or not int(rate) > 0:
            raise ValueError("Qwen返回音频批次或采样率无效")
        rate = int(rate)
        samples = _mono(wavs[0])
        speed = line.get("speed", 1.0)
        if speed != 1.0:
            log(f"语速 {speed:g}× · FFmpeg保音高后处理")
            samples = _tempo(samples, rate, speed)
        yield rate, samples

    result = render_lines(lines, out, infer, log)
    torch.cuda.synchronize()
    peak = torch.cuda.max_memory_reserved(0)
    log(f"Qwen真实CUDA峰值保留 {peak/2**30:.3f} GiB")
    return result


def _child(argv, payload=None):
    env = dict(os.environ, PYTHONUTF8="1", PYTHONUNBUFFERED="1")
    parsed = None
    process = subprocess.Popen(
        argv, stdin=subprocess.PIPE if payload is not None else subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        encoding="utf-8", errors="replace", env=env,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    if payload is not None:
        process.stdin.write(json.dumps(payload, ensure_ascii=False) + "\n")
        process.stdin.close()
    for row in process.stdout:
        line = row.strip()
        if line.startswith("RESULT:"):
            if parsed is not None:
                process.kill()
                raise RuntimeError("子进程返回重复结果")
            parsed = json.loads(line[7:])
        elif line.startswith("VS:"):
            print(line, flush=True)
        elif line:
            log(line)
    if process.wait():
        raise RuntimeError(f"Qwen子进程失败，退出码 {process.returncode}")
    return parsed


def train(job):
    import numpy as np
    import soundfile as sf
    from scipy.signal import resample_poly

    epochs = job.get("epochs")
    if not isinstance(epochs, int) or not 1 <= epochs <= 8:
        raise ValueError("Qwen训练轮数无效")
    if not job.get("items"):
        raise ValueError("没有可训练授权素材")
    preview = job.get("preview") or {}
    if preview.get("tone", "自然") != "自然" or not str(preview.get("text", "")).strip():
        raise ValueError("Qwen训练版验证试听必须是自然语气且有文稿")
    base, _ = _checkpoint(None)
    task_dir = Path(job["out_dir"])
    preview_out = Path(job["preview_out"])
    if not task_dir.is_absolute() or not preview_out.is_absolute():
        raise ValueError("训练输出路径必须为本机绝对路径")
    run = task_dir / ("qwen-" + uuid.uuid4().hex[:12])
    run.mkdir(parents=True, exist_ok=False)
    # 使用一条授权训练素材作为固定 24kHz 参考；
    # 独立留出的预览录音不得参与训练。
    wav, sr = sf.read(_local_file(job["items"][0].get("path")), dtype="float32", always_2d=True)
    wav = wav.mean(axis=1)
    if sr != 24000:
        gcd = math.gcd(sr, 24000)
        wav = resample_poly(wav, 24000 // gcd, sr // gcd)
    reference = run / "reference.wav"
    sf.write(reference, _mono(wav), 24000, subtype="PCM_16")
    raw = run / "raw.jsonl"
    rows = []
    for item in job["items"]:
        text = item.get("text")
        if not isinstance(text, str) or not text.strip():
            raise ValueError("训练素材缺少校对文本")
        rows.append({"audio": str(_local_file(item["path"])), "text": text,
                     "ref_audio": str(reference)})
    raw.write_text("".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows),
                   encoding="utf-8")
    encoded = run / "encoded.jsonl"
    evidence = run / "training-evidence.json"
    stage = Path(__file__).with_name("qwen_train_stage.py")
    cap = str(job["cap"])
    log(f"Qwen训练准备 · {len(rows)}条素材 · 官方24kHz数据格式")
    _child([sys.executable, "-X", "utf8", "-u", str(stage), "prepare",
            str(base), str(raw), str(encoded), cap])
    log("Qwen真实局部层SFT · 批次1 · SDPA")
    _child([sys.executable, "-X", "utf8", "-u", str(stage), "sft",
            str(base), str(encoded), str(run), str(epochs), cap, str(evidence)])
    training = json.loads(evidence.read_text(encoding="utf-8"))
    if training["steps"] <= 0 or training["initial_trainable_sha256"] == training["final_trainable_sha256"]:
        raise RuntimeError("Qwen未验证到真实权重更新")
    checkpoint = run / f"checkpoint-epoch-{epochs - 1}"
    assets = {"kind": "checkpoint_dir", "path": str(checkpoint.resolve()), "speaker": SPEAKER}
    _checkpoint(assets)
    log("训练权重保存完毕 · 独立新进程加载进行自然语气试听验证")
    result = _child(
        [sys.executable, "-X", "utf8", "-u", str(Path(__file__))],
        {"type": "tts", "engine": "qwen3-tts", "cap": job["cap"], "out": str(preview_out),
         "weights": assets, "lines": [{**preview, "tone": "自然", "speed": preview.get("speed", 1.0),
                                      "pause": preview.get("pause", 0.0)}]},
    )
    if not result or not preview_out.is_file() or preview_out.stat().st_size <= 44:
        raise RuntimeError("Qwen训练版本独立重载试听未验证")
    return {"assets": assets, "preview": {"path": str(preview_out), **result}, "training": training}


def main():
    job = json.loads(sys.stdin.buffer.readline())
    if job.get("engine") != "qwen3-tts":
        raise ValueError("非Qwen任务")
    if job["type"] == "tts":
        result = synthesize(job)
    elif job["type"] == "train":
        result = train(job)
    else:
        raise ValueError("未知Qwen任务")
    print("RESULT:" + json.dumps(result, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()

