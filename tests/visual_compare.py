"""通过原生 Figma 导出的 PNG 及几何数据进行用户界面视觉回归。

业务波形、名称、状态、原生标题栏按钮及自定义字体缩放可能存在差异；
整图差异用于辅助审查，不代表已通过逐像素一致性验收。
"""
import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

SIZES = ("1440-light", "1440-dark", "1280-light", "1280-dark",
         "960-light", "960-dark")
PAGES = ("editor", "voices", "dataset", "training", "history",
         "settings", "engine", "storage")


def compare(design, actual, output, before=None):
    output.mkdir(parents=True, exist_ok=True)
    results = []
    for size in SIZES:
        for i, page in enumerate(PAGES):
            target = design / size / f"{i}.png"
            screenshot = actual / size / f"{i}.png"
            with Image.open(target) as t, Image.open(screenshot) as a:
                t, a = t.convert("RGB"), a.convert("RGB")
                assert a.size == t.size, (size, page, a.size, t.size)
                w, h = t.size
                tree = json.loads(target.with_suffix(".json").read_text(encoding="utf8"))
                sidebar, main = tree["children"][:2]
                top, toolbar = [n for n in main["children"] if n["name"] == "分隔线"][:2]
                x = round(sidebar["w"]) - 1
                # 仅核对固定界面框架，不比较动态文本或示例音频。
                anchors = {
                    "sidebar_edge": (x, round(h * 0.50)),
                    "top_divider": (w - 4, round(top["y"])),
                    "toolbar_divider": (w - 4, round(toolbar["y"])),
                    "shell_background": (w - 6, max(0, round(toolbar["y"]) + 5)),
                }
                delta = np.abs(np.asarray(t, dtype=np.int16) - np.asarray(a, dtype=np.int16))
                mismatches = {k: {"figma": t.getpixel(pt), "app": a.getpixel(pt)}
                              for k, pt in anchors.items() if t.getpixel(pt) != a.getpixel(pt)}
                result = {"size": size, "page": page, "mean_rgb_error": round(float(delta.mean()), 3),
                          "chrome_color_mismatches": mismatches}
                old = (before / size / f"{i}.png") if before else None
                if old and i < 6 and old.is_file():
                    with Image.open(old) as original:
                        if original.size == t.size:
                            result["before_mean_rgb_error"] = round(float(np.abs(np.asarray(t, dtype=np.int16) - np.asarray(original.convert("RGB"), dtype=np.int16)).mean()), 3)
                canvas = Image.new("RGB", (w * 2 + 12, h + 32), "#252629")
                draw = ImageDraw.Draw(canvas)
                draw.text((12, 9), f"Figma {size} / {page}", fill="white")
                draw.text((w + 24, 9), "Actual Windows / Flutter", fill="white")
                canvas.paste(t, (0, 32))
                canvas.paste(a, (w + 12, 32))
                canvas.save(output / f"{size}-{i}-{page}.png", optimize=True)
                results.append(result)
    (output / "metrics.json").write_text(json.dumps(results, indent=2), encoding="utf8")
    print(f"{len(results)} matched-size design/app pairs; {sum(not x['chrome_color_mismatches'] for x in results)} exact sampled chrome-color matches")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("design", type=Path)
    p.add_argument("actual", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("--before", type=Path)
    args = p.parse_args()
    compare(args.design, args.actual, args.output, args.before)
