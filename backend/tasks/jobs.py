"""有界离线子进程；任务结束时始终卸载模型。"""

import io
import json
import os
import queue
import re
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

import psutil
import pynvml as nv
import win32api
import win32con
import win32job
import yaml
from worker import BERT, HUBERT, ROOT, S1, G, M
from engines.protocol import LEGACY, worker_command, validate_synthesis

GB = 1024**3
try:
    nv.nvmlInit()
    GPU = nv.nvmlDeviceGetHandleByIndex(0)
except nv.NVMLError:
    GPU = None


def stats():
    total = free = 0
    name = "CUDA 不可用"
    try:
        if GPU is not None:
            mem = nv.nvmlDeviceGetMemoryInfo(GPU)
            total, free, name = mem.total, mem.free, nv.nvmlDeviceGetName(GPU)
    except nv.NVMLError:
        pass
    return dict(
        total=total, free=free, device=name, ram=psutil.virtual_memory().available
    )


def budget(info, kind):
    if info["ram"] < 10 * GB:
        raise ValueError("可用内存不足 10 GiB，请稍后重试")
    if kind == "asr":
        return 0
    cap = int(min(info["total"] * 0.60, info["free"] - 1.5 * GB, 4.5 * GB))
    if cap < ({"check": 0.15, "tts": 2.1, "train": 3.0}[kind] * GB):
        raise ValueError("显存不足。需额外预留 1.5 GiB，请释放显存后重试。")
    return cap


