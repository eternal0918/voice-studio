import hashlib
import shutil
import subprocess
import time
import uuid
from pathlib import Path

import numpy as np
import soundfile as sf
from worker import G

SR = 32000


def uid():
    return uuid.uuid4().hex


def quality(x):
    if np.mean(abs(x) > 0.999) > 0.002:
        return "削波"
    if np.max(abs(x)) < 0.015:
        return "音量过低"
    if np.mean(abs(x) < 0.0004) > 0.85:
        return "静音过长"
    return "通过"


def peaks(x, n=84):
    step = max(1, len(x) // n)
    arr = x[: step * n].reshape(-1, step)
    a = np.abs(arr).max(axis=1)
    return (a / max(float(a.max()), 0.01)).round(3).tolist()


def wavefile(file):
    with sf.SoundFile(file) as f:
        # 限制读取缓冲区和显示峰值数量，即使渲染持续数小时也不例外。
        # 保留最后一个不完整的分桶。
        width = max(1, (len(f) + 1199) // 1200)
        flat = []
        left, peak = width, 0.0
        for b in f.blocks(blocksize=65536, dtype="float32"):
            b = np.abs(b)
            if b.ndim > 1:
                b = b.max(axis=1)
            at = 0
            while at < len(b):
                n = min(left, len(b) - at)
                peak = max(peak, float(b[at : at + n].max()))
                left -= n
                at += n
                if not left:
                    flat.append(peak)
                    left, peak = width, 0.0
        if left != width:
            flat.append(peak)
        return dict(
            peaks=(np.array(flat) / max(max(flat, default=0), 0.01)).round(3).tolist(),
            seconds=len(f) / f.samplerate,
        )


def spans(x):
    """将每段限制在 9.8 秒内，优先在低能量的 20ms 帧附近切分。"""
    start = 0
    while len(x) - start > 9.8 * SR:
        end = min(start + int(9.8 * SR), len(x) - int(3.2 * SR))
        low = start + int(4.5 * SR)
        frame = SR // 50
        buf = x[low : low + ((end - low) // frame) * frame]
        rms = np.mean(buf.reshape(-1, frame) ** 2, axis=1)
        end = low + int(np.argmin(rms)) * frame + frame // 2
        yield x[start:end]
        start = end
    if len(x) > start:
        yield x[start:]


def piece(folder, vid, x, source, tone="自然", source_name=None):
    k = uid()
    file = folder / (k + ".wav")
    sf.write(file, x, SR)
    return dict(
        id=k,
        voice=vid,
        path=str(file),
        source=source,
        **({"sourceName": Path(source_name).name} if source_name else {}),
        duration=round(len(x) / SR, 3),
        tone=tone,
        text="",
        checked=False,
        quality=quality(x),
        peaks=peaks(x),
    )


def ingest(folder, vid, paths, log, cancel):
    clips = []
    for source in paths:
        if cancel.is_set():
            raise InterruptedError()
        if shutil.disk_usage(folder).free < 4 * 1024**3:
            raise ValueError("磁盘余量不足，已停止导入")
        p = Path(source)
        if not p.drive or str(p).startswith("\\\\"):
            raise ValueError("请使用本地音频文件")
        if not p.is_file() or p.suffix.lower() not in {
            ".wav",
            ".m4a",
            ".mp3",
            ".flac",
            ".ogg",
            ".aac",
        }:
            raise ValueError("请选择本地 WAV、MP3、M4A、FLAC、OGG 或 AAC 文件")
        if p.stat().st_size > 512 * 1024**2:
            raise ValueError("单文件请小于 512 MB")
        log("导入 " + p.name)
        with p.open("rb") as src:
            digest = hashlib.file_digest(src, "sha256").hexdigest()
        orig = folder / (digest + p.suffix.lower())
        if not orig.exists():
            shutil.copyfile(p, orig)
        wav = folder / (uid() + ".tmp.wav")
        try:
            result = subprocess.run(
                [
                    str(G / "ffmpeg.exe"),
                    "-v",
                    "error",
                    "-nostdin",
                    "-threads",
                    "2",
                    "-protocol_whitelist",
                    "file,pipe",
                    "-i",
                    str(orig),
                    "-vn",
                    "-t",
                    "3601",
                    "-ac",
                    "1",
                    "-ar",
                    str(SR),
                    "-threads",
                    "2",
                    str(wav),
                ],
                capture_output=True,
                creationflags=subprocess.CREATE_NO_WINDOW
                | subprocess.BELOW_NORMAL_PRIORITY_CLASS,
                timeout=150,
            )
            if result.returncode:
                raise ValueError("无法解码，请检查文件 " + p.name)
            with sf.SoundFile(wav) as f:
                if len(f) > 3600 * SR or len(f) < SR:
                    raise ValueError("单次录音长度须在 1 秒到 1 小时之间")
                for block in f.blocks(blocksize=SR * 120, dtype="float32"):
                    for x in spans(block):
                        if cancel.is_set():
                            raise InterruptedError()
                        if len(x) > 0.5 * SR:
                            clips.append(piece(folder, vid, x, orig.name, source_name=p.name))
        finally:
            wav.unlink(missing_ok=True)
    if not clips:
        raise ValueError("未找到可用音频")
    return clips


def splice(previous, idx, dest, lines, cancel=None):
    """替换单个提示段，同时原样复制其余 PCM 采样，不重新采样。"""
    tmp = dest.with_suffix(".tmp.wav")
    marks = []

    def check_cancel():
        if cancel is not None and cancel.is_set():
            raise InterruptedError("已停止")

    try:
        check_cancel()
        with sf.SoundFile(previous["path"]) as old, sf.SoundFile(dest) as fresh:
            rate = old.samplerate
            if fresh.samplerate != rate:
                raise ValueError("采样率不同，请重新生成全文")
            offsets = [round(t * rate) for t in previous["marks"]] + [len(old)]
            with sf.SoundFile(
                tmp, "w", samplerate=rate, channels=1, subtype="PCM_16"
            ) as output:
                for i, line in enumerate(lines):
                    check_cancel()
                    marks.append(output.tell() / rate)
                    if i == idx:
                        for buf in fresh.blocks(65536, dtype="int16"):
                            check_cancel()
                            output.write(buf)
                        if i + 1 < len(lines):
                            output.write(
                                np.zeros(int(rate * line["pause"]), dtype="int16")
                            )
                    else:
                        old.seek(offsets[i])
                        for buf in old.blocks(
                            65536, frames=offsets[i + 1] - offsets[i], dtype="int16"
                        ):
                            check_cancel()
                            output.write(buf)
        check_cancel()
        tmp.replace(dest)
        return marks
    finally:
        tmp.unlink(missing_ok=True)


def record(folder, vid, log, cancel):
    import sounddevice as sd

    file = folder / (uid() + ".tmp.wav")
    try:
        try:
            rate = int(sd.query_devices(kind="input")["default_samplerate"])
            frames = []
            with sd.InputStream(samplerate=rate, channels=1, dtype="float32") as stream:
                for n in range(80):
                    if cancel.is_set():
                        raise InterruptedError()
                    if n % 10 == 0:
                        log("正在录音 · 剩余 " + str(8 - n // 10) + " 秒")
                    data, overflow = stream.read(rate // 10)
                    if overflow:
                        raise ValueError("录音中断，请关闭高负载应用后重试")
                    frames.append(data)
            sf.write(file, np.concatenate(frames), rate)
        except sd.PortAudioError as exc:
            raise ValueError(
                "麦克风不可用，请检查 Windows 的录音设备或导入文件"
            ) from exc
        clips = ingest(folder, vid, [str(file)], log, cancel)
        for clip in clips:
            clip["sourceName"] = time.strftime("录音-%Y%m%d-%H%M%S.wav")
        return clips
    finally:
        file.unlink(missing_ok=True)


class Player:
    def __init__(self):
        self.stream = self.file = None
        self.volume = 0.75
        self.id = ""
        self.start = 0

    def stop(self):
        if self.stream is not None:
            self.stream.abort()
            self.stream.close()
            self.stream = None
        if self.file is not None:
            self.file.close()
        self.file = None
        self.id = ""

    def play(self, key, path, at=0, end=None):
        import sounddevice as sd

        self.stop()
        self.file = f = sf.SoundFile(path)
        f.seek(min(max(0, int(at * f.samplerate)), len(f) - 1))
        limit = int(end * f.samplerate) if end else len(f)

        def callback(out, frames, timing, status):
            data = f.read(max(0, min(limit - f.tell(), frames)), dtype="float32")
            out.fill(0)
            out[: len(data), 0] = data * self.volume
            if len(data) < frames:
                raise sd.CallbackStop()

        try:
            self.stream = sd.OutputStream(
                samplerate=f.samplerate, channels=1, callback=callback, dtype="float32"
            )
            self.id = key
            self.stream.start()
            self.start = time.monotonic() - at
        except Exception:
            self.stop()
            raise ValueError("音频输出不可用，请检查 Windows 默认播放设备")

    def status(self):
        if self.stream and not self.stream.active:
            self.stop()
        return dict(id=self.id, at=time.monotonic() - self.start if self.id else 0)
