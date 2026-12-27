"""一次性安装官方且校验值固定的英文 G2P 数据。

合成保持离线；不要从推理工作进程调用本脚本。
"""
from hashlib import sha256
from pathlib import Path
from urllib.request import urlopen
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "runtimes" / "nltk_data"
BASE = "https://raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/"
# 官方 NLTK 数据索引 SHA-256 值。
PACKAGES = (
    ("taggers", "averaged_perceptron_tagger", "e1f13cf2532daadfd6f3bc481a49859f0b8ea6432ccdcd83e6a49a5f19008de9"),
    ("taggers", "averaged_perceptron_tagger_eng", "6025f530624335c67d6547d44757b357b4e79bae030a0383e9887a92c1718f0b"),
    ("corpora", "cmudict", "d07cca47fd72ad32ea9d8ad1219f85301eeaf4568f8b6b73747506a71fb5afd6"),
)


def install():
    for category, name, digest in PACKAGES:
        directory = DEST / category
        directory.mkdir(parents=True, exist_ok=True)
        archive = directory / (name + ".zip")
        if not archive.is_file() or sha256(archive.read_bytes()).hexdigest() != digest:
            with urlopen(BASE + category + "/" + archive.name, timeout=30) as response:
                data = response.read()
            if sha256(data).hexdigest() != digest:
                raise ValueError("NLTK data checksum mismatch: " + name)
            part = archive.with_suffix(".part")
            part.write_bytes(data)
            part.replace(archive)
        # g2p_en 导入时的探测需要压缩包路径，
        # 新版 NLTK 则需要解压后的英文标注器 JSON 目录。
        target = directory.resolve()
        with ZipFile(archive) as z:
            if z.testzip() is not None:
                raise ValueError("Invalid NLTK data archive: " + name)
            for member in z.infolist():
                if not (target / member.filename).resolve().is_relative_to(target):
                    raise ValueError("Unsafe NLTK resource path")
            z.extractall(target)
        print(name + ": SHA256 verified, offline resource installed", flush=True)


if __name__ == "__main__":
    install()
