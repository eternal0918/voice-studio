"""按需执行本地 GPU 参考音色克隆冒烟测试，不访问用户音频或数据库。"""
import argparse
import json
import time
import wave
import sys
from pathlib import Path
from threading import Event

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))
from tasks.jobs import worker
from engines.protocol import mark_reference_verified, validate_synthesis


def run(key):
    ref = ROOT / "runtimes/smoke/ref.wav"
    if not ref.is_file():
        raise FileNotFoundError("Run the existing synthetic Windows fixture first.")
    evidence = ROOT / "runtimes/engine-smoke" / key
    evidence.mkdir(parents=True, exist_ok=True)
    # 此参考音频由 Windows SAPI 生成，并非用户录音。
    prompt = "今天的风很轻，适合出去走走。沿着小路，我们来到了海边。"
    texts = [
        "清晨的海面很安静，我们一起沿着小路慢慢走。",
        "Today is a good day. Let us enjoy the morning together.",
        "今天用 VoiceStudio 试试 English 和中文混读。"
    ]
    task = dict(type="tts", engine=key, weights=None,
                out=str(evidence / "reference.wav"),
                lines=[dict(text=text, path=str(ref), prompt=prompt,
                            tone="自然", speed=1.0, pause=0.4) for text in texts])
    samples, logs = [], []
    def log(message):
        logs.append(message)
        print(message, flush=True)
    start = time.perf_counter()
    result = worker(task, log, Event(), samples.append, verification=key != "v2Pro",
                    verification_scope=str(evidence))
    elapsed = time.perf_counter() - start
    validate_synthesis(task, result)
    (evidence / "probe.log").write_text("\n".join(logs), encoding="utf8")
    marker = None
    if key != "v2Pro":
        assert any("cuda" in message.lower() for message in logs), logs
        marker = mark_reference_verified(key, task, result, device="cuda:0")
    print("PASS", key, result, marker, flush=True)
    with wave.open(task["out"], "rb") as f:
        duration = f.getnframes() / f.getframerate()
    metrics = {"engine": key, "duration": duration, "wallSecondsIncludingLoad": elapsed,
               "rate": result["rate"], "marks": result["marks"],
               "minFreeVramGiB": (min(s["free"] for s in samples) / 2**30) if samples else None,
               "fixture": "Windows SAPI synthetic reference",
               "texts": texts, "verified": True}
    (evidence / "metrics.json").write_text(json.dumps(metrics, ensure_ascii=False, indent=2), encoding="utf8")
    print(json.dumps(metrics, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("engine", choices=("v2Pro", "qwen3-tts", "cosyvoice3"))
    run(parser.parse_args().engine)