def constrain(process):
    # Job Object 同时限制子孙进程，并在服务退出时清理它们。
    h = win32job.CreateJobObject(None, "")
    cls = win32job.JobObjectExtendedLimitInformation
    limits = win32job.QueryInformationJobObject(h, cls)
    limits["BasicLimitInformation"]["LimitFlags"] = (
        win32job.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        | win32job.JOB_OBJECT_LIMIT_JOB_MEMORY
    )
    limits["JobMemoryLimit"] = 16 * GB
    win32job.SetInformationJobObject(h, cls, limits)
    handle = win32api.OpenProcess(
        win32con.PROCESS_SET_QUOTA | win32con.PROCESS_TERMINATE, False, process.pid
    )
    win32job.AssignProcessToJobObject(h, handle)
    handle.Close()
    p = psutil.Process(process.pid)
    cores = p.cpu_affinity()
    p.cpu_affinity(cores[-min(6, max(1, len(cores) // 3)) :])
    p.nice(psutil.BELOW_NORMAL_PRIORITY_CLASS)
    return h


def worker(task, log, cancel, sample, *, verification=False, verification_scope=None):
    if cancel.is_set():
        raise InterruptedError("已停止")
    # 该标志仅是用于受控本地验证的私有 Python API；
    # 不得从公开任务载荷读取绕过校验的标志。
    command = worker_command(
        task, legacy_python=sys.executable,
        **({"verification": True, "verification_scope": verification_scope}
           if verification else {}),
    )
    task["cap"] = budget(stats(), task["type"])
    if cancel.is_set():
        raise InterruptedError("已停止")
    proc = subprocess.Popen(
        command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        creationflags=subprocess.CREATE_NO_WINDOW,
        env={
            **os.environ,
            "PYTHONUTF8": "1",
            "HF_HUB_OFFLINE": "1",
            "TRANSFORMERS_OFFLINE": "1",
            "TOKENIZERS_PARALLELISM": "false",
            "CUDA_VISIBLE_DEVICES": "0",
        },
    )
    result = None
    guard = None
    last = ""
    q = queue.Queue(256)
    reader_stop = threading.Event()
    reader = None

    def enqueue(line):
        while not reader_stop.is_set():
            try:
                q.put(line, timeout=0.25)
                return True
            except queue.Full:
                continue
        return False

    def read():
        try:
            for line in io.TextIOWrapper(proc.stdout, encoding="utf8", errors="replace"):
                if not enqueue(line.strip()):
                    break
        finally:
            enqueue(None)

    try:
        guard = constrain(proc)
        reader = threading.Thread(target=read, daemon=True)
        reader.start()
        proc.stdin.write(json.dumps(task).encode() + b"\n")
        proc.stdin.close()
        then = 0
        while True:
            if cancel.is_set():
                raise InterruptedError("已停止")
            if time.monotonic() - then >= 1:
                s = stats()
                sample(s)
                if s["ram"] < 6 * GB or (task["cap"] and s["free"] < GB):
                    raise RuntimeError("已触发系统资源保护，请释放内存或显存后重试")
                then = time.monotonic()
            try:
                line = q.get(timeout=0.25)
            except queue.Empty:
                continue
            if line is None:
                break
            if line.startswith("RESULT:"):
                if result is not None:
                    raise RuntimeError("引擎重复返回结果")
                result = json.loads(line[7:])
                if not isinstance(result, dict):
                    raise RuntimeError("引擎结果协议无效")
            elif line.startswith("VS: "):
                log(line[4:])
            elif line:
                if "out of memory" in line.lower():
                    raise RuntimeError("显存预算不足，已停止。请释放显存后重试或手动选择其他就绪引擎。")
                if re.search(r"Train Epoch:|Epoch \d+:|Error:", line):
                    log(line[:170])
                last = line
                if os.environ.get("VS_DEBUG"):
                    print(line, flush=True)
        exit_code = proc.wait(20)
        if cancel.is_set():
            raise InterruptedError("已停止")
        if exit_code or result is None:
            raise RuntimeError("引擎退出，" + last[:220])
        if task["type"] == "tts":
            result = validate_synthesis(task, result)
        elif task["type"] == "train" and task.get("engine", "v2Pro") not in LEGACY:
            from engines.protocol import validate_training

            result = validate_training(task, result)
        if cancel.is_set():
            raise InterruptedError("已停止")
        return result
    finally:
        reader_stop.set()
        if proc.poll() is None:
            proc.kill()
        proc.wait()
        if guard:
            guard.Close()
        if reader:
            reader.join(timeout=2)
        proc.stdout.close()


def train(folder, items, engine, epochs, log, cancel, sample):
    if engine not in LEGACY:
        raise ValueError("此训练入口仅支持 GPT-SoVITS v2Pro / v2")
    folder.mkdir(parents=True, exist_ok=True)
    out = folder / "weights"
    out.mkdir(exist_ok=True)
    if shutil.disk_usage(folder).free < 50 * GB:
        raise ValueError("训练前请保留至少 50 GiB 硬盘空间")
    pro = engine == "v2Pro"
    cfg = G / "GPT_SoVITS/configs"
    base = cfg / ("s2v2Pro.json" if pro else "s2.json")
    gen = M / ("v2Pro/s2Gv2Pro.pth" if pro else "gsv-v2final-pretrained/s2G2333k.pth")
    disc = M / ("v2Pro/s2Dv2Pro.pth" if pro else "gsv-v2final-pretrained/s2D2333k.pth")
    listing = folder / "train.list"
    listing.write_text(
        "\n".join(x["path"] + "|speaker|ZH|" + x["text"] for x in items), "utf8"
    )
    env = dict(
        inp_text=str(listing),
        inp_wav_dir="",
        exp_name="voice",
        opt_dir=str(folder),
        is_half="True",
        i_part="0",
        all_parts="1",
        bert_pretrained_dir=str(BERT),
        cnhubert_base_dir=str(HUBERT),
        sv_path=str(next((M / "sv").glob("*.ckpt"))),
        pretrained_s2G=str(gen),
        s2config_path=str(base),
    )

    def stage(label, script, *args):
        if cancel.is_set():
            raise InterruptedError()
        log(label)
        worker(
            dict(type="train", env=env, script=script, args=args, engine=engine),
            log,
            cancel,
            sample,
        )

    for label, script in [
        ("提取文本特征", "1-get-text"),
        ("提取语音特征", "2-get-hubert-wav32k"),
        ("提取说话人特征", "2-get-sv"),
        ("提取语义特征", "3-get-semantic"),
    ]:
        if script == "2-get-sv" and not pro:
            continue
        marker = folder / (script + ".done")
        if not marker.exists():
            partial = {
                "1-get-text": "2-name2text-0.txt",
                "3-get-semantic": "6-name2semantic-0.tsv",
            }.get(script)
            if partial:
                (folder / partial).unlink(missing_ok=True)
            stage(label, "prepare_datasets/" + script + ".py")
            marker.touch()
    for filename, prefix in [
        ("2-name2text.txt", ""),
        ("6-name2semantic.tsv", "item_name\tsemantic_audio\n"),
    ]:
        path = folder / filename
        data = path.with_name(path.stem + "-0" + path.suffix).read_text("utf8").strip()
        if len(data.splitlines()) != len(items):
            raise ValueError("特征不完整，请检查音频与转写并新建任务")
        path.write_text(prefix + data + "\n", "utf8")
    exp = str(folder)
    s2 = json.loads(base.read_text())
    s2["train"].update(
        batch_size=1,
        epochs=epochs,
        pretrained_s2G=str(gen),
        pretrained_s2D=str(disc),
        if_save_latest=True,
        if_save_every_weights=True,
        save_every_epoch=1,
        gpu_numbers="0",
        log_interval=10,
        grad_ckpt=False,
    )
    s2["model"]["version"] = engine
    s2["data"]["exp_dir"] = exp
    s2.update(s2_ckpt_dir=exp, save_weight_dir=str(out), name="voice", version=engine)
    (folder / f"logs_s2_{engine}").mkdir(exist_ok=True)
    (folder / "s2.json").write_text(json.dumps(s2), "utf8")
    if not list(out.glob(f"voice_e{epochs}_*.pth")):
        stage("SoVITS 训练", "s2_train.py", "--config", str(folder / "s2.json"))
    s1 = yaml.safe_load((cfg / "s1longer-v2.yaml").read_text())
    s1["train"].update(
        epochs=epochs,
        batch_size=1,
        save_every_n_epoch=1,
        if_save_every_weights=True,
        if_save_latest=True,
        if_dpo=False,
        half_weights_save_dir=str(out),
        exp_name="voice",
    )
    s1["data"]["num_workers"] = 0
    s1.update(
        pretrained_s1=str(S1),
        train_semantic_path=str(folder / "6-name2semantic.tsv"),
        train_phoneme_path=str(folder / "2-name2text.txt"),
        output_dir=str(folder / "logs_s1"),
    )
    (folder / "s1.yaml").write_text(yaml.safe_dump(s1), "utf8")
    if not (out / f"voice-e{epochs}.ckpt").exists():
        stage("GPT 训练", "s1_train.py", "--config_file", str(folder / "s1.yaml"))
    files = [out / f"voice-e{epochs}.ckpt", *out.glob(f"voice_e{epochs}_*.pth")]
    if len(files) != 2 or not all(
        p.is_file() and p.stat().st_size > 1024**2 for p in files
    ):
        raise ValueError("训练未生成完整的权重对")
    return [str(p) for p in files]
