"""按需对 Qwen 局部监督微调及独立加载检查点进行冒烟测试。"""
import argparse
import json
import sys
import time
import uuid
from pathlib import Path
from threading import Event

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))
from engines.protocol import (mark_training_verified, validate_synthesis,
                              validate_training, worker_command)


def run(plan=False):
    key = "qwen3-tts"
    base = ROOT / "runtimes/engine-smoke"
    fixture = json.loads((base / "training-fixture/manifest.json").read_text("utf-8-sig"))
    scope = base / key / "training" / (time.strftime("%Y%m%d-%H%M%S-") + uuid.uuid4().hex[:6])
    scope.mkdir(parents=True, exist_ok=False)
    holdout = fixture["holdout"]
    training_task = dict(type="train", engine=key, epochs=1, out_dir=str(scope),
                         preview_out=str(scope / "preview.wav"), items=fixture["items"],
                         preview={**holdout, "prompt": holdout["text"], "speed": 1.0, "pause": 0.0})
    worker_command(training_task, verification=True, verification_scope=str(scope))
    if plan:
        print("PLAN validated; GPU not started", scope, flush=True)
        return
    from tasks.jobs import worker
    logs, samples = [], []
    def log(message):
        logs.append(message)
        print(message, flush=True)
    def run_worker(task):
        return worker(task, log, Event(), samples.append, verification=True,
                      verification_scope=str(scope))
    def record(name, payload):
        (scope / name).write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf8")
    started = time.perf_counter()
    try:
        result = validate_training(training_task, run_worker(training_task))
        record("training-task.json", training_task)
        record("training-result.json", result)
        # 启用独立进程、全新输出，并使用未参与训练的不同文本。
        # 不传参考字段：训练后的 0.6B CustomVoice 仅支持自然语气。
        verification_task = dict(type="tts", engine=key, weights=result["assets"],
                                 out=str(scope / "fresh-verify.wav"),
                                 lines=[dict(text="\u4eca\u5929\u6211\u4eec\u9a8c\u8bc1\u672c\u5730\u8bed\u97f3\u6a21\u578b\u3002", tone="\u81ea\u7136", speed=1.0, pause=0.1)])
        initial_logs = len(logs)
        fresh = validate_synthesis(verification_task, run_worker(verification_task))
        record("verification-task.json", verification_task)
        record("verification-result.json", fresh)
        if result["training"].get("device") != "cuda:0" or not any("cuda:0" in msg.lower() for msg in logs[initial_logs:]):
            raise RuntimeError("No real GPU device evidence in training / independent TTS")
        marker = mark_training_verified(key, training_task, result, verification_task, fresh,
                                        device="cuda:0", training_device="cuda:0", trained_tone_reference=False)
        record("marker.json", marker)
        print("PASS", scope, json.dumps(marker, ensure_ascii=False), flush=True)
    finally:
        (scope / "probe.log").write_text("\n".join(logs), encoding="utf8")
        record("metrics.json", {"elapsedSeconds": time.perf_counter() - started,
                                "minFreeVramGiB": min((x["free"] / 2**30 for x in samples), default=None),
                                "fixture": fixture["source"]})


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--plan", action="store_true", help="validate schema/installation without running GPU")
    run(parser.parse_args().plan)
