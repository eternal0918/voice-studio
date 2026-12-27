"""使用官方 LLM 交叉熵目标进行实验性 CosyVoice3 部分层监督微调。

不使用 DeepSpeed/NCCL，也不修改上游源代码。单进程训练器冻结
主干网络，仅训练末层和语音解码器。只有优化步骤改变可训练参数摘要后，
才是真实检查点。服务在标记训练可用前，仍须通过独立进程的 GPU 重新加载和预览。
"""
from __future__ import annotations

import hashlib
import json
import math
import os
from pathlib import Path
import sys

from cosy_engine import (
    MODEL, ROOT, SOURCE, REVISION, PREFIX, check_assets, setup_imports, step,
    enforce_offline,
)

METHOD = "cosyvoice3-lm-partial-layers"
SOURCE_COMMIT = "06becc8476ae40d1cb9afe8143e7311e650a301c"
BASE_LLM_SHA256 = "69f43bd545131c30e98947fb360ea8b4dc9916d8e83dded7757c7ea4f5a24970"


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        while chunk := source.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def trainable_hash(parameters) -> str:
    import torch
    digest = hashlib.sha256()
    for name, parameter in parameters:
        value = parameter.detach().cpu().contiguous()
        digest.update(name.encode("utf8"))
        digest.update(str(tuple(value.shape)).encode("ascii"))
        digest.update(str(value.dtype).encode("ascii"))
        digest.update(value.view(torch.uint8).numpy().tobytes())
    return digest.hexdigest()


def validate_job(job: dict):
    if job.get("engine") != "cosyvoice3" or job.get("type") != "train":
        raise ValueError("CosyVoice3 训练请求无效")
    items = job.get("items")
    if not isinstance(items, list) or len(items) < 4:
        raise ValueError("CosyVoice3 至少需要4段已授权训练录音，另留1段试听")
    if job.get("epochs") not in (1, 2, 4, 8):
        raise ValueError("训练轮数无效")
    preview = job.get("preview")
    if not isinstance(preview, dict):
        raise ValueError("缺少留出试听")
    paths, ids, digests = set(), set(), set()
    prepared = []
    for item in items:
        name = item.get("id")
        transcript = item.get("text")
        path = Path(item["path"]).resolve(strict=True)
        if not path.is_file() or not isinstance(name, str) or not name:
            raise ValueError("训练录音不存在或缺少ID")
        if not isinstance(transcript, str) or not transcript.strip() or "<|" in transcript:
            raise ValueError("训练录音缺少有效校对文本")
        checksum = sha_file(path)
        if name in ids or path in paths or checksum in digests:
            raise ValueError("训练样本存在重复录音或ID")
        paths.add(path)
        ids.add(name)
        digests.add(checksum)
        prepared.append((path, transcript))
    holdout = Path(preview["path"]).resolve(strict=True)
    if holdout in paths or sha_file(holdout) in digests:
        raise ValueError("留出试听录音不能进入训练")
    out = Path(job["out_dir"]).resolve()
    if out == MODEL or MODEL in out.parents or SOURCE in out.parents:
        raise ValueError("不能覆盖官方 Base 资源")
    return prepared, out


