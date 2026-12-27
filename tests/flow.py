import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import soundfile as sf
from tasks.jobs import ROOT
from services.studio import Studio


def run(home):
    s = Studio(home)

    def do(a, **p):
        res = s.command(dict(action=a, **p))
        if "job" in res:
            s.thread.join(300)
            print(s.job["log"])
            assert not s.job["active"] and not s.job["error"], s.job
        return res

    vid = do("voice", name="系统测试", consent="本人录音")["id"]
    do("import", voice=vid, paths=[str(ROOT / "runtimes/smoke/ref.wav")])
    c = do("state")["clips"][0]
    assert not c["checked"] and c["text"]
    do("clip", voice=vid, id=c["id"], tone="自然", text=c["text"], checked=True)
    lines = [
        dict(text=t, ref=c["id"], tone="自然", speed=1.0, pause=0.5)
        for t in ("清晨，海面上升起一层薄雾。", "海浪轻轻拍打着岸边的礁石。")
    ]
    do("synthesize", voice=vid, lines=lines, title="测试")
    item = do("state")["history"][0]
    print(item)
    assert len(item["marks"]) == 2 and item["duration"] > 2
    assert max(do("wave", id=item["id"])["peaks"]) > 0.8
    path = do("export", id=item["id"])["path"]
    with sf.SoundFile(path) as f:
        print(f.comment)
        assert "VoiceStudio" in f.comment
    replacement = {**lines[1], "text": "看，太阳出来了！"}
    do(
        "synthesize",
        voice=vid,
        lines=[replacement],
        title="局部测试",
        previous=item["id"],
        index=1,
    )
    newer = do("state")["history"][0]
    assert newer["lines"][1] == replacement
    n = round(item["marks"][1] * item["rate"])
    assert (
        sf.read(newer["path"], frames=n)[0] == sf.read(item["path"], frames=n)[0]
    ).all()
    do("revoke", voice=vid)
    try:
        do("export", id=item["id"])
    except ValueError:
        pass
    else:
        raise AssertionError("revocation failed")
    do("remove", voice=vid)
    assert not do("state")["clips"]
    s.db.close()
    print("PASS")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=ROOT / "runtimes/smoke") as folder:
        run(folder)
