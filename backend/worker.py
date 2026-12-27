"""每个进程执行一个离线任务，不联网，不跨音色缓存模型。"""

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


def tts_inputs(line, chunk, document_lang=None, prompt_lang=None):
    """将文稿和参考音频文本分别转换为本地 v2 语言模式。"""
    from longform import language_for

    return dict(
        text=chunk,
        text_lang=language_for(
            chunk, fallback=document_lang or language_for(line["text"])
        ),
        ref_audio_path=line["path"],
        prompt_text=line["prompt"],
        prompt_lang=prompt_lang or language_for(line["prompt"]),
        text_split_method="cut5",
        batch_size=1,
        split_bucket=False,
        parallel_infer=False,
        speed_factor=line["speed"],
        # 逻辑停顿和自然片段间呼吸只由 render_lines 写入一次；
        # 上游片段间隔还会在末尾添加填充。
        fragment_interval=0.0,
        seed=42,
        use_cuda_graph=False,
        use_flash_attention=False,
    )


def _prepare_english():
    """安装脚本只安装一次资源；合成始终离线。"""
    path = str(ROOT / "runtimes/nltk_data")
    os.environ["NLTK_DATA"] = path
    try:
        import nltk
    except ImportError as exc:
        raise RuntimeError("英文离线依赖未安装，请先执行本机依赖准备；推理不会联网下载") from exc

    # 始终使用已安装的私有目录，即使其他库在设置
    # 环境变量之前已导入 NLTK。
    if path not in nltk.data.path:
        nltk.data.path.insert(0, path)
    required = (
        "taggers/averaged_perceptron_tagger.zip",
        "taggers/averaged_perceptron_tagger_eng",
        "corpora/cmudict.zip",
    )
    missing = []
    for resource in required:
        try:
            nltk.data.find(resource, paths=[path])
        except LookupError:
            missing.append(resource)
    if missing:
        raise RuntimeError(
            "英文离线语言资源缺失：" + "、".join(missing)
            + "。请先执行本机依赖准备，推理不会联网下载。"
        )


def run(job):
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
    routing = {}
    if job["type"] == "tts":
        from longform import language_for

        # 只计算一次段落语言，避免每个片段重复扫描长文本。
        routing = {
            id(line): (language_for(line["text"]), language_for(line["prompt"]))
            for line in job["lines"]
        }
        if any(lang in ("en", "zh") for pair in routing.values() for lang in pair):
            _prepare_english()
    engine = job.get("engine", "v2Pro")
    if job["type"] in ("tts", "train") and engine not in ("v2Pro", "v2"):
        raise ValueError("此工作进程仅支持 GPT-SoVITS v2Pro / v2")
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

    weights = job.get("weights")
    if weights is None:
        weights = [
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
    if (
        not isinstance(weights, (list, tuple))
        or len(weights) != 2
        or not all(isinstance(w, str) and Path(w).is_file() for w in weights)
    ):
        raise ValueError("音色权重不完整，未自动回退到基础模型")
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
    from longform import render_lines

    def infer(line, chunk):
        target, prompt = routing[id(line)]
        return model.run(tts_inputs(line, chunk, target, prompt))
    with torch.no_grad():
        result = render_lines(job["lines"], job["out"], infer, step)
    step("合成完成 · 峰值 %.2f GiB" % (torch.cuda.max_memory_allocated() / 2**30))
    return result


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

    # 禁止上游 Python 库隐式远程下载。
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
