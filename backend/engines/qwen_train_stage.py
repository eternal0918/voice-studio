"""适配硬件的固定版本官方单说话人监督微调，不修改上游代码。

0.6B 架构在实际推理路径中将 text_hidden_size 投影至编解码器隐藏尺寸；
官方监督微调脚本省略了此投影。保留其数据集、教师强制损失及 CustomVoice 导出，
仅训练最后两个 talker 层、最终归一化层和输出头，以及 predictor 的 transformer
与输出头，以适应笔记本显存上限。这不是全参数监督微调。
"""
import hashlib
import json
import sys
from pathlib import Path

from qwen_engine import RUNTIME, SPEAKER, configure_cuda, log

SOURCE = RUNTIME / "source" / "finetuning"


def _hash_weights(model):
    import torch

    h = hashlib.sha256()
    for name, value in model.named_parameters():
        if value.requires_grad:
            h.update(name.encode("utf-8"))
            array = value.detach().contiguous().view(torch.uint8).cpu().numpy()
            h.update(array.tobytes())
    return h.hexdigest()


def prepare(base, raw, encoded, cap):
    torch, _ = configure_cuda(int(cap))
    sys.path.insert(0, str(SOURCE))
    import prepare_data

    prepare_data.BATCH_INFER_NUM = 1
    sys.argv = [
        "prepare_data.py", "--device", "cuda:0",
        "--tokenizer_model_path", str(Path(base) / "speech_tokenizer"),
        "--input_jsonl", raw, "--output_jsonl", encoded,
    ]
    prepare_data.main()
    expected = [json.loads(row) for row in Path(raw).read_text(encoding="utf-8").splitlines()]
    actual = [json.loads(row) for row in Path(encoded).read_text(encoding="utf-8").splitlines()]
    if len(expected) != len(actual):
        raise RuntimeError("Qwen音频codes数量与训练素材不一致")
    for before, after in zip(expected, actual):
        if before["audio"] != after["audio"] or before["text"] != after["text"]:
            raise RuntimeError("Qwen音频codes与训练文本错位")
        codes = after.get("audio_codes")
        if not isinstance(codes, list) or not codes or any(len(frame) != 16 for frame in codes):
            raise RuntimeError("Qwen音频codes缺失或尺寸不正确")
    torch.cuda.synchronize()
    log(f"Qwen训练编码已验证：{len(actual)}条 · CUDA峰值保留 {torch.cuda.max_memory_reserved()/2**30:.3f} GiB")


def _replace(source, old, new):
    if source.count(old) != 1:
        raise RuntimeError("固定的官方Qwen训练源码已变化，拒绝执行未审计补丁")
    return source.replace(old, new)


