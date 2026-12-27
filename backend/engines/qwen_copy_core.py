"""物理复制指定的已安装官方依赖包。
使用已验证的旧版 Python 运行，绝不修改其环境。
"""
import importlib.metadata as metadata
import shutil
import sys
from pathlib import Path

packages = (
    "numpy", "scipy", "librosa", "soundfile", "onnxruntime", "einops",
    "safetensors", "numba", "llvmlite", "scikit-learn", "joblib",
    "threadpoolctl", "pooch", "audioread", "decorator", "lazy_loader",
    "msgpack", "soxr", "cffi", "pycparser", "flatbuffers", "protobuf",
    "coloredlogs", "humanfriendly", "packaging", "psutil", "pyyaml",
    "regex", "requests", "certifi", "urllib3", "charset-normalizer",
    "idna", "tqdm", "colorama", "filelock", "typing_extensions",
    "sympy", "mpmath", "networkx", "jinja2", "markupsafe", "fsspec",
)

if __name__ == "__main__":
    source = Path(sys.prefix).resolve() / "Lib" / "site-packages"
    target = Path(sys.argv[1]).resolve()
    if source == target:
        raise RuntimeError("target must be an isolated environment")
    for name in packages:
        try:
            dist = metadata.distribution(name)
        except metadata.PackageNotFoundError:
            continue
        for file in dist.files or []:
            origin = (source / str(file)).resolve()
            if source not in origin.parents or not origin.is_file():
                continue
            dest = target / origin.relative_to(source)
            if dest.exists():
                continue
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(origin, dest)
        print(f"Copied {name}=={dist.version}", flush=True)
