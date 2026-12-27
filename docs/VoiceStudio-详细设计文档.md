# VoiceStudio 详细设计文档（SDD）

| 项目 | 内容 |
|---|---|
| 文档版本 | V1.6（双新引擎适配、训练与兼容设计） |
| 日期 | 2026-12-26 |
| 产品 / 仓库 | VoiceStudio / voice-studio |
| 目标 | Windows x64 本地语音创作，Flutter UI，高刷新率与本机资源约束 |
| 源码基线 | master @ c4adaab |
| 需求 | [PRD](VoiceStudio-产品需求文档-PRD.md) |
| 资料 | [需求与设计资料索引](需求与设计资料索引.md)、[模块与接口约定](modules.md)、[运行记录](verification.md)、[多引擎选型与验收](VoiceStudio-多引擎选型与验收.md) |
| 视觉依据 | [设计稿索引](../../VoiceStudio-设计预览/设计稿索引.md)、本机 Figma V2.2 自适应稿（历史版本，已清理）、V2.1 历史基准（历史版本，已清理） |

**边界说明**：B 表示源码基线，T 表示本轮目标设计（尚待实现与验收），C 表示候选。本设计优先复用现有功能、宿主和数据结构，避免引入仅为架构美观而无实际需要的服务、数据库迁移、重型状态管理或全局 SDK 更新。本机验收数据引用现有记录；撰写本文件未执行新训练、模型下载、应用重构或帧率测试。

**V1.1 修订记录（2026-12-26）**：本版按 Figma V2.1 同步六页、设置子页、加载及关键业务状态的可读性、排版与交互设计。保留 V1.0 的业务契约、API、数据结构、资源预算和源码基线；本机 Figma 副本与旧 V2 同存，在线同步未确认。

**V1.2 修订记录（2026-12-26）**：保留 1440×960 V2.1 主稿，另增 1280×800、960×600 两档共32张响应式可编辑画板。前端模块与公共外壳按同一断点落实；兼容的录音原名字段 sourceName 不改变内部唯一身份、数据表和接口路径。实现证据及未验收项见 [V2.2 实现与验收](VoiceStudio-V2.2-实现与验收.md)。

**V1.3 修订记录（2026-12-26）**：取消固定用户文稿段数和字数上限，增加后端最多 64 个 Unicode 码点的内部小段、分批合成/拼接与验收设计。保留用户段落、语气、语速、停顿、候选及标记语义；录音转写 180 字上限、既有接口和数据结构兼容要求不变。本修订新增要求与测试计划，不声明新增长文运行结果。

> V1.4 修订记录（2026-12-27）：按本机 Figma 实际 PNG、节点坐标、自动布局属性及 Dev Mode CSS 重新对照六模块及设置子页，精确映射边距、颜色、内描边、字号、行高和实例图标。保留 Flutter、真实业务状态、现有字体偏好及 Windows 窗口控制；长文内部切分实现为 64 Unicode 码点硬上限，不再拒绝超过原 160 字或 100 段的文稿。空白行按自然分段间隔处理，非空正文逐字保留。具体构建、测试结果及未验收边界详见 [V2.3 视觉与长文验收](VoiceStudio-V2.3-视觉与长文验收.md)。

**V1.5 修订记录（2026-12-27）**：按用户要求将创作文稿从历史中文限定扩展到中文、纯英文和中英混读；沿用 GPT-SoVITS v2/v2Pro，按实际文本自动选合成语种，保留长文内部安全上限、英文词边界、原用户段落参数及候选语义。数据集的录音转写/训练语言仍为中文，180 字校对限额不改；新增多语言真实本机 GPU 与发音/口音验收计划，不声明未经验证的多语种训练或质量结果。

**V1.6 修订记录（2026-12-27）**：新增 Qwen3-TTS-12Hz-0.6B-Base 和 Fun-CosyVoice3-0.5B-2512 双引擎目标，保留 GPT-SoVITS v2Pro/v2 历史模型与数据兼容。现有默认偏好不自动覆盖；引擎独立本机环境与能力门槛；参考克隆不等于训练，真实权重更新、独立检查点、原引擎重载和留出试听后才登记训练版。新增能力、性能与训练结果未由历史记录推定，按 AT-13/14/15 如实验收。

## 1. 技术选型与环境（B）

| 层 | 现有技术 | 设计决策 |
|---|---|---|
| UI | Dart 3 / Flutter 3.10.6；AOT；仅 Flutter 基础依赖及 flutter_test | 保持项目现有 SDK；先测高刷新率瓶颈，确有必要才按项目隔离升级 |
| Windows 宿主 | C# .NET Framework WinForms + Flutter Windows C ABI，PerMonitor DPI 感知 | 继续处理窗口和宿主生命周期；如呈现受限先定位宿主/引擎/驱动链路 |
| 本地服务 | Python 3.11.6 + FastAPI / Uvicorn | 单进程 HTTP 服务，127.0.0.1 随机端口；临时 Bearer 令牌 |
| 推理与训练 | PyTorch 2.5.1+cu124、GPT-SoVITS v2Pro/v2（B） | V1.6 新增 Qwen3-TTS 0.6B-Base / Fun-CosyVoice3 0.5B（T）；各引擎独立运行时与离线模型资源，保持现有默认设置，真实训练版本绑定引擎；CUDA 不可用或预算不足显式失败 |
| ASR 与音频 | Sherpa ONNX Paraformer CPU、FFmpeg、soundfile、sounddevice | 录音数据本地处理；不依赖外部转写或云端推理 |
| 存储 | SQLite（2 张 JSON 表）+ 本机目录 | 优先兼容当前 schema；逻辑实体不等于物理表，按需要增量演进 |
| 目标硬件 | Ryzen 9 7945HX、RTX 4060 Laptop 8 GiB、64 GB RAM、本机报告 240 Hz | 真实显存余量和窗口所在屏刷新能力动态测量；静止减负、训练串行 |

模型固定来源见 [运行记录](verification.md) 与 [依赖锁](../backend/requirements.lock.txt)、[GPU 依赖](../backend/gpu.txt)、[权重清单](../backend/tools/weights.json)、[ASR 清单](../backend/tools/asr.json)、[准备脚本](../backend/tools/prepare.py)。GPT-SoVITS 既有上游修订版为 6d51ffceafbf240145619af4c92408a6e54b7924；部署时核对实际安装目录，不能仅依据文档假定生效。首次初始化联网，业务运行离线；新增引擎单独锁定修订、文件清单/hash、执行环境与依赖，不覆盖历史运行时。

## 2. 系统总体架构

```mermaid
flowchart LR
    U["使用者"]
    UI["Flutter UI<br/>六个业务页 / 共享组件"]
    HOST["Windows WinForms 宿主<br/>窗口、DPI、文件选择、生命周期"]
    API["127.0.0.1 FastAPI<br/>临时 Token"]
    S["Studio 业务控制器<br/>授权、状态、历史、任务"]
    DB[("SQLite<br/>studio / draft")]
    F[("应用数据目录<br/>录音、权重、输出")]
    P["任务工作进程<br/>Job Object / 取消 / 资源保护"]
    A["CPU ASR / FFmpeg"]
    G["CUDA 引擎适配层<br/>GPT-SoVITS v2Pro/v2（B）<br/>Qwen3-TTS / CosyVoice3（T）"]
    M[("项目 models / runtimes")]
    U --> UI
    HOST --> UI
    HOST -->|"启动 / stdin / stdout"| API
    UI -->|"StudioClient HTTP"| API
    API --> S
    S --> DB
    S --> F
    S -->|"单重任务"| P
    P --> A
    P --> G
    A --> F
    G --> F
    M --> P
```

**模块边界**：

- 宿主管窗口和进程，不重复实现授权、训练、音频业务逻辑。
- Flutter 只通过 StudioClient 与本地服务交换业务 JSON，不直接读取数据库、调用训练脚本或擅自操作用户素材。
- Studio 是业务状态唯一写入者；锁内校验、创建任务、提交持久化；耗时任务在锁外运行并可取消。
- 模型进程按阶段创建，不为每个页面常驻模型。ASR 与训练/合成不与其他重任务并发。
- 文件由服务按音色和任务归属管理；独立导出属于用户，后续音色删除不回溯。

### 2.1 项目结构与职责

```text
voice-studio/
  frontend/
    host.cs            # WinForms 宿主、文件选择、进程启停
    lib/
      main.dart        # 六页导航、全局业务状态、轮询和草稿
      studio_client.dart
      window.dart      # 自定义顶栏、窗口命令
      editor.dart      # 文稿及选中段落控制
      pages.dart       # 共享搜索、列、区块帮助方法
      voice_page.dart  # 音色
      dataset_page.dart # 数据集
      training_page.dart # 训练
      history_page.dart # 历史
      settings_page.dart # 通用、引擎、存储
      player.dart      # 波形、播放、游标
      controls.dart    # 通用控件、动效和进度
      appearance.dart  # 亮暗/系统主题
      typography.dart  # 本机字体和字号
      glyphs.dart      # 图标与绘制
    test/
    build.ps1
  backend/
    server.py          # 回环 HTTP、会话与关闭
    studio.py          # 状态、授权、数据持久化、任务提交
    audio.py           # 录音、切分、合并、波形、音频拼接
    jobs.py            # 资源预算、工作进程、训练阶段
    worker.py          # ASR / CUDA 确认 / 推理和训练
    tools/             # 初始化与依赖清单
    tests/
  models/              # 本地大文件，不纳入普通 Git 提交
  runtimes/            # Python、引擎与大文件运行时
  desktop/             # 本地发布目录
  docs/
  tests/               # 联调、进程、窗口、模型回归
  setup.ps1 / build.ps1
```

现有详细入口见 [modules.md](modules.md)。旧版文档即使使用 VoiceStudio 目录名，当前实际仓库根为 voice-studio，内部路径相对仓库根解析。缓存和构建文件可在必要时按现有构建脚本重新生成，不应修改或重新下载已验证权重。外部相邻的设计预览和历史方案是本机归档资料，不一定随 Git 克隆获得；以 [需求索引](需求与设计资料索引.md) 指向的已授权资料为准，不将外部素材无授权复制入仓库。

## 3. 启动、窗口与 UI 架构（UX-01）

### 3.1 宿主启动时序（B）

