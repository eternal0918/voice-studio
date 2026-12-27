"""普通话、英语语音生成及分块路由的纯 CPU 回归测试。"""

import copy
import os
import re
import sys
import tempfile
import types
import unittest
from contextlib import nullcontext
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))

import numpy as np
import soundfile as sf

from media import audio
import worker as worker_module
from longform import MAX_CHUNK_CHARS, language_for, render_lines, text_chunks
from services.studio import Studio, cleanlines

RATE = 32000
FRAMES = 32
PROMPT = "清晨的微风吹过海边的小路。"


def line(text, tone="自然", speed=1.0, pause=0.0):
    return dict(text=text, tone=tone, speed=speed, pause=pause)


def prepared_studio(home):
    """使用独立合成测试素材，不读取用户录音，也不运行 ASR。"""
    studio = Studio(home)
    vid = studio.command(dict(action="voice", name="双语测试", consent="本人录音"))["id"]
    folder = Path(studio.d["voices"][0]["folder"])
    refs = {}
    for tone in ["自然", "温柔"]:
        clip = audio.piece(
            folder, vid, np.full(RATE * 4, 0.1, dtype=np.float32),
            "test-reference.wav"
        )
        studio.d["clips"].append(clip)
        studio.command(dict(action="clip", voice=vid, id=clip["id"],
                            text=PROMPT, tone=tone, checked=True))
        refs[tone] = clip
    return studio, vid, refs


