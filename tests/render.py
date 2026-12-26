"""Exercise the compiled Flutter host against a separate service and fixture database."""

import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
import audio
import numpy as np
import psutil
import soundfile as sf
from jobs import ROOT
from studio import Studio

dark = "--dark" in sys.argv
fixture = "empty" if "VS_EMPTY_TEST" in os.environ else "render"
folder = ROOT / "runtimes" / (fixture + ("-dark" if dark else ""))
s = Studio(folder)
mode = "dark" if dark else "light"
font = os.getenv("VS_TEST_FONT", "HarmonyOS Sans SC")
size = os.getenv("VS_TEST_SIZE", "14")
(folder / "appearance.txt").write_text(f"{mode}\n{font}\n{size}", encoding="utf8")
if not s.d["voices"] and "VS_EMPTY_TEST" not in os.environ:
    vid = s.command({"action": "voice", "name": "我的声音", "consent": "本人录音"})[
        "id"
    ]
    v = s.voice(vid)
    raw = ROOT / "runtimes/smoke/ref.wav"
    samples = audio.ingest(Path(v["folder"]), vid, [str(raw)], print, s.cancel)
    lines = []
    out = folder / "test.wav"
    for sentence, tone in zip(
        [
            "清晨，海面上升起一层薄雾，远处的灯塔还亮着。",
            "海浪轻轻拍打着岸边的礁石。",
            "沿着木栈道往前走，风里有一点淡淡的咸味。",
            "看，太阳出来了！",
        ],
        ["自然", "温柔", "自然", "开心"],
    ):
        x = samples[0].copy()
        x.update(id=audio.uid(), tone=tone, text=sentence, checked=True)
        s.d["clips"].append(x)
        lines.append(
            {"tone": tone, "text": sentence, "speed": 1.0, "pause": 0.5, "ref": x["id"]}
        )
    a, sr = sf.read(samples[0]["path"])
    sf.write(out, np.tile(a, 4), sr)
    k = audio.uid()
    s.d["draft"] = {"voice": vid, "rendered": k, "title": "海边的清晨", "lines": lines}
    s.d["history"].append(
        {
            "title": "海边的清晨",
            "name": v["name"],
            "id": k,
            "voice": vid,
            "version": 0,
            "engine": "v2Pro",
            "path": str(out),
            "rate": sr,
            "lines": lines,
            "marks": [len(a) * i / sr for i in range(4)],
            "created": "2026-12-23 14:32:06",
            "duration": len(a) * 4 / sr,
        }
    )
    s.save()
s.db.close()
for file in [folder / (str(i) + ".png") for i in range(7)] + [folder / "flutter.log"]:
    file.unlink(missing_ok=True)
desktop = "desktop.staging" if "--stage" in sys.argv else "desktop"
p = subprocess.Popen(
    [ROOT / desktop / "VoiceStudio.exe"],
    env={**os.environ, "VS_HOME": str(folder), "VS_RENDER_TEST": "1"},
)
try:
    time.sleep(3)
    if p.poll() is None:
        live = psutil.Process(p.pid)
        for x in [live] + live.children(recursive=True):
            print(x.name(), x.memory_info().rss // 1024**2, "MiB")
    p.wait(timeout=30)
finally:
    if p.poll() is None:
        p.terminate()
print("exit", p.returncode)
for path in folder.glob("*.log"):
    print(path.read_text("utf8")[-2200:])
assert p.returncode == 0 and all(
    (folder / (str(i) + ".png")).is_file() for i in range(7)
)
assert not (folder / "flutter.log").exists()