```mermaid
sequenceDiagram
    participant H as Windows 宿主
    participant S as Python 服务
    participant F as Flutter UI
    H->>H: 解析工程根 / VS_HOME，检查单实例 Mutex
    H->>S: 启动 runtimes/py 中的 Python
    H->>S: stdin 写入随机 Token
    S->>S: 初始化 SQLite，绑定 127.0.0.1:0
    S-->>H: stdout 首行返回随机端口
    H->>H: 设置 VS_PORT / VS_TOKEN
    H->>F: 创建 Flutter 引擎并挂载客户区
    F->>S: GET /status、POST state
    S-->>F: job / player / hw / state
    F->>F: 逐区显示已就绪内容（T）
    H->>S: 关闭 stdin，触发 cancel / shutdown
    S->>S: 退出工作进程、关闭音频与数据库
```

启动异常写入应用数据目录 startup.log；失败时不显示虚假数据。开发时 VS_HOME 使用独立临时目录，基线同一路径限制单实例。窗口原生消息依据物理像素，Flutter 内逻辑像素与 devicePixelRatio 转换；尺寸变化、跨屏、WndProc、捕获拖动与弹窗命中遵循现有 host.cs / window.dart。既有白屏修复是 Flutter 子窗口从 (0,0) 覆盖客户区，需保留回归测试。宿主和 Flutter 销毁时取消定时器、泄漏监听、关闭 HTTP 连接；实际疾速启动优化不能突破真实服务初始化。

### 3.2 前端状态分层（B → T）

B：main.dart 中 _Studio 持有业务快照、当前草稿、选中音色/片段/历史、页面、播放、任务与外观；StudioClient 请求 HTTP；支持测试注入 api。当前播放轮询约 160 ms、忙时约 650 ms、空闲约 1400 ms；草稿编辑 400 ms 防抖持久化。连接超时 4 s、响应等待 25 s，直连回环地址不经代理。

T：在不依赖新重型框架的前提下，将状态按职责拆为可测试的小对象（设计名，不表示已有类）：

| 状态域 | 持有 | 刷新边界 |
|---|---|---|
| StudioSession | API、服务可用性、全局 revision、请求错误 | 本地连接/断开、重启 |
| LibraryState | 音色、片段、版本、历史、授权、目录 | 业务成功或 revision 变化；不随每一帧刷新 |
| DraftState | 文稿 ID、段落 ID、内容 revision、选中段、当前已采用 take | 每次编辑只更新相关编辑区；400 ms 防抖或显式持久化 |
| JobState | jobId、phase、stageProgress、confirmed counters、cancelRequested、error/result | 同 jobId 的状态事件；禁止旧事件覆盖 |
| PlayerState | audioId、position、duration、isSeeking、marks | 游标局部刷新；不影响文稿编辑/图像解码 |
| AppearanceState | theme、font、baseSize、reduceMotion、dpi | 改动时局部更新；持久化现有设置 |
| SectionLoadState | 每区 idle/loading/ready/empty/error、attemptId | 分批就绪替换、错误重试独立执行 |

首版继续支持单一当前 GET/POST API 和轮询；可利用各域 notifier、局部 setState、ValueListenableBuilder、RepaintBoundary 等轻量实现。无需为高刷改成 240 Hz 请求、无需初期改用 WebSocket。若当前 160 ms 播放采样造成可感知游标跳跃，帧调度内做时间插值并周期对齐真实位置；暂停、拖动、切换文件时停止外推。

### 3.3 外观、布局、组件（T）

最新 Figma V2.1 的六页明暗基准为 1440×960；本地 [设计稿索引](../../VoiceStudio-设计预览/设计稿索引.md) 给出 24 个画板及节点 ID，实际编辑基准为 本机 Figma V2.2 自适应稿（历史版本，已清理）、V2.1 历史基准（历史版本，已清理）。以下颜色仍来自离线演示的实际 CSS 变量，不是当前 Flutter ThemeData 数值，也不宣称与 Figma 最终变量逐项完全一致。迁移时通过最新 .fig 核对最终色值并校验对比度。

| 语义 Token | 浅色原型 | 深色原型 |
|---|---|---|
| page / surface | #FFFFFF | #18191C |
| sidebar | #FAFAFA | #141518 |
| textPrimary | #141519 | #F3F4F6 |
| textSecondary | #696C72 | #A3A6AF |
| outline | #E4E5E7 | #34363C |
| hover | #EEEEF0 | #26282E |
| subtleSurface | #F3F3F5 | #25262B |
| skeletonBase / shine | #EDEEF0 / #FCFCFD | #292B30 / #393B42 |
| accent | #4065E7 | #9EB4FF |
| selectedSurface | #EEF3FF | #233250 |
| success | #198458 | #77D7AC |
| warning | #AE6814 | #FBBE74 |

以 semantic ColorScheme / ThemeExtension 为单一来源；避免散落硬编码色值。设计样式的卡片尺寸、内边距和圆角按最新设计稿核对，不在交互不成熟时引入过多视觉装饰。排版保持应用默认 HarmonyOS Sans SC 14 逻辑 px，12～18 px 可配置；设计稿 Noto Sans SC/Inter 为设计素材参考，缺字回退和字号比例以当前应用约束为准。目标 4.5:1 文本和主要按钮对比度。图标继续复用受授权资源，最终分发核对 Lucide、字体与封面许可；图像素材按显示尺寸解码，不默认云端取图。

| 组件 | 当下入口 | 目标职责 |
|---|---|---|
| AppShell / SideNav / WindowBar | main.dart、window.dart | 左侧主导航、顶栏状态、主题和窗口控件、键盘焦点；导航切换保存状态 |
| StatusPill / JobIndicator | main.dart、pages.dart | 以 jobId 和真实状态展示 CUDA、任务、停止；不误用示例 GPU 数字 |
| ParagraphRow / ParameterInspector | editor.dart | 唯一段落 ID、文本、语气/参考/语速/停顿、单段试听及候选操作；正文基于实际字体测量，候选状态、已采用音频提示和候选操作彼此独立，元信息与更多操作不重叠 |
| WaveformView / Playhead | player.dart | 波形底图与实时游标分层；按 marks 映射时间，拖动与当前段联动 |
| VoiceCard / VoiceTable | pages.dart | 版本、授权、试听、状态；封面异步独立加载；无授权时禁用具体操作；信息区与加载骨架统一约束，标题、标签、时长和操作按可用空间布局 |
| DatasetTable / ClipInspector | pages.dart | 样本质检、文本校对、切分合并和状态过滤；选区波形独立显示；表格列对齐，转写正文自然换行或编辑滚动，状态和校对操作完整可见 |
| TrainMonitor / Progress | pages.dart、controls.dart | 准备/阶段/不可计量/可计量/终止状态，不把轮内 100% 当最终成功；样本信息和设备/恢复说明按内容测量行高，无裁切 |
| HistoryList / ExportActions | pages.dart | 历史时间分组、失效提示、复用参数、导出；日期组中四区均对齐，常规标题完整显示，异常状态保留可读说明 |
| SectionSkeleton / CoverReveal | controls.dart（拟补） | 布局等尺寸占位、真实进度、图片 14→0 px 模糊；可终止、支持减少动画；保持真实卡片边界，分区说明按内容行高，不因加载切换挤占控制 |
| SettingsPanels | appearance.dart、typography.dart、pages.dart | 通用/引擎/存储配置、自然换行及长路径适配；不裁切有效性、安全与资源说明 |
| ErrorEmptyState | main.dart、pages.dart（拟收敛） | 区分空、加载、错误、失联，保留已加载区，重试入口一致；状态正文完整显示，确保下一步及取消按钮可达 |

响应式布局验证 1440×960、1280×800、960×600；优先压缩次要区或其滚动容器，关键主操作、编辑区、取消入口不得被遮住。原生文件对话框遵循 Windows 字体；自定义窗口拖动需避免抢占菜单和文字编辑。

#### 3.3.1 V2.1 排版规则与画板对照（T）

下表中的 px 是本机 1440×960 Figma 画板的实测/设计参考几何；运行时使用 Flutter 逻辑尺寸、实际字体、文字缩放和布局约束，不照搬固定高度。节点 ID 未变，原始 V2 副本保留。

| 页面 / 画板 ID（浅色 / 深色） | V2.1 视觉复查与修订 | Flutter 实现约束 |
|---|---|---|
| VS-01 / 7:7800、7:11528 | 候选状态行 24 px，文稿操作行边界收回至 75 px；段落编辑区原宽保留 | 正文按宽度换行；段落元信息、试听、更多、添加文稿不重叠；候选与已采用状态分别可见 |
| VS-02 / 7:8501、7:12229 | 音色卡 360×294；358×181 信息区行距 12 px，上/下内边距 16/17 px，已就绪加载卡同步 | 四行依次为名称、分类/授权、试听、管理与创作；时长靠右对齐（44 px 为设计预算，非本次实测变更）；缩窗时波形可缩、卡片可增高或换列 |
| VS-03 / 7:9259、7:12987 | 转写正文框 1→26 px，表头/行布局、操作图标、校对禁用状态保留 | 表格列宽统一语义；长转写可换行/滚动，不以 26 px 限制正文；质检与参考资格独立显示 |
| VS-04 / 7:9825、7:13553 | 样本信息行 24 px，设备监控两条说明自然高度 18/19 px；原恢复说明卡与三列布局保留 | 样本与设备说明按实际字形测量；恢复条件可读；阶段、采样、按钮及停止入口不被挤占 |
| VS-05 / 7:10333、7:14061 | 明暗各 6 条样例复查无横向文字溢出，保留原列宽和失效/撤销状态 | 正常中文标题与状态完整显示；长内容、缩窗和字号变化按可用宽度适配，不压缩状态或禁用原因；授权/文件语义不变 |
| VS-06 通用/引擎/存储 | 通用 7:11063、7:14791；引擎 7:18288、7:19410；存储 7:18870、7:19992；过低正文 1 px 修正至 20/22/44/48 px | 设置正文根据行数增高，长路径可换行、可横向滚动或查看完整路径；保留设置卡和已验证业务说明，避免按钮被遮挡 |
| UX-03 / 加载规范 7:17858；A1~C 共 5 个动效帧 | 加载说明 1→21/50 px，实际就绪的音色卡复用同一排版 | 保持分区占位与卡片边界，正文和反馈按内容增高；实际事件驱动，不能通过排版制造进度 |
| 关键业务状态 / 7:20532、7:20713 | 状态正文 1→46/69 px，保留理由与下一步按钮 | 对缺参考、候选、撤销、导入失败、恢复、历史失效分别显示解释；明暗一致、长文不遮挡按键 |

