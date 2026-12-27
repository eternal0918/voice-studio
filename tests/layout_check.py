"""使用最新 Figma 原生节点树建立设计合同，不使用截图。"""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "runtimes/figma-baseline-v25"
PAGES = ["语音创作", "我的音色", "数据集", "训练中心", "历史记录", "设置"]
CARDS = ["我的声音","晚间电台","山间来信","城市漫步","晨间播报","海岸随笔"]
GEOMETRY = ("x","y","w","h")
TOL = {"x":1, "y":1, "w":0.5, "h":0.5, "lineHeight":1e-6}


def walk(n, x=0, y=0):
    yield dict(n, x=x, y=y)
    for c in n.get("children", []):
        yield from walk(c, x+c["x"], y+c["y"])


def argb(paint):
    c = paint["color"]
    return int.from_bytes(bytes(round(255*v) for v in (
        paint.get("opacity",1), c["r"],c["g"],c["b"])), "big")


def contract(tree, page):
    nodes = list(walk(tree))
    result = {}

    def find(name, kind="FRAME", occurrence=0):
        matches = [n for n in nodes if n["name"] == name and (n["type"] == kind or (kind == "FRAME" and n["type"] == "INSTANCE"))]
        if len(matches) <= occurrence:
            raise ValueError(f"Missing design node {name} in {tree['id']}")
        return matches[occurrence]

    def under(parent, name, kind=None):
        # 在指定语义容器内查找，避免命中其它同名图层。
        candidates = list(walk(parent, parent["x"], parent["y"]))
        return next(n for n in candidates[1:] if n["name"] == name and
                    (kind is None or n["type"] == kind))

    def text_in(parent, name=None):
        return next(n for n in list(walk(parent,parent["x"],parent["y"]))[1:]
                    if n["type"] == "TEXT" and (name is None or n["name"] == name))

    def bind(key, n, paint=False, attrs=GEOMETRY):
        if isinstance(n,str):
            n = find(n)
        expected = {k:n[k] for k in attrs}
        if paint:
            expected["radius"] = n["cornerRadius"]
            if n["strokes"]:
                expected.update(strokeWidth=n["strokeWeight"],stroke=argb(n["strokes"][0]))
            if n["fills"]:
                expected.update(fill=argb(n["fills"][0]))
        if n["type"] == "TEXT":
            if n["lineHeight"]["unit"] != "PIXELS":
                raise ValueError(n["id"])
            expected.update(fontSize=n["fontSize"],lineHeight=n["lineHeight"]["value"],
                            weight=n.get("fontWeight", n.get("fontName",{}).get("variationSettings",{}).get("wght",400)),
                            color=argb(n["fills"][0]))
        result[key] = {"id":n["id"], "expected":expected}

    bind("sidebarBody","侧边栏",attrs=("x","w"))
    bind("search","全局搜索",True)
    bind("toolbar","页面工具栏")
    for i,label in enumerate(PAGES):
        bind(f"nav{i}", "前往 / "+label)
    title = find("页面工具栏")["children"][0]
    bind("heading",next(n for n in nodes if n["id"] == title["id"]))
    if tree["w"] > 960:
        for i,name in enumerate(("浅色","深色","系统")):
            bind(f"mode{i}",find(name,"TEXT"))
    if page == 0:
        for key, name in (("document","文稿编辑"), ("inspector","声音设置"),
                          ("selector","选择音色"), ("player","试听与定位")):
            bind(key,name,True)
        bind("wave","分段波形")
        bind("transport","播放控制")
        for key,name in (("editorConfig","参数配置 / 独立纵向滚动"),
                         ("editorFooter","候选与生成 / 固定操作区"),
                         ("candidateStatus","候选状态"),("candidateActions","候选操作")):
            bind(key,name)
        bind("regenerate","重新生成此段")
        bind("regenerateLabel",find("重新生成此段","TEXT"))
        for key,parent,index in [("cover","选择音色",0),("selectorChevron","选择音色",-1),
                                 ("regenerateIcon","重新生成此段",0)]:
            control=find(parent)
            child=control["children"][index]
            bind(key,dict(child,x=control["x"]+child["x"],y=control["y"]+child["y"]))
        for i in range(4):
            para=find(f"第 {i+1} 段")
            bind(f"paragraph{i}",para)
            bind(f"paragraphPlay{i}",under(para,"播放","FRAME"))
            bind(f"paragraphMore{i}",under(para,"段落更多操作","FRAME"))
            field = find("编辑区", occurrence=i)
            bind(f"input{i}", field)
            text = field["children"][0]
            result[f"input{i}"]["expected"].update(
                fontSize=text["fontSize"], lineHeight=text["lineHeight"]["value"],
                weight=text.get("fontWeight",text.get("fontName",{}).get("variationSettings",{}).get("wght",400)))
        for r in range(2):
            row = find(f"语气选项 {r+1}")
            for i,c in enumerate(row["children"]):
                bind(f"tone{r}{i}",dict(c,x=row["x"]+c["x"],y=row["y"]+c["y"]))
    elif page == 1:
        bind("voiceFilter","音色筛选")
        for i,name in enumerate(CARDS):
            card=find(name)
            bind(f"card{i}",card)
            bind(f"voiceCover{i}",under(card,"封面裁切","FRAME"))
            info=under(card,"音色信息","FRAME")
            bind(f"voiceInfo{i}",info)
            bind(f"voiceActions{i}",under(info,"管理和创作","FRAME"))
            bind(f"voiceWave{i}",under(info,"波形  /  音频振幅","FRAME"))
        filt=find("音色筛选")
        bind("voiceGridToggle",under(filt,"layout-grid","FRAME"))
        bind("voiceListToggle",under(filt,"list","FRAME"))
    elif page == 2:
        bind("datasetSelector","数据集选择")
        bind("datasetTable","音频与转写",True)
        bind("clip","片段剪辑")
        bind("transcript","转写内容")
        head=find("表头")
        for i,name in enumerate(("音频","时长","转写文本","语气","质检","参考状态")):
            bind(f"datasetHeader{i}",text_in(under(head,name,"FRAME")),attrs=())
        for i in range(6):
            row=find(f"录音 {i+1:03}")
            bind(f"datasetRow{i}",row)
            children=row["children"]
            for key,k in (("datasetFilename",1),("datasetDuration",2),
                          ("datasetTranscript",3),("datasetTone",4)):
                c=children[k]
                local=dict(c,x=row["x"]+c["x"],y=row["y"]+c["y"])
                bind(f"{key}{i}",text_in(local),attrs=())
            bind(f"datasetMore{i}",under(row,"录音更多操作","FRAME"),attrs=("w","h"))
        selector=find("数据集选择")
        bind("datasetVoiceName",text_in(selector,"我的声音"),attrs=())
        clip=find("片段剪辑")
        bind("datasetClipTitle",text_in(under(clip,"REC_003.wav","FRAME")),attrs=())
        bind("datasetWaveform",under(clip,"选区与波形","FRAME"))
        transcript=find("转写内容")
        bind("datasetReviewTitle",text_in(under(transcript,"转写校对","FRAME")),attrs=())
        field=under(transcript,"转写文本","FRAME")
        bind("inputDatasetTranscript",field,True)
        t=text_in(field)
        result["inputDatasetTranscript"]["expected"].update(
            fontSize=t["fontSize"],lineHeight=t["lineHeight"]["value"])
    elif page == 3:
        for tone,label in zip(("gold","blue","green"),("准备中","训练中","已完成")):
            lane=find(label)
            bind("lane"+tone,lane,True)
            bind("trainingHeader"+tone,under(lane,"列标题","FRAME"))
        bind("trainingEpochRow",find("合法轮数"),attrs=("w","h"))
        bind("trainingStageProgress",find("业务进度"),attrs=("w","h"))
        bind("trainingStop",find("停止训练"),attrs=("w","h"))
    elif page == 4:
        bind("historyFilter","筛选记录")
        bind("historyFooter","保存位置",True)
    else:
        bind("settingsLeft","外观与工作习惯" if page==5 else "本机配置")
        bind("settingsRight","预览与本机状态" if page==5 else "说明与状态")
        if page==5:
            for key,name in (("settingsAppearance","外观与字体"),("settingsHabits","工作习惯"),
                             ("settingsPreview","文字预览"),("settingsDevice","本机状态")):
                bind(key,name,True)
        if page==6:
            bind("engine","GPT-SoVITS v2Pro")
            bind("alternate","GPT-SoVITS v2")
    return result


