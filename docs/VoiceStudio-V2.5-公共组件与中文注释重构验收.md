# VoiceStudio V2.5 公共组件与中文注释重构验收

日期：2026-12-27。保持最新原生 Figma V2.5 设计、业务功能及接口不变，仅进一步改进自研工程结构和代码说明。

## 一、公共组件真实模块化

公共组件目录为 `frontend/lib/ui/components/`，普通 Dart library imports，不依赖应用 `studio.dart`、不使用 `part of`，支持独立导入、测试和跨页面复用。统一出口为 `studio_components.dart`。

| 文件 | 公开组件 / 能力 | 责任 |
|---|---|---|
| studio_tokens.dart | StudioPalette、StudioLayoutTokens、studioMotion、studioLineHeight、studioShadow | 源自原生设计的颜色、响应式、字体、阴影、时间 |
| studio_button.dart | StudioButton | 主/次按钮、原生图标、按压/悬停/键盘焦点/禁用 |
| studio_panel.dart | StudioPanel、StudioPanelDecoration | 通用卡片/面板、自适应、描边是否占布局空间 |
| studio_badge.dart | StudioBadge | 业务状态徽标，配置文字、行高、尺寸、语义颜色 |
| studio_surface.dart | StudioSurfaceFeedback | 菜单与业务控件的统一被动交互外观 |
| studio_text.dart | StudioText | 通用字体、字号、字重、行高与省略策略 |
| studio_glyph.dart | StudioGlyph | 复用原生 Figma 图标 PNG 及旧图集兼容 |
| studio_feedback.dart | StudioPageTransition、StudioPressFeedback、StudioMenuSurface、StudioSelectionRow、StudioShimmer | 页面淡入、按压、菜单状态、选择行和加载扫光 |
| studio_components.dart | 公共导出入口 | 统一依赖边界 |

共 9 个独立 Dart 文件、11 个公开 Widget。公共面板实际在4个不同业务模块共7处使用；状态徽标在创作、音色、训练、设置4模块实际使用；统一交互外观在不同页面直接复用8处。原有 `btn/txt/glyph` 等轻量适配器仅转发构造公开组件，并提供历史 QA 测量标签、图标映射兼容，不再保存重复 Widget 实现。旧分区页面保持领域专属布局、业务回调及生命周期。

## 二、代码注释规范与覆盖

本轮不局限于新增代码，遍历自研工程的前端、后端、工程宿主、测试脚本、工具及根目录脚本；已有英文自然语言注释及说明性 Python docstring 统一中文。保留代码标识、业务/用户界面字符串、命令、文件路径、第三方许可证、编码和 lint/shebang 指令，不改依赖库及生成缓存。

- 后端 Python/PowerShell：24 文件、99 行英文注释及38个文档字符串；忽略文档字符串后的可执行 AST 与词法序列逐文件一致，PowerShell 非注释行一致。
- 前端测试及自研宿主、构建脚本：10 文件、48行英文注释改为中文；字节级非注释内容保持不变。
- 自研测试及根脚本：19 文件、49行说明/注释；Python AST/词法序列及其它语言非注释行一致。
- Flutter 原有基础模块及少量遗留测试说明由整合阶段继续完成。新增 `tests/code_style_audit.py`，实际扫描107个自研文件、英文自然语言候选0，验证11个公开 Widget 及独立文件边界。该脚本为自然语言候选检查，不修改源码。

后续新建/修改的自研代码注释以中文为默认，必要技术名词、指令及专有标识保留原文。业务模块不重复自行创建等价的通用组件，确有不同的布局/语义才使用专属 Widget。

## 三、回归结果

- Flutter analyze：零问题；87项单元及 Widget 测试全部通过（包括独立组件无应用业务依赖的测试、面板边框占位、反馈状态以及上轮全部84项）。
- Python：21+9=30项全部通过。
- 原生设计资源：48画板、12菜单、38组件集、80SVG、6图片、80本地图标、30公共状态色，零失败。
- Windows 阶段包：48张画板、12菜单，6,912项真实布局/样式/字体检查零失败；24项活跃训练状态因实机空闲而未执行，保持专项 Flutter 测试覆盖。

日志：`runtimes/v25-component-refactor-flutter-final.log`、`runtimes/v25-component-refactor-backend.log`、`runtimes/layout-qa-v25-components/report.json`。无截图估值、无容差扩大，未进行 Git commit 或 push。

## 四、部署及模型能力回归

正式发布入口 `desktop/VoiceStudio.exe` 已部署重构版，102 个发布文件与通过阶段验收的文件逐一 SHA-256 一致。app.so SHA-256 `8d30f09fa18a2797218cc92fb1079ff48a31f9c09219e10b9d2658d3155a645a`；旧正式包备份至 `runtimes/desktop.before-components-20261227-141013`。部署记录 `runtimes/v25-components-deployment.json`。

后端源码注释会参与既有模型能力指纹，单纯修改注释也会使旧验证失效。为保留真实业务可用性，使用原有隔离 SAPI 合成素材和现成官方测试脚本依次复验，而非直接修改标志。Qwen3-TTS 与 CosyVoice3 的参考克隆、真实 CUDA 局部训练和独立检查点重新加载均通过，原脚本在真实验证后更新标记。

| 引擎 | 参考音频/耗时 | 实际优化 | 训练峰值显存（保留） | 训练+独立重新加载 |
|---|---|---|---|---|
| Qwen3-TTS 0.6B | 14.88s / 65.80s | 2步，144,721,664参数，哈希变化 | 3.338 GiB | 87.88s，24kHz |
| CosyVoice3 0.5B | 15.52s / 36.50s | 6步，20,970,240参数，哈希变化 | 1.473 GiB | 68.04s，24kHz |

真实后端 `engine_catalog()` 回读：v2Pro、v2、Qwen3-TTS、CosyVoice3 全部 ready/inference/reference/training=True；Qwen/Cosy 的训练验证标志均 True，Qwen自然语气限制与 Cosy 逐段参考能力未变。旧 v2 的历史 trainingVerified=False 状态未改变。验证标记位于 `runtimes/engine-ready/`，全程隔离合成音频，不使用真人素材；实测不是对真人音色相似度或语气质量作出保证。

正式发布路径的独立 Windows 复验也已完成：48 张画板、12 菜单、6,912 项实际布局检查全部通过，失败0；24个训练活动态因实机真实空闲未执行，专项组件测试通过。原生 HWND 客户区、窗口拖动、最大化、恢复及缩放命中测试通过。证据 `runtimes/layout-qa-v25-components-deployed/report.json` 与 `runtimes/v25-components-window.log`。