**布局实现**：公共语义间距、卡片内距和边界对齐；长文本用 TextPainter 或实际 Flutter 布局测量，正文优先自然换行、可增长，确有高度约束时使用滚动容器或展开完整内容。主要操作区按内容分配最小空间，不给正文设置 1 px / 单行固定高度；文本缩放、窗口变化及 DPI 跨屏后重做布局。标签/状态避免仅靠颜色，裁切禁止覆盖必要说明。本节视觉排版变更限定在 UI 层，不引入新的 API、配置字段或数据库迁移。

#### 3.3.2 V2.2 响应式实现规则

| 逻辑窗口 | 1440×960 | 1280×800 | 960×600 |
|---|---|---|---|
| 侧栏 / 内容外边距 | 248 / 32 | 248 / 24 | 72 / 16 |
| 语音创作 | 744+360，间距24 | 638+330，间距16 | 510+330，间距16；参数及文稿分别滚动 |
| 音色卡网格 | 3列×360 | 3列×312 | 2列×360 |
| 数据集 | 表格1128，双校对卡 | 表格横滚144，校对卡堆叠 | 表格横滚272，校对卡堆叠 |
| 训练看板 | 3列×360 | 2列×480，第三列下一行 | 2列×416，第三列下一行 |
| 历史记录 | 宽窗四列同排 | 两行记录 | 两行记录 |
| 设置 | 双栏744/360 | 双栏647/313 | 纵向堆叠 |

以上逻辑宽度为设计参考，Flutter 按实际父约束 layout，字号与 DPI 变化由自然换行、滚动和列数规则响应；侧栏 <1050px 自动折叠。Canvas 原始图标和六封面由 Figma 本地资产导出并绑定实际页面，动态音频波形、版本、授权、任务进度及设备数值仅来自真实业务状态。所有原型滚动区域均保留可编辑图层，32 个响应式画板和48项滚动配置已验收。

## 4. 高刷新率与动效实现（UX-02 / UX-03）

### 4.1 高刷机制（T）

显示模式随显示器变化；刷新率来自窗口所在显示器实际模式/宿主测量，有变化时记录窗口、DPI、刷新率，Flutter 视觉调度以引擎真实 VSync 回调为主。不要每 16 ms 自己推进一帧，避免把所有屏幕锁定为 60 fps。

| 显示模式 | 帧间隔参考值 | 应记录 |
|---:|---:|---|
| 60 Hz | 16.67 ms | 构建、光栅、实际呈现 |
| 120 Hz | 8.33 ms | 同上 |
| 144 Hz | 6.94 ms | 同上 |
| 165 Hz | 6.06 ms | 同上 |
| 240 Hz | 4.17 ms | 本机重点；不能由显示模式推得 240 fps |

设计顺序：
1. 最小可视动画仅使用 Ticker/AnimationController，并记录时间戳及完整时长；对比现有 3.10.6 引擎和 WinForms 子窗口的 Flutter FrameTiming 与 Windows 实际呈现证据。在 240 Hz 下若仍只有约 16.67 ms 间隔，先定位引擎调度、宿主线程、合成器、驱动/DPI 或窗口模式。
2. 热路径只计算必要插值；同一动画用单调经过时间（t = elapsed / duration）保持时长，跨屏不重启、不跳变。耗时工作不在 UI 事件回调内执行。
3. WaveformView 缓存静态波形路径和尺度，游标/悬停分离为局部绘制；不要每 tick 解码音频、请求服务、刷新全部页面。
4. 不可见列表采用懒构建，适量缓存；最小化或后台页面通过 TickerMode 等停用循环装饰，恢复读取真实任务状态。持续播放时仅可见游标插值更新。
5. 训练工作进程按现有资源标准让步；采样 UI 与模型资源一起观测。压力高时降低装饰动画、图片滤镜和最大同时扫光数量，保护输入、取消、保存和播放定位。自动降级不能隐藏真实性能问题。
6. 若实测引擎/宿主不支持高刷目标，再单独评估项目内 SDK 升级或宿主调整；在独立可回退分支实验，不影响全局 SDK 或发布版。

Flutter profile/debug 渲染指标与真实实际呈现不同；最终发布构建需验证 Windows 呈现。单帧预算是周期参考而非承诺所有动作 P99 必须在 4.17 ms；首轮实验记实际 P95、P99、掉帧与连续卡顿，按屏、动作、训练状态确定可落地阈值。

### 4.2 分区加载（T）

定义每区状态 idle/loading/ready/empty/error，另存本次请求 attemptId。进页面时保留内容尺寸的骨架占位；扫光从左至右，线性 1.4 s/轮；数据实际达到 ready/empty/error 即停止当前区动画，不等待全部区。数据已就绪与图片解码分开，图片错误不得阻塞卡片文字和按钮。

同尺寸骨架与真实卡片共用布局约束，A1/A2/B1/B2/C 加载画板内已就绪的音色卡复用 V2.1 信息区排版；未就绪部分仍保留骨架。加载说明及失败、恢复原因完整可读，不为排版改动动画预算。

各区独立使用已有 state 数据或局部异步结果，无需先引入网络多路接口。若本地 state 已完整可用直接显示；不要为了展示骨架强行增加固定延时。离开页面 dispose 监听、取消或丢弃未完成请求；减少动态效果使用静态骨架；错误区域提供重试并生成新的 attemptId。

### 4.3 真实进度（B → T）

B：后台 job.progress 为可解析的训练轮内百分比，其他阶段无此字段，当前 _Progress 使用 260 ms 缓出。T：进度展示器统一对接 jobId/stage/sequence/confirmedProgress；同一进度语义内从当前显示值追到最新确认值，建议 180 ms ease-out；连续事件重新定向，不超调，不人工前进。轮次/阶段切换可从新阶段起点显示；不可比较的阶段不拼为虚假总百分比。只有实际数量与总量已知，才计算 overall = processed / total。

示例：

```text
已确认 20% → 45% → 70%
动画显示 = 从当前显示值缓动到最新确认值
无后续事件 = 停在 70%，不跳成 90% 或 100%
收到新 job / 已取消旧 job = 丢弃旧回调
阶段完成 = 可显示本阶段完成；整个业务完成必须等待实际终态
未知总量 = 显示阶段 / 已处理条数，不造 ETA
```

上传、发布只是在设计原型中的进度场景，现阶段无相应服务；本地导入和模型处理可先使用真实字节或数量指标。取消请求发出进入 cancelRequested，等 worker、临时文件和任务提交状态确认后再显示 stopped。取消后的回调不可覆盖新任务。

### 4.4 图片入场（T）

图像加载分 download/local read（如有）、decode、ready/error；本地读取优先，缓存命中可直接显示。缩按实际显示尺寸解码，成功后从 14 逻辑 px 模糊到 0，700 ms ease-out，裁在封面边界。渐变/滤镜动画完成即移除滤镜，不要常驻 saveLayer 或重复模糊；离屏停止，已加载重入不重复演示。减少动画与高资源压力直接显示清晰图，错误使用静态占位，不影响文本与使用音色操作。

## 5. 六页业务设计（对应 PRD）

| 页面 | 数据输入与状态 | 操作、提交与异常边界 |
|---|---|---|
| VS-01 创作 | voiceId/version、draft.lines、reference、history、marks、player | 编辑防抖；冻结用户段落及参数快照并校验授权/参考；后台内部拆分和分批合成（T）；成功归历史；选择 take 后更新渲染和波形（候选与快照保护为 T）；文稿/旧音频不同步时导出提示 |
| VS-02 音色 | voices、versions、clip 统计、consent | 新建/编辑、参考试听、手动切换版本、撤销/删除; 训练完成不自动启用; 失效资源显示原因 |
| VS-03 数据集 | clips，样本原源、时长、峰值、quality、text/tone/checked/eligible | 文件选择/拖入，实际导入与 ASR，人工校对; split/merge 使原校对失效，重新标注; 对错误批次有明确原子回滚或拒绝说明 |
| VS-04 训练中心 | job、pending、hw、训练配置与样本合格数 | check/train/cancel/discard；显示引擎、阶段、轮内与总任务状态；对小样本先验收；新版本试听完成后手动采用 |
| VS-05 历史 | history、音色授权、版本，文件可用性 | 播放、复用参数、导出、删除；目标日期分组/检索；缺文件/撤销授权不可伪造成功 |
| VS-06 设置 | engine、data/export、appearance、字体清单 | 本地有效目录、默认 engine；外观实时持久化；修改数据目录不迁移旧库；只清理已识别的临时文件 |

### 5.1 导入、标注与训练输入完整性（VS-03）

B：audio.ingest 只接受明确本机盘符及支持格式，大小上限 512 MiB，FFmpeg 解码为 32 kHz/单声道，源内容 SHA-256 生成应用内部副本文件名；音频切段生成独立 UUID 文件名。每源最多 1 小时，读取块处理；导入启动需要 5 GiB 空间，过程中低于 4 GiB 拒绝。音频质检：削波比例 >0.002（abs>0.999）、峰值<0.015、静音占比>0.85（abs<0.0004）分别提示；实际实现以 audio.py 为准。ASR 用 CPU，失败时可人工校对；录音转写校对的 180 字上限仍保留，与文稿合成输入无关。原源外部文件不修改，重复内容副本可复用，不得用重复录音凑训练样本。

T：保留独立应用 clip ID、原始显示名、来源摘要、transcript、语言与授权归属。后续特征阶段按实际选定 ID 做集合级校验，而不仅依赖退出码或行数。当前训练已经校验文本及语义行数，并用 UUID basename 降低碰撞风险，但尚未证明所有中间特征与接受 ID 严格一致。

验收夹具：不同文件夹各有同名“温柔 01.wav”且内容、已知文本不同；再加坏文件或缺失文件；测试可接受的合法中文路径和拒绝原因。验证一条夹具批次失败可以整批回滚，不静默跳过错误；若未来采用部分成功策略，也必须明确接受与拒绝列表并经用户确认训练范围。训练 manifest 不写未经转义的外部分隔符或换行；用于录音校对和训练的中文 validtext 历史规则拒绝英文、管道符、换行、制表符并要求含中文；该边界仍保留，不作为新增创作文稿输入的语言校验。每一合格片段唯一映射到文本、HuBERT/WAV、语义和 v2Pro 说话人特征（如该引擎需要）。不要为了验证导入就执行长训练。

### 5.2 段落级重生成及候选（VS-01，B → T）

B：当单段重生成 request 含 previous/index，服务检查同 voice、version、engine，有效索引，采样率一致；前端先检查段数及其他段内容相同。audio.splice 读取旧音频与新段，保留其他 PCM int16 采样，重算 marks，结果另存历史；不满足条件则单独生成该段或显式全文生成。当前前端 job.result 完成后可能直接更新 rendered，因此需要更严格的输入快照与显式采用。

