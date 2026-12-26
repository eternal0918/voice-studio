"""One offline job per process. No network, no cross-profile model cache."""

import json
import os
import runpy
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
G = ROOT / "runtimes/GPT-SoVITS-main"
M = ROOT / "models"
BERT = M / "chinese-roberta-wwm-ext-large"
HUBERT = M / "chinese-hubert-base"
S1 = next((M / "gsv-v2final-pretrained").glob("*.ckpt"))


def step(msg):
    print("VS: " + msg, flush=True)


def cuda(cap):
    import torch

    torch.set_num_threads(3)
    torch.set_num_interop_threads(1)
    if not torch.cuda.is_available():
        raise RuntimeError("CUDA 不可用，请检查显卡驱动")
    torch.cuda.set_per_process_memory_fraction(
        min(0.62, cap / torch.cuda.get_device_properties(0).total_memory)
    )
    torch.ones(16, device="cuda")
    return torch


def run(job):
    import numpy as np
    import soundfile as sf

    if job["type"] == "asr":
        import sherpa_onnx

        root = M / "asr"
        asr = sherpa_onnx.OfflineRecognizer.from_paraformer(
            str(root / "model.int8.onnx"), str(root / "tokens.txt"), num_threads=3
        )
        result = {}
        for i, item in enumerate(job["items"]):
            step("转写 %d / %d" % (i + 1, len(job["items"])))
            data, sr = sf.read(item["path"], dtype="float32")
            stream = asr.create_stream()
            stream.accept_waveform(sr, data)
            asr.decode_stream(stream)
            result[item["id"]] = stream.result.text.strip()
        return result
    engine = job.get("engine", "v2Pro")
    os.chdir(G)
    sys.path[:0] = [str(G / "GPT_SoVITS"), str(G)]
    os.environ.update(
        hz="25hz",
        version=engine,
        bert_path=str(BERT),
        _CUDA_VISIBLE_DEVICES="0",
        language="zh_CN",
        PATH=str(G) + os.pathsep + os.environ["PATH"],
    )
    torch = cuda(job["cap"])
    if job["type"] == "check":
        step(
            f"CUDA {torch.version.cuda} · {torch.cuda.get_device_name(0)} · 张量测试通过"
        )
        return {}
    if job["type"] == "train":
        os.environ.update(job["env"])
        script = G / "GPT_SoVITS" / job["script"]
        sys.path.insert(0, str(script.parent))
        sys.argv = [str(script), *job["args"]]
        runpy.run_path(str(script), run_name="__main__")
        step(f"阶段峰值 {torch.cuda.max_memory_allocated() / 2**30:.2f} GiB")
        return {}
    step("载入 " + engine + " 模型")
    from TTS_infer_pack.TTS import TTS, TTS_Config

    weights = job.get("weights") or [
        str(S1),
        str(
            M
            / (
                "v2Pro/s2Gv2Pro.pth"
                if engine == "v2Pro"
                else "gsv-v2final-pretrained/s2G2333k.pth"
            )
        ),
    ]
    if not all(Path(w).is_file() for w in weights):
        raise ValueError("音色权重不完整")
    config = TTS_Config(
        {
            "custom": dict(
                version=engine,
                device="cuda",
                is_half=True,
                t2s_weights_path=weights[0],
                vits_weights_path=weights[1],
                bert_base_path=str(BERT),
                cnhuhbert_base_path=str(HUBERT),
            )
        }
    )
    config.configs_path = str(Path(job["out"]).with_suffix(".yaml"))
    model = TTS(config)
    marks = []
    with torch.no_grad():
        dest = None
        try:
            for i, line in enumerate(job["lines"]):
                step("合成第 %d / %d 段" % (i + 1, len(job["lines"])))
                result = list(
                    model.run(
                        dict(
                            text=line["text"],
                            text_lang="all_zh",
                            ref_audio_path=line["path"],
                            prompt_text=line["prompt"],
                            prompt_lang="all_zh",
                            text_split_method="cut5",
                            batch_size=1,
                            split_bucket=False,
                            parallel_infer=False,
                            speed_factor=line["speed"],
                            fragment_interval=0.12,
                            seed=42,
                            use_cuda_graph=False,
                            use_flash_attention=False,
                        )
                    )
                )
                if not result:
                    raise ValueError("合成失败，请检查文本")
                marked = False
                for rate, audio in result:
                    if not np.any(audio):
                        raise ValueError("生成了空音频，请检查参考片段")
                    if dest is None:
                        dest = sf.SoundFile(
                            job["out"],
                            mode="w",
                            samplerate=rate,
                            channels=1,
                            subtype="PCM_16",
                        )
                    if dest.samplerate != rate:
                        raise ValueError("采样率不一致")
                    if not marked:
                        marks.append(dest.tell() / rate)
                        marked = True
                    dest.write(audio.reshape(-1))
                if i + 1 < len(job["lines"]):
                    dest.write(np.zeros(int(rate * line["pause"]), dtype="int16"))
        finally:
            if dest:
                dest.close()
    step("合成完成 · 峰值 %.2f GiB" % (torch.cuda.max_memory_allocated() / 2**30))
    return {"marks": marks, "rate": rate}


if __name__ == "__main__":
    job = json.loads(sys.stdin.buffer.readline())
    sys.argv = [sys.argv[0]]
    for k in [
        "MKL_NUM_THREADS",
        "OMP_NUM_THREADS",
        "OPENBLAS_NUM_THREADS",
        "NUMEXPR_NUM_THREADS",
    ]:
        os.environ[k] = "3"
    os.environ.update(
        HF_HUB_OFFLINE="1",
        TRANSFORMERS_OFFLINE="1",
        TOKENIZERS_PARALLELISM="false",
        CUDA_VISIBLE_DEVICES="0",
        HF_HUB_DISABLE_TELEMETRY="1",
    )

    # Prevent implicit remote downloads by upstream Python libraries.
    def offline(event, args):
        if (
            event == "socket.connect"
            and isinstance(args[1], tuple)
            and args[1][0] not in ("127.0.0.1", "::1", "localhost")
        ):
            raise PermissionError("离线运行时禁止外部网络连接")

    sys.addaudithook(offline)
    start = time.monotonic()
    result = run(job)
    print("RESULT:" + json.dumps(result), flush=True)
