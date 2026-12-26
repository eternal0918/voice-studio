import copy
import hashlib
import json
import re
import shutil
import sqlite3
import threading
import time
from datetime import datetime
from pathlib import Path

import audio
import numpy as np
import soundfile as sf
from jobs import GB, M, stats, train, worker

TONES = ["自然", "温柔", "开心", "严肃", "悲伤", "激动"]


def now():
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")


def find(rows, key):
    for x in rows:
        if x["id"] == key:
            return x
    raise ValueError("未选择项目或项目已删除")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def validtext(text):
    return bool(re.search("[\u3400-\u9fff]", text)) and not re.search(
        r"[a-zA-Z|\r\n\t]", text
    )


def refok(x):
    return x["checked"] and x["quality"] == "通过" and 3.1 <= x["duration"] <= 9.9


def cleanlines(lines):
    require(0 < len(lines) <= 100, "请填写 1 至 100 段文稿")
    for x in lines:
        require(
            x["tone"] in TONES and 0.6 <= x["speed"] <= 1.6 and 0 <= x["pause"] <= 3,
            "语气、语速或停顿无效",
        )
        require(
            len(x["text"]) <= 160 and validtext(x["text"]),
            "请分段输入中文，每段最多 160 字，外文缩写请用中文读法",
        )
    return lines


