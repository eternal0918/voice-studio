"""可续传的固定版本 Qwen 资源，大文件显式采用 HTTP 范围请求。

即使使用完全相同的 ModelScope 镜像，也按 HF 官方摘要校验模型；
CUDA wheel 来自官方 PyTorch 并按公布的 SHA-256 校验。
"""
import argparse
import hashlib
import json
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RUNTIME = ROOT / "runtimes" / "qwen-tts"
MODELS = ROOT / "models" / "qwen3-tts"
REVISION = "5d83992436eae1d760afd27aff78a71d676296fc"
HF_ID = "Qwen/Qwen3-TTS-12Hz-0.6B-Base"
CHUNK = 32 * 1024 * 1024

WHEELS = {
    "torch-2.8.0+cu128-cp312-cp312-win_amd64.whl": (
        3461384651, "0ad925202387f4e7314302a1b4f8860fa824357f9b1466d7992bf276370ebcff"
    ),
    "torchaudio-2.8.0+cu128-cp312-cp312-win_amd64.whl": (
        4673203, "cce3a60cd9a97f7360c8f95504ac349311fb7d6b9b826135936764f4de5f782d"
    ),
}

def digest(path, size, git=False):
    h = hashlib.sha1(f"blob {size}\0".encode()) if git else hashlib.sha256()
    with path.open("rb") as f:
        while data := f.read(1024 * 1024):
            h.update(data)
    return h.hexdigest()


def checked(path, size, checksum, git=False):
    return path.is_file() and path.stat().st_size == size and digest(path, size, git) == checksum


def get(url, start=None, end=None):
    headers = {"User-Agent": "VoiceStudio-Qwen/1.0"}
    if start is not None:
        headers["Range"] = f"bytes={start}-{end}"
    return urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=45)


def ranged(url, target, size, checksum, workers):
    if checked(target, size, checksum):
        print("Verified", target.name, flush=True)
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    chunks = target.parent / (target.name + ".chunks")
    chunks.mkdir(exist_ok=True)
    count = (size + CHUNK - 1) // CHUNK

    def one(i):
        start, end = i * CHUNK, min((i + 1) * CHUNK, size) - 1
        length = end - start + 1
        path = chunks / f"{i:05}.part"
        for attempt in range(8):
            try:
                actual = path.stat().st_size if path.exists() else 0
                if actual == length:
                    return path
                if actual > length:
                    path.unlink()
                    actual = 0
                with get(url, start + actual, end) as src:
                    expected_range = f"bytes {start + actual}-{end}/{size}"
                    if src.status != 206 or src.headers.get("Content-Range") != expected_range:
                        raise RuntimeError(f"unexpected range {src.status} {src.headers.get('Content-Range')}")
                    with path.open("ab") as out:
                        while data := src.read(1024 * 1024):
                            out.write(data)
                if path.stat().st_size != length:
                    raise ValueError("truncated chunk")
                print(f"{target.name} chunk {i + 1}/{count} complete", flush=True)
                return path
            except Exception as exc:
                print(f"{target.name} chunk {i + 1} retry {attempt+1}: {exc}", flush=True)
                time.sleep(2 + attempt)
        raise RuntimeError(f"download failed: {target.name} chunk {i}")

    with ThreadPoolExecutor(max_workers=workers) as pool:
        parts = list(pool.map(one, range(count)))
    staging = target.with_suffix(target.suffix + ".verified-part")
    with staging.open("wb") as output:
        for part in parts:
            with part.open("rb") as inp:
                while data := inp.read(1024 * 1024):
                    output.write(data)
    if not checked(staging, size, checksum):
        raise RuntimeError(f"size/checksum mismatch: {target.name}; retained parts for diagnosis")
    staging.replace(target)
    for part in parts:
        part.unlink()
    chunks.rmdir()
    print("Verified", target, flush=True)


def model_download(workers):
    MODELS.mkdir(parents=True, exist_ok=True)
    RUNTIME.mkdir(parents=True, exist_ok=True)
    manifest_path = RUNTIME / "model-manifest.json"
    if manifest_path.is_file():
        meta = json.loads(manifest_path.read_text(encoding="utf-8"))
    else:
        api = f"https://huggingface.co/api/models/{HF_ID}/revision/{REVISION}?blobs=true"
        with get(api) as src:
            meta = json.load(src)
        manifest_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    if meta["sha"] != REVISION:
        raise ValueError("Unexpected upstream revision")
    for entry in meta["siblings"]:
        name, size = entry["rfilename"], entry["size"]
        path = MODELS / name
        lfs = entry.get("lfs")
        checksum = lfs["sha256"] if lfs else entry["blobId"]
        if checked(path, size, checksum, git=not lfs):
            continue
        if lfs:
            # 官方 Qwen ModelScope 镜像具有完全相同的 LFS 摘要。
            # 范围请求可避免数 GB 的 CDN 响应长时间停滞。
            mirror = f"https://www.modelscope.cn/models/{HF_ID}/resolve/master/{name}"
            ranged(mirror, path, size, checksum, workers)
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            url = f"https://huggingface.co/{HF_ID}/resolve/{REVISION}/{name}"
            with get(url) as src:
                data = src.read()
            temp = path.with_suffix(path.suffix + ".verified-part")
            temp.write_bytes(data)
            if not checked(temp, size, checksum, git=True):
                raise RuntimeError(f"metadata checksum mismatch: {name}")
            temp.replace(path)
    (MODELS / ".voice-studio-ready.json").write_text(json.dumps({
        "upstream": HF_ID, "revision": REVISION,
        "files_verified": len(meta["siblings"]),
        "weights_sha256": {
            x["rfilename"]: x["lfs"]["sha256"] for x in meta["siblings"] if "lfs" in x
        },
    }, indent=2), encoding="utf-8")
    print("MODEL_READY", flush=True)


def wheel_download(workers):
    output = RUNTIME / "wheels"
    for name, (size, sha256) in WHEELS.items():
        url = "https://download.pytorch.org/whl/cu128/" + name.replace("+", "%2B")
        ranged(url, output / name, size, sha256, workers)
    print("WHEELS_READY", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("target", choices=["model", "wheels"])
    parser.add_argument("--workers", type=int, default=4, choices=range(1, 9))
    args = parser.parse_args()
    (model_download if args.target == "model" else wheel_download)(args.workers)

