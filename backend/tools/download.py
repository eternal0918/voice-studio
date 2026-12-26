"""Fetch pinned upstream assets and verify before activating."""

import hashlib
import json
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parents[1]


def fetch(url, dest, digest=None, size=None, git=False):
    dest = ROOT / dest
    dest.parent.mkdir(exist_ok=True, parents=True)
    if dest.exists() and (size is None or dest.stat().st_size == size):
        if digest is None or check(dest, size, git) == digest:
            return
    part = dest.with_suffix(dest.suffix + ".part")
    if part.exists() and size is not None and part.stat().st_size >= size:
        if part.stat().st_size == size and digest and check(part, size, git) == digest:
            part.replace(dest)
            return
        part.unlink()
    for n in range(6):
        try:
            print("Downloading", dest, flush=True)
            start = part.stat().st_size if part.exists() else 0
            req = urllib.request.Request(
                url,
                headers={
                    "User-Agent": "VoiceStudio/0.1",
                    **({"Range": f"bytes={start}-"} if start else {}),
                },
            )
            with urllib.request.urlopen(req, timeout=50) as src:
                if src.status == 206 and not src.headers.get("Content-Range", "").startswith(
                    f"bytes {start}-"
                ):
                    part.unlink(missing_ok=True)
                    raise ValueError("Unexpected download range")
                with part.open("ab" if src.status == 206 else "wb") as out:
                    while b := src.read(1024 * 1024):
                        out.write(b)
            if size and part.stat().st_size != size:
                raise ValueError(part.stat().st_size)
            if digest and check(part, size, git) != digest:
                part.unlink()
                raise ValueError("Checksum mismatch")
            part.replace(dest)
            print("Ready", dest, flush=True)
            return
        except Exception as exc:
            if isinstance(exc, urllib.error.HTTPError) and exc.code == 416:
                part.unlink(missing_ok=True)
            print(dest.name, exc, flush=True)
            time.sleep(2 + n)
    raise RuntimeError(dest)


def check(path, size, git):
    h = hashlib.sha1(f"blob {size}\0".encode()) if git else hashlib.sha256()
    with path.open("rb") as f:
        while b := f.read(1024**2):
            h.update(b)
    return h.hexdigest()


def weights():
    mf = json.loads((TOOLS / "weights.json").read_text())

    def one(m):
        name = m["rfilename"]
        fetch(
            "https://huggingface.co/lj1995/GPT-SoVITS/resolve/"
            + mf["sha"]
            + "/"
            + name,
            "models/" + name,
            m.get("lfs", {}).get("sha256", m["blobId"]),
            m["size"],
            "lfs" not in m,
        )

    with ThreadPoolExecutor(2) as pool:
        list(pool.map(one, mf["siblings"]))


if __name__ == "__main__":
    weights()