T：候选待试听、保留已采用音频应同时清晰可见；「试听候选」与「采用此版本」为独立操作，不能把试听等同采用。应用拥有 draftId、paragraphId（独立于引擎文本拆分）、draftRevision、lineRevision、requestId/jobId、previousTakeId、engine/version、reference 等；请求提交时生成冻结快照。完成记录入历史时同时保留源 revision，只有仍与当前选中上下文相符才作为候选展示；用户点击“采用此版本”后才替换 currentTakeId，更新 marks、总时长与保存草稿。失败、取消、输入变更或重复点击不破坏已采用音频。对于不满足拼接条件，明确展示“本段音频”，不得当成整篇同步稿。

```mermaid
flowchart TD
    A["已采用的整篇音频 A/B/C"] --> B["修改 B 的文本或语气"]
    B --> C{"同音色 / 版本 / 引擎<br/>其他段与结构未变?"}
    C -->|是| D["提交 B 冻结快照 + previous/index"]
    C -->|否| E["单段独立试听或全文生成"]
    D --> F["生成 B 候选"]
    E --> F
    F --> G{"任务成功且 revision 仍有效?"}
    G -->|否| H["保留旧 take；错误或旧历史可追溯"]
    G -->|是| I["试听候选"]
    I -->|采用| J["PCM 拼接 / 更新 marks / 持久化"]
    I -->|拒绝| H
```

夹具使用 A=1.0 s、原 B=2.0 s、C=1.5 s，新 B=2.5 s，无附加间隔：C 起点 3.0→3.5 s，A/C PCM 按段 SHA-256 或逐样本比较一致。实际加入停顿时按每段间隔和采样点整数计算。注意音频拼接不保证整篇语韵自然，仍需上下文试听。若在任务执行时 B 再次编辑，旧 B 可以标为历史，但不得成为当前文稿已采用结果。

### 5.3 长文内部拆分与分批拼接（VS-01.1 / VS-01.3 / VS-01.7，T）

**输入与段落身份**：编辑器、草稿保存和 synthesize 的 lines[] 均不再按原 100 段或 160 字/段拒绝有效用户文稿。多行粘贴仍形成用户自己的段落；编辑、候选、历史、波形和 marks 只认原用户段落顺序及其快照，禁止将模型内部小段写回草稿或增加用户段数。创作文稿改为校验有效中文、纯英文或中英混合文本，合法数字/标点保留；语气、授权、参考、语速和停顿等校验不变；实际 RAM、VRAM、磁盘/文件格式或请求失败需提示明确原因，不能改用新的固定文稿字数门槛。

**模型调用与拼接**：后端按标点优先切至完整自然句或短语，以最多 64 个 Unicode 码点为每个模型输入小段的工程目标；英文及中英混读遇到硬上限时优先在英文词间空白或合适标点边界切分，不任意断开普通英文词；若存在超过内部安全上限且无可用边界的单一连续词，再安全按长度切分。保留正文顺序、大小写、词间空格与合法标点语义，不漏字、不重复、不产生空小段；此长度仅约束内部模型调用，不是用户输入限制。每个内部小段使用所属用户段落冻结的同一音色版本、引擎、参考、语气及语速；在单一 GPU 重任务内分批顺序生成，及时回收中间缓冲并按实际采样率检查输出。先拼接同一用户段落的所有小段，再仅按原段末规则附加一次用户设置的 0～3 s 停顿，禁止对每个内部小段重复附加该停顿。按用户段落顺序拼接输出，保留已有采样与音频格式约定；内部断句自然度另行试听，不能只用文本无损推断真实听感。

**时间轴、候选与取消**：用整数采样点累计整段实际拼接时长；marks 按原用户段落索引计算，每个原段落一个起点，不新增内部小段标记。单段重新生成仍是一个用户段落的完整候选；该段内部小段数改变不影响 previous/index 的用户段落语义，未改段 PCM 保持不变，采用时重算后续标记。内部小段未全部成功之前不得提交最终历史、候选或替换已采用音频；在批间检查取消与资源余量，失败/取消清理本任务临时输出并保留旧音频和文稿，输入 revision 不符的结果不自动采用。总内部小段数已知时按真实完成量展示进度，否则展示阶段或已处理数量；没有完成事件不虚构进度。

**验收（AT-11，待执行并记录）**：合成替身覆盖超过原限的 101 用户段、单段 320 字以上（有/无标点）、空白与非法文本、参数一致性、逐段拼接采样、一个用户段末停顿、marks 数量和顺序、单段候选及 A/C PCM 不变，模拟中途失败、取消、资源不足和晚到结果；用本机已授权语音执行代表性真实长文生成，记录模型版本、每批实际耗时、RAM/VRAM 与磁盘峰值、拼接自然度及取消清理。替身通过不能当作真实 GPU 长文已验收。

### 5.4 创作文稿语种路由与训练边界（VS-01.8，T）

- **双重校验分离**：创作文稿校验与 dataset/clip/训练校对校验分开。编辑器、保存、全文与单段合成不再因英文字符而拒绝；保留中文、纯英文、中英混读中的大小写、词间空格、数字和合法标点，纯数字段落可合成；继续拒绝无有效可读内容、不合法控制字符及数据分隔符，不用中文改写英文来绕过检查。录音转写依旧是 Paraformer 中文 ASR，数据集人工校对仍执行 180 字中文基线；训练清单、实际参考文本语种及授权身份不随生成文稿语言改变。
- **语种与数据契约**：服务根据实际送入模型的文本内容，在本机 GPT-SoVITS `text_lang` 选择纯中文 `all_zh`、纯英文 `en`、中英混合 `zh`。纯数字内部小段继承所属用户段落上下文语种，缺语种的纯数字用户段落默认中文；参考 `prompt_lang` 按合法参考文本独立判定，现有中文参考为 `all_zh`，不受目标文稿英文模式影响。内部小段自动匹配语种并在英文词边界处理，不增加用户段落、不新增必填语言字段或改变 lines[] / previous / index 语义；参考、音色版本、语气、语速、段末停顿继续来自冻结的原用户段落。
- **离线资源**：英文或混读涉及本机 GPT-SoVITS 英语前处理资源；安装阶段一次性准备 `runtimes/nltk_data`，包括 `taggers/averaged_perceptron_tagger.zip`（g2p_en 旧资源探测）、`taggers/averaged_perceptron_tagger_eng`（NLTK 3.10.4 英文标注）与 `corpora/cmudict.zip`（英语发音词典）。仅目标文本或参考文本含英文时在 TTS 前校验对应离线资源与路径。缺失时明确报错，不在模型运行时联网下载、切换引擎或静默降级；纯中文仍走原有路径。
- **验收（AT-12）**：替身校验三种语种路由、独立参考语种、合法数字及标点、英文缩写、纯数字上下文继承和 64 码点边界、普通英文词边界、非法输入及校对/训练规则隔离、原文和参数/marks 保持及候选保护；实际本机授权录音条件下分别试听中文、英文及混读，记录模型/设备、实际传入语言模式、发音可懂度、口音、语种切换自然度及音色一致性。仅能确认实际验证的语种、引擎和参考组合，不承诺母语级、无口音或未实现的英文训练/ASR。

## 6. 本机服务接口契约

### 6.1 现有 API（B）

| 接口 | 请求 | 响应 |
|---|---|---|
| GET /status | Header Authorization: Bearer <session-token> | {drop, rev, job, player, hw} |
| POST /action | 同 Header；application/json，顶层 action 字段及对应参数 | 200 JSON；业务校验错误 400 {error}；会话鉴权 403 |

仅 127.0.0.1 随机端口；服务端不开放文档或 WebSocket，客户端使用 DIRECT；Token 临时生成通过管道传给宿主，不落日志或文档。数据返回路径为本机路径，仅用于应用授权的业务操作。错误字段现为 human-readable string，避免将未定义 error code 误写为已有。目标可最小增量增加 code/field/requestId 以支持可测试异常，不破坏现有字段。

请求动作对应 backend/services/studio.py 的 Studio.command 及 frontend/lib/data/studio_client.dart。下表 value 单位与可选条件，以源码为准。

| 分组 | action | 主要 JSON 参数（除 action） | 响应/行为 |
|---|---|---|---|
| 状态 | state | — | voices/clips/history/settings/draft/pending/rev/tones/models；clips 附 eligible；V1.6 拟兼容新增 engines 能力清单（T） |
| 任务 | check | — | {job}；设备自检后台任务 |
| 任务 | cancel | — | {}；设置当前取消事件，完成以 status 为准 |
| 音色 | voice | name, consent（新建）；id（编辑时） | {id} |
| 音色 | version | voice, index | {} |
| 音色 | revoke / remove | voice | {}；撤销 / 删除应用管理音色 |
| 数据 | import | voice, paths[] | {job}；导入/转写 |
| 数据 | record | voice | {job}；8 秒默认录音 |
| 数据 | asr | voice, ids[] | {job}；重转写 |
| 数据 | clip | voice, id, text, tone, checked | {}；保存校对与语气 |
| 数据 | split | voice, id, at（秒） | {}；切分 |
| 数据 | merge / erase | voice, id | {}；合并下一同源片段 / 删除片段 |
| 创作 | draft | draft 对象（title, voice, lines, rendered 等） | {}；SQLite 独立草稿记录 |
| 创作 | synthesize | voice, title, lines[]（原用户段落）；previous, index（可选，原用户段落级拼接） | {job}；内部小段由后台生成，中文/纯英文/混读自动选择目标语言（T），不增加现有请求必填字段 |
| 播放 | wave | id（片段或历史） | {peaks[], seconds} |
| 播放 | play | id, at（可选秒），end（可选秒） | {} |
| 播放 | stop / volume | — / value（0～1） | {} |
| 训练 | train | voice, epochs（既有 GPT 1/2/4/8） | {job}；若 pending 存在须匹配原配置；新引擎仅开放自身已验收的训练配置，不复用不适用的旧轮数/权重契约（T） |
| 训练 | discard | voice | {}；放弃 pending，不自动清除已有训练文件 |
| 历史 | export | id | {path}；WAV 导出并写 AI 合成注释 |
| 历史 | historyDelete | id | {}；删除相应历史输出 |
| 设置 | settings | engine, data, export, reset（各可选） | {}；合法目录校验 |
| 设置 | clear | — | {}；仅可识别临时文件 |

在重任务 active 时当前服务允许 state、cancel、wave、play、stop、volume、draft、export 等先行分支；其他写入受互斥 liveness 校验。UI 与服务都必须验证授权与资源，不能单靠按钮禁用实现。当前没有明确独立的持久化排队任务 API，不新增伪队列。

