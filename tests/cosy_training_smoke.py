"""按需验证真实 CUDA 训练流程；仅使用 SAPI 合成测试素材。"""
from datetime import datetime
import argparse
import json
from pathlib import Path
import sys
from threading import Event
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))
from tasks.jobs import worker
from engines.protocol import validate_training, validate_synthesis, mark_training_verified


def run(mark=False, epochs=1):
    fixture = ROOT / "runtimes/engine-smoke/training-fixture/manifest.json"
    manifest = json.loads(fixture.read_text(encoding="utf-8-sig"))
    assert manifest["source"] == "Windows synthetic speech; engineering test only"
    evidence = ROOT / "runtimes/engine-smoke/cosyvoice3" / (
        "train-" + datetime.now().strftime("%Y%m%d-%H%M%S"))
    evidence.mkdir(parents=True, exist_ok=False)
    scope = str(evidence)
    holdout = manifest["holdout"]
    preview_line = dict(
        text="\u8fd9\u662f\u4e00\u6bb5\u72ec\u7acb\u6d4b\u8bd5\u7684\u53e3\u64ad\u5185\u5bb9\uff0cWelcome to VoiceStudio.",
        path=holdout["path"], prompt=holdout["text"], ref=holdout["id"],
        tone=holdout["tone"], speed=1.0, pause=0.0,
    )
    task = dict(type="train", engine="cosyvoice3", epochs=epochs,
                out_dir=scope, items=manifest["items"], preview=preview_line,
                preview_out=str(evidence / "preview.wav"))
    train_logs, fresh_logs, stats = [], [], []

    def logger(name, messages):
        def log(message):
            messages.append(message)
            with (evidence / (name + ".log")).open("a", encoding="utf8") as file:
                file.write(message + "\n")
            print(message, flush=True)
        return log

    start = time.perf_counter()
    trained = worker(task, logger("train", train_logs), Event(), stats.append,
                     verification=True, verification_scope=scope)
    result = validate_training(task, trained)
    assert result["training"]["steps"] == epochs * len(manifest["items"])
    assert any("CUDA" in m for m in train_logs)
    assert any("loss=" in m for m in train_logs)
    verify = dict(type="tts", engine="cosyvoice3", weights=result["assets"],
                  out=str(evidence / "fresh.wav"), lines=[
                      {**preview_line, "text": "A fresh checkpoint is ready for the test.", "pause": 0.4},
                      {**preview_line, "text": "\u72ec\u7acb\u52a0\u8f7d\u7ed3\u675f\uff0c\u73b0\u5728\u6d4b\u8bd5 English \u548c\u4e2d\u6587\u3002"}])
    fresh = worker(verify, logger("fresh", fresh_logs), Event(), stats.append,
                   verification=True, verification_scope=scope)
    validate_synthesis(verify, fresh)
    assert any("CUDA resident" in m for m in fresh_logs)
    assert any("checkpoint" in m for m in fresh_logs)
    marker = None
    if mark:
        marker = mark_training_verified("cosyvoice3", task, trained, verify, fresh,
                                        device="cuda:0", training_device="cuda:0",
                                        trained_tone_reference=True)
    report = dict(train_task=task, train_result=trained, verify_task=verify,
                  verify_result=fresh, wallSeconds=time.perf_counter()-start,
                  minFreeVramGiB=min(s["free"] for s in stats)/2**30 if stats else None,
                  marker=str(marker) if marker else None)
    (evidence / "metrics.json").write_text(json.dumps(report, ensure_ascii=True, indent=2),
                                           encoding="utf8")
    print("PASS", str(evidence), json.dumps(result["training"]), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--mark", action="store_true", help="Certify after valid CUDA results")
    parser.add_argument("--epochs", type=int, choices=(1, 2, 4, 8), default=1)
    args = parser.parse_args()
    run(mark=args.mark, epochs=args.epochs)
