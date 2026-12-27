"""使用隔离的真实 Windows 构建采集 8 个视图基线及字体对话框。"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = Path(__file__).resolve().parents[1]
SIZE_MODES = [(w, dark) for w in (1440, 1280, 960) for dark in (False, True)]


def capture(width, dark, out, font="HarmonyOS Sans SC", font_size=14, label=None, stage=True):
    key = label or f"{width}-{'dark' if dark else 'light'}"
    fixture = "v22-visual-" + key
    folder = ROOT / "runtimes" / (fixture + ("-dark" if dark else ""))
    dest = out / key
    env = {**os.environ, "VS_RENDER_FIXTURE": fixture, "VS_RENDER_VISUAL": "1",
           "VS_TEST_FONT": font, "VS_TEST_SIZE": str(font_size), "PYTHONIOENCODING": "utf8"}
    for flag in ("VS_MEDIUM_TEST", "VS_COMPACT_TEST", "VS_EMPTY_TEST"):
        env.pop(flag, None)
    if width == 1280: env["VS_MEDIUM_TEST"] = "1"
    if width == 960: env["VS_COMPACT_TEST"] = "1"
    dest.mkdir(parents=True, exist_ok=True)
    cmd = [sys.executable, str(ROOT / "tests/render.py")]
    if stage: cmd.append("--stage")
    if dark: cmd.append("--dark")
    proc = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, timeout=90)
    (dest / "run.log").write_bytes(proc.stdout + proc.stderr)
    if proc.returncode:
        raise RuntimeError(f"{key}: {proc.returncode} {proc.stdout[-1200:]} {proc.stderr[-1200:]}")
    for i in range(9):
        shutil.copy2(folder / f"{i}.png", dest / f"{i}.png")
    print(key, "PASS (9 screenshots)", flush=True)


if __name__ == "__main__":
    output = ROOT / "runtimes/v23-visual/final"
    with ThreadPoolExecutor(max_workers=2) as ex:
        jobs = [ex.submit(capture, w, d, output) for w, d in SIZE_MODES]
        for job in jobs: job.result()
    capture(1440, False, output, font="Noto Sans SC", label="1440-light-design-font")
    capture(960, True, output, font_size=18, label="960-dark-18px")