示例（虚构业务 ID，仅展示字段）：

```json
{
  "action": "synthesize",
  "voice": "<voice-id>",
  "title": "三段示例",
  "lines": [
    {
      "text": "今天的海面很平静。",
      "tone": "温柔",
      "speed": 1.0,
      "pause": 0.5,
      "ref": "<approved-clip-id>"
    }
  ]
}
```

返回 `{"job":"<job-id>"}` 表示已接收任务，不等于生成完成。训练 `{"action":"train","voice":"<voice-id>","epochs":1}` 同理。结果需通过 status 同 jobId 的终态与 result ID，再通过 state 历史/版本读回。action 的 request body 由 StudioClient 填充 action；UI 单一来源处理超时、400、403，避免每页自行发 HTTP。

### 6.2 状态结构与计划中的演进（B → T）

| 字段 | 当前含义 |
|---|---|
| rev | Studio 持久化修订计数；非独立段落内容版本 |
| job.id,name,phase,active | 本次重任务、当前显示阶段、是否占用重任务 |
| job.progress | 可选、轮内真实比例 0～1，不是总训练完成进度 |
| job.log, samples, elapsed | 最后最多 80 行日志；最多 180 个整机已用显存采样；耗时秒 |
| job.error, result | 错误文本与已提交的 ID；取消不伪造 result |
| player.id, at | 当前音频及播放秒位置 |
| hw.total/free/device/ram | NVML 整机专用显存总/空闲字节、设备名、系统可用内存字节 |
| drop | 宿主拖入文件列表，读出后清空 |

T：在现有结构上增加可选 job.status/phaseKey、eventSeq、stageProgress/totalProgress（仅已知时）、requestId、cancelRequested、startedAt 及输入 snapshot revision。旁路总进度未知时显示 null；新增字段先兼容原客户端。单段候选采用需要 draftRevision/paragraphId 概念，可用新增 adoptTake 动作或客户端 draft 持久化配合服务端核验实现，具体 API 在联调用例通过后固定；不要在文档把该动作描述为现在已存在。

#### 6.2.1 多引擎能力与内部任务协议（V1.6，T）

- 稳定 engine key：`v2Pro`、`v2` 兼容 GPT-SoVITS；`qwen3-tts` 对应 Qwen3-TTS 0.6B-Base；`cosyvoice3` 对应 Fun-CosyVoice3 0.5B-2512。现有 `settings.engine`、`models` 保持兼容，不因启动或安装改写用户偏好。内部协议 `backend/engines/protocol.py` 已定义 catalog 能力字段，供 `state.engines` 集成：`{key,id,label,installed,ready,inference,reference,training,reason,trainingReason,sampleRate,trainingVerified,trainingVerificationReason,trainingMethod,trainingMethodLabel,trainedToneReference,trainingResume,speedControl}`，key=id 为同一持久化键。`installed` 表示模型及依赖安装状态；`ready` 仅对应本机真实 CUDA 推理 smoke 通过且资源完整；`reference` / `training` 分别表示可用能力，训练未经独立验证必须为 false；未安装、未验证、不可用理由由真实状态提供，不因下载成功即 ready。新引擎的 `ready/inference/reference` 依赖完整模型/依赖和 `runtimes/engine-ready/<key>.json` 中当前 worker/模型/运行时指纹对应的真实 CUDA 参考推理证据；发生变更必须重测，指纹是本地变更检测而非替代文件完整性审计。训练另依赖 `runtimes/engine-ready/<key>.training.json` 独立实机证据。`trainingVerified` 区分训练入口可用与已独立验证（旧 v2 入口不等于 v2 实机训练已验证）。`trainedToneReference` 旧 GPT 为 true，Qwen 为 false，CosyVoice 仅独立训练通过且实际 requires_reference 才为 true；`trainingResume` 仅旧 GPT 为 true；Qwen `speedControl=postprocess`（FFmpeg atempo 保音高后处理），其他引擎 `native`。Qwen 已定义部分层训练方法 key `qwen-official-sft-partial-layers`、方法名“Qwen 官方 SFT 格式部分层微调（非全参数 SFT）”，CosyVoice3 方法 key `cosyvoice3-lm-partial-layers` 表示“CosyVoice3 LM 部分层与解码器微调（非全参数训练）”；只有各自训练门槛通过时才发布方法能力。
- `versions[0]` 保持参考档案 `weights=null`，在用户显式选择的 ready 引擎下调用；已训练版本使用自身 engine 与 checkpoint，不被全局设置改变。参考档案逐段要求合法参考；Qwen 训练版 CustomVoice 仅自然语气，其合成不要求逐段参考且不支持指定语气/指令，非自然语气明确拒绝。缺资源、目标能力不支持或参考档案缺合法参考，UI 和服务端均明确阻止执行，绝不自动切换。
- 适配复用内部 TTS 任务契约：`{type:'tts',engine,cap,out,lines:[{text,path,prompt,speed,pause,tone,ref}],weights}`，结果 `RESULT {marks,rate}`，真实采样率、每个逻辑用户段一个 mark；不向 HTTP 客户端追加必填语言字段或内部小段。新增训练内部协议已定义但能力尚未验收开放：`{type:train,engine,cap,out_dir,epochs,items:[{id,path,text,tone}],preview:{text,path,prompt,speed,pause,tone},preview_out}`；`RESULT {assets:{kind:checkpoint_dir,path,speaker},preview:{path,marks:[0.0],rate},training:{method,steps,trainable_parameters,initial_trainable_sha256,final_trainable_sha256,peak_cuda_bytes}}`。父服务必须检查独立产物、实际采样率 WAV 合法性，并以新进程重载同一引擎验证留出试听后才登记版本；未实现的训练不得返回成功。

## 7. 持久化、文件与数据关系

### 7.1 当前物理结构（B）

默认 %LOCALAPPDATA%/VoiceStudio（可由 VS_HOME 设测试隔离）；studio.db 包含两个表：

```sql
CREATE TABLE IF NOT EXISTS studio (id integer primary key, data text);
CREATE TABLE IF NOT EXISTS draft (id integer primary key, data text);
```

studio id=1 存业务 JSON 快照；draft id=1 独立保存当前草稿 JSON。状态内顶层已有 voices、clips、history、settings、draft、pending；保存以事务替换数据，revision 自增，重启重新读取草稿。普通文件存储不加密。当前 job、日志采样是会话内对象；可恢复训练 pending 与检查点存在磁盘数据，不能认为已实现跨重启持久化全量队列。

```text
%LOCALAPPDATA%/VoiceStudio/
  studio.db
  appearance.txt
  startup.log
  data/<voice-uuid>/
      <sha256>.<原格式>        # 应用管理源副本
      <clip-uuid>.wav          # 片段
      <history-uuid>.wav       # 合成记录
      <task-uuid>/             # 特征、日志、训练输出
          train.list
          weights/
          preview.wav
  exports/                     # 独立导出（默认）
```

data/export 可配置合法本机目录。改变 data 只影响后续新建音色；数据库保留当前音色目录绝对路径，因此不自动迁移用户已经存在的音色文件。应用目录重命名与用户库是不同范畴，不要求重建用户库。

### 7.2 逻辑实体与归属（B + T，不是物理表清单）

```mermaid
erDiagram
    VOICE ||--o{ CLIP : owns
    VOICE ||--o{ VERSION : has
    VOICE ||--o{ JOB : authorizes
    JOB ||--o{ CHECKPOINT : records
    VOICE ||--o{ HISTORY : owns
    VERSION ||--o{ HISTORY : generated_by
    DRAFT ||--o{ PARAGRAPH : contains
    PARAGRAPH }o--o| CLIP : references
    HISTORY ||--o{ TAKE_MARK : maps
    HISTORY ||--o{ EXPORT : copied_as
```

| 实体 | 当前/拟补字段 | 约束与保存时机 |
|---|---|---|
| Voice（B） | id, folder, name, consent, created, updated, version, versions[], revoked（撤销才有） | UUID 名目录；授权枚举本人录音/已授权/已撤销；名称唯一；创建/编辑/撤销/删除事务 |
| Clip（B） | id,voice,path,source,duration,tone,text,checked,quality,peaks；eligible 派生 | App 生成 UUID；属于且仅属于一个音色；源副本摘要；切分/合并新 ID；校对失效 |
| Clip 扩展（T） | originalDisplayName/sourceDigest/sourceSessionId、rejectedReason（按需） | 保留原始名和来源，不将同名路径作主键；reject 日志不伪造记录 |
| Version（B/T） | voices.versions[] 中 label,weights,engine,created；拟增加独立版本 ID、基础模型修订及 checkpoint 清单（T，兼容旧稿） | 参考档案 weights=null；GPT 旧成对路径 list 原样保留，新引擎仅在真实训练验收后登记 `{kind: checkpoint_dir, path: ...}` 及模型/配置；版本与引擎绑定、手动选择，旧版本保留，参考缓存不冒充训练权重 |
| Draft（B） | title, voice, lines, rendered | 当前一份草稿，独立表，防抖保存；生成或退出前显式保存 |
| Draft/Paragraph（T） | draftId/revision, paragraphId/revision, currentTakeId/candidateTakeId；段落原有参数 | UUID 与修订保证异步结果只作用于对应输入；内部拆分不改原段落/参数；新增字段兼容旧稿读取 |
| Job（B） | status job 会话态；pending 持久化 id/voice/digest/epochs/engine | 活跃任务互斥，恢复 digest 匹配素材列表及引擎轮数 |
| Checkpoint（B） | task 目录阶段 marker、配置、特征、权重文件 | 阶段完成后独立 marker；恢复前校验内容；缺/mismatch 重新开始或放弃 |
| History（B） | id,voice,name,version,engine,lines,title,path,created,duration,marks,rate | 输出成功且授权后提交；源音色/版本不再可用时界面提示；旧音频不覆盖 |
| History 扩展（T） | sourceRevision/sourceParagraphId、scope、takeState、requestId | 可区分全文、段落独立、拼接候选；过时结果保留历史但不可自动采用 |
| Export（逻辑） | 用户独立 WAV 文件、来源 historyId（写注释） | 导出不是历史对象的别名；删除音色不删除独立副本；现无独立 export 表 |

### 7.3 一致性、回滚与清理

B：后台 work 结束后锁内检查 cancel 再 commit/save，失败执行 cleanup；导入失败可清本次新生成文件，预先存在的记录保留。音色目录删除检查 UUID 命名和配置目录边界。缺权重推理拒绝。

