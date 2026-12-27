import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend" / "engines"))
import cosy_engine
import cosy_train


class CosyAdapterTest(unittest.TestCase):
    def test_prompt_preserves_mixed_transcript_without_control_injection(self):
        source = "现在读 Hello World，测试中英混读。"
        self.assertEqual(cosy_engine.normalized_prompt(source), cosy_engine.PREFIX + source)
        for invalid in ("", "   ", "text<|endofprompt|>", "text|>"):
            with self.assertRaises(ValueError):
                cosy_engine.normalized_prompt(invalid)

    def test_bad_or_missing_checkpoint_cannot_fall_back(self):
        with self.assertRaises(ValueError):
            cosy_engine.checkpoint_llm({"kind": "reference", "path": "whatever"})
        self.assertIsNone(cosy_engine.checkpoint_llm(None))
        with tempfile.TemporaryDirectory() as temp:
            with self.assertRaises(ValueError):
                cosy_engine.checkpoint_llm({"kind":"checkpoint_dir","path":temp})

    def test_holdout_and_distinct_content_required(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            items = []
            for i in range(4):
                file = root / f"{i}.wav"
                file.write_bytes(f"synthetic-fixture-token-{i}".encode())
                items.append({"id":str(i), "path":str(file), "text":f"第{i}段"});
            holdout = root / "holdout.wav"
            holdout.write_bytes(b"independent-fixture")
            job = {"type":"train","engine":"cosyvoice3","epochs":1,
                   "items":items,"preview":{"path":str(holdout)},"out_dir":str(root/"job")}
            accepted, output = cosy_train.validate_job(job)
            self.assertEqual(len(accepted),4)
            self.assertEqual(output,root/"job")
            holdout.write_bytes((root/"0.wav").read_bytes())
            with self.assertRaises(ValueError):
                cosy_train.validate_job(job)
            holdout.write_bytes(b"independent-fixture")
            (root/"2.wav").write_bytes((root/"1.wav").read_bytes())
            with self.assertRaises(ValueError):
                cosy_train.validate_job(job)

    def test_hash_changes_only_when_cpu_tensor_changes(self):
        # 纯 CPU 张量测试，不初始化 CUDA，也不训练模型。
        import torch
        p = torch.nn.Parameter(torch.tensor([1.0,2.0], device="cpu"))
        parameters = [("head.weight",p)]
        before = cosy_train.trainable_hash(parameters)
        self.assertEqual(before,cosy_train.trainable_hash(parameters))
        with torch.no_grad():
            p[0] += .1
        self.assertNotEqual(before,cosy_train.trainable_hash(parameters))


if __name__ == "__main__":
    unittest.main()
