"""Prepare the pinned upstream tree without changing global SDKs or user's models."""

import shutil
import zipfile

import imageio_ffmpeg

from download import ROOT, TOOLS, fetch, json, weights

R = ROOT / "runtimes"
G = R / "GPT-SoVITS-main"
M = ROOT / "models"
REV = "6d51ffceafbf240145619af4c92408a6e54b7924"


def prepare():
    weights()
    mf = json.loads((TOOLS / "asr.json").read_text())
    for m in mf["siblings"]:
        name = m["rfilename"]
        fetch(
            "https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14/resolve/"
            + mf["sha"]
            + "/"
            + name,
            "models/asr/" + name,
            m.get("lfs", {}).get("sha256", m["blobId"]),
            m["size"],
            "lfs" not in m,
        )
    fetch(
        f"https://codeload.github.com/RVC-Boss/GPT-SoVITS/zip/{REV}",
        "runtimes/gsv.zip",
        "f6938aa7b6db84eefd27b52287aaf2103730fb244ac1afddd940623c6227af6d",
    )
    with zipfile.ZipFile(R / "gsv.zip") as archive:
        if archive.comment.decode() != REV:
            raise RuntimeError("Upstream revision mismatch")
        if not G.exists():
            archive.extractall(R)
            (R / f"GPT-SoVITS-{REV}").rename(G)
    s = G / "GPT_SoVITS"
    if not (s / "text/G2PWModel/g2pW.onnx").is_file():
        fetch(
            "https://www.modelscope.cn/models/kamiorinn/g2pw/resolve/master/G2PWModel_1.1.zip",
            "runtimes/g2pw.zip",
            "b116f6930a7ee55eef6576a8d8e14bf40c1106583439e8ae924b901512379c64",
        )
        with zipfile.ZipFile(R / "g2pw.zip") as archive:
            archive.extractall(s / "text")
        (s / "text/G2PWModel_1.1").rename(s / "text/G2PWModel")
    shutil.copyfile(imageio_ffmpeg.get_ffmpeg_exe(), G / "ffmpeg.exe")
    # Windows wheels for jieba_fast are unavailable. Use the API-compatible Python package.
    for f in (s / "text").rglob("*.py"):
        src = f.read_text("utf8")
        if "jieba_fast" in src:
            f.write_text(src.replace("jieba_fast", "jieba"), "utf8")
    # Single GPU and zero subprocess loaders on this host; no distributed rendezvous.
    for f in [s / "s2_train.py", s / "AR/data/data_module.py", s / "s1_train.py"]:
        src = f.read_text("utf8")
        for a, b in [
            ("num_workers=4,", "num_workers=0,"),
            ("num_workers=max(self.num_workers, 12),", "num_workers=0,"),
            ("persistent_workers=True", "persistent_workers=False"),
            ("prefetch_factor=16", "prefetch_factor=None"),
            ("prefetch_factor=2", "prefetch_factor=None"),
            (
                'strategy=DDPStrategy(process_group_backend="nccl" if platform.system() != "Windows" else "gloo")\n        if torch.cuda.is_available()\n        else "auto",',
                'strategy="auto",',
            ),
        ]:
            src = src.replace(a, b)
        f.write_text(src, "utf8")
    # CLI mode uses warnings instead of the web UI. Single-GPU sampler has no process group.
    for f, a, b in [
        (G / "tools/my_utils.py", "import gradio as gr", "import warnings as gr"),
        (G / "tools/my_utils.py", "gr.Warning(", "gr.warn("),
        (
            s / "AR/data/data_module.py",
            "DistributedBucketSampler(self._train_dataset, batch_size=batch_size)",
            "DistributedBucketSampler(self._train_dataset, batch_size=batch_size, rank=0, num_replicas=1)",
        ),
    ]:
        f.write_text(f.read_text("utf8").replace(a, b), "utf8")
    # Yield regularly during full GPU training batches to keep the desktop responsive.
    for f, a, b in [
        (
            s / "s2_train.py",
            "        optim_g.zero_grad()",
            '        __import__("time").sleep(0.10)  # VoiceStudio pacing\n        optim_g.zero_grad()',
        ),
        (
            s / "AR/models/t2s_lightning_module.py",
            "    def training_step(self, batch: Dict, batch_idx: int):",
            '    def training_step(self, batch: Dict, batch_idx: int):\n        __import__("time").sleep(0.025)  # VoiceStudio pacing',
        ),
    ]:
        text = f.read_text("utf8")
        if "VoiceStudio pacing" not in text:
            f.write_text(text.replace(a, b), "utf8")
    # Upstream uses this one relative path internally.
    dest = s / "pretrained_models/sv"
    dest.mkdir(exist_ok=True)
    for p in (M / "sv").glob("*.ckpt"):
        shutil.copyfile(p, dest / p.name)


if __name__ == "__main__":
    prepare()