T：
- 文件先写应用归属目录中的临时名，解码核验后原子替换为最终文件名，再提交元数据；崩溃时启动执行只读完整性检查，对孤儿文件/缺失状态提示与可选修复，避免静默清除用户文件。
- 草稿采用单调 revision 并考虑意外退出，先保留旧 draft；去抖保存失败提示，关闭前尽可能等待确认，不把失败显示“已保存”。
- 双层校验授权（UI 提示 + 服务硬校验）；删除前列出应用归属、关联权重、历史和片段，独立导出与外部原录音不在删除范围。
- 新字段按向后兼容方式读取默认值，若需真正数据迁移先备份 studio.db 和测试库，迁移脚本失败回滚。无必要不拆表。原物理 JSON 随规模增加需测试加载/保存延迟，再决定是否正规化。
- 训练 artifact 及输入 digest 需与准确的 clip ID 关联，严格校验每阶段特征齐全而非只数行；恢复检查点只使用自身任务目录，耗时长的阶段不能跨不同配置共享。

## 8. 模型调用、资源策略与任务生命周期

### 8.1 合成路径（VS-01 / VS-02）

既有 GPT 参考档案：使用内置 S1 与当前 v2/v2Pro 对应 S2 权重，通过授权同一说话人的指定语气录音及准确参考文本条件推理；训练版使用自己 engine 和成对权重。V1.6 双新引擎参见 §8.1.1；engine 不由当前全局默认覆盖已训练版本。语气优先是实际参考选择，不是所有模型已验证的统一 emotion 参数。

B：worker.py 构造 TTS_Config.custom（version/device=cuda/is_half/paths），加载前检查权重存在。V1.4 及之前中文专用合成使用 all_zh；cut5，batch_size=1，split_bucket=False，parallel_infer=False，speed_factor 按段，fragment_interval 0.12，seed=42，禁用 CUDA graph / flash attention 为当前兼容策略。逐段落盘 PCM 16-bit 单声道，检测空音频、采样率不一致，并加指定段间停顿。既有 v2Pro、v2 输出测试均为 32 kHz 单声道 WAV。固定 seed 不用于保证未改段声音完全相同，必须复用原音频。

T：在模型配置实际解析后记录有效 CUDA 设备、模型版本、S1/S2 实际文件路径及摘要/大小、torch/CUDA/驱动版本；对任何不匹配或回退报错并不进入合成，避免“输出 WAV”被误作“指定 GPU 和权重已生效”。日志仅保留必要路径/摘要，避免泄露原始录音内容。v2Pro 与 v2 分别做独立配置及同输入对照，绝不默认切其他模型。

T（V1.5）：不更换本机 GPT-SoVITS v2/v2Pro 或权重路径；实际合成小段按纯中文 `text_lang=all_zh`、纯英文 `text_lang=en`、中英混合 `text_lang=zh` 路由，纯数字块继承用户段落上下文，纯数字段落默认中文。`prompt_lang` 独立按参考文本判定，现有中文参考 `all_zh`；沿用其他推理参数和离线 GPU 路径。英语前处理 NLTK 本地资源按需校验；缺项明确失败，不联网或静默切换引擎。V1.6 实测补充：旧 GPT CUDA 四段生成 25.96 秒 WAV，原文和原段 marks 保留，9 项 CPU 回归与离线 G2P 验证通过，三项官方 NLTK 资源已按 `backend/tools/nltk_setup.py` 官方 SHA256 核验。发音、口音及跨语种音色质量以 AT-12 本机 GPU 真人试听为准。

#### 8.1.1 新双引擎适配、采样与语气（V1.6，T）

