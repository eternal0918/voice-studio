import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))

import numpy as np
import soundfile as sf

from media import audio
from longform import MAX_CHUNK_CHARS, NATURAL_GAP, render_lines, text_chunks
from services.studio import Studio, cleanlines

RATE = 32000


def line(text, pause=0.0, speed=1.0):
    return dict(text=text, tone="自然", speed=speed, pause=pause)


def pcm(path):
    return sf.read(path, dtype="int16")[0]


class LongFormTest(unittest.TestCase):
    def test_unicode_boundaries_and_validation(self):
        first = "甲" * 40 + "。"
        source = first + "乙" * 220 + "𠀀" + "丙\u0301" + "甲" * 80 + "！"
        chunks = list(text_chunks(source))
        self.assertEqual("".join(chunks), source)
        self.assertEqual(chunks[0], first)
        self.assertTrue(all(0 < len(x) <= MAX_CHUNK_CHARS for x in chunks))
        for chunk in chunks[1:]:
            self.assertFalse(chunk.startswith("\u0301"))
        numbered = "甲" * 60 + "12.34" + "乙" * 80
        self.assertEqual(list(text_chunks(numbered))[0], "甲" * 60)
        for source in [
            "甲" * 1000,
            "甲" * 62 + "𠀀\u0301" + "乙" * 100,
            "甲" * 63 + "𠀀\u0301" + "乙" * 100,
            "甲" * 20 + "。" * 160 + "乙" * 75,
        ]:
            parts = list(text_chunks(source))
            self.assertEqual("".join(parts), source)
            self.assertTrue(all(0 < len(x) <= MAX_CHUNK_CHARS for x in parts))
        lines = [line("长文" * 200)] + [line("中文")] * 101
        self.assertIs(cleanlines(lines), lines)
        for invalid in [line("こんにちは"), line("中文|"), line("中文\n中文"), line(""), line("中文", speed=2)]:
            with self.assertRaises(ValueError):
                cleanlines([invalid])

    def test_streaming_marks_and_pause(self):
        calls, logs = [], []

        def infer(row, chunk):
            calls.append((row["speed"], chunk))
            # 不同的非零 PCM 数据块有助于暴露采样顺序和缓冲错误。
            yield RATE, np.full(5, len(calls) * 10, np.int16)
            yield RATE, np.full(3, len(calls) * 10 + 1, np.int16)

        rows = [line("甲" * 40 + "。" + "乙" * 80, pause=0.5, speed=1.25),
                line("丙" * 80, pause=2, speed=0.8)]
        with tempfile.TemporaryDirectory() as home:
            dest = Path(home) / "out.wav"
            result = render_lines(rows, dest, infer, logs.append)
            self.assertEqual([len(s) for _, s in calls], [41, 64, 16, 64, 16])
            self.assertEqual([v for v, _ in calls], [1.25] * 3 + [0.8] * 2)
            gap = int(RATE * NATURAL_GAP)
            pause = int(RATE * 0.5)
            blocks = [np.r_[np.full(5, n * 10, np.int16),
                            np.full(3, n * 10 + 1, np.int16)] for n in range(1, 6)]
            expected = np.concatenate([blocks[0], np.zeros(gap, np.int16),
                                      blocks[1], blocks[2], np.zeros(pause, np.int16),
                                      blocks[3], blocks[4]])
            np.testing.assert_array_equal(pcm(dest), expected)
            self.assertEqual(result["marks"], [0.0, (24 + gap + pause) / RATE])
            self.assertEqual(result["rate"], RATE)
            self.assertEqual(len(logs), 5)
            self.assertIn("原段 2 / 2", logs[-1])
            self.assertIn("切块 2 / 2", logs[-1])

    def test_studio_command_and_partial_replacement(self):
        calls = []

        def fake_worker(task, log, cancel, sample):
            self.assertEqual(task["type"], "tts")

            def synth(row, chunk):
                calls.append((chunk, row["speed"], row["path"], row["prompt"]))
                value = (sum(ord(c) for c in chunk) % 30000) + 1
                yield RATE, np.full(13, value, np.int16)

            return render_lines(task["lines"], task["out"], synth, log, cancel)

        with tempfile.TemporaryDirectory() as home, patch("services.studio.worker", fake_worker):
            studio = Studio(home)
            try:
                vid = studio.command(dict(action="voice", name="测试", consent="本人录音"))["id"]
                folder = Path(studio.d["voices"][0]["folder"])
                ref = audio.piece(
                    folder, vid, np.full(RATE * 4, 0.1, dtype=np.float32), "source.wav"
                )
                studio.d["clips"].append(ref)
                studio.command(dict(action="clip", voice=vid, id=ref["id"],
                                    tone="自然", text="真实字段的测试参考。", checked=True))

                def generate(lines, **extra):
                    studio.command(dict(action="synthesize", voice=vid, title="测试",
                                        lines=lines, **extra))
                    studio.thread.join(20)
                    self.assertFalse(studio.job["active"], studio.job)
                    self.assertFalse(studio.job["error"], studio.job)
                    return studio.d["history"][0]

                many = [line("甲" * 200, pause=0.0)] + [line("乙")] * 101
                history = generate(many)
                self.assertEqual(len(history["marks"]), 102)
                self.assertEqual([x["text"] for x in history["lines"]],
                                 [x["text"] for x in many])
                self.assertGreater(len(calls), 102)
                self.assertEqual({x[2] for x in calls}, {ref["path"]})
                self.assertEqual({x[3] for x in calls}, {"真实字段的测试参考。"})
                self.assertTrue(all(len(x[0]) <= MAX_CHUNK_CHARS for x in calls))
                self.assertGreater(studio.command(dict(action="wave", id=history["id"]))["seconds"], 0)

                old_lines = [line("开头", pause=0.25), line("中" * 200, pause=0.3),
                             line("结尾", pause=1.5)]
                old = generate(old_lines)
                old_pcm = pcm(old["path"])
                replacement = line("新" * 450, pause=0.65, speed=1.2)
                newer = generate([replacement], previous=old["id"], index=1)
                new_pcm = pcm(newer["path"])
                self.assertEqual(len(newer["marks"]), 3)
                self.assertEqual(newer["lines"][1]["text"], replacement["text"])
                self.assertEqual(newer["lines"][1]["speed"], 1.2)
                a = round(old["marks"][1] * RATE)
                old_c = round(old["marks"][2] * RATE)
                new_c = round(newer["marks"][2] * RATE)
                self.assertGreater(new_c, old_c)
                np.testing.assert_array_equal(old_pcm[:a], new_pcm[:a])
                np.testing.assert_array_equal(old_pcm[old_c:], new_pcm[new_c:])
                np.testing.assert_array_equal(pcm(old["path"]), old_pcm)
                self.assertEqual(newer["marks"][1], old["marks"][1])

                before_files = {x.name for x in folder.iterdir()}
                before_history = len(studio.d["history"])
                entered = threading.Event()

                def interrupted(task, log, cancel, sample):
                    def synth(row, chunk):
                        yield RATE, np.full(10, 4, np.int16)
                        entered.set()
                        if not cancel.wait(5):
                            raise AssertionError("cancel command not observed")
                    return render_lines(task["lines"], task["out"], synth, log, cancel)

                with patch("services.studio.worker", interrupted):
                    studio.command(dict(action="synthesize", voice=vid, title="cancel",
                                        lines=[line("未完成" * 100)]))
                    self.assertTrue(entered.wait(5))
                    studio.command(dict(action="cancel"))
                    studio.thread.join(20)
                    self.assertFalse(studio.job["active"])
                    self.assertEqual(studio.job["phase"], "已停止")
                self.assertEqual(len(studio.d["history"]), before_history)
                self.assertEqual({x.name for x in folder.iterdir()}, before_files)

                def failing(task, log, cancel, sample):
                    def synth(row, chunk):
                        yield RATE, np.full(10, 4, np.int16)
                        yield RATE // 2, np.ones(10, np.int16)
                    return render_lines(task["lines"], task["out"], synth, log, cancel)

                with patch("services.studio.worker", failing):
                    studio.command(dict(action="synthesize", voice=vid, title="failure",
                                        lines=[line("未完成" * 100)]))
                    studio.thread.join(20)
                    self.assertIn("采样率不一致", studio.job["error"])
                self.assertEqual(len(studio.d["history"]), before_history)
                self.assertEqual({x.name for x in folder.iterdir()}, before_files)
                studio.command(dict(action="revoke", voice=vid))
                with self.assertRaisesRegex(ValueError, "撤销授权"):
                    studio.command(dict(action="synthesize", voice=vid, title="denied",
                                        lines=[line("中文" * 200)]))
            finally:
                studio.db.close()

    def test_waveform_final_bucket_and_splice_cancel(self):
        with tempfile.TemporaryDirectory() as home:
            path = Path(home) / "large.wav"
            size = 65536 * 3 + 13
            values = np.ones(size, np.int16)
            values[-1] = 30000
            sf.write(path, values, RATE, subtype="PCM_16")
            result = audio.wavefile(path)
            self.assertLessEqual(len(result["peaks"]), 1200)
            self.assertEqual(result["peaks"][-1], 1)
            self.assertEqual(result["seconds"], size / RATE)
            dest = Path(home) / "replacement.wav"
            sf.write(dest, np.full(10, 100, np.int16), RATE, subtype="PCM_16")
            cancel = threading.Event()
            cancel.set()
            with self.assertRaises(InterruptedError):
                audio.splice({"path": str(path), "marks": [0.0]}, 0, dest,
                             [line("中文")], cancel)
            self.assertFalse(dest.with_suffix(".tmp.wav").exists())
            np.testing.assert_array_equal(pcm(dest), np.full(10, 100, np.int16))


if __name__ == "__main__":
    unittest.main(verbosity=2)
