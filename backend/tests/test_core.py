"""离线回归检查，不需要 GPU 任务或麦克风。"""

import json
import os
import secrets
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from media import audio
import numpy as np
from tasks.jobs import GB, ROOT, budget
from services.studio import Studio


class StudioTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.s = Studio(self.temp.name)
        self.addCleanup(self.s.db.close)

    def do(self, a, **params):
        return self.s.command(dict(action=a, **params))

    def test_budget(self):
        self.assertEqual(
            budget(dict(ram=15 * GB, total=8 * GB, free=5 * GB), "train"), int(3.5 * GB)
        )
        self.assertLessEqual(
            budget(dict(ram=62 * GB, total=24 * GB, free=20 * GB), "tts"), 4.5 * GB
        )
        for kind in ["tts", "train", "check"]:
            with self.assertRaises(ValueError):
                budget(dict(ram=50 * GB, total=8 * GB, free=GB), "%s" % kind)
        with self.assertRaises(ValueError):
            budget(dict(ram=4 * GB, total=8 * GB, free=GB), "asr")

    def test_consent_and_edit(self):
        with self.assertRaises(ValueError):
            self.do("voice", name="测试")
        k = self.do("voice", name="测试", consent="本人录音")["id"]
        v = self.s.voice(k)
        self.assertIsNone(v["versions"][0]["weights"])
        with self.assertRaises(ValueError):
            self.do("train", voice=k, epochs=1)
        with self.assertRaises(ValueError):
            self.do(
                "synthesize",
                voice=k,
                lines=[dict(text="你好。", tone="温柔", speed=1, pause=0)],
            )
        a = np.random.default_rng(1).normal(0, 0.02, audio.SR * 8).astype("float32")
        x = audio.piece(Path(v["folder"]), k, a, "original.wav", source_name="原始录音.wav")
        self.s.d["clips"].append(x)
        self.do("split", id=x["id"], voice=k, at=4)
        rows = self.do("state")["clips"]
        self.assertEqual([r["duration"] for r in rows], [4, 4])
        self.assertEqual([r["sourceName"] for r in rows], ["原始录音.wav"] * 2)
        self.assertEqual(len({r["id"] for r in rows}), 2)
        self.do("merge", id=rows[0]["id"], voice=k)
        self.assertEqual(len(self.s.d["clips"]), 1)
        self.assertFalse(self.s.d["clips"][0]["checked"])
        self.assertEqual(self.s.d["clips"][0]["sourceName"], "原始录音.wav")
        self.assertEqual(self.s.d["clips"][0]["source"], "original.wav")
        self.do("revoke", voice=k)
        with self.assertRaises(ValueError):
            self.do("train", voice=k, epochs=1)

    def test_audio(self):
        self.assertEqual(audio.quality(np.zeros(1000)), "音量过低")
        self.assertEqual(audio.quality(np.ones(1000)), "削波")
        a = np.random.default_rng(3).normal(0, 0.1, audio.SR * 37)
        chunks = list(audio.spans(a))
        self.assertTrue(all(3.1 <= len(c) / audio.SR <= 9.9 for c in chunks))
        self.assertTrue(np.array_equal(np.concatenate(chunks), a))

    def test_auth(self):
        token = secrets.token_hex(32)
        p = subprocess.Popen(
            [sys.executable, "-u", "backend/server.py"],
            cwd=ROOT,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            env={**os.environ, "VS_HOME": str(Path(self.temp.name) / "auth")},
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        try:
            p.stdin.write((token + "\n").encode())
            p.stdin.flush()
            port = int(p.stdout.readline())
            opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
            url = f"http://127.0.0.1:{port}/status"
            time.sleep(0.4)
            with self.assertRaises(urllib.error.HTTPError) as err:
                opener.open(url, timeout=3)
            self.assertEqual(err.exception.code, 403)
            with opener.open(
                urllib.request.Request(
                    url, headers={"Authorization": "Bearer " + token}
                ),
                timeout=3,
            ) as req:
                self.assertFalse(json.load(req)["job"]["active"])
        finally:
            p.stdin.close()
            p.stdout.close()
            try:
                p.wait(timeout=6)
            except subprocess.TimeoutExpired:
                p.kill()
                p.wait()
        self.assertEqual(p.returncode, 0)


if __name__ == "__main__":
    unittest.main()
