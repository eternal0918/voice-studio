"""Local synthetic-fixture integration test, isolated from real profiles."""

import shutil
import sys
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from jobs import ROOT, stats, train, worker

root = ROOT / "runtimes/smoke"
items = []
for i in range(4):
    audio = root / f"{i}.wav"
    shutil.copyfile(root / "ref.wav", audio)
    items.append(
        dict(
            id=str(i),
            path=str(audio),
            text="今天的风很轻，适合出去走走。沿着小路，我们来到了海边。",
        )
    )


def log(s):
    print(s, flush=True)


opts = (log, threading.Event(), lambda _: None)
if __name__ == "__main__":
    print(stats())
    if not (root / "train").exists():
        print(worker(dict(type="asr", items=items[:1]), *opts))
    weights = train(root / "train", items, "v2Pro", 1, *opts)
    print(weights)
    print(
        worker(
            dict(
                type="tts",
                weights=weights,
                out=str(root / "trained.wav"),
                lines=[
                    dict(
                        path=items[0]["path"],
                        text="清晨，海面上升起一层薄雾。",
                        prompt=items[0]["text"],
                        speed=1.0,
                        pause=0.5,
                    )
                ],
            ),
            *opts,
        )
    )
