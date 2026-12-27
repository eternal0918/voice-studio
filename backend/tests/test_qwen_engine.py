"""独立 Qwen 工作进程的 CPU 契约测试，不作为 GPU 或模型成功的证明。"""
import json
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np
import soundfile as sf

ENGINES = Path(__file__).resolve().parents[1] / "engines"
sys.path.insert(0, str(ENGINES))
import qwen_engine as qwen
import qwen_train_stage


class FakeModel:
    device = types.SimpleNamespace(type="cuda")
    calls = []
    prompts = []

    @classmethod
    def from_pretrained(cls, _path, **kwargs):
        cls.load_kwargs = kwargs
        return cls()

    def create_voice_clone_prompt(self, **kwargs):
        self.prompts.append(kwargs)
        return ("actual-ref", kwargs["ref_text"])

    def generate_voice_clone(self, **kwargs):
        self.calls.append(("clone", kwargs))
        return [np.full(2400, 0.1, dtype=np.float32)], 24000

    def generate_custom_voice(self, **kwargs):
        self.calls.append(("trained", kwargs))
        return [np.full(2400, 0.1, dtype=np.float32)], 24000


class QwenContractTest(unittest.TestCase):
    def setUp(self):
        FakeModel.calls.clear()
        FakeModel.prompts.clear()
        cuda = types.SimpleNamespace(
            synchronize=lambda: None,
            max_memory_reserved=lambda _: 123,
            max_memory_allocated=lambda _: 100,
        )
        self.fake_torch = types.SimpleNamespace(cuda=cuda)
        self.module = types.ModuleType("qwen_tts")
        self.module.Qwen3TTSModel = FakeModel

    def run_fake(self, task, speaker=None):
        with patch.object(qwen, "_checkpoint", return_value=(Path("fixture"), speaker)), \
                patch.object(qwen, "configure_cuda", return_value=(self.fake_torch, None)), \
                patch.dict(sys.modules, {"qwen_tts": self.module}):
            return qwen.synthesize(task)

    def test_actual_longform_contract_reference_auto_marks(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            ref = base / "reference.wav"
            sf.write(ref, np.full(24000, .15), 24000)
            out = base / "out.wav"
            texts = ["这里是一段中文。", "English only, please.",
                     "今天 OpenAI 发布了新的模型！ " * 8]
            task = {
                "engine": "qwen3-tts", "type": "tts", "cap": 4 * 2**30,
                "out": str(out), "weights": None,
                "lines": [{"text": t, "path": str(ref), "prompt": "参考文本",
                           "speed": 1.0, "pause": .25, "tone": "自然"} for t in texts],
            }
            result = self.run_fake(task)
            from engines.protocol import validate_synthesis
            self.assertEqual(set(result), {"marks", "rate"})
            self.assertEqual(validate_synthesis(task, result), result)
            self.assertEqual(len(result["marks"]), len(texts))
            self.assertEqual(result["marks"][0], 0)
            self.assertTrue(all(a < b for a, b in zip(result["marks"], result["marks"][1:])))
            self.assertEqual(result["rate"], 24000)
            self.assertEqual(sf.info(out).subtype, "PCM_16")
            self.assertEqual(len(FakeModel.prompts), 1)
            self.assertEqual(FakeModel.prompts[0]["ref_text"], "参考文本")
            self.assertFalse(FakeModel.prompts[0]["x_vector_only_mode"])
            self.assertTrue(all(call[1]["language"] == "Auto" for call in FakeModel.calls))
            self.assertGreater(len(FakeModel.calls), len(texts))
            self.assertTrue(all(len(call[1]["text"]) <= 64 for call in FakeModel.calls))

    def test_trained_natural_only_and_no_reference(self):
        with tempfile.TemporaryDirectory() as d:
            task = {"engine": "qwen3-tts", "type": "tts", "cap": 4*2**30,
                    "out": str(Path(d) / "out.wav"), "weights": {},
                    "lines": [{"text": "自然语气。", "speed": 1.0, "pause": 0,
                               "tone": "温柔"}]}
            with self.assertRaisesRegex(ValueError, "仅自然语气"):
                self.run_fake(task, speaker=qwen.SPEAKER)
            task["lines"][0]["tone"] = "自然"
            result = self.run_fake(task, speaker=qwen.SPEAKER)
            self.assertEqual(result["marks"], [0])
            kind, kwargs = FakeModel.calls[0]
            self.assertEqual(kind, "trained")
            self.assertEqual(kwargs["speaker"], qwen.SPEAKER)
            self.assertNotIn("ref_audio", kwargs)
            self.assertNotIn("instruct", kwargs)
            self.assertFalse(FakeModel.prompts)

    def test_reject_bad_audio(self):
        for invalid in [[], [0, 0], [float("nan")], [[1, 2], [3, 4]]]:
            with self.assertRaises(ValueError):
                qwen._mono(invalid)
        np.testing.assert_array_equal(qwen._mono([2, -2]), [1, -1])

    @unittest.skipUnless(qwen.FFMPEG.is_file(), "bundled FFmpeg not installed")
    def test_atempo_preserves_pitch_and_real_speed(self):
        rate = 24000
        data = (0.2 * np.sin(np.arange(rate) * (2*np.pi*440/rate))).astype(np.float32)
        result = qwen._tempo(data, rate, 1.5)
        self.assertAlmostEqual(len(result), rate/1.5, delta=rate*.12)
        frequency = np.argmax(np.abs(np.fft.rfft(result))) * rate / len(result)
        self.assertAlmostEqual(frequency, 440, delta=8)
        self.assertIs(qwen._tempo(data, rate, 1.0), data)

    @unittest.skipUnless((qwen_train_stage.SOURCE/"sft_12hz.py").is_file(),
                         "official Qwen source not installed")
    def test_pinned_training_patch_compiles(self):
        code = qwen_train_stage.patched_sft()
        compile(code, "official-sft-partial", "exec")
        self.assertIn("talker.text_projection(model.talker.model.text_embedding", code)
        self.assertIn("qwen-official-sft-partial-layers", code)
        self.assertIn("actual_steps += 1", code)
        self.assertIn("initial_trainable_sha256", code)
        self.assertIn("attn_implementation=\"sdpa\"", code)


if __name__ == "__main__":
    unittest.main()

