"""V2.5 原生设计资料、资源与公共令牌的独立校验。"""
from pathlib import Path
import hashlib
import json
import re
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "runtimes/figma-baseline-v25"
PREVIEW = ROOT.parent / "VoiceStudio-设计预览"
ASSETS = ROOT / "frontend/assets"


def main():
    manifest = json.loads((BASE / "manifest.json").read_bytes())
    assert manifest["version"] == "V2.5-detail-refined-clean"
    assert len(manifest["boards"]) == 48 and len(manifest["menus"]) == 12
    assert len(manifest["components"]) == 38 and len(manifest["assets"]) == 86
    assert not manifest["cssErrors"]
    for entry in manifest["boards"] + manifest["menus"] + manifest["components"]:
        node = json.loads((BASE / (entry["key"]+".json")).read_bytes())
        assert node["id"] == entry["id"]
    # 各原始素材的字节、图像摘要及图标文件的来源必须可追溯。
    hashes = set()
    svg_count = 0
    for entry in manifest["assets"]:
        path = BASE / entry["path"]
        raw = path.read_bytes()
        assert len(raw) == entry["bytes"] and raw
        if "hash" in entry:
            assert hashlib.sha1(raw).hexdigest() == entry["hash"]
            hashes.add(entry["hash"])
        else:
            node = ET.fromstring(raw)
            assert node.tag.endswith("svg") and "viewBox" in node.attrib
            assert float(node.attrib["width"]) > 0 and float(node.attrib["height"]) > 0
            svg_count += 1
    assert svg_count == 80
    cover_hashes = {hashlib.sha1(f.read_bytes()).hexdigest()
                    for f in (ASSETS / "covers").glob("voice_*.jpg")}
    assert hashes == cover_hashes
    with zipfile.ZipFile(PREVIEW / "VoiceStudio-Figma-icons.zip") as original:
        with zipfile.ZipFile(PREVIEW / "VoiceStudio-Figma-instance-icons.zip") as overrides:
            icons = list((ASSETS / "icons/figma").glob("*.png"))
            assert len(icons) == 80
            for f in icons:
                source = overrides if f.name in overrides.namelist() else original
                assert f.read_bytes() == source.read(f.name)
    # 颜色令牌与 Figma 变量独立比对，避免实现侧自行改变设计预期。
    variables = json.loads((BASE / "variables.json").read_bytes())
    actual = {v["name"]: next(iter(v["valuesByMode"].values()))
              for v in variables["variables"] if v["name"].startswith(("dark/", "light/"))}
    dart = (ROOT / "frontend/lib/ui/components/studio_tokens.dart").read_text(encoding="utf8")
    getters = re.findall(r"Color get (\w+)\s*=>\s*dark\s*\?\s*const Color\(0x([0-9a-f]+)\)\s*:\s*const Color\(0x([0-9a-f]+)\)", dart)
    for name,dark,light in getters:
        for theme,code in (("dark",dark),("light",light)):
            value = actual[theme+"/"+name]
            expected = bytes(round(value[k]*255) for k in ("a","r","g","b")).hex()
            assert code == expected, (theme,name,code,expected)
    assert len(getters) >= 14
    print(json.dumps({"画板":48,"菜单":12,"组件集":38,"原始SVG":svg_count,
                      "原始照片":len(hashes),"本地图标":len(icons),"公共状态色":len(getters)*2,
                      "失败":0},ensure_ascii=False))


if __name__ == "__main__":
    main()