class BilingualTest(unittest.TestCase):
    def test_studio_synthesis_preserves_text_parameters_and_marks(self):
        calls = []
        submitted = []

        def fake_worker(task, log, cancel, sample):
            self.assertEqual(task["type"], "tts")
            self.assertIn(task["engine"], ("v2", "v2Pro"))
            submitted.append(copy.deepcopy(task))

            def infer(row, chunk):
                calls.append((copy.deepcopy(row), chunk))
                yield RATE, np.full(FRAMES, 500 + len(calls), np.int16)

            return render_lines(task["lines"], task["out"], infer, log, cancel)

        with tempfile.TemporaryDirectory() as home, patch("services.studio.worker", fake_worker):
            studio, vid, refs = prepared_studio(home)
            try:
                original = [
                    line("你好，今天是12月26日。", speed=.9, pause=.25),
                    line("Good morning! It's 9:30.", "温柔", speed=1.2, pause=.5),
                    line("欢迎使用 VoiceStudio 2.0，Let's go!", speed=1.05, pause=.7),
                ]
                expected = [
                    dict(row, ref=refs[row["tone"]]["id"]) for row in original
                ]
                self.assertTrue(all(len(row["text"]) <= MAX_CHUNK_CHARS for row in original))
                payload = copy.deepcopy(original)
                studio.command(dict(action="synthesize", voice=vid, title="中英混读",
                                    lines=payload))
                studio.thread.join(20)
                self.assertFalse(studio.job["active"], studio.job)
                self.assertFalse(studio.job["error"], studio.job)
                self.assertEqual(len(submitted), 1)
                history = studio.d["history"][0]
                self.assertEqual(history["lines"], expected)
                self.assertEqual(history["rate"], RATE)
                self.assertEqual(history["marks"],
                                 [0.0, FRAMES / RATE + .25,
                                  (2 * FRAMES) / RATE + .25 + .5])
                self.assertEqual([(row["text"], row["tone"], row["speed"], row["pause"])
                                  for row in submitted[0]["lines"]],
                                 [(row["text"], row["tone"], row["speed"], row["pause"])
                                  for row in original])
                self.assertEqual([chunk for _, chunk in calls],
                                 [row["text"] for row in original])
                for row, _ in calls:
                    self.assertEqual(row["prompt"], PROMPT)
                    self.assertEqual(row["path"], refs[row["tone"]]["path"])
                    self.assertEqual(row["ref"], refs[row["tone"]]["id"])

                samples, rate = sf.read(history["path"], dtype="int16")
                self.assertEqual(rate, RATE)
                expected_pcm = np.concatenate([
                    np.full(FRAMES, 501, np.int16),
                    np.zeros(int(.25 * RATE), np.int16),
                    np.full(FRAMES, 502, np.int16),
                    np.zeros(int(.5 * RATE), np.int16),
                    np.full(FRAMES, 503, np.int16),
                ])
                np.testing.assert_array_equal(samples, expected_pcm)
            finally:
                studio.db.close()

    def test_validation_and_authorization_still_guard_synthesis(self):
        with tempfile.TemporaryDirectory() as home, patch("services.studio.worker") as fake:
            studio, vid, refs = prepared_studio(home)
            try:
                def synth(row):
                    return studio.command(dict(action="synthesize", voice=vid,
                                               title="校验测试", lines=[row]))

                # 混合语言支持不得允许分隔符或空模型提示词，
                # 也不得放宽语气、速度和停顿校验。
                for text in ("", "  ", "!?，。…", "Привет", "こんにちは", "中文|English",
                             "English\n中文", "中文\tEnglish", "\ud800"):
                    with self.subTest(text=repr(text)):
                        with self.assertRaises(ValueError):
                            synth(line(text))
                for row in [line("Hello", speed=2.0), line("你好", pause=3.5),
                            line("Hello", tone="未知")]:
                    with self.assertRaises(ValueError):
                        synth(row)

                # 训练及已校对参考音频的转写仍仅支持中文。
                with self.assertRaises(ValueError):
                    studio.command(dict(action="clip", voice=vid,
                                        id=refs["自然"]["id"], tone="自然",
                                        text="English reference", checked=True))
                self.assertEqual(cleanlines([line("123.45")])[0]["text"], "123.45")

                with self.assertRaisesRegex(ValueError, "缺少"):
                    synth(line("Good morning!", tone="激动"))
                studio.command(dict(action="revoke", voice=vid))
                with self.assertRaisesRegex(ValueError, "撤销授权"):
                    synth(line("Good morning!"))
                self.assertFalse(studio.job["active"])
                self.assertFalse(studio.d["history"])
                fake.assert_not_called()
            finally:
                studio.db.close()

    def test_worker_separates_target_language_from_chinese_reference(self):
        captured = []

        class FakeConfig:
            def __init__(self, config):
                self.custom = config["custom"]

        class FakeModel:
            def __init__(self, config):
                self.config = config

            def run(self, inputs):
                captured.append(copy.deepcopy(inputs))
                yield RATE, np.full(FRAMES, 900, np.int16)

        no_gpu = types.SimpleNamespace(
            no_grad=nullcontext,
            cuda=types.SimpleNamespace(max_memory_allocated=lambda: 0),
        )
        package = types.ModuleType("TTS_infer_pack")
        package.__path__ = []
        model_module = types.ModuleType("TTS_infer_pack.TTS")
        model_module.TTS = FakeModel
        model_module.TTS_Config = FakeConfig

        with tempfile.TemporaryDirectory() as home:
            folder = Path(home)
            weights = []
            for name in ("mock.ckpt", "mock.pth"):
                path = folder / name
                path.write_bytes(b"test fixture; not real weights")
                weights.append(str(path))
            texts = ["今天的天气很好。", "Good morning! It's 9:30.",
                     "欢迎使用 VoiceStudio 2.0，Let's go!"]
            rows = [
                dict(line(text, speed=1.1, pause=.2), path=str(folder / "ref.wav"),
                     prompt=PROMPT)
                for text in texts
            ]
            job = dict(type="tts", cap=1, engine="v2Pro", weights=weights,
                       lines=rows, out=str(folder / "result.wav"))
            with patch.dict(sys.modules, {
                    "TTS_infer_pack": package, "TTS_infer_pack.TTS": model_module
                 }), patch.object(sys, "path", list(sys.path)), \
                    patch.dict(os.environ, {}, clear=False), \
                    patch.object(worker_module.os, "chdir"), \
                    patch.object(worker_module, "cuda", return_value=no_gpu), \
                    patch.object(worker_module, "step"):
                result = worker_module.run(job)
            self.assertEqual([x["text"] for x in captured], texts)
            self.assertEqual([x["text_lang"] for x in captured[:2]], ["all_zh", "en"])
            self.assertEqual(captured[2]["text_lang"], "zh")
            self.assertEqual({x["prompt_lang"] for x in captured}, {"all_zh"})
            self.assertEqual({x["prompt_text"] for x in captured}, {PROMPT})
            self.assertEqual({x["ref_audio_path"] for x in captured},
                             {str(folder / "ref.wav")})
            self.assertEqual({x["speed_factor"] for x in captured}, {1.1})
            self.assertEqual({x["fragment_interval"] for x in captured}, {0.0})
            self.assertEqual(len(result["marks"]), len(texts))
            self.assertEqual(result["rate"], RATE)

    def test_numeric_chunks_follow_line_language_without_changing_reference(self):
        self.assertEqual(language_for("中文"), "all_zh")
        self.assertEqual(language_for("English"), "en")
        self.assertEqual(language_for("中文 English"), "zh")
        self.assertEqual(language_for("123.45"), "all_zh")
        for text, expected in [("Repeat 123.45 twice.", "en"),
                               ("读取 123.45", "all_zh"),
                               ("读数 Value 123.45", "zh")]:
            row = dict(line(text), path="reference.wav", prompt=PROMPT)
            inputs = worker_module.tts_inputs(row, "123.45")
            self.assertEqual(inputs["text_lang"], expected)
            self.assertEqual(inputs["prompt_lang"], "all_zh")

    def test_long_english_words_are_kept_whole_when_possible(self):
        # 单纯按 Unicode 码点数量切分会使部分人为设定的边界落在词内。
        # 保留空格、标点和数字。
        source = (
            "VoiceStudio provides reliable bilingual speech for long documents. "
            "We don't split well-organized words when using 12.34 percent of "
            "the budget, even if another sentence has no special punctuation. "
        ) * 7
        parts = list(text_chunks(source))
        self.assertEqual("".join(parts), source)
        self.assertTrue(all(0 < len(part) <= MAX_CHUNK_CHARS for part in parts))
        words = [
            match.span() for match in
            re.finditer(r"[A-Za-z]+(?:['’-][A-Za-z]+)*|\d+(?:[.,:]\d+)*",
                        source)
            if len(match.group()) <= MAX_CHUNK_CHARS
        ]
        offset = 0
        for part in parts[:-1]:
            offset += len(part)
            self.assertFalse(any(start < offset < end for start, end in words),
                             f"English word split near {source[offset-20:offset+20]!r}")
        # 若单个词元超出引擎长度预算，应进行有界切分，
        # 而非丢失、拒绝或发送无长度限制的模型输入。
        giant = "a" * (MAX_CHUNK_CHARS * 3 + 7)
        parts = list(text_chunks(giant))
        self.assertEqual("".join(parts), giant)
        self.assertTrue(all(0 < len(part) <= MAX_CHUNK_CHARS for part in parts))
        rows = [line(source), line("你好 Hello! 12.34", speed=.8, pause=1.0)]
        self.assertIs(cleanlines(rows), rows)


if __name__ == "__main__":
    unittest.main(verbosity=2)
