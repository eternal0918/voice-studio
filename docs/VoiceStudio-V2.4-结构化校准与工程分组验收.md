# VoiceStudio V2.4 结构化校准与工程分组验收

日期：2026-12-27；续接原 Voice Studio 会话中因额度中断的任务。对应[产品需求](VoiceStudio-产品需求文档-PRD.md)、[详细设计](VoiceStudio-详细设计文档.md)、[V2.4 多引擎验收](VoiceStudio-V2.4-多引擎实现与验收.md)。

## 1. 范围与设计来源

- Windows 桌面 Flutter，保留现有语音业务、四引擎能力、历史及用户主题/字体/字号/模型配置，不改变模型权重与实际用户库。
- 复用原会话已导出的 48 份 Figma 本地结构化画板 JSON (`runtimes/figma-baseline/<宽度>-<主题>/<0–7>.json`)。原生 Figma V2.4 的多引擎菜单设计源为同级设计预览目录中的 `Figma/多引擎V2.4/code.js` 和 `VoiceStudio-Desktop-V2.4-multi-engine.fig`；菜单几何由插件规则独立转换，非新的 Figma MCP 调用或云端导出。
- 核对 Figma JSON SHA-256 与已有报告全部一致；最终 staging app.so 与布局采集 manifest 的 SHA-256 一致，且构建时间不早于本轮最后 Dart 源文件修改。未重新扫全量设计或依赖，不执行截图比对。

## 2. 按职责分组

| 目录 | 职责 |
|---|---|
| `frontend/lib/main.dart` | Flutter 启动入口 |
| `frontend/lib/app/` | 应用外壳、页面路由与共享状态 |
| `frontend/lib/data/`、`platform/` | 后端 API 客户端、Windows 窗口适配 |
| `frontend/lib/ui/` | 主题、设计 Token、控件、图标、字体 |
| `frontend/lib/features/` | editor / voices / dataset / training / history / settings |
| `frontend/lib/qa/` | 仅测试模式启用的 RenderBox、文本与装饰采集 |
| `backend/server.py`、`worker.py` | HTTP / 独立 worker 入口 |
| `backend/services/`、`media/`、`tasks/` | 业务状态、音频、任务与资源保护 |
| `backend/engines/`、`tools/`、`tests/` | 模型适配、安装工具、回归 |

旧引用已同步更新到现行路径；保留启动脚本和 API 契约。

## 3. 结构化运行时验收

采集由 `frontend/lib/qa/layout_probe.dart` 和 `tests/layout_matrix.py` 实现；仅在隔离的 `VS_RENDER_TEST` + `VS_LAYOUT_TEST` 环境启用，不采集真实用户内容。`tests/layout_check.py` 从设计节点生成预期属性，与 Windows 运行时实际值比较，不依赖截图推断。实际测试逻辑窗口 1440×960、1280×800、960×600，每种亮/暗模式；DPR=1.25，textScale=1，测试字体 HarmonyOS Sans SC，基础 14 px。8 个画板状态 × 6 个组合，另 12 个默认/备用引擎菜单状态。

| 结果 | 数值 |
|---|---:|
| 原会话首轮已报告 | 4,128 项 / 216 项差异（历史记录） |
| 最终 staging 画板 | 48 |
| 菜单 | 12 |
| 验收属性总数 | 4632 |
| 超容差/缺失属性 | 0 |

校准包括主题切换样式、窄屏语音文稿与语气按钮、训练栏、设置页分栏/空间不足时设备资源信息、音色选择器、局部重生成的文字与图标以及多引擎菜单；布局、文字字号/行高/字重、颜色、圆角、描边按合同检查。实际统计：color=150, fill=102, fontSize=174, h=864, lineHeight=174, radius=102, stroke=102, strokeWidth=102, w=912, weight=174, x=912, y=864。容差：位置 ≤1 逻辑 px、宽高 ≤0.5 逻辑 px，行高 1e-6，其他数值精确。菜单几何依据 V2.4 本地原生补稿的规则；不把菜单示意状态当作模型真实状态。