def menu_contract(tree):
    """直接读取最新版菜单画板，不从旧版布局推算。"""
    nodes = list(walk(tree))
    menu = next(n for n in nodes if n["type"] == "FRAME" and "菜单展开（设计状态示例）" in n["name"])
    result = {}
    for row in menu["children"]:
        key = row["name"].split(" / ")[0]
        if key not in ("v2Pro", "v2", "qwen3-tts", "cosyvoice3"):
            continue
        result["engineRow-"+key] = {"id":row["id"], "expected":{
            "x": menu["x"]+row["x"], "y": menu["y"]+row["y"],
            "w": row["w"], "h": row["h"]}}
    return result

def compare(expected, actual):
    for key, entry in expected.items():
        got = actual.get(key,{})
        for prop, value in entry["expected"].items():
            measured = got.get(prop)
            tolerance = TOL.get(prop,0)
            if type(measured) not in (int,float) or not abs(value-measured)<=tolerance:
                yield dict(key=key,node=entry["id"],property=prop,
                           expected=value,actual=measured,tolerance=tolerance)


def verify(out, base=BASE):
    manifest=json.loads((out/"manifest.json").read_bytes())
    if manifest.get("complete") is not True:
        raise ValueError("Incomplete Windows run")
    failures, boards, menus, not_executed = [], [], [], []
    for width in (1440,1280,960):
        for theme in ("light","dark"):
            for i in range(8):
                path=f"{width}-{theme}/{i}.json"
                raw=(base/path).read_bytes()
                tree=json.loads(raw)
                observed=json.loads((out/path).read_bytes())
                if (observed["width"],observed["height"],observed["theme"],observed["page"],observed["textScale"]) != (
                        tree["w"],tree["h"],theme,i,1):
                    raise ValueError(f"Environment mismatch: {path}")
                expected=contract(tree,i)
                skipped = []
                if i == 3 and observed.get("trainingActive") is False:
                    # 活跃训练控件只有实际有任务时才会显示；不把空闲页
                    # 的缺失计为还原失败，也不冒充已经实机核验。
                    for key in ("trainingStageProgress","trainingStop"):
                        if key not in observed["nodes"]:
                            entry=expected.pop(key)
                            item=dict(board=path,key=key,node=entry["id"],
                                      checks=len(entry["expected"]),
                                      reason="真实空闲训练页；活跃状态由独立组件测试覆盖")
                            skipped.append(item)
                            not_executed.append(item)
                errors=list(compare(expected,observed["nodes"]))
                if i == 6:
                    for alt in range(2):
                        filename=f"{width}-{theme}/menu{alt}.json"
                        menu=json.loads((out/filename).read_bytes())
                        for attr in ("width","height","theme","page","dpr","textScale"):
                            if menu[attr]!=observed[attr]:
                                raise ValueError(f"Environment mismatch: {filename}")
                        rows=menu_contract(json.loads((base / "menus" / f"{width}-{theme}" / ("fallback.json" if alt else "default.json")).read_bytes()))
                        extra=set(menu["nodes"])-set(rows)
                        if extra:
                            raise ValueError(f"Unmapped menu rows: {extra}")
                        diffs=list(compare(rows,menu["nodes"]))
                        failures.extend(dict(board=filename,**e) for e in diffs)
                        menus.append(dict(board=filename,checks=len(rows)*4,failed=len(diffs),targets=rows))
                failures.extend(dict(board=path,**e) for e in errors)
                boards.append(dict(board=path,id=tree["id"],sha256=sha256(raw).hexdigest(),
                                   dpr=observed["dpr"],checks=sum(len(e["expected"]) for e in expected.values()),
                                   failed=len(errors),notExecuted=skipped,targets=expected))
    summary=dict(boards=len(boards),menus=len(menus),checks=sum(b["checks"] for b in boards+menus),failed=len(failures),notExecutedChecks=sum(n["checks"] for n in not_executed))
    report=dict(summary=summary,manifest=manifest,failures=failures,notExecuted=not_executed,boards=boards,menus=menus)
    (out/"report.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf8")
    print(summary,Counter((f["key"],f["property"]) for f in failures).most_common(15))
    return int(bool(failures))


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("out",type=Path)
    p.add_argument("--base",type=Path,default=BASE)
    a=p.parse_args()
    raise SystemExit(verify(a.out,a.base))
