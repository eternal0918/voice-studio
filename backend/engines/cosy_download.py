"""精确获取固定版本上游 Fun-CosyVoice3-0.5B-2512 基础模型资源。"""
import argparse
import json
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend" / "tools"))
from download import fetch

REPO = "FunAudioLLM/Fun-CosyVoice3-0.5B-2512"
REV = "29e01c4e8d000f4bcd70751be16fa94bf3d85a18"
FILES = {
    "cosyvoice3.yaml", "llm.pt", "flow.pt", "hift.pt",
    "campplus.onnx", "speech_tokenizer_v3.onnx",
    "CosyVoice-BlankEN/config.json", "CosyVoice-BlankEN/generation_config.json",
    "CosyVoice-BlankEN/merges.txt", "CosyVoice-BlankEN/model.safetensors",
    "CosyVoice-BlankEN/tokenizer_config.json", "CosyVoice-BlankEN/vocab.json",
    "README.md", "configuration.json",
}
TRAIN_FILES = {"speech_tokenizer_v3.batch.onnx"}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--training-resources", action="store_true")
    args = parser.parse_args()
    names = FILES | (TRAIN_FILES if args.training_resources else set())
    req = urllib.request.Request(f"https://huggingface.co/api/models/{REPO}/revision/{REV}?blobs=true",
                                 headers={"User-Agent": "VoiceStudio-CosyVoice-Setup/1"})
    with urllib.request.urlopen(req, timeout=60) as response:
        model = json.load(response)
    assert model["sha"] == REV, "Unexpected model revision"
    assert model.get("cardData", {}).get("license") == "apache-2.0", "Unexpected model license"
    by_name = {f["rfilename"]: f for f in model["siblings"]}
    if names - by_name.keys():
        raise RuntimeError(f"Missing upstream artifacts: {names-by_name.keys()}")
    def download(name):
        meta = by_name[name]
        lfs = meta.get("lfs")
        digest = lfs["sha256"] if lfs else meta["blobId"]
        # 官方 FunAudioLLM ModelScope 镜像通常具有更好的本地吞吐量。
        # 仍按固定版本的 HF 元数据逐字节验证。
        url = (f"https://www.modelscope.cn/api/v1/models/{REPO}/repo?Revision=master&FilePath={name}"
               if lfs else f"https://huggingface.co/{REPO}/resolve/{REV}/{name}")
        fetch(url,
              "models/cosyvoice3/" + name, digest, meta["size"], not lfs)
    print("Official Base model:", REPO, REV, flush=True)
    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(download, sorted(names)))
    print("Verified pinned CosyVoice3 base assets.", flush=True)

if __name__ == "__main__":
    main()
