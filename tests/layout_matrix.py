"""采集 Windows 上实际 Flutter 布局数据，不进行栅格截图。"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
RUN = ROOT / "runtimes"
MODES = [(w, t) for w in (1440, 1280, 960) for t in ("light", "dark")]


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def build_id(stage):
    folder = ROOT / ("desktop.staging" if stage else "desktop")
    return {p.name: digest(p) for p in [folder / "app.so", folder / "VoiceStudio.exe",
            folder / "flutter_windows.dll", *sorted((folder / "flutter_assets/assets/fonts").glob("*.ttf"))]}


def collect(spec, stage, out):
    width, theme = spec
    key = f"{width}-{theme}"
    folder = out / key
    folder.mkdir(parents=True, exist_ok=True)
    fixture = f"v22-layout-{key}"
    env = {**os.environ, "VS_RENDER_FIXTURE": fixture, "VS_LAYOUT_TEST": "1",
           "VS_TEST_FONT": "HarmonyOS Sans SC", "VS_TEST_SIZE": "14", "PYTHONIOENCODING": "utf8"}
    for flag in ("VS_MEDIUM_TEST", "VS_COMPACT_TEST", "VS_EMPTY_TEST", "VS_RENDER_VISUAL"):
        env.pop(flag, None)
    if width != 1440:
        env["VS_MEDIUM_TEST" if width == 1280 else "VS_COMPACT_TEST"] = "1"
    cmd = [sys.executable, "-B", str(ROOT / "tests/render.py")]
    if stage:
        cmd.append("--stage")
    if theme == "dark":
        cmd.append("--dark")
        fixture += "-dark"
    with (folder / "run.log").open("wb") as stream:
        proc = subprocess.run(cmd, env=env, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT, timeout=100)
    if proc.returncode:
        raise RuntimeError(f"Check {folder / 'run.log'}")
    for i in range(8):
        data = (RUN / fixture / f"{i}.layout.json").read_bytes()
        if json.loads(data)["page"] != i:
            raise ValueError(f"{key} page mismatch")
        (folder / f"{i}.json").write_bytes(data)
    for i in range(2):
        data = (RUN / fixture / f"menu{i}.layout.json").read_bytes()
        (folder / f"menu{i}.json").write_bytes(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--deployed", action="store_true", help="use desktop instead of desktop.staging")
    parser.add_argument("--out", type=Path, default=RUN / "layout-qa")
    args = parser.parse_args()
    out = args.out.resolve()
    stage = not args.deployed
    out.mkdir(parents=True, exist_ok=True)
    build = build_id(stage)
    (out / "manifest.json").write_text('{"complete":false}', encoding="utf8")
    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(lambda spec: collect(spec, stage, out), MODES))
    if build_id(stage) != build:
        raise RuntimeError("Build changed while collecting")
    (out / "manifest.json").write_text(json.dumps({"complete": True, "stage":stage, "build":build,
        "fixture":digest(ROOT / "tests/render.py")}, indent=2), encoding="utf8")
    from layout_check import verify
    return verify(out)


if __name__ == "__main__":
    sys.exit(main())
