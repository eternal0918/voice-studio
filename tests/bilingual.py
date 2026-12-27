"""使用本地合成测试素材，按需验证真实 GPU 上的多语言语音合成。"""
import sys
import tempfile
from pathlib import Path
import shutil

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import soundfile as sf
from tasks.jobs import ROOT
from services.studio import Studio


def run(home, evidence):
    s = Studio(home)

    def do(action, **payload):
        res = s.command(dict(action=action, **payload))
        if "job" in res:
            s.thread.join(300)
            print("\n".join(s.job["log"]), flush=True)
            assert not s.job["active"] and not s.job["error"], s.job
        return res

    try:
        vid = do("voice", name="中英混读系统测试", consent="本人录音")["id"]
        do("import", voice=vid, paths=[str(ROOT / "runtimes/smoke/ref.wav")])
        ref = do("state")["clips"][0]
        assert ref["text"]
        do("clip", voice=vid, id=ref["id"], tone="自然", text=ref["text"], checked=True)
        samples = [
            "今天天气很好，我们一起出发吧。",
            "Today is a good day. Let us test VoiceStudio.",
            "今天我们使用 VoiceStudio 生成语音，支持 English 和中文混读。",
            "版本 2.3 已准备好，the GPU is ready，接下来请耐心等待。",
        ]
        lines = [dict(text=text, tone="自然", speed=1.0, pause=0.4, ref=ref["id"])
                 for text in samples]
        draft = dict(voice=vid, title="中英混读实测", lines=lines, rendered="")
        do("draft", draft=draft)
        assert do("state")["draft"] == draft
        do("synthesize", voice=vid, lines=lines, title="中英混读实测")
        item = do("state")["history"][0]
        assert item["lines"] == lines and len(item["marks"]) == len(samples)
        assert item["marks"][0] == 0 and all(b > a for a, b in zip(item["marks"], item["marks"][1:]))
        with sf.SoundFile(item["path"]) as f:
            assert f.samplerate == item["rate"] and len(f) > f.samplerate * 2
            assert item["duration"] > item["marks"][-1]
            for i, start in enumerate(item["marks"]):
                end = item["marks"][i+1] if i+1<len(samples) else item["duration"]
                f.seek(round(start*f.samplerate))
                wave = f.read(round((end-start)*f.samplerate), dtype="float32")
                assert wave.size and abs(wave).max() > 0.01
        evidence.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(item["path"], evidence)
        print(f"PASS: Chinese, English, mixed Chinese/English, numeric mixed; {item['duration']:.2f}s, original text/marks preserved; {evidence}", flush=True)
    finally:
        s.cancel.set()
        if s.thread and s.thread.is_alive():
            s.thread.join(30)
        s.db.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=ROOT / "runtimes/smoke") as folder:
        run(folder, ROOT / "runtimes/bilingual-qa/bilingual-output.wav")
