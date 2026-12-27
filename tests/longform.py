"""按需执行真实 GPU 长文回归测试，仅使用合成参考音频。"""
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import soundfile as sf
from tasks.jobs import ROOT
from services.studio import Studio


def run(home):
    s = Studio(home)

    def do(action, **payload):
        res = s.command(dict(action=action, **payload))
        if "job" in res:
            s.thread.join(600)
            print("\n".join(s.job["log"]), flush=True)
            assert not s.job["active"] and not s.job["error"], s.job
        return res

    try:
        vid = do("voice", name="长文系统测试", consent="本人录音")["id"]
        do("import", voice=vid, paths=[str(ROOT / "runtimes/smoke/ref.wav")])
        clip = do("state")["clips"][0]
        assert clip["text"]
        do("clip", voice=vid, id=clip["id"], tone="自然", text=clip["text"], checked=True)
        text = (
            "清晨的公园安静而明亮，树叶上还挂着晶莹的露珠。"
            "一条石板小路沿着缓缓流动的溪水向远处延伸，空气里带着草木的清香。"
            "路边的花朵在微风里轻轻摇摆，偶尔有小鸟从树梢飞过，留下清脆的鸣叫。"
            "我们停在湖边的长椅旁，听着水声，望着远处逐渐明亮的天空。"
            "阳光穿过树枝落在地面上，我们沿着小路继续向前，享受这个平静的早晨。"
            "走到桥边时，水面映出远处的山和云，眼前的景色让人觉得格外舒畅。"
        )
        assert len(text) > 160, len(text)
        line = dict(text=text, tone="自然", speed=1.0, pause=0.5, ref=clip["id"])
        # 验证超过旧段落上限后的持久化，无需运行包含 100 段的 GPU 任务。
        draft = dict(voice=vid, title="长文保存", lines=[line] * 101, rendered="")
        do("draft", draft=draft)
        assert do("state")["draft"] == draft
        lines = [line, {**line, "text": "今天的散步结束了。"}]
        do("synthesize", voice=vid, lines=lines, title="长文合成")
        item = do("state")["history"][0]
        assert item["lines"] == lines and len(item["marks"]) == 2
        assert item["marks"][0] == 0 and item["duration"] > item["marks"][1] > 2
        assert max(do("wave", id=item["id"])["peaks"]) > 0.5
        with sf.SoundFile(item["path"]) as f:
            assert f.samplerate == item["rate"] and len(f) > f.samplerate * 2
        replacement = {**lines[1], "text": "我们明天再来这里。"}
        do("synthesize", voice=vid, lines=[replacement], title="长文局部重生成",
           previous=item["id"], index=1)
        newer = do("state")["history"][0]
        assert newer["lines"] == [line, replacement]
        n = round(item["marks"][1] * item["rate"])
        with sf.SoundFile(item["path"]) as old, sf.SoundFile(newer["path"]) as new:
            assert newer["marks"][1] == item["marks"][1]
            while n:
                count = min(n, 65536)
                assert (old.read(count, dtype="int16") == new.read(count, dtype="int16")).all()
                n -= count
        print(f"PASS: {len(text)} characters; {item['duration']:.2f}s; 101 paragraphs persisted; unchanged PCM verified.", flush=True)
    finally:
        s.cancel.set()
        if s.thread and s.thread.is_alive():
            s.thread.join(30)
        s.db.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=ROOT / "runtimes/smoke") as folder:
        run(folder)