| 引擎 | 上游能力（不等同本机验收） | VoiceStudio 开放条件 |
|---|---|---|
| Qwen3-TTS 0.6B-Base | 原始 Base 支持短参考语音克隆；官方系列覆盖 10 种语言，并提供单说话人 SFT 路径。 | 目标先验中文/英文/混读；用实际授权参考 WAV 与准确参考文本、语气；`generate_voice_clone` 成功后才开启 reference。Base 参考克隆按段选择实际参考和语气，以 Auto 路径验证中英混读；官方单说话人训练产物为 CustomVoice，使用实际导出的固定 speaker（`voice_studio`），0.6B 官方仅 `instruct=None`，训练版只允许自然语气且不要求/读取逐段参考。语速以 FFmpeg atempo 保音高后处理，不假称原生 speed_factor。详见 [官方模型](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-Base)、[微调说明](https://github.com/QwenLM/Qwen3-TTS/blob/main/finetuning/README.md)。 |
| Fun-CosyVoice3 0.5B-2512 | 官方覆盖 9 种语言，提供零样本、跨语种和指令类控制以及训练/推理方案。 | 目标先验中文/英文/混读；实际 `inference_zero_shot` / 参考文本、授权 WAV、采样率核验后开放 reference。`inference_instruct2` 若用于细调，须独立验证目标情感、速度与说话人稳定性，不以接口存在承诺所有语气。详见 [官方模型](https://huggingface.co/FunAudioLLM/Fun-CosyVoice3-0.5B-2512)、[官方项目](https://github.com/FunAudioLLM/CosyVoice)。 |
| GPT-SoVITS v2Pro/v2 | 历史路径真实短样本推理与 v2Pro 工程训练；V1.5 中英文路由保留。 | 兼容旧音色、历史和指定既有训练版本；当前完整性与已验证组合必须符合实况，不用作静默降级，也不将 GPT 权重交给新引擎。 |

各引擎独立可定位 Python 环境、锁定依赖/源码修订、精确模型目录与离线资源清单：Qwen `runtimes/qwen-tts/venv` + `models/qwen3-tts`（模型修订 `5d83992436eae1d760afd27aff78a71d676296fc`），CosyVoice `runtimes/cosyvoice3/venv` + `models/cosyvoice3`（模型修订 `29e01c4e8d000f4bcd70751be16fa94bf3d85a18`）；旧 GPT 保留 `runtimes/py` 与原模型目录。V1.6 两个锁定的官方基础模型权重均已下载完整且通过 SHA256 校验；后续两个新引擎独立环境及真实 CUDA 参考烟测已通过，Qwen 与 CosyVoice3 实际部分层训练和独立重载均通过（合成参考工程样本）；Qwen 陈旧 .part 清理后已完成参考及训练/独立重载实机复验，当前可用状态以最新 catalog 为准。详见 [V2.4 工程验收](VoiceStudio-V2.4-多引擎实现与验收.md)。安装/更新与日常推理分离，回环服务启动本机单一 worker，预热/自检也占用资源保护。只从本地资源加载，禁止隐式网络下载、未验证远程代码或上传录音，失败拒绝执行，不静默切换模型/CPU。参考档案无训练权重，若缓存真实参考特征，缓存只是推理资源非训练产物。优先使用各引擎实际输出的 PCM16 单声道 WAV（旧 GPT 既有 32 kHz，双新引擎预期原生 24 kHz，以实测 WAV header 为准），正确记录 `rate`、时长与采样点 marks；单请求冻结同引擎/版本/采样率，异引擎或采样率不符不无提示拼接，未改段 PCM 原样复用。历史播放与独立文件导出维持原权限与文件语义。

现有默认引擎保持用户选择；新引擎 ready 才出现可选择动作。若 Qwen 实机参考推理及微调均通过，可推荐用于新音色，不自动改写旧默认或迁移已有训练版。跨引擎语言、语气和音色效果以真实试听判定，不承诺型号优势即实测质量。

### 8.2 训练路径（VS-04，既有 GPT 基线）

```mermaid
flowchart TD
    A["设备自检、授权与合格片段 >=5"] --> B["留一段试听 / 固化配置 digest"]
    B --> C["文本特征"]
    C --> D["HuBERT / WAV 特征"]
    D --> E{"v2Pro?"}
    E -->|是| F["说话人特征"]
    E -->|否| G["语义特征"]
    F --> G
    G --> H["检查特征与样本 ID 完整（T）"]
    H --> I["SoVITS 阶段训练"]
    I --> J["GPT 阶段训练"]
    J --> K["成对权重校验 + 试合成"]
    K --> L["保存新版本 / 历史试听"]
    L --> M["用户手动启用或保留旧版本"]
```

当前训练轮数 1/2/4/8，两阶段均 batch_size=1；准备 manifest 一行一条 `path|speaker|ZH|text`，文本/语义分片合并后现有行数校验。该训练语言仍为中文基线，不因合成文稿支持英文/混读而自动扩展。v2Pro 有说话人特征阶段，v2 跳过。阶段 marker、权重文件支持已有配置恢复。首轮用不同、已授权的录音，工程测试不以重复系统合成音替代真人质量测试。

权重须完整成对且大小校验通过、能正确重载并生成留出参考试听才写入新版本。T：检查成对文件实际身份、冻结清单 digest、特征 ID 集合、模型/语音试听可复验；不因部分 stage marker 存在就认定输入完整。训练被停止时保留可恢复文件，未完成轮次可能需重启，接口不能声称任意时刻断电可恢复。

#### 8.2.1 新双引擎实际训练与显存门槛（V1.6，T）

采用上游对应模型真实单说话人微调路径、合法同一说话人录音/准确文本及独立留出集，不重用 GPT 成对权重、旧阶段 marker 或固定轮数语义。Qwen 官方 SFT 包含音频编码准备、真实训练 checkpoint 和自定义 speaker 重载试听；本机适配采用官方格式的部分层真实微调而非全参数 SFT，记录实际更新步数、可训练参数量、参数前后 SHA256 与实际 CUDA 峰值；CosyVoice3 采用 LM 部分层及解码器微调，已取得实际更新、独立 checkpoint 和两次独立重载工程证据；训练版仍需合法参考。旧数据集可以显式复用但须按新引擎预处理和接受清单核对。部分冻结、低秩适配、梯度累积、混合精度和低内存优化器等方案仅在当前模型/环境实际支持并验证后使用，不承诺 8 GiB 全量 SFT 必然成功。

放行独立训练能力：在真实 RTX 4060 8 GiB 安全显存预算下确认有效 CUDA 与可训练参数、真实 forward/backward 和 optimizer step、参数更新或权重差异、引擎独立 checkpoint、原引擎重载、留出与语气试听；记录配置、峰值 allocated/reserved、实际设备余量、RAM、磁盘以及取消后的资源释放。资源不足、OOM、预处理失败、训练产物无效或试听失败，一律不提交训练版本，不把参考克隆包装成训练。仅真实训练及检查点验收成功才新增版本并绑定原引擎、base revision；旧音色、旧引擎、旧版本与历史不覆盖。当前仅旧 GPT `trainingResume=true`，Qwen/CosyVoice 不支持恢复，取消后从头重试。恢复仅适用于实际可用的本引擎 checkpoint 且输入和配置匹配；Qwen 自定义 speaker 以留出文本和独立进程重载试听，训练版非自然语气不执行，不伪造语气控制通过。

### 8.3 生命周期（B → T）

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Preparing: 合法请求和资源检查
    Preparing --> Running: 创建 worker
    Preparing --> Failed: 校验失败
    Running --> Validating: 推理或训练完成
    Validating --> Committing: 结果校验通过
    Validating --> Failed: 文件/模型/输入校验失败
    Committing --> Succeeded: 数据提交成功
    Preparing --> Cancelling: 取消请求
    Running --> Cancelling: 取消 / 资源保护
    Validating --> Cancelling: 取消请求
    Cancelling --> Stopped: worker 退出并完成清理
    Running --> Failed: 引擎异常
    Succeeded --> Idle
    Failed --> Idle: 释放资源
    Stopped --> Idle: 可重试或匹配配置恢复
```

B：Studio.background 创建线程，worker 子进程通过 stdin JSON、stdout VS: / RESULT: 回传；Windows Job Object 关闭释放子进程；取消是 threading.Event，后台结束前 active 不清除。T：在现有生命周期中加入可读 phaseKey 和 cancelling 状态，覆盖 UI 退出、超时、资源护栏和旧回调。资源保护原因区分于用户主动取消。取消或失败时不能把未完成音频作为正式历史，直到进程退出并结算后才允许下一个重任务。无失效记录的隐式重试。停止后先做短任务复验。

### 8.4 资源调度（B）

| 约束 | 实现与判定 |
|---|---|
| GPU 单任务 | 合成/训练串行；ASR CPU 但纳入同一重任务互斥。模型随任务结束释放 |
| 显存预算 | 既有 GPT cap = min(total × 0.60, free − 1.5 GiB, 4.5 GiB)；自检至少 0.15 GiB、TTS 2.1 GiB、训练 3.0 GiB。新引擎继承重任务互斥及保守资源护栏，实际最小峰值单独实测，不以 GPT 峰值或参数量推定；无法适配安全预算则报告不可用，不关闭护栏 |
| PyTorch | set_per_process_memory_fraction(min(0.62,cap/device_total))；检查真实 CUDA 张量 |
| 内存护栏 | 启动模型任务可用 RAM≥10 GiB（ASR 同样检查）；运行中可用 RAM<6 GiB 或 CUDA 空闲显存<1 GiB 触发保护 |
| CPU | Windows Job Object 约束进程组提交内存 16 GiB；CPU affinity 最多 6 个核且≤可用逻辑处理器的 1/3（至少 1）；低于正常优先级 |
| 数值/线程 | Torch 3 线程 / interop 1；服务数值库环境默认 2；低并发加载，训练 batch 1、关闭额外数据加载进程 |
| 磁盘 | 导入前≥5 GiB、运行中≥4 GiB；训练前≥50 GiB；单文件 ≤512 MiB，≤1h |
| 采样 | worker 约每 1 s 查询系统资源，日志记录阶段，GPU 数据是设备级 NVML，不同于单进程专用显存 |

既有测试（见 verification.md）：短样本 v2Pro/v2 推理峰值 PyTorch allocated 1.67/1.51 GiB；SoVITS/GPT 工程训练峰值约 3.46/2.31 GiB；训练子进程工作集采样约 4.28 GiB，设备空闲显存最低约 1.71 GiB。均为当时环境短样本统计，不含完整驱动开销，也不代表真人数据规模。无需把 64 GB 主内存当 8 GiB 专用显存替代。

T：实测记录 PyTorch peak allocated 和 reserved 两列，设备级 VRAM idle/peak 用 NVML 采样并记录频率，Windows WDDM 若缺少逐进程显存指标不造数。冷启动、warm 路径分开，因当前模型按次释放，明确所测热缓存/常驻定义。不默认预载多个模型；训练期间 UI 应可编辑并测输入、滚动与重绘开销。显存峰值超过 guard、OOM 或连续 UI 卡顿时选择释放资源、降级装饰效果、v2 对照或缩短测试素材，不无提示切 CPU。

## 9. 安全、异常、离线与可追溯

- 本地录音及权重仅接受本人或明确获授权的同一说话人素材；本机存储普通文件非加密。录音授权确认不等于可冒充身份；不实现实时电话变声、声纹认证或自动外联。
- FastAPI 回环随机端口 + 会话临时令牌；物理窗口、授权及文件路径校验属于不同安全边界。禁止暴露 Token、录音文本和敏感路径到外部日志或仓库。默认业务无需网络，首次下载来源和摘要由锁定脚本核验。
- 文件路径必须合法本机目录、逐项归属音色；没有明确授权不读取/删除外部原件。删除音色前列明影响；历史导出再检查授权，独立导出不回溯删除。
- 服务失联、模型缺失或权重校验失败应记录可操作错误，保留旧档案和草稿。UI 仅将服务已提交且文件有效的结果标记成功。
- 导出 WAV 包含 AI 合成标识；分享需告知听者，版本信息可溯源。对外分发前分别核对模型/代码/字体/图标/照片许可及使用限制。
- 日志按 jobId、stage、requestId（T）、实际设备和错误原因组织，用户可定位，但避免原始录音内容/敏感转写入普通诊断日志。
- 任务终止必须等待子进程清理和 commit guard 结算；过时数据加载、旧候选或取消回调不覆盖当前页面或已确认音频。

## 10. 测试策略与验收记录

### 10.1 分层测试

| 层与文件 | 必须覆盖 |
|---|---|
| backend/tests/test_core.py | 授权、输入约束、路径边界、资源预算、样本时长/音质、切分、恢复配置、ID 完整性（T） |
| frontend/test/studio_client_test.dart | status/action、401/403/400/超时等异常，契约兼容；不把接收 job 当成功 |
| frontend/test/workspace_test.dart | 中文输入、多段编辑、选中同步、单段请求参数、过时结果、加载、取消显示、静音与导航 |
| frontend/test/appearance_test.dart | 明、暗、系统主题、字体/字号持久化及缺字回退、高对比、减少动画 |
| tests/session.dart | 真实本地服务会话、请求与关闭、临时库隔离 |
| tests/window.py / render.py | 原生窗口首次位置、白屏、拖动、菜单、最大化、最小尺寸、DPI 与跨屏；截图不是帧率证据 |
| tests/flow.py / training.py | GPU 真实生成、ASR、训练、停止/恢复、权重重载/版本回退、逐段 PCM、导出 |
| 新增高刷验收夹具（T） | 最小动画、实际呈现、输入延迟、资源与减少装饰效果时的差异；中文 IME 及中文路径手工验收 |
| 授权真人盲听（T） | 相同文本/速度/采样参数对照 v2Pro、v2；真实语气与音色独立评价，留出独立录音/文字 |

具体命令采用现有 [modules.md](modules.md) / [verification.md](verification.md)，从仓库根 PowerShell 7 执行。以下为当前可用命令说明，未在本次文档补充中运行。先确认项目目录的运行时存在，避免误触发首次联网初始化。

```powershell
$py = './runtimes/py/Scripts/python.exe'
& $py -m unittest discover -s backend/tests -v
dart tests/session.dart
Push-Location frontend
try {
    dart analyze lib test
    flutter --no-version-check test --no-pub
} finally { Pop-Location }
& $py tests/window.py --stage
# 完整模型/训练回归仅在授权素材和资源满足时单独执行：
# & $py tests/flow.py
# & $py tests/training.py
```

需要首次构建/修复时使用项目 setup.ps1/build.ps1，制品 desktop/VoiceStudio.exe。发布文件夹与 backend、models、runtimes 采用当前相对结构，不能只复制裸 exe。新版前端可先在 stub/state 夹具测试，与真实服务独立验证，再验收 release；文件夹更名后的绝对缓存若实际影响构建，先验证，再使用项目既有构建脚本重建相关缓存。当前并无证据证明需要安装包或全局 Flutter 迁移。

### 10.2 需求追踪与放行

| 需求/验收 | 代码入口 | 验收关键结论 |
|---|---|---|
| VS-01 / AT-01 / AT-02 / AT-10 / AT-11 / AT-12 / AT-13 / AT-15 | editor.dart/player.dart/studio.py/audio.py/worker.py | 授权参考、合成/训练文本校验分离、中文/英文/混读路由与真实发音、英文词边界、长文内部分段/顺序拼接及原用户段末停顿与 marks、真实生成、A/C PCM 不变、候选 revision 安全、真人盲听 |
| VS-02 / AT-01 / AT-06 / AT-13 / AT-14 / AT-15 | pages.dart/studio.py | 授权阻断、版本试合成、旧权重保留、手动切换 |
| VS-03 / AT-03 / AT-06 | pages.dart/audio.py/studio.py/jobs.py | 同名、坏文件、分隔符、唯一 ID 与特征集合；原件不动、校对语气真实 |
| VS-04 / AT-04 / AT-05 / AT-14 | pages.dart/jobs.py/worker.py/studio.py | 实际 CUDA + 权重验证、阶段资源、取消后下一任务、恢复一致性 |
| VS-05 / AT-01 / AT-06 | pages.dart/studio.py | 历史文件可读、授权复用、导出安全与标记、删除边界 |
| VS-06 / AT-06 / AT-07 / AT-13 / AT-15 | appearance.dart/typography.dart/pages.dart/studio.py | 主题、字体、大小、目录与引擎设置持久化，现有文稿不被清空 |
| UX-01 / AT-07 | host.cs/window.dart/main.dart/appearance.dart | 首帧窗口、DPI、跨屏、中文 IME、长内容/尺寸、原生拖动；按 V2.1 实施六页与设置子页的 3 尺寸×3 字号×主题/DPI 组合，长文本及状态可读、列和卡片对齐、主操作可达 |
| UX-02 / AT-08 | controls.dart/player.dart/host.cs | 时间驱动与实际呈现帧率，动效/资源对比，静止不持续重绘 |
| UX-03 / AT-09 | controls.dart/pages.dart/main.dart/job fields | 分区真实就绪、可计量与不可计量、缓存/低资源/取消/错序；骨架切换前后边界一致，加载和异常说明完整可读，操作不被覆盖 |
| NF-01 / AT-04 / AT-05 / AT-06 / AT-08 | jobs.py/server.py/worker.py | 预算保护，离线、安全、失败恢复与 UI 并行 |

**设计层验证记录（2026-12-26，Figma V2.1）**：24 个可编辑画板，自动布局边界与相邻项检查候选 18→0，执行异常 0 项。抽查语音创作、音色、数据集、训练中心、历史、通用/引擎/存储设置、加载动效和关键业务状态画板。在本机另存 .fig 并检查文件完整性，云端同步未确认。

**待做运行时排版验收（AT-07 / AT-09）**：分别在 1440×960、1280×800、960×600 和 12/14/18 逻辑 px、明暗/系统主题下运行 Flutter，覆盖超过原 160 字限制的长文稿段落及超过原 100 段的编辑/滚动、长音色名（36 字）、180 字转写文本、设备/恢复说明、历史标题与异常状态、长本机路径、加载切换以及关键业务状态。检查文字实际边界、相邻布局、焦点/滚动、主按钮与禁用状态；记录环境/窗口、DPI、字号、截图与结果。Figma 复查通过仅说明设计稿指定检查项通过，不能将上述运行时矩阵、真实 240 FPS、功能或质量测试标为通过。

### 10.3 高刷测量表（待填，禁止以示例值冒充实测）

测试环境记录：日期、Git commit、系统 build、驱动、Flutter/引擎、宿主、显示器/连接方式、刷新率、DPI、构建模式、任务/电源、样本长度。profile 记录 Flutter FrameTiming；release 记录 Windows 呈现或可靠平台帧统计；没有呈现数据时明确“未验证”。

| 场景 | 屏幕 Hz | 构建 ms P50/P95/P99 | 光栅 ms P50/P95/P99 | 实际呈现间隔 ms P50/P95/P99 | 掉帧定义/比例 | 输入延迟 ms | CPU / RAM / VRAM | 结果 |
|---|---:|---|---|---|---|---|---|---|
| 首屏与切页 | 240 | 待测 | 待测 | 待测 | 待定义/测 | 待测 | 待测 | 未验证 |
| 列表滚动及悬停 | 240 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 未验证 |
| 波形拖动和播放游标 | 240 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 未验证 |
| 骨架/进度/封面入场 | 240 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 未验证 |
| 相同动画普通屏 | 60（如可用） | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 未验证 |
| 跨屏/DPI/刷新率切换 | 实际值 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 未验证 |
| 训练中编辑 | 240 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 未验证 |
| 空闲/最小化 | 实际值 | 不适用/待测 | 不适用/待测 | 统计重绘 | 不适用 | 恢复时测 | 待测 | 未验证 |

建议每个场景固定数据和动作、预热后 30 s ×3，报告平均与最差样本、刷新率变化与 CPU/GPU 压力。掉帧统计必须说明基于实际目标数据与采样定义（例如间隔超过目标周期的定义）；不从 1 秒内 Flutter 回调数推断屏幕真实呈现。240 Hz 周期目标 4.17 ms，若渲染链路不达目标，定位到约束层并据实制定适用帧率档。

### 10.4 GPU 质量与任务恢复记录（待填）

| 模型/阶段 | 实际设备/版本/权重 | 冷/热/批次 | 首可听或完成 ms | 音频秒数 | PyTorch peak allocated/reserved MiB | 设备 VRAM idle/peak MiB | 系统 RAM/磁盘 | 失败/取消/恢复 | 盲听相似度/语气/自然度 |
|---|---|---|---|---|---|---|---|---|---|
| v2 TTS | 待核对 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| v2Pro TTS | 待核对 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| Qwen3-TTS 0.6B 参考克隆 / 实际 SFT（分开） | 待核对 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| Fun-CosyVoice3 0.5B 参考克隆 / 实际微调（分开） | 待核对 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 | 待测 |
| v2Pro SoVITS（1轮） | 待核对 | 独立素材 | 待测 | — | 待测 | 待测 | 待测 | 待测 | 留出试听 |
| v2Pro GPT（1轮） | 待核对 | 独立素材 | 待测 | — | 待测 | 待测 | 待测 | 待测 | 留出试听 |

RTX 4060 Laptop 是目标设备。现有分配峰值数据可作为历史参考，记录实际 effective device/model/weights；样本人声授权、参考一致性、操作步骤和停止后恢复单独验收后再做默认引擎取舍。

## 11. 实施计划与风险控制

| 顺序 | 交付与代码区域 | 退出条件 | 失败回退 |
|---|---|---|---|
| S0 基线核查 | 锁定当前源码/模型、Flutter 最小高刷探针、现有窗口和中文输入回归 | 可重现实测环境；识别帧率瓶颈并划定真正支持的技术路径 | 保持当前运行版，单独实验 SDK/宿主 |
| S1 业务正确性 | studio.py/jobs.py/worker.py/audio.py + editor.dart/main.dart：长文分段与拼接、jobId、候选、revision、导入 ID 完整性、取消 | AT-01～06、AT-11～AT-15 已开放能力关键边界通过；未验收训练不开放，旧格式草稿/音色可读 | 兼容已有 schema 和协议；保留老权重、原历史 |
| S2 公共壳和六页 | appearance/typography/window/controls，逐页迁移新视觉；以 mock fixture 和当前服务双验证 | AT-07，6 页功能全覆盖，亮暗/尺寸保持业务 | 页面分批提交；可按模块回退而非一锅端 |
| S3 动效与高刷 | SectionLoad、真实进度、CoverReveal、波形局部渲染 | AT-08/09 实测记录，空闲/训练下可用，降低装饰可控 | 禁用不必要效果，保留业务真值与基本交互 |
| S4 集成验收 | 实机授权试听、离线验证、故障/取消/重启、可靠发布目录 | 全部 P0、明确 P1 遗留，AT-10 质量证据 | 保留可运行基线并明确不达标原因，不承诺虚假 240 FPS |

主要风险：Flutter 引擎嵌入链路可能限制实际呈现，高刷和 CUDA 会争用系统资源；用户素材质量导致相似度不足；训练特征缺失/数据同名；异步候选与草稿状态漂移；版本与引擎不兼容；Windows 中文路径、IME 或目录重命名引发缓存/路径问题。以上均通过前文场景验收，有证据再改动。未经同意不升级系统/全局 SDK、不把本机素材上传、不在仓库提交模型或用户数据、不改 Figma 原稿。

## 12. 文档维护与后续决策

- 需求变更按 PRD 的 VS/UX/NF 编号同步此文；保留现有接口/数据格式，新增行为先标 T，落地后补验证记录。
- 性能测试不回写为设计示例，实测单独记录环境、代码版本、失败、数据口径、通过标准。保留既有 [本机运行记录](verification.md)，不覆盖旧证据。
- 设计需求以最新 [设计稿索引](../../VoiceStudio-设计预览/设计稿索引.md) 为准；仅在得到明确请求时对 Figma 进行创建或修改，核对指定账户与本地操作习惯。
- 文档按 Markdown 保存；新静态资源采用同级 .asset 文件夹和相对路径。本文图使用 Mermaid 源码，无需生成外部静态图；复制/移动时同时保留相对引用的依赖位置。
- V1.2 同步本轮 UI 和少量向后兼容的业务字段实现。未更改模型版本、全局 SDK、用户数据或 Git 提交历史；后续每个阶段通过验证后，由用户决定是否提交与推送。

- 多引擎实际设计补稿：Figma V2.4 本地原生文件（历史版本，已清理）。独立新增12个默认/备用引擎菜单态（明暗、三尺寸）+2张Qwen训练版自然语气限制说明，保留原稿；菜单可用状态是设计示例，不代表实际本机运行状态。

- 最新 V2.4 本机工程证据、Figma 原生补稿、真实参考及训练验收状态见 [VoiceStudio V2.4 多引擎实现与验收](VoiceStudio-V2.4-多引擎实现与验收.md)。


> 2026-12-27 结构化校准与工程目录分组验收：[VoiceStudio-V2.4-结构化校准与工程分组验收](VoiceStudio-V2.4-结构化校准与工程分组验收.md)。


> 2026-12-27：Figma V2.5 视觉与交互设计原生验收完成（仅设计，尚未进行代码落地）：[设计优化规范](../../VoiceStudio-设计预览/VoiceStudio-V2.5-视觉与交互优化规范.md) · V2.5 原生设计稿（历史版本，已清理）。当前程序仍是此前已部署的 V2.4 结构化校准版本，后续实现应以用户确认的 V2.5 为新基准。

### V2.5 工作习惯精修（设计稿更新，未落地代码）

最新原生设计稿：VoiceStudio-Desktop-V2.5-habits-refined.fig（历史版本，已清理）。详细字号、行高、内边距和六组原生回读结果见 [V2.5 视觉与交互优化规范 §7](../../VoiceStudio-设计预览/VoiceStudio-V2.5-视觉与交互优化规范.md)。原业务内容和状态不变，后续 UI 还原使用最新版。

### V2.5 全页面精修（最新设计基准）

[VoiceStudio-Desktop-V2.5-detail-refined.fig](../../VoiceStudio-设计预览/VoiceStudio-Desktop-V2.5-detail-refined.fig) 是当前最新原生设计稿，包含48张响应画板、12菜单及工作习惯修订；细节与验收见 [视觉与交互优化规范 §8](../../VoiceStudio-设计预览/VoiceStudio-V2.5-视觉与交互优化规范.md)。尚未落地至Flutter/Python，后续按此文件重新导出节点基准。

### 旧设计稿清理（2026-12-27）

当前唯一原生设计稿为 [VoiceStudio-Desktop-V2.5-detail-refined.fig](../../VoiceStudio-设计预览/VoiceStudio-Desktop-V2.5-detail-refined.fig)，清理后的完整版本。旧版本页面和本地旧版 .fig 已移除，图标及封面库迁移到最新版。历史需求、代码、样式基准及验收记录保留；不再引用旧 .fig 作为当前交付。

### V2.5 原生设计落地

已完成六业务模块 Flutter 落地，共用按钮、状态、面板、响应式令牌及原资源统一管理，代码注释采用中文。详情见 [V2.5 原生设计落地与验收](./VoiceStudio-V2.5-原生设计落地与验收.md)，与唯一最新 Figma 稿对应；真实业务数据和模型训练不模拟。

### 公共组件与全自研源码中文注释（V2.5）

公共组件目录 `frontend/lib/ui/components/` 作为独立 Dart library，不依赖应用 `part`，公开通用按钮、面板、状态徽标、文字、图标及交互动效；业务专属功能仍按模块组织。新增/修改代码中的自然语言说明统一中文，保留技术指令和业务值。详见 [公共组件与中文注释重构验收](./VoiceStudio-V2.5-公共组件与中文注释重构验收.md)。