已知设计偏离：按既有 PRD 保留用户可配置字体与默认 HarmonyOS Sans SC，设计原字体 Noto Sans SC / Inter 可在应用中选择设计稿字体选项。字体族、字形栅格化、可视化素材逐像素以及完整一万余设计节点未全量比较，不能把零超容差描述为像素级 1:1。Windows 原生系统窗口控件保留；其他字体/字号、其他 DPI 和所有业务动态数据状态未在此 48+12 矩阵穷举。未进行截图、Pixel Diff 或 Golden 验收，也不虚报节省额度。

证据：`runtimes/layout-qa/manifest.json`、`report.json`，对应每个画板/菜单测量 JSON，报告含设计节点 ID、源文件 SHA-256、实际 DPR、属性合同和失败列表。最终 staging `app.so` SHA-256：`a29e51b025f16e1797ab91bdb48141fcea0a1e2aa6c54e13b551faba504309d4`。

## 4. 当前回归

- Flutter 静态分析：无问题；68 项测试通过，包含窄屏设置显存显示、响应式和多引擎业务。
- Python：项目 21 + backend 9 = 30 项测试通过。
- Windows staging 原生窗口：拖拽、交互命中、最大化/恢复、Flutter 客户区填充通过。
- 原 GPT-SoVITS v2Pro 实机完整业务链：合成测试音导入/转写、两段 CUDA 合成、导出 AI 标记、局部重生成不改变前段、撤销授权与删除测试数据通过；原段峰值 1.67 GiB；独立临时库，不接触用户录音。
- Qwen3-TTS 和 CosyVoice3：在公共 worker 路由中使用独立 Windows SAPI 合成参考、同一段中文/English 混读实机 CUDA 重测通过，分别输出 4.080 秒 / 4.400 秒、24 kHz；峰值 reserved 分别 2.592 / 1.877 GiB，证据 `runtimes/qa-final-engine-route/`（JSON、WAV）。未覆盖两模型的再次完整训练，仅保持此前已通过的训练资质。
- Dart / Python 生产会话验证通过：实际本机 HTTP 服务和客户端，在独立临时库往返读写并正常退出。
- 最终正式包独立重新采集 48 个画板及 12 个菜单，4,632 项属性检查，零超容差或缺失，和 staging 的构建指纹一致。

## 5. 可重复执行

项目根目录 PowerShell：

```powershell
& .\frontend\build.ps1 -Stage
& .\runtimes\py\Scripts\python.exe -B tests/layout_matrix.py
& .\runtimes\py\Scripts\python.exe -B tests/layout_check.py runtimes/layout-qa
# 正式包独立验证（避免覆盖 staging 证据）
& .\runtimes\py\Scripts\python.exe -B tests/layout_matrix.py --deployed --out runtimes/layout-qa-deployed
```

本地自动验收输出摘要与失败项；相同构建和 fixture 的报告可复用，代码或基准改变须复测。无新的训练质量承诺。

## 6. 最终部署与独立实测

- 本机发布时间 2026-12-27 12:32:38，已替换为正式目录 `desktop/VoiceStudio.exe`，逐个校验 102 个发布文件 SHA-256 一致。保留旧版备份 `runtimes/desktop.before-calibration-20261227-123237`。
- 正式包独立矩阵验收：48 画板、12 菜单、4,632 属性、0 失败，见 `runtimes/layout-qa-deployed/report.json`、`manifest.json` 和实测数据；构建 SHA 与 staging 完全一致。
- 示例：960×600 暗色创作界面的右上第三个语气按钮 `tone02`，设计节点 `8:35891`，Figma x=832.333, y=336.000, w=92.667, h=30.000；正式包实测 x=832.333, y=336.000, w=92.667, h=30.000 逻辑 px。原窄屏语气按钮几何与设计一致（文本实际可见性仍由相应响应式测试验证，并非像素证明）。
- 发布时能力目录复核：四引擎 reference/训练入口皆可用；v2Pro、Qwen、Cosy 的既有真实训练验证有效，v2 保留旧训练入口未单独做完整训练复验。无默认切换、无 Git 提交或推送；正式数据未写入。
