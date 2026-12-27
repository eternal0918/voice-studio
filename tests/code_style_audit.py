"""检查自研代码的中文说明及独立 Flutter 组件边界，不修改任何文件。"""
import ast
import io
import json
from pathlib import Path
import re
import tokenize

ROOT = Path(__file__).resolve().parents[1]
SUFFIXES = {".py", ".dart", ".ps1", ".cs", ".bat", ".sh"}
SKIP_PARTS = {"__pycache__", "build", ".dart_tool", "vendor", ".venv", "node_modules"}
CHINESE = re.compile(r"[\u3400-\u9fff]")
ENGLISH = re.compile(r"[A-Za-z]{2,}(?:\s+[A-Za-z]{2,}){2,}")
DIRECTIVE = re.compile(
    r"^\s*(#!|#\s*(coding|type|noqa|pragma)|//\s*(ignore|dart format|"
    r"ignore_for_file|noinspection)|(?:#|//|\*)\s*(copyright|license|SPDX))",
    re.IGNORECASE,
)


def source_files():
    """仅遍历自研工程，排除运行环境、模型、构建产物和依赖。"""
    paths = set()
    for name in ("backend", "frontend/lib", "frontend/test", "tests", ".githooks"):
        directory = ROOT / name
        for p in directory.rglob("*"):
            if p.is_file() and (p.suffix.lower() in SUFFIXES or name == ".githooks"):
                if not (set(p.relative_to(ROOT).parts) & SKIP_PARTS):
                    paths.add(p)
    for directory in (ROOT, ROOT / "frontend"):
        for p in directory.iterdir():
            if p.is_file() and p.suffix.lower() in SUFFIXES:
                paths.add(p)
    return sorted(paths)


def comments(path):
    raw = path.read_bytes()
    text = raw.decode("utf-8-sig")
    if path.suffix == ".py":
        for tok in tokenize.tokenize(io.BytesIO(raw).readline):
            if tok.type == tokenize.COMMENT:
                yield tok.start[0], tok.string
        for node in ast.walk(ast.parse(text)):
            if isinstance(node, (ast.Module, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                doc = ast.get_docstring(node, clean=False)
                if doc:
                    yield getattr(node, "lineno", 1), doc
        return
    for i, line in enumerate(text.splitlines(), 1):
        if re.match(r"^\s*(//+|#|/\*|\*)\s*", line):
            yield i, line
        else:
            tail = re.search(r"\s(//|#)\s+([A-Za-z][A-Za-z\s,;:.-]{12,})$", line)
            if tail:
                yield i, tail.group(0)


def main():
    files = source_files()
    candidates = []
    for path in files:
        for line, value in comments(path):
            if ENGLISH.search(value) and not CHINESE.search(value) and not DIRECTIVE.search(value):
                candidates.append({"file": str(path.relative_to(ROOT)), "line": line, "comment": value})
    components = ROOT / "frontend/lib/ui/components"
    independent = sorted(components.glob("*.dart"))
    widgets = []
    for p in independent:
        code = p.read_text(encoding="utf-8-sig")
        assert not re.search(r"^\s*part\s+of\b", code, re.MULTILINE), p
        assert "app/studio.dart" not in code, p
        widgets.extend(re.findall(r"^class (Studio\w+) extends (?:StatefulWidget|StatelessWidget)", code, re.MULTILINE))
    assert len(widgets) >= 11
    print(json.dumps({"files": len(files), "englishCommentCandidates": candidates,
                      "independentComponentFiles": len(independent),
                      "publicWidgets": widgets}, ensure_ascii=False, indent=2))
    return int(bool(candidates))


if __name__ == "__main__":
    raise SystemExit(main())