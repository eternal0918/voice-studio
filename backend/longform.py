"""为单个已加载的 TTS 模型提供有界文本切分和流式 PCM 写入。"""

from pathlib import Path
import unicodedata

import numpy as np
import soundfile as sf

MAX_CHUNK_CHARS = 64
NATURAL_GAP = 0.12
_SENTENCE = "。！？!?；;…"
_CLAUSE = "，、：,:．."
_CLOSERS = "”’」』】）》〉〕〗〙〛\"'"
_NUM_SEPARATORS = ".,，．：:"


def _numeric_separator(text, i):
    return (
        text[i] in _NUM_SEPARATORS
        and 0 < i < len(text) - 1
        and text[i - 1].isdigit()
        and text[i + 1].isdigit()
    )


def _han(c):
    code = ord(c)
    return (
        0x3400 <= code <= 0x9FFF
        or 0xF900 <= code <= 0xFAFF
        or 0x20000 <= code <= 0x2FA1F
        or 0x30000 <= code <= 0x323AF
    ) and c.isalpha()


def _latin(c):
    return (
        "A" <= c <= "Z"
        or "a" <= c <= "z"
        or (c.isalpha() and "LATIN" in unicodedata.name(c, ""))
    )


def language_for(text, fallback="all_zh"):
    """使用实际本地 v2 语言模式：zh 表示中英混合。"""
    chinese = english = False
    for c in text:
        chinese = chinese or _han(c)
        english = english or _latin(c)
        if chinese and english:
            return "zh"
    return "en" if english else "all_zh" if chinese else fallback


def synthesis_text_valid(text):
    """要求包含可发音的中文、英文或数字；继续拒绝不安全的分隔符和控制字符。

    此验证仅针对文稿，不用于中文 ASR 或训练素材。
    此处不规范化或修改原始文本。
    """
    if not isinstance(text, str):
        return False
    spoken = False
    for c in text:
        category = unicodedata.category(c)
        if c == "|" or category.startswith("C"):
            return False
        if c.isalpha():
            if not (_han(c) or _latin(c)):
                return False
            spoken = True
        elif c.isdecimal():
            spoken = True
    return spoken


def _token_char(text, i):
    """词元包含英文单词、复合词、缩写和格式化数字。"""
    c = text[i]
    if _latin(c) or c.isdecimal() or unicodedata.category(c).startswith("M"):
        return True
    if 0 < i < len(text) - 1:
        if c in "'’‐‑-." and _latin(text[i - 1]) and _latin(text[i + 1]):
            return True
        if _numeric_separator(text, i):
            return True
    return False


def _internal_punctuation(text, i):
    return _numeric_separator(text, i) or (
        text[i] == "."
        and 0 < i < len(text) - 1
        and _latin(text[i - 1])
        and _latin(text[i + 1])
    )


def _natural_boundary(text, end):
    i = end - 1
    while i >= 0 and text[i] in _CLOSERS:
        i -= 1
    return (
        i >= 0
        and text[i] in _SENTENCE + _CLAUSE
        and not _internal_punctuation(text, i)
    )


def _continuation(text, i):
    """不要将组合标记、变体选择符或连接的表情图形与基础字符切分。"""
    return (
        unicodedata.category(text[i]).startswith("M")
        or text[i] == "\u200d"
        or text[i - 1] == "\u200d"
        or "\U0001f3fb" <= text[i] <= "\U0001f3ff"
    )


def _spoken(text):
    # 纯标点片段不能作为独立模型输入。
    return any(unicodedata.category(c)[0] in "LN" for c in text)


