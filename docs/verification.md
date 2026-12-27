# 运行记录与开发说明

## 本机验证

Windows 10 Pro、RTX 4060 Laptop 8 GiB、Python 3.11.6、PyTorch 2.5.1+cu124、Flutter 3.10.6。因本机没有 Visual Studio C++ 工具链，使用系统 .NET Framework 的 C# 编译器创建 WinForms 窗口，调用 Flutter Windows 引擎的 C ABI 嵌入 AOT 客户端。六个页面使用 Dart 和 Flutter 绘制。无需更换全局 Flutter SDK。

| 检查项 | 本次结果 |
|---|---|
| 启动与页面 | 编译版使用独立测试库启动与退出，渲染 1280 × 800、960 × 600 窗口，另测空白库。Flutter 组件测试覆盖多行粘贴、切换页面、新建音色 |
| 首次显示 | 用 [原生窗口测试](../tests/window.py) 启动编译版，不触发缩放。修复前 Flutter 子窗口左上角在主窗口客户区的 (32767, 32767)。修复后 1280 × 800 和 960 × 600 两种尺寸均从 (0, 0) 开始，子窗口完整覆盖客户区 |
| 标题栏 | 使用独立临时库向测试窗口发送原生鼠标消息，实测从品牌名拖动后窗口向右 32 像素、向下 14 像素，再从顶栏空白处拖回原位。检查菜单、窗口按钮、编辑区和边缘的命中结果，以及双击最大化、还原和从最大化状态拖下 |
| 界面和动效 | [组件测试](../frontend/test/workspace_test.dart) 检查编辑器字体、选中段落、搜索清空、静音恢复、菜单箭头和减少动画模式。用模拟播放状态检查播放图标的中间帧、暂停恢复和编辑器状态保留 |
| 亮暗模式 | [主题测试](../frontend/test/appearance_test.dart) 覆盖标题栏和设置页切换、文稿与编辑器状态保留、弹窗、重启读取、恢复默认和模拟系统主题变化。正文、次级文字、强调文字在普通背景、选中行和工具栏上的对比度，以及主按钮文字对比度均达到 4.5 比 1 |
| 字体和字号 | 使用本机字体名称列表。测试按中英文名称过滤、字号步进和下拉选择、重启读取、无效设置回退和仅重置字体。960 × 600 下渲染 MiSans 12 px 亮色版、微软雅黑 UI 18 px 暗色版 |
| 设备 | CUDA 张量分配通过。应用启动样本中，窗口进程约 113 至 124 MiB，Python 服务进程合计约 96 至 101 MiB |
| 导入与合成 | Windows 系统合成的 8.53 秒普通话录音经 FFmpeg 处理、Paraformer 转写。两段 v2Pro 合成输出 7.62 秒、32 kHz 单声道 WAV，冷启动至完成约 17 秒。重生成第二段后第一段 PCM 逐样本相同 |
| 备用引擎 | v2 另行生成 32 kHz WAV。v2Pro 与 v2 的推理显存分配峰值约为 1.67 和 1.51 GiB |
| 训练 | 用重复系统合成音做工程测试，v2Pro 各 1 轮。实际测试停止、重启已停任务、权重保存、重载试听与版本回退。SoVITS 和 GPT 阶段的 PyTorch 显存分配峰值约 3.46 和 2.31 GiB |
| 资源余量 | 本轮训练子进程工作集采样峰值约 4.28 GiB，整机空闲显存采样最低约 1.71 GiB |
| 校验 | 三条测试输出转写与输入中文一致，忽略标点。未做真实人声相似度、自然度或多情绪盲测。未用个人录音，也未启用麦克风做真人实录 |
| 访问控制 | 无令牌请求返回 403，持有本次令牌的请求可用。撤销授权后导出被阻止。测试覆盖低资源拒绝启动、基础质量检测及音频切分合并 |

本轮实测仅代表当时的设备状态和这些短样本。任务进程的 PyTorch 分配统计不包含全部驱动开销。终止和恢复测试是在特征提取阶段执行，未验证任意时刻断电恢复。Windows 桌面自动化工具超时，画面通过应用内渲染测试检查。系统文件选择器、拖放和真实麦克风录制没有逐项手工验收。播放设备以应用内音量零测试，未改动系统音量。

## 负载限制

- Python 端不常驻模型。推理、训练、ASR 采用单任务互斥。不同阶段使用不同子进程，Windows Job Object 限制工作进程组提交内存 16 GiB，进程优先级低于正常，最多使用 6 个逻辑处理器且不超过可用数的三分之一。数值库默认 3 线程，训练 batch 为 1，关闭额外数据加载进程。训练批次间有短暂让步。
- CUDA 分配预算取总显存的 60%、当前空闲显存减 1.5 GiB、4.5 GiB 三者中最小值。预算低于合成 2.1 GiB 或训练 3 GiB 时拒绝启动。可用物理内存不足 10 GiB 时不启动模型任务。
- 每秒检查可用内存与显存。运行中可用内存低于 6 GiB，或 CUDA 任务期间全机空闲显存低于 1 GiB，会停止当前任务。只处理本应用子进程。该策略限制显存与并发，GPU 的瞬时计算利用率仍可能升高。
- 训练前要求所在磁盘可用至少 50 GiB。单个导入源最多 512 MB、1 小时。项目内模型和运行时合计约 8.3 GiB，训练和个人数据另计。