def run_train(job):
    items, out = validate_job(job)
    check_assets()
    setup_imports()
    import torch
    import onnxruntime
    import numpy as np
    import whisper
    import soundfile as sf
    from hyperpyyaml import load_hyperpyyaml
    from cosyvoice.utils.file_utils import load_wav
    from cosyvoice.llm.llm import CosyVoice3LM

    torch.set_num_threads(3)
    torch.set_num_interop_threads(1)
    if not torch.cuda.is_available():
        raise RuntimeError("CosyVoice3 CUDA 不可用")
    cap = job["cap"]
    if not isinstance(cap, int) or cap <= 0:
        raise ValueError("训练显存预算无效")
    total = torch.cuda.get_device_properties(0).total_memory
    torch.cuda.set_per_process_memory_fraction(min(1.0, cap / total), 0)
    torch.cuda.reset_peak_memory_stats(0)
    device = torch.device("cuda:0")
    if not torch.cuda.is_bf16_supported():
        raise RuntimeError("本机 CUDA 未支持官方兼容的 BF16 训练")
    step(f"CosyVoice3 部分层训练 · CUDA {torch.version.cuda} · {torch.cuda.get_device_name(0)}")
    # 遵循上游 train.py 的模型专用覆盖逻辑：
    # 自回归 LLM 专用优化进程不加载 flow 和 vocoder。
    with (MODEL / "cosyvoice3.yaml").open("r", encoding="utf8") as yaml:
        cfg = load_hyperpyyaml(yaml, overrides={
            "qwen_pretrain_path": str(MODEL / "CosyVoice-BlankEN"),
            "flow": None, "hift": None, "hifigan": None,
        })
    model = cfg["llm"]
    if not isinstance(model, CosyVoice3LM):
        raise RuntimeError("官方 CosyVoice3LM 训练模型不匹配")
    base = torch.load(MODEL / "llm.pt", map_location="cpu", weights_only=True)
    model.load_state_dict(base, strict=True)
    del base
    model.requires_grad_(False)
    last = model.llm.model.model.layers[-1]
    last.requires_grad_(True)
    model.llm_decoder.requires_grad_(True)
    model.eval()
    last.train()
    model.llm_decoder.train()
    # 冻结权重采用与 autocast 一致的 BF16 计算精度，
    # 避免在 CUDA 上保留整个 0.5B 主干网络的第二份 FP32 副本。
    # 可训练参数及其 Adam 状态保留全精度。
    # 以下从未修改的原始 FP32 基础权重重建检查点。
    for parameter in model.parameters():
        if not parameter.requires_grad and parameter.is_floating_point():
            parameter.data = parameter.data.to(torch.bfloat16)
    model.to(device)
    parameters = [(name, p) for name, p in model.named_parameters() if p.requires_grad]
    if any(p.dtype != torch.float32 for _, p in parameters):
        raise RuntimeError("Trainable CosyVoice3 parameters must retain FP32 precision")
    torch.cuda.empty_cache()
    step(f"CUDA train resident allocated={torch.cuda.memory_allocated()/2**30:.3f} GiB")
    if not parameters:
        raise RuntimeError("没有实际可训练参数")
    initial = trainable_hash(parameters)
    count = sum(p.numel() for _, p in parameters)
    step(f"冻结其余骨干 · 最后1层及speech decoder · {count} 可训练参数")

    tokenizer = cfg["get_tokenizer"]()
    allowed = cfg["allowed_special"]
    instruct_ids = tokenizer.encode(PREFIX, allowed_special=allowed)
    option = onnxruntime.SessionOptions()
    option.intra_op_num_threads = 1
    session = onnxruntime.InferenceSession(
        str(MODEL / "speech_tokenizer_v3.onnx"), sess_options=option,
        providers=["CPUExecutionProvider"],
    )
    encoded = []
    for i, (path, text) in enumerate(items):
        info = sf.info(path)
        if not 0 < info.duration <= 30 or info.samplerate < 16000:
            raise ValueError("CosyVoice3 训练录音需不超过30秒且至少16kHz采样率")
        speech = load_wav(str(path), 16000)
        feat = whisper.log_mel_spectrogram(speech, n_mels=128)
        inputs = session.get_inputs()
        token = session.run(None, {
            inputs[0].name: feat.numpy(),
            inputs[1].name: np.array([feat.shape[2]], dtype=np.int32),
        })[0].flatten().tolist()
        text_ids = tokenizer.encode(text, allowed_special=allowed)
        if not token or not text_ids or min(token) < 0 or max(token) >= model.speech_token_size:
            raise RuntimeError("训练语音或文本 token 无效")
        batch = {}
        for key, values in (
            ("speech_token", token), ("text_token", text_ids),
            ("instruct_token", instruct_ids),
        ):
            batch[key] = torch.tensor([values], dtype=torch.long)
            batch[key + "_len"] = torch.tensor([len(values)], dtype=torch.int32)
        encoded.append(batch)
        step(f"训练特征 {i+1}/{len(items)} · speech={len(token)} text={len(text_ids)}")
    del session
    optimizer = torch.optim.Adam([p for _, p in parameters], lr=1e-5)
    losses = []
    for epoch in range(job["epochs"]):
        for i, batch in enumerate(encoded):
            optimizer.zero_grad(set_to_none=True)
            with torch.autocast(device_type="cuda", dtype=torch.bfloat16):
                loss = model(batch, device)["loss"]
            val = float(loss.detach().cpu())
            if not math.isfinite(val):
                raise RuntimeError("CosyVoice3 训练 loss 非有限值")
            loss.backward()
            grad = torch.nn.utils.clip_grad_norm_([p for _, p in parameters], 5.0)
            if not torch.isfinite(grad):
                raise RuntimeError("CosyVoice3 训练梯度非有限值")
            optimizer.step()
            losses.append(val)
            step(f"CosyVoice3 LLM SFT 第 {epoch+1}/{job['epochs']} 轮 · {i+1}/{len(items)} · loss={val:.6f}")
    final = trainable_hash(parameters)
    if final == initial or not losses:
        raise RuntimeError("未发生真实参数变化，拒绝发布训练结果")
    peak = torch.cuda.max_memory_allocated(0)
    reserved = torch.cuda.max_memory_reserved(0)
    checkpoint = out / "cosyvoice3-trained"
    checkpoint.mkdir(parents=True, exist_ok=False)
    path = checkpoint / "llm.pt"
    tmp = checkpoint / "llm.pt.part"
    del optimizer
    # 恢复未修改的原始 FP32 张量，而非临时 BF16 推理副本。
    # 仅用优化器更新后的参数替换基础状态。
    trained_parameters = {name: p.detach().cpu() for name, p in parameters}
    del parameters, model
    state = torch.load(MODEL / "llm.pt", map_location="cpu", weights_only=True)
    for name, value in trained_parameters.items():
        if name not in state or state[name].shape != value.shape:
            raise RuntimeError("Trained parameter does not match Base checkpoint")
        state[name] = value.to(state[name].dtype)
    torch.save(state, tmp)
    tmp.replace(path)
    del state
    file_hash = sha_file(path)
    if file_hash == BASE_LLM_SHA256:
        raise RuntimeError("训练 checkpoint 等同于 Base，拒绝发布")
    report = {
        "method": METHOD, "base_model_revision": REVISION,
        "source_commit": SOURCE_COMMIT, "llm_sha256": file_hash,
        "steps": len(losses), "trainable_parameters": count,
        "initial_trainable_sha256": initial, "final_trainable_sha256": final,
        "peak_cuda_bytes": peak, "peak_reserved_bytes": reserved,
        "first_loss": losses[0], "last_loss": losses[-1],
    }
    target = checkpoint / "training.json"
    target_tmp = checkpoint / "training.json.part"
    target_tmp.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf8")
    target_tmp.replace(target)
    step(f"新 checkpoint 已写入，待独立重载试听 · CUDA峰值 {peak/2**30:.3f} GiB")
    return {"assets": {"kind": "checkpoint_dir", "path": str(checkpoint)},
            "training": report}


def main():
    enforce_offline()
    job = json.loads(sys.stdin.buffer.readline())
    result = run_train(job)
    print("RESULT:" + json.dumps(result, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