def text_chunks(text, limit=MAX_CHUNK_CHARS):
    """生成精确且非空的 Unicode 片段，对文本和段落数量不设置对外限制。"""
    if limit < 1:
        raise ValueError("切分长度必须为正数")
    start = 0
    while start < len(text):
        bound = min(start + limit, len(text))
        end = bound
        if bound < len(text):
            # 优先在句末切分，其次选择预算后半段的分句边界。
            # 无标点长文仍需按字符硬切分。
            lower = start + max(1, limit // 2)
            for punctuation in (_SENTENCE, _CLAUSE):
                for i in range(bound - 1, lower - 2, -1):
                    if text[i] in punctuation and not _internal_punctuation(text, i):
                        stop = i + 1
                        while stop < bound and text[stop] in _CLOSERS:
                            stop += 1
                        if _spoken(text[start:stop]):
                            end = stop
                            break
                if end != bound or _natural_boundary(text, end):
                    break

            # 尽量保留完整英文单词、缩写、复合词与格式化数字：
            # 将跨越边界的词元整体移到下一片段。
            # 单个词元超过整个硬上限时必须切分。
            if end < len(text) and _token_char(text, end - 1) and _token_char(text, end):
                n = end
                while n > start and _token_char(text, n - 1):
                    n -= 1
                if n > start:
                    end = n

            # 硬上限允许时，保持组合字符序列完整。
            original = end
            while end > start and _continuation(text, end):
                end -= 1
            if end == start:
                end = original
        yield text[start:end]
        start = end


def render_lines(lines, path, synth, log=lambda _: None, cancel=None):
    """将每个有界模型输出直接写入 PCM；标记为原 UI 段落起点。

    synth(line, chunk) 生成 (sample_rate, PCM samples)，且须与 line 使用
    相同音色配置和语速。调用方负责模型加载及 GPU 生命周期。
    """
    output = None
    rate = None
    marks = []

    def check_cancel():
        if cancel is not None and cancel.is_set():
            raise InterruptedError("已停止")

    try:
        for i, line in enumerate(lines):
            check_cancel()
            text = line["text"]
            # 统计有效片段以准确报告进度，无需缓存音频
            # 或另存整篇文本的片段列表。
            total = sum(_spoken(chunk) for chunk in text_chunks(text))
            if not total:
                raise ValueError("文稿没有可合成的中英文或数字内容")
            ordinal = offset = 0
            marked = False
            for chunk in text_chunks(text):
                offset += len(chunk)
                check_cancel()
                if not _spoken(chunk):
                    # 保留原始历史记录和分段中的每个字符；
                    # 连续独立标点不生成单独的语音 PCM。
                    continue
                ordinal += 1
                log(f"合成原段 {i + 1} / {len(lines)} · 切块 {ordinal} / {total}")
                produced = False
                for sr, samples in synth(line, chunk):
                    check_cancel()
                    samples = np.asarray(samples).reshape(-1)
                    if not samples.size or not np.any(samples):
                        raise ValueError("生成了空音频，请检查参考片段")
                    if rate is None:
                        rate = int(sr)
                        if rate <= 0:
                            raise ValueError("采样率无效")
                        output = sf.SoundFile(
                            path, "w", samplerate=rate, channels=1, subtype="PCM_16"
                        )
                    if sr != rate:
                        raise ValueError("采样率不一致，请检查引擎")
                    if not marked:
                        marks.append(output.tell() / rate)
                        marked = True
                    output.write(samples)
                    produced = True
                if not produced:
                    raise ValueError("合成失败，请检查文本")
                check_cancel()
                # 自然标点切分可加入短暂的片段间呼吸停顿。
                # 逻辑段落末尾不得再加入该停顿。
                if ordinal < total and _natural_boundary(text, offset):
                    output.write(np.zeros(int(rate * NATURAL_GAP), dtype="int16"))
            if i + 1 < len(lines):
                output.write(np.zeros(int(rate * line["pause"]), dtype="int16"))
        check_cancel()
        if output is None:
            raise ValueError("合成失败，请检查文本")
        output.close()
        output = None
        return {"marks": marks, "rate": rate}
    except BaseException:
        if output is not None:
            output.close()
        Path(path).unlink(missing_ok=True)
        raise
