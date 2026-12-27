"""使用独立服务与测试数据库检验已编译的 Flutter 宿主程序。"""

import os
import re
from datetime import datetime, timedelta
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from media import audio
import numpy as np
import psutil
import soundfile as sf
from tasks.jobs import ROOT
from services.studio import Studio

dark = "--dark" in sys.argv
fixture = os.environ.get("VS_RENDER_FIXTURE", "empty" if "VS_EMPTY_TEST" in os.environ else "render")
layout = os.getenv("VS_LAYOUT_TEST") == "1"
if layout and not fixture.startswith("v22-layout-"):
    raise ValueError("Layout runs require a dedicated test database")
assert re.fullmatch(r"[a-zA-Z0-9_-]+", fixture), "Use a named test fixture only"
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
    if fixture.startswith("v22-"):
        # 纯质量验证素材仅使用 Windows 合成参考音频，
        # 不使用真实人声、推测的训练进度或用户音色库。
        today = datetime.now()
        s.d["history"][0]["created"] = today.replace(hour=14, minute=32, second=0).strftime("%Y-%m-%d %H:%M:%S")
        for i in range(2):
            x = audio.piece(Path(v["folder"]), vid, a, samples[0]["source"], ["严肃", "悲伤"][i], f"REC_00{i+5}.wav")
            x.update(text=["远处传来一阵潮声。", "傍晚的海面很安静。"][i], checked=i==0)
            s.d["clips"].append(x)
        for i, label in enumerate(["晚间电台","山间来信","城市漫步","晨间播报","海岸随笔"], 1):
            key = s.command({"action":"voice","name":label,"consent":"已授权"})["id"]
            voice = s.voice(key)
            ref = audio.ingest(Path(voice["folder"]), key, [str(raw)], print, s.cancel)[0]
            ref.update(tone=["严肃","温柔","开心","自然","悲伤"][i-1],text="测试用合成语音参考。",checked=True,sourceName=f"REC_00{i}.wav")
            s.d["clips"].append(ref)
            history_path = folder / f"test-{i}.wav"
            if i != 4:
                sf.write(history_path, a, sr)
            s.d["history"].append({
                "title":["夜间节目片头","松林里的回声","周末散步指南","今日要闻简报","写给海风的信"][i-1],
                "name":label,"id":audio.uid(),"voice":key,"version":0,"engine":"v2Pro","path":str(history_path),"rate":sr,
                "lines":[{"tone":ref["tone"],"text":ref["text"],"speed":1.0,"pause":0.5,"ref":ref["id"]}],
                "marks":[0.0],"duration":len(a)/sr,
                "created":(today-timedelta(days=0 if i<=2 else 1)).replace(hour=12+i,minute=8,second=0).strftime("%Y-%m-%d %H:%M:%S")
            })
            if i == 5:
                voice["consent"] = "已撤销"
        for i, x in enumerate(s.d["clips"][:4],1):
            x["sourceName"] = f"REC_00{i}.wav"
    s.save()
if layout:
    order = ["我的声音", "晚间电台", "山间来信", "城市漫步", "晨间播报", "海岸随笔"]
    s.d["voices"].sort(key=lambda v: order.index(v["name"]))
    for i, voice in enumerate(s.d["voices"]):
        voice["updated"] = f"2026-12-23 12:00:{59-i}"
    s.save()
s.db.close()
count = 8 if layout else (9 if os.getenv("VS_RENDER_VISUAL") == "1" else 7)
suffix = ".layout.json" if layout else ".png"
outputs = [folder / (str(i) + suffix) for i in range(count)]
if layout:
    outputs.extend(folder / f"menu{i}.layout.json" for i in range(2))
for file in outputs + [folder / "flutter.log"]:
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
    p.wait(timeout=45)
finally:
    if p.poll() is None:
        p.terminate()
print("exit", p.returncode)
for path in folder.glob("*.log"):
    print(path.read_text("utf8")[-2200:])
assert p.returncode == 0 and all(file.is_file() for file in outputs)
assert not (folder / "flutter.log").exists()