## 源码和复现

启动时先将 Flutter 视图挂到主窗口，再立即按客户区大小定位。主窗口在创建视图前已确定尺寸，首次打开可能没有后续的 Resize 事件。应用内截图只验证 Flutter 的绘制结果，窗口位置由单独的原生测试检查。设置不同的 `VS_HOME` 目录可隔离测试库和默认库，同一路径仍限制为一个实例。

标题栏由 [Flutter 布局](../frontend/lib/platform/window.dart) 提供物理像素边界，鼠标捕获和窗口移动由 Windows 宿主线程处理。弹出菜单和对话框时暂停标题栏拖动。应用内文字及波形刻度默认使用本机打包的 HarmonyOS Sans SC。宿主只枚举字体名称，[字体选择器](../frontend/lib/ui/typography.dart) 在滚动时按需绘制可见的字体样例。选择其他字体后，缺字时优先用 HarmonyOS Sans SC 补齐。原生文件选择器和系统消息框沿用 Windows 字体。对外分发前需另行核对字体许可。

界面使用内置图像生成工具制作的 [25 个透明图标](../frontend/assets/icons/studio.png)，保留了[生成提示词](icon-prompt.txt)。[图标绘制](../frontend/lib/ui/glyphs.dart) 在启动时将整张图集解码一次并缩至 627 × 627，按源矩形取图、按主题着色。播放暂停的矢量动画和窗口控制按钮保留内置图标。运行时不需要联网生成图标。主题和外观控件见 [appearance.dart](../frontend/lib/ui/appearance.dart)。

- [客户端](../frontend/lib/main.dart) 使用 Flutter 与原生 [Windows 窗口](../frontend/host.cs)。[本地服务](../backend/server.py) 只绑定 127.0.0.1 随机端口，启动凭证通过进程管道传递。前端轮询轻量状态。数据索引和草稿使用 SQLite，音频另存为文件。
- [音频处理](../backend/media/audio.py)、[业务逻辑](../backend/services/studio.py)、[资源限制和训练适配](../backend/tasks/jobs.py)、[推理及离线转写](../backend/worker.py)。
- [GPT-SoVITS 上游源码](https://github.com/RVC-Boss/GPT-SoVITS/tree/6d51ffceafbf240145619af4c92408a6e54b7924) 固定修订版。原许可见 [LICENSE](../runtimes/GPT-SoVITS-main/LICENSE)。[准备脚本](../backend/tools/prepare.py) 对项目内副本处理单卡采样、低并发数据加载、批次间隔、jieba 兼容及去除 Gradio 界面依赖。
- [语音权重](https://huggingface.co/lj1995/GPT-SoVITS) 和 [中文转写](https://huggingface.co/csukuangfj/sherpa-onnx-paraformer-zh-2023-09-14) 的文件版本与摘要在 [weights.json](../backend/tools/weights.json) 和 [asr.json](../backend/tools/asr.json)。G2PW 的 SHA-256 固定在准备脚本。FFmpeg 来自项目虚拟环境的 imageio-ffmpeg。外部分发前应分别核对第三方依赖与模型的许可。
- 正常启动无需以下命令。仅在重建或修复时，从当前项目根目录使用 PowerShell 7。准备独立环境需要 Python 3.11 x64 与已缓存 Windows 引擎的 Flutter 3.10.6。脚本在当前进程中使用可选代理，关闭终端后失效。

```powershell
# 使用现有运行时，仅重编译界面
.\build.ps1

# 从源代码恢复运行时、校验模型并构建，联网时可选此命令
.\setup.ps1 -ProxyPort 7897
```

回归命令如下。训练测试需要 CUDA 与额外磁盘空间。最后两个集成测试使用临时音色库。

```powershell
$py = '.\runtimes\py\Scripts\python.exe'
& $py -m unittest discover -v -s backend/tests
dart tests/session.dart
Push-Location frontend
flutter --no-version-check test --no-pub
Pop-Location
& $py tests\window.py
$env:VS_COMPACT_TEST = '1'
try { & $py tests\window.py } finally { Remove-Item Env:VS_COMPACT_TEST }
.\tests\fixture.ps1
& $py tests\render.py
& $py tests\render.py --dark
& $py tests\flow.py
& $py tests\training.py
```


> 2026-12-27 结构化校准与工程目录分组验收：[VoiceStudio-V2.4-结构化校准与工程分组验收](VoiceStudio-V2.4-结构化校准与工程分组验收.md)。

### V2.5 原生设计落地

已完成六业务模块 Flutter 落地，共用按钮、状态、面板、响应式令牌及原资源统一管理，代码注释采用中文。详情见 [V2.5 原生设计落地与验收](./VoiceStudio-V2.5-原生设计落地与验收.md)，与唯一最新 Figma 稿对应；真实业务数据和模型训练不模拟。

### 公共组件与全自研源码中文注释（V2.5）

公共组件目录 `frontend/lib/ui/components/` 作为独立 Dart library，不依赖应用 `part`，公开通用按钮、面板、状态徽标、文字、图标及交互动效；业务专属功能仍按模块组织。新增/修改代码中的自然语言说明统一中文，保留技术指令和业务值。详见 [公共组件与中文注释重构验收](./VoiceStudio-V2.5-公共组件与中文注释重构验收.md)。