class Studio:
    def __init__(self, home):
        self.home = Path(home).resolve()
        self.home.mkdir(exist_ok=True, parents=True)
        self.db = sqlite3.connect(self.home / "studio.db", check_same_thread=False)
        self.db.execute(
            "create table if not exists studio (id integer primary key, data text)"
        )
        self.db.execute(
            "create table if not exists draft (id integer primary key, data text)"
        )
        data = self.db.execute("select data from studio where id=1").fetchone()
        self.d = (
            json.loads(data[0])
            if data
            else dict(
                voices=[],
                clips=[],
                history=[],
                settings=self.defaults(),
                draft=None,
                pending=None,
            )
        )
        saved = self.db.execute("select data from draft where id=1").fetchone()
        if saved:
            self.d["draft"] = json.loads(saved[0])
        self.lock = threading.RLock()
        self.cancel = threading.Event()
        self.thread = None
        self.player = audio.Player()
        self.job = dict(
            active=False,
            id="",
            name="",
            phase="暂无任务",
            log=[],
            samples=[],
            elapsed=0,
            error="",
            result="",
        )
        self.revision = 0
        self.dropped = []

    def defaults(self):
        return dict(
            engine="v2Pro",
            data=str(self.home / "data"),
            export=str(self.home / "exports"),
        )

    def save(self):
        with self.db:
            self.db.execute(
                "insert or replace into studio values(1,?)",
                (json.dumps(self.d, ensure_ascii=False),),
            )
        self.revision += 1

    def voice(self, key, auth=True):
        v = find(self.d["voices"], key)
        if auth:
            require(v["consent"] != "已撤销", "此音色已撤销授权")
        return v

    def media(self, key):
        x = find(self.d["clips"] + self.d["history"], key)
        self.voice(x["voice"])
        return x

    def log(self, msg):
        with self.lock:
            job = self.job
            progress = re.search(
                r"(?:Train Epoch: (\d+) \[(\d+)%|Epoch (\d+):\s*(\d+)%)", msg
            )
            if progress:
                a, b, c, d = progress.groups()
                job["progress"] = int(b or d) / 100
                msg = (
                    "SoVITS" if a else "GPT"
                ) + f" 第 {int(a) if a else int(c) + 1} 轮  {b or d}%"
                if job["phase"] == msg:
                    return
            else:
                job.pop("progress", None)
            job["phase"] = msg
            job["log"] = (job["log"] + [now()[11:] + "  " + msg])[-80:]

    def sample(self, s):
        with self.lock:
            self.job["samples"] = (
                self.job["samples"] + [round((s["total"] - s["free"]) / GB, 2)]
            )[-180:]

    def status(self):
        with self.lock:
            if self.job["active"]:
                self.job["elapsed"] = round(time.monotonic() - self.start)
            dropped, self.dropped = self.dropped, []
            return dict(
                drop=dropped,
                rev=self.revision,
                job=copy.deepcopy(self.job),
                player=self.player.status(),
                hw=stats(),
            )

    def background(self, name, work, commit, cleanup=None):
        require(not self.job["active"], "当前有任务运行，请等待或停止")
        self.cancel.clear()
        self.start = time.monotonic()
        self.job = dict(
            id=audio.uid(),
            name=name,
            phase="准备中",
            active=True,
            log=[],
            samples=[],
            elapsed=0,
            error="",
            result="",
        )
        self.log(name)

        def runner():
            success = False
            try:
                result = work()
                with self.lock:
                    if self.cancel.is_set():
                        raise InterruptedError()
                    self.job["result"] = commit(result) or ""
                    self.save()
                    success = True
                    self.log("已完成")
            except InterruptedError:
                self.log("已停止")
            except Exception as e:
                with self.lock:
                    self.job["error"] = str(e) or type(e).__name__
                    self.log("失败 · " + self.job["error"])
            finally:
                if not success and cleanup:
                    try:
                        cleanup()
                    except OSError:
                        self.log("临时文件清理未完成")
                with self.lock:
                    self.job["active"] = False
                    self.job["elapsed"] = round(time.monotonic() - self.start)

        self.thread = threading.Thread(target=runner, daemon=True)
        self.thread.start()
        return {"job": self.job["id"]}

    @property
    def opts(self):
        return self.log, self.cancel, self.sample

    def command(self, p):
        with self.lock:
            a = p["action"]
            if a == "state":
                result = copy.deepcopy(self.d)
                for x in result["clips"]:
                    x["eligible"] = refok(x)
                return {
                    **result,
                    "rev": self.revision,
                    "tones": TONES,
                    "models": str(M),
                }
            if a == "cancel":
                self.cancel.set()
                return {}
            if a == "wave":
                return audio.wavefile(self.media(p["id"])["path"])
            if a == "play":
                self.player.play(
                    p["id"], self.media(p["id"])["path"], p.get("at", 0), p.get("end")
                )
                return {}
            if a == "stop":
                self.player.stop()
                return {}
            if a == "volume":
                self.player.volume = max(0, min(1, p["value"]))
                return {}
            if a == "draft":
                self.d["draft"] = p["draft"]
                with self.db:
                    self.db.execute(
                        "insert or replace into draft values(1,?)",
                        (json.dumps(p["draft"], ensure_ascii=False),),
                    )
                return {}
            if a == "export":
                x = find(self.d["history"], p["id"])
                self.voice(x["voice"])
                folder = Path(self.d["settings"]["export"])
                folder.mkdir(parents=True, exist_ok=True)
                dest = folder / (
                    re.sub(r'[<>:"/\\|?*]', "_", x["title"])[:60]
                    + "-AI合成-"
                    + audio.uid()[:8]
                    + ".wav"
                )
                shutil.copyfile(x["path"], dest)
                with sf.SoundFile(dest, "r+") as f:
                    f.comment = "AI generated by VoiceStudio / " + x["id"]
                return {"path": str(dest)}
            require(not self.job["active"], "有任务正在使用数据，请先等待或停止任务")
            if a == "check":
                return self.background(
                    "设备自检",
                    lambda: worker({"type": "check"}, *self.opts),
                    lambda r: None,
                )
            if a == "voice":
                title = p["name"].strip()
                require(0 < len(title) <= 36, "请填写音色名称")
                require(
                    not any(
                        x["name"] == title and x["id"] != p.get("id")
                        for x in self.d["voices"]
                    ),
                    "名称已存在",
                )
                if p.get("id"):
                    v = self.voice(p["id"])
                else:
                    require(
                        p.get("consent") in ["本人录音", "已授权"], "请确认录音授权"
                    )
                    k = audio.uid()
                    folder = Path(self.d["settings"]["data"]) / k
                    folder.mkdir(exist_ok=False, parents=True)
                    v = dict(
                        id=k,
                        folder=str(folder),
                        consent=p["consent"],
                        created=now(),
                        versions=[dict(label="参考档案", weights=None)],
                        version=0,
                    )
                    self.d["voices"].insert(0, v)
                v.update(name=title, updated=now())
                self.save()
                return {"id": v["id"]}
            if a == "settings":
                s = self.d["settings"]
                if p.get("reset"):
                    s.update(self.defaults())
                if "engine" in p:
                    require(p["engine"] in ("v2Pro", "v2"), "不支持此引擎")
                    s["engine"] = p["engine"]
                for field in ["data", "export"]:
                    if field in p:
                        folder = Path(p[field]).resolve(strict=True)
                        require(
                            not any(
                                folder.is_relative_to(Path(v["folder"]).resolve())
                                for v in self.d["voices"]
                            ),
                            "请选择音色目录以外的位置",
                        )
                        require(
                            folder.is_dir()
                            and folder.drive
                            and not str(folder).startswith("\\\\"),
                            "请选择本机目录",
                        )
                        s[field] = str(folder)
            elif a == "clear":
                for v in self.d["voices"]:
                    for f in Path(v["folder"]).glob("*.tmp.wav"):
                        f.unlink(missing_ok=True)
                for f in self.home.glob("*.tmp"):
                    f.unlink(missing_ok=True)
            elif a == "historyDelete":
                x = find(self.d["history"], p["id"])
                self.player.stop()
                Path(x["path"]).unlink(missing_ok=True)
                self.d["history"].remove(x)
            else:
                vid = p.get("voice", "")
                v = self.voice(vid, a not in ("remove", "revoke"))
                folder = Path(v["folder"])
                clips = [x for x in self.d["clips"] if x["voice"] == vid]
                if a in ("remove", "revoke"):
                    self.player.stop()
                    if self.d["pending"] and self.d["pending"]["voice"] == vid:
                        self.d["pending"] = None
                    if a == "remove":
                        for location in (
                            self.d["settings"]["data"],
                            self.d["settings"]["export"],
                        ):
                            require(
                                not Path(location)
                                .resolve()
                                .is_relative_to(folder.resolve()),
                                "请先将数据和导出目录移出该音色目录",
                            )
                        require(
                            folder.name == vid and re.fullmatch("[a-f0-9]{32}", vid),
                            "目录校验失败",
                        )
                        if folder.exists():
                            shutil.rmtree(folder)
                        for field in ("history", "clips"):
                            self.d[field] = [
                                x for x in self.d[field] if x["voice"] != vid
                            ]
                        self.d["voices"].remove(v)
                    else:
                        v.update(consent="已撤销", revoked=now())
                elif a == "version":
                    require(0 <= p["index"] < len(v["versions"]), "版本不存在")
                    v["version"] = p["index"]
                elif a in ("import", "record", "asr"):
                    existing = set(folder.iterdir())

                    def rollback():
                        # Only remove new, app-generated audio names created by this import.
                        for f in set(folder.iterdir()) - existing:
                            if re.fullmatch(
                                r"(?:[0-9a-f]{32}|[0-9a-f]{64})\.(?:wav|mp3|m4a|aac|ogg|flac)",
                                f.name,
                            ):
                                f.unlink(missing_ok=True)

                    def ingest():
                        if a == "record":
                            items = audio.record(folder, vid, self.log, self.cancel)
                        elif a == "import":
                            require(
                                0 < len(p["paths"]) <= 100,
                                "请每次选择 1 至 100 个音频文件",
                            )
                            require(
                                shutil.disk_usage(folder).free >= 5 * GB,
                                "音频导入需要至少 5 GiB 空间",
                            )
                            items = audio.ingest(
                                folder, vid, p["paths"], self.log, self.cancel
                            )
                        else:
                            items = [find(clips, x) for x in p["ids"]]
                        try:
                            words = worker(dict(type="asr", items=items), *self.opts)
                        except RuntimeError as e:
                            if a == "asr":
                                raise
                            self.log("自动转写失败，可手动校对。" + str(e))
                            words = {}
                        return items, words

                    def commit(result):
                        items, words = result
                        for x in items:
                            x.update(text=words.get(x["id"], ""), checked=False)
                        if a != "asr":
                            self.d["clips"].extend(items)
                        v["updated"] = now()
                        return items[0]["id"]

                    return self.background(
                        {
                            "import": "导入与转写",
                            "record": "录音与转写",
                            "asr": "重新转写",
                        }[a],
                        ingest,
                        commit,
                        rollback,
                    )
                elif a == "synthesize":
                    return self.synthesize(v, clips, p)
                elif a == "train":
                    return self.training(v, clips, p)
                elif a == "discard":
                    require(
                        self.d["pending"] and self.d["pending"]["voice"] == vid,
                        "没有可放弃的任务",
                    )
                    self.d["pending"] = None
                else:
                    x = find(clips, p["id"])
                    if a == "clip":
                        require(p["tone"] in TONES, "请选择语气")
                        if p["checked"]:
                            require(
                                validtext(p["text"]) and len(p["text"]) <= 180,
                                "请校对中文转写，删除英文、换行及竖线",
                            )
                        x.update(
                            text=p["text"].strip(), tone=p["tone"], checked=p["checked"]
                        )
                    elif a in ["split", "merge", "erase"]:
                        self.player.stop()
                        rows = self.d["clips"]
                        index = rows.index(x)
                        xs = [x]
                        new = []
                        if a != "erase":
                            buf, sr = sf.read(x["path"], dtype="float32")
                            if a == "split":
                                at = int(p["at"] * sr)
                                require(
                                    sr <= at <= len(buf) - sr,
                                    "切分后两段都需要至少 1 秒",
                                )
                                parts = [buf[:at], buf[at:]]
                            else:
                                require(x != clips[-1], "没有下一段")
                                y = clips[clips.index(x) + 1]
                                require(
                                    y["source"] == x["source"]
                                    and y["duration"] + x["duration"] <= 10,
                                    "只能合并同一录音，且总长不超过 10 秒",
                                )
                                xs.append(y)
                                parts = [
                                    np.concatenate(
                                        [buf, sf.read(y["path"], dtype="float32")[0]]
                                    )
                                ]
                            new = [
                                audio.piece(folder, vid, b, x["source"], x["tone"])
                                for b in parts
                            ]
                        for old in xs:
                            rows.remove(old)
                        rows[index:index] = new
                        for old in xs:
                            Path(old["path"]).unlink(missing_ok=True)
                        if not any(
                            z["source"] == x["source"] and z["voice"] == vid
                            for z in rows
                        ):
                            (folder / x["source"]).unlink(missing_ok=True)
                    else:
                        raise ValueError("未知操作")
                    v["updated"] = now()
            self.save()
            return {}

    def synthesize(self, v, clips, p):
        lines = cleanlines(p["lines"])
        version = v["versions"][v["version"]]
        engine = version.get("engine", self.d["settings"]["engine"])
        refs = []
        for x in lines:
            options = [c for c in clips if refok(c) and c["tone"] == x["tone"]]
            require(
                options,
                "缺少「"
                + x["tone"]
                + "」语气参考。请导入 3.1 至 9.9 秒的清晰录音并确认校对。",
            )
            ref = find(options, x["ref"]) if x.get("ref") else options[0]
            x["ref"] = ref["id"]
            refs.append(dict(**x, path=ref["path"], prompt=ref["text"]))
        previous = None
        if p.get("previous"):
            previous = find(self.d["history"], p["previous"])
            idx = p["index"]
            require(
                previous["voice"] == v["id"]
                and previous["version"] == v["version"]
                and previous["engine"] == engine
                and len(lines) == 1
                and 0 <= idx < len(previous["lines"]),
                "音色、版本或引擎已变更，请重新生成全文",
            )
            lines = copy.deepcopy(previous["lines"])
            lines[idx] = p["lines"][0]
        k = audio.uid()
        dest = Path(v["folder"]) / (k + ".wav")

        def work():
            try:
                result = worker(
                    dict(
                        type="tts",
                        out=str(dest),
                        lines=refs,
                        engine=engine,
                        weights=version["weights"],
                    ),
                    *self.opts,
                )
                if previous:
                    result["marks"] = audio.splice(previous, idx, dest, lines)
                return result
            except BaseException:
                dest.unlink(missing_ok=True)
                raise
            finally:
                dest.with_suffix(".yaml").unlink(missing_ok=True)

        def commit(result):
            self.d["history"].insert(
                0,
                dict(
                    id=k,
                    voice=v["id"],
                    name=v["name"],
                    version=v["version"],
                    engine=engine,
                    lines=lines,
                    title=p["title"][:80] or "未命名",
                    path=str(dest),
                    created=now(),
                    duration=sf.info(dest).duration,
                    **result,
                ),
            )
            return k

        return self.background(
            "生成语音 · " + v["name"],
            work,
            commit,
            lambda: dest.unlink(missing_ok=True),
        )

    def training(self, v, clips, p):
        ready = [x for x in clips if refok(x)]
        require(
            len(ready) >= 5,
            "至少需要 5 段已校对的 3.1 至 9.9 秒录音。其中 1 段留作试听。",
        )
        engine = self.d["settings"]["engine"]
        pending = self.d["pending"]
        epochs = p["epochs"]
        require(epochs in [1, 2, 4, 8], "训练轮数无效")
        digest = hashlib.sha256(
            json.dumps([ready, engine, epochs], sort_keys=True).encode()
        ).hexdigest()
        if pending:
            require(
                pending["voice"] == v["id"] and pending["digest"] == digest,
                "任务配置已变更。请恢复原配置或放弃旧任务。",
            )
        else:
            pending = dict(
                id=audio.uid(),
                voice=v["id"],
                digest=digest,
                epochs=epochs,
                engine=engine,
            )
            self.d["pending"] = pending
            self.save()
        folder = Path(v["folder"]) / pending["id"]

        def work():
            weights = train(folder, ready[:-1], engine, epochs, *self.opts)
            self.log("验证权重 · 留出片段合成测试")
            test = folder / "preview.wav"
            worker(
                dict(
                    type="tts",
                    weights=weights,
                    out=str(test),
                    engine=engine,
                    lines=[
                        dict(
                            path=ready[-1]["path"],
                            prompt=ready[-1]["text"],
                            text="这是一段用于试听的文字。",
                            speed=1.0,
                            pause=0,
                        )
                    ],
                ),
                *self.opts,
            )
            return weights, test

        def commit(result):
            weights, test = result
            v["versions"].append(
                dict(label="已训练", engine=engine, weights=weights, created=now())
            )
            v["updated"] = now()
            n = len(v["versions"]) - 1
            self.d["pending"] = None
            k = audio.uid()
            self.d["history"].insert(
                0,
                dict(
                    id=k,
                    voice=v["id"],
                    name=v["name"],
                    version=n,
                    engine=engine,
                    lines=[
                        dict(
                            text="这是一段用于试听的文字。",
                            tone=ready[-1]["tone"],
                            speed=1.0,
                            pause=0,
                            ref=ready[-1]["id"],
                        )
                    ],
                    title="新版本试听 · " + v["name"],
                    path=str(test),
                    created=now(),
                    duration=sf.info(test).duration,
                    marks=[0],
                    rate=sf.info(test).samplerate,
                ),
            )
            return k

        return self.background("训练 " + v["name"] + " · " + engine, work, commit)
