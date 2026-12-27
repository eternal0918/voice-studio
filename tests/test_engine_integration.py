"""共享服务路由及能力回归测试；推理和训练均使用模拟实现。"""
import copy
import io
import json
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))

import numpy as np
import soundfile as sf

from media import audio
from tasks import jobs
from engines import protocol
from longform import render_lines
from services.studio import Studio


class EngineStudioTest(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.TemporaryDirectory()
        self.addCleanup(self.home.cleanup)
        self.studio = Studio(self.home.name)
        self.addCleanup(self.studio.db.close)
        self.catalog = {
            key: dict(
                id=key, label=key, installed=True,
                ready=key in protocol.LEGACY,
                reference=key in protocol.LEGACY,
                training=key in protocol.LEGACY,
                trainedToneReference=key in protocol.LEGACY,
                trainingResume=key in protocol.LEGACY,
                reason="等待真实 CUDA 验证",
                trainingReason="真实训练尚未验证",
            )
            for key in ("v2Pro", "v2", "qwen3-tts", "cosyvoice3")
        }

        def require_engine(key, *, training=False):
            if key not in self.catalog:
                raise ValueError("不支持此引擎")
            row = self.catalog[key]
            if not row["training" if training else "ready"]:
                raise ValueError(row["trainingReason" if training else "reason"])
            return row

        self.capability = patch("services.studio.require_engine", side_effect=require_engine)
        self.capability.start()
        self.addCleanup(self.capability.stop)
        self.catalog_patch = patch("services.studio.engine_catalog", side_effect=lambda: list(self.catalog.values()))
        self.catalog_patch.start()
        self.addCleanup(self.catalog_patch.stop)
        # 仅为模拟训练产物使用小型替代文件清单。
        # 不改动真实引擎资源与生产就绪标记。
        self.model_files = patch.dict(protocol.MODEL_FILES, {
            "qwen3-tts": {"config.json": 0, "model.safetensors": 0,
                            "speech_tokenizer/model.safetensors": 3}
        })
        self.model_files.start()
        self.addCleanup(self.model_files.stop)
        self.tasks = []
        self.worker_patch = patch("services.studio.worker", side_effect=self.fake_worker)
        self.worker_patch.start()
        self.addCleanup(self.worker_patch.stop)
        self.voice = self.command("voice", name="引擎接口测试", consent="本人录音")["id"]
        self.folder = Path(self.studio.d["voices"][0]["folder"])
        self.clips = [
            audio.piece(self.folder, self.voice,
                        np.full(audio.SR * 4, .1, np.float32), "source.wav")
            for _ in range(5)
        ]
        self.studio.d["clips"].extend(self.clips)
        for ref in self.clips:
            self.command("clip", voice=self.voice, id=ref["id"], tone="自然",
                         text="授权样本的参考转写。", checked=True)

    def command(self, action, **kwargs):
        return self.studio.command(dict(action=action, **kwargs))

    def fake_worker(self, task, log, cancel, sample):
        task["cap"] = int(4.5 * jobs.GB)
        self.tasks.append(copy.deepcopy(task))
        rate = 32000 if task["engine"] in protocol.LEGACY else 24000

        def infer(line, chunk):
            v = sum(ord(c) for c in chunk) % 30000 + 1
            yield rate, np.full(13, v, np.int16)

        if task["type"] == "train":
            self.assertEqual(task["engine"], "qwen3-tts")
            checkpoint = Path(task["out_dir"]) / "checkpoint-final"
            (checkpoint / "speech_tokenizer").mkdir(parents=True)
            (checkpoint / "config.json").write_text(json.dumps({
                "tts_model_type": "custom_voice",
                "talker_config": {"spk_id": {"voice_studio": 3000}},
            }), encoding="utf-8")
            (checkpoint / "model.safetensors").write_bytes(b"mock")
            (checkpoint / "speech_tokenizer/model.safetensors").write_bytes(b"tok")
            preview = render_lines([task["preview"]], task["preview_out"], infer, log, cancel)
            return dict(
                assets={"kind": "checkpoint_dir", "path": str(checkpoint), "speaker": "voice_studio"},
                preview={"path": task["preview_out"], **preview},
                training={
                    "method": "qwen-official-sft-partial-layers",
                    "steps": 1, "trainable_parameters": 10, "peak_cuda_bytes": 1024,
                    "initial_trainable_sha256": "a" * 64,
                    "final_trainable_sha256": "b" * 64,
                },
            )
        self.assertEqual(task["type"], "tts")
        return render_lines(task["lines"], task["out"], infer, log, cancel)

    def allow_qwen(self, *, training=False):
        self.catalog["qwen3-tts"].update(
            ready=True, reference=True, training=training, reason="",
            trainingReason="" if training else "真实训练尚未验证",
        )

    def result(self, action, **kwargs):
        self.command(action, **kwargs)
        self.studio.thread.join(15)
        self.assertFalse(self.studio.job["active"], self.studio.job)
        self.assertFalse(self.studio.job["error"], self.studio.job)
        return self.studio.d["history"][0]

    def generate(self, rows, **params):
        return self.result("synthesize", voice=self.voice, lines=rows, title="测试", **params)

    @staticmethod
    def line(text="你好 English.", tone="自然", pause=0.1, speed=1.0, **fields):
        return dict(text=text, tone=tone, speed=speed, pause=pause, **fields)

    def test_catalog_gate_default_and_same_engine_patch(self):
        state = self.command("state")
        self.assertEqual([e["id"] for e in state["engines"]],
                         ["v2Pro", "v2", "qwen3-tts", "cosyvoice3"])
        self.assertEqual(state["settings"]["engine"], "v2Pro")
        with self.assertRaisesRegex(ValueError, "等待真实 CUDA"):
            self.command("settings", engine="qwen3-tts")
        self.assertEqual(self.studio.d["settings"]["engine"], "v2Pro")
        self.assertEqual(self.tasks, [])

        self.allow_qwen()
        self.command("settings", engine="qwen3-tts")
        # 确认当前选择能够持久化，同时不将版本 0 改为训练音色。
        stored = json.loads(self.studio.db.execute("select data from studio where id=1").fetchone()[0])
        self.assertEqual(stored["settings"]["engine"], "qwen3-tts")
        self.assertEqual(stored["voices"][0]["version"], 0)
        self.assertIsNone(stored["voices"][0]["versions"][0]["weights"])
        with self.assertRaisesRegex(ValueError, "真实训练尚未验证"):
            self.command("train", voice=self.voice, engine="qwen3-tts", epochs=1)
        self.assertIsNone(self.studio.d["pending"])
        self.assertEqual(self.tasks, [])

        old = self.generate([self.line("开头"), self.line("中段" * 100), self.line("结尾")],
                            engine="qwen3-tts")
        self.assertEqual(old["engine"], "qwen3-tts")
        self.assertEqual(old["rate"], 24000)
        self.assertEqual(len(old["marks"]), 3)
        self.assertIsNone(self.tasks[-1]["weights"])
        self.assertIn("path", self.tasks[-1]["lines"][0])
        self.assertEqual(old["lines"][0]["ref"], self.clips[0]["id"])
        replaced = self.generate([self.line("新段" * 200, pause=0.2)],
                                 previous=old["id"], index=1, engine="qwen3-tts")
        old_pcm = sf.read(old["path"], dtype="int16")[0]
        new_pcm = sf.read(replaced["path"], dtype="int16")[0]
        a = round(old["marks"][1] * old["rate"])
        np.testing.assert_array_equal(old_pcm[:a], new_pcm[:a])
        np.testing.assert_array_equal(
            old_pcm[round(old["marks"][2] * old["rate"]):],
            new_pcm[round(replaced["marks"][2] * replaced["rate"]):])
        self.command("settings", engine="v2Pro")
        count = len(self.tasks)
        with self.assertRaisesRegex(ValueError, "引擎已变更"):
            self.command("synthesize", voice=self.voice, title="不能跨引擎拼接",
                         lines=[self.line()], previous=old["id"], index=1)
        self.assertEqual(len(self.tasks), count)

    def test_fixed_legacy_version_and_invalid_result(self):
        self.allow_qwen()
        self.command("settings", engine="qwen3-tts")
        v = self.studio.d["voices"][0]
        files = [self.folder / "old.ckpt", self.folder / "old.pth"]
        for p in files:
            p.write_bytes(b"fixture")
        v["versions"].append({
            "label": "已训练", "engine": "v2Pro", "weights": list(map(str, files))
        })
        self.command("version", voice=self.voice, index=1)
        before = len(self.tasks)
        for stale_version in (0, True, 1.0):
            with self.assertRaisesRegex(ValueError, "音色版本已变更"):
                self.command("synthesize", voice=self.voice, title="旧版本",
                             lines=[self.line()], engine="v2Pro",
                             expectedVersion=stale_version)
        self.assertEqual(len(self.tasks), before)
        fixed = self.generate([self.line()], engine="v2Pro", expectedVersion=1)
        self.assertEqual(fixed["engine"], "v2Pro")
        self.assertEqual(fixed["rate"], 32000)
        self.assertEqual(self.tasks[-1]["weights"], list(map(str, files)))
        count = len(self.tasks)
        with self.assertRaisesRegex(ValueError, "引擎已变更"):
            self.command("synthesize", voice=self.voice, title="错引擎",
                         lines=[self.line()], engine="qwen3-tts")
        self.assertEqual(len(self.tasks), count)
        v["versions"][1]["weights"] = []
        with self.assertRaisesRegex(ValueError, "未自动回退"):
            self.command("synthesize", voice=self.voice, title="坏版本", lines=[self.line()])
        v["versions"][1]["weights"] = list(map(str, files))
        before = len(self.studio.d["history"])
        before_files = {p.name for p in self.folder.iterdir()}

        def corrupt(task, *opts):
            result = self.fake_worker(task, *opts)
            return dict(result, marks=[1.0])

        with patch("services.studio.worker", side_effect=corrupt):
            self.command("synthesize", voice=self.voice, title="坏标记", lines=[self.line()])
            self.studio.thread.join(15)
            self.assertTrue(self.studio.job["error"])
        self.assertEqual(len(self.studio.d["history"]), before)
        self.assertEqual({p.name for p in self.folder.iterdir()}, before_files)

    def test_mock_new_training_fresh_reload_and_natural_no_reference(self):
        self.allow_qwen(training=True)
        self.command("settings", engine="qwen3-tts")
        # 此处新引擎公开训练接口成功，仅因其能力被明确模拟，
        # 且两个工作进程阶段均产生有效测试文件。
        preview = self.result("train", voice=self.voice, engine="qwen3-tts", epochs=1)
        train_task, fresh = self.tasks[-2:]
        self.assertEqual(train_task["type"], "train")
        self.assertEqual(fresh["type"], "tts")
        self.assertEqual(train_task["engine"], fresh["engine"])
        self.assertNotEqual(train_task["preview_out"], fresh["out"])
        self.assertNotIn("path", fresh["lines"][0])
        self.assertNotIn("prompt", fresh["lines"][0])
        self.assertNotIn("ref", fresh["lines"][0])
        self.assertNotIn("ref", preview["lines"][0])
        v = self.studio.d["voices"][0]
        self.assertEqual(v["version"], 0)  # 训练完成后不自动采用新音色
        self.assertEqual(v["versions"][1]["weights"], fresh["weights"])
        self.assertEqual(v["versions"][1]["training"]["steps"], 1)
        self.assertIsNone(self.studio.d["pending"])
        v["versions"][1]["weights"]["path"], original = str(self.folder), v["versions"][1]["weights"]["path"]
        with self.assertRaisesRegex(ValueError, "训练资产"):
            self.command("version", voice=self.voice, index=1)
        self.assertEqual(v["version"], 0)
        v["versions"][1]["weights"]["path"] = original
        with self.assertRaisesRegex(ValueError, "版本不存在"):
            self.command("version", voice=self.voice, index=True)
        self.assertEqual(v["version"], 0)
        self.command("version", voice=self.voice, index=1)
        self.command("settings", engine="v2Pro")  # 训练引擎仍为 Qwen
        self.studio.d["clips"].clear()  # CustomVoice 不使用参考音频作为条件
        result = self.generate([self.line(ref="not-used")], engine="qwen3-tts")
        self.assertEqual(result["engine"], "qwen3-tts")
        self.assertEqual(result["rate"], 24000)
        self.assertNotIn("ref", result["lines"][0])
        self.assertNotIn("ref", self.tasks[-1]["lines"][0])
        self.assertNotIn("path", self.tasks[-1]["lines"][0])
        count = len(self.tasks)
        with self.assertRaisesRegex(ValueError, "只支持自然语气"):
            self.command("synthesize", voice=self.voice, title="不支持语气",
                         lines=[self.line(tone="开心")], engine="qwen3-tts")
        self.assertEqual(len(self.tasks), count)
        self.command("revoke", voice=self.voice)
        with self.assertRaisesRegex(ValueError, "撤销授权"):
            self.command("synthesize", voice=self.voice, title="禁用",
                         lines=[self.line()], engine="qwen3-tts")
        self.assertEqual(len(self.tasks), count)

    def test_training_cancel_is_not_fake_resume(self):
        self.allow_qwen(training=True)
        self.command("settings", engine="qwen3-tts")
        started = threading.Event()

        def cancelled(task, log, cancel, sample):
            started.set()
            self.assertTrue(cancel.wait(5))
            raise InterruptedError()

        with patch("services.studio.worker", side_effect=cancelled):
            self.command("train", voice=self.voice, engine="qwen3-tts", epochs=1)
            self.assertTrue(started.wait(5))
            self.command("cancel")
            self.studio.thread.join(15)
        self.assertEqual(self.studio.job["phase"], "已停止")
        self.assertIsNotNone(self.studio.d["pending"])
        self.assertEqual(self.studio.d["history"], [])
        self.assertEqual(len(self.studio.d["voices"][0]["versions"]), 1)
        with self.assertRaisesRegex(ValueError, "尚未验证断点恢复"):
            self.command("train", voice=self.voice, engine="qwen3-tts", epochs=1)
        self.command("discard", voice=self.voice)
        self.assertIsNone(self.studio.d["pending"])


    def test_legacy_training_resume_keeps_fixed_weight_pair(self):
        started = threading.Event()
        folders = []

        def stop_train(folder, items, engine, epochs, log, cancel, sample):
            folders.append(folder)
            self.assertEqual(engine, "v2Pro")
            started.set()
            self.assertTrue(cancel.wait(5))
            raise InterruptedError()

        with patch("services.studio.train", side_effect=stop_train):
            self.command("train", voice=self.voice, engine="v2Pro", epochs=1)
            self.assertTrue(started.wait(5))
            self.command("cancel")
            self.studio.thread.join(15)
        self.assertEqual(self.studio.job["phase"], "已停止")
        pending = self.studio.d["pending"]["id"]
        self.assertEqual(len(self.studio.d["voices"][0]["versions"]), 1)

        def resume_train(folder, items, engine, epochs, log, cancel, sample):
            self.assertEqual(folder, folders[0])
            self.assertEqual(folder.name, pending)
            self.assertEqual(engine, "v2Pro")
            self.assertEqual(len(items), 4)
            weights = folder / "weights"
            weights.mkdir(exist_ok=True)
            paths = [weights / "voice.ckpt", weights / "voice.pth"]
            for file in paths:
                file.write_bytes(b"fixture")
            return [str(file) for file in paths]

        with patch("services.studio.train", side_effect=resume_train):
            result = self.result("train", voice=self.voice, engine="v2Pro", epochs=1)
        v = self.studio.d["voices"][0]
        self.assertEqual(v["version"], 0)
        self.assertEqual(v["versions"][1]["engine"], "v2Pro")
        self.assertEqual(v["versions"][1]["weights"], self.tasks[-1]["weights"])
        self.assertEqual(result["lines"][0]["ref"], self.clips[-1]["id"])
        self.assertIsNone(self.studio.d["pending"])

    def test_failed_fresh_reload_and_persistence_do_not_publish(self):
        self.allow_qwen(training=True)
        self.command("settings", engine="qwen3-tts")

        def wrong_fresh_rate(task, *opts):
            if task["type"] == "train":
                return self.fake_worker(task, *opts)
            # PCM 有效但采样率错误：独立重新加载仍失败。
            return render_lines(task["lines"], task["out"],
                                lambda row, text: [(32000, np.ones(100, np.int16))])

        with patch("services.studio.worker", side_effect=wrong_fresh_rate):
            self.command("train", voice=self.voice, engine="qwen3-tts", epochs=1)
            self.studio.thread.join(15)
        self.assertIn("采样率", self.studio.job["error"])
        self.assertEqual(self.studio.job["result"], "")
        self.assertEqual(self.studio.d["history"], [])
        self.assertEqual(len(self.studio.d["voices"][0]["versions"]), 1)
        pending = self.folder / self.studio.d["pending"]["id"]
        self.assertFalse((pending / "preview.wav").exists())
        self.assertFalse((pending / "preview_verified.wav").exists())
        self.command("discard", voice=self.voice)
        self.command("settings", engine="v2Pro")
        before_files = {p.name for p in self.folder.iterdir()}
        revision = self.studio.revision
        with patch.object(self.studio, "save", side_effect=OSError("mock persistence failure")):
            self.command("synthesize", voice=self.voice, title="写入失败",
                         lines=[self.line()])
            self.studio.thread.join(15)
        self.assertIn("mock persistence failure", self.studio.job["error"])
        self.assertEqual(self.studio.job["result"], "")
        self.assertEqual(self.studio.d["history"], [])
        self.assertEqual(self.studio.revision, revision)
        self.assertEqual({p.name for p in self.folder.iterdir()}, before_files)



class EngineDispatchTest(unittest.TestCase):
    def test_job_routes_and_verification_is_not_a_task_flag(self):
        with tempfile.TemporaryDirectory() as home:
            path = Path(home) / "voice.wav"
            sf.write(path, np.ones(100, np.int16), 24000, subtype="PCM_16")
            result = {"marks": [0.0], "rate": 24000}
            command = ["qwen-python", "-u", "qwen_engine.py"]
            stats = dict(total=8 * jobs.GB, free=7 * jobs.GB, ram=40 * jobs.GB)
            scope = Path(home)
            task = dict(type="tts", engine="qwen3-tts", out=str(path),
                        lines=[{"text": "test"}], weights=None, verification=True)
            for verify in (False, True):
                proc = Mock()
                proc.stdout = io.BytesIO(("VS: mock\nRESULT:" + json.dumps(result) + "\n").encode())
                proc.stdin = io.BytesIO()
                proc.wait.return_value = 0
                proc.poll.return_value = 0
                with patch("tasks.jobs.worker_command", return_value=command) as router, \
                     patch("tasks.jobs.stats", return_value=stats), \
                     patch("tasks.jobs.subprocess.Popen", return_value=proc) as popen, \
                     patch("tasks.jobs.constrain") as guard:
                    args = dict(verification=True, verification_scope=scope) if verify else {}
                    got = jobs.worker(task.copy(), lambda msg: None, threading.Event(),
                                      lambda stat: None, **args)
                    self.assertEqual(got, result)
                    self.assertEqual(popen.call_args.args[0], command)
                    self.assertEqual(router.call_args.kwargs.get("verification", False), verify)
                    self.assertEqual(router.call_args.kwargs.get("verification_scope"),
                                     scope if verify else None)
                    guard.return_value.Close.assert_called_once()


    def test_late_cancel_cannot_publish_worker_result(self):
        with tempfile.TemporaryDirectory() as home:
            path = Path(home) / "voice.wav"
            sf.write(path, np.ones(100, np.int16), 24000, subtype="PCM_16")
            result = {"marks": [0.0], "rate": 24000}
            stats = dict(total=8 * jobs.GB, free=7 * jobs.GB, ram=40 * jobs.GB)
            task = dict(type="tts", engine="qwen3-tts", out=str(path),
                        lines=[{"text": "test"}], weights=None)
            for cancelled_when in ("wait", "validate"):
                cancel = threading.Event()
                proc = Mock()
                proc.stdout = io.BytesIO(("RESULT:" + json.dumps(result) + "\n").encode())
                proc.stdin = io.BytesIO()
                proc.poll.return_value = 0

                def wait(*args):
                    if cancelled_when == "wait":
                        cancel.set()
                    return 0

                def validate(*args):
                    if cancelled_when == "validate":
                        cancel.set()
                    return result

                proc.wait.side_effect = wait
                with patch("tasks.jobs.worker_command", return_value=["qwen-python"]), \
                     patch("tasks.jobs.stats", return_value=stats), \
                     patch("tasks.jobs.subprocess.Popen", return_value=proc), \
                     patch("tasks.jobs.constrain") as guard, \
                     patch("tasks.jobs.validate_synthesis", side_effect=validate) as check:
                    with self.assertRaises(InterruptedError):
                        jobs.worker(task.copy(), lambda msg: None, cancel, lambda stat: None)
                    self.assertEqual(check.call_count, 0 if cancelled_when == "wait" else 1)
                    guard.return_value.Close.assert_called_once()



if __name__ == "__main__":
    unittest.main(verbosity=2)
