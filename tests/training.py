"""Cancel, resume, validate and roll back in a temporary blank library."""

import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))

import psutil
from jobs import GB, ROOT, stats
from studio import Studio


def run(home):
    s = Studio(home)

    def do(a, **p):
        return s.command(dict(action=a, **p))

    vid = do("voice", name="受限测试", consent="本人录音")["id"]
    do("import", voice=vid, paths=[str(ROOT / "runtimes/smoke/ref.wav")] * 5)
    s.thread.join(100)
    assert not s.job["error"], s.job
    for clip in do("state")["clips"]:
        do(
            "clip",
            voice=vid,
            id=clip["id"],
            tone="自然",
            text=clip["text"],
            checked=True,
        )
    do("train", voice=vid, epochs=1)
    time.sleep(2)
    try:
        do("check")
    except ValueError:
        pass
    else:
        raise AssertionError("parallel execution permitted")
    do("cancel")
    s.thread.join(20)
    assert not s.job["active"] and s.d["pending"] and not s.job["error"], s.job
    print("cancelled", s.job["log"])
    do("train", voice=vid, epochs=1)
    peak = 0
    low = 1e12
    phase = ""
    while s.thread.is_alive():
        if phase != s.job["phase"]:
            phase = s.job["phase"]
            print(phase)
        low = min(low, stats()["free"])
        try:
            peak = max(
                peak,
                sum(
                    p.memory_info().rss
                    for p in psutil.Process().children(recursive=True)
                ),
            )
        except psutil.Error:
            pass
        s.thread.join(0.5)
    print("Max worker RSS GiB", peak / GB, "Minimum global free VRAM GiB", low / GB)
    assert not s.job["error"] and not s.d["pending"], s.job["log"][-8:]
    do("version", voice=vid, index=1)
    assert s.voice(vid)["version"] == 1
    do("version", voice=vid, index=0)
    assert s.voice(vid)["version"] == 0
    s.db.close()
    print("PASS")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=ROOT / "runtimes/smoke") as folder:
        run(folder)