def patched_sft():
    script = (SOURCE / "sft_12hz.py").read_text(encoding="utf-8")
    script = _replace(
        script,
        'accelerator = Accelerator(gradient_accumulation_steps=4, mixed_precision="bf16", log_with="tensorboard")',
        'accelerator = Accelerator(gradient_accumulation_steps=4, mixed_precision="bf16")\n'
        '    if accelerator.device.type != "cuda" or accelerator.num_processes != 1:\n'
        '        raise RuntimeError("Qwen局部微调需要单GPU CUDA")',
    )
    script = _replace(
        script,
        'attn_implementation="flash_attention_2",',
        'attn_implementation="sdpa", local_files_only=True,',
    )
    script = _replace(
        script,
        'config = AutoConfig.from_pretrained(MODEL_PATH)',
        'config = AutoConfig.from_pretrained(MODEL_PATH, local_files_only=True)',
    )
    script = _replace(
        script,
        "optimizer = AdamW(qwen3tts.model.parameters(), lr=args.lr, weight_decay=0.01)",
        """# Keep the official training graph and export, but optimize only
    # the late layers for 8GB hardware; this is a genuine partial SFT.
    qwen3tts.model.speech_tokenizer = None  # codec targets are already prepared
    qwen3tts.model.requires_grad_(False)
    for module in [*qwen3tts.model.talker.model.layers[-2:],
                   qwen3tts.model.talker.model.norm,
                   qwen3tts.model.talker.codec_head,
                   qwen3tts.model.talker.code_predictor]:
        module.requires_grad_(True)
    for embedding in qwen3tts.model.talker.code_predictor.get_input_embeddings():
        embedding.requires_grad_(False)
    trainable = [p for p in qwen3tts.model.parameters() if p.requires_grad]
    trainable_parameters = sum(p.numel() for p in trainable)
    if not trainable_parameters:
        raise RuntimeError("Qwen没有可优化参数")
    torch.cuda.empty_cache()
    initial_digest = _hash_weights(qwen3tts.model)
    actual_steps = 0
    print(f"VS: Qwen局部微调可训练参数 {trainable_parameters}", flush=True)
    optimizer = AdamW(trainable, lr=args.lr, weight_decay=0.01)""",
    )
    script = _replace(
        script,
        "input_text_embedding = model.talker.model.text_embedding(input_text_ids) * text_embedding_mask",
        "input_text_embedding = model.talker.text_projection(model.talker.model.text_embedding(input_text_ids)) * text_embedding_mask",
    )
    script = _replace(
        script,
        "                optimizer.step()\n                optimizer.zero_grad()",
        "                optimizer.step()\n"
        "                if accelerator.sync_gradients and not accelerator.optimizer_step_was_skipped:\n"
        "                    actual_steps += 1\n"
        "                optimizer.zero_grad()",
    )
    script = _replace(
        script,
        "shutil.copytree(MODEL_PATH, output_dir, dirs_exist_ok=True)",
        'shutil.copytree(MODEL_PATH, output_dir, dirs_exist_ok=True, ignore=shutil.ignore_patterns(".voice-studio-ready.json"))',
    )
    script = _replace(
        script,
        'if __name__ == "__main__":\n    train()',
        '''    accelerator.wait_for_everyone()
    if accelerator.is_main_process:
        final_digest = _hash_weights(accelerator.unwrap_model(model))
        if actual_steps <= 0 or final_digest == initial_digest:
            raise RuntimeError("Qwen没有发生实际优化步骤/训练参数变化")
        torch.cuda.synchronize()
        _stage_evidence_path.write_text(json.dumps({
            "method": "qwen-official-sft-partial-layers",
            "steps": actual_steps,
            "trainable_parameters": trainable_parameters,
            "initial_trainable_sha256": initial_digest,
            "final_trainable_sha256": final_digest,
            "peak_cuda_bytes": torch.cuda.max_memory_reserved(0),
            "peak_allocated_bytes": torch.cuda.max_memory_allocated(0),
            "device": "cuda:0",
        }, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"VS: Qwen真实局部层SFT完成 {actual_steps} 个优化步骤", flush=True)

if __name__ == "__main__":
    train()''',
    )
    return script


def sft(base, encoded, output, epochs, cap, evidence):
    configure_cuda(int(cap))
    sys.path.insert(0, str(SOURCE))
    sys.argv = [
        "sft_12hz.py", "--init_model_path", base, "--output_model_path", output,
        "--train_jsonl", encoded, "--batch_size", "1", "--lr", "2e-6",
        "--num_epochs", epochs, "--speaker_name", SPEAKER,
    ]
    namespace = {
        "__name__": "__main__", "__file__": str(SOURCE / "sft_12hz.py"),
        "_hash_weights": _hash_weights, "_stage_evidence_path": Path(evidence),
    }
    exec(compile(patched_sft(), str(SOURCE / "sft_12hz.py"), "exec"), namespace)


if __name__ == "__main__":
    mode, *values = sys.argv[1:]
    if mode == "prepare":
        prepare(*values)
    elif mode == "sft":
        sft(*values)
    else:
        raise ValueError("未知Qwen训练阶段")

