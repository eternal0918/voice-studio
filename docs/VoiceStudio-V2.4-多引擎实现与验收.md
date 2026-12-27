# VoiceStudio V2.4 多引擎实现与验收

日期：2026-12-27；对应 [PRD V1.6](VoiceStudio-产品需求文档-PRD.md)、[详细设计 V1.6](VoiceStudio-详细设计文档.md)、[多引擎选型](VoiceStudio-多引擎选型与验收.md)。

## 1. 本版范围与兼容边界

- 新接入 Qwen3-TTS-12Hz-0.6B-Base 和 Fun-CosyVoice3-0.5B-2512，保留 GPT-SoVITS v2Pro/v2 的旧音色、成对训练权重、历史和原默认设置。参考档案无专属训练权重；只有实际权重更新、独立 checkpoint、同引擎新进程核验通过后才新增训练版。
- settings 引擎页按真实 catalog 启用或禁用默认/备用引擎选项，展示推理与训练状态；备用选择需要用户确认，不自动迁移旧训练版。训练版固定所属引擎。实际历史记录采样率和 marks 保留，跨引擎/不兼容采样率禁止无提示混拼，失败或取消不提交半成品。
- 合成文稿支持中文、英文与中英混读；沿用原段、内部 64 码点安全分段、语速、段末停顿及候选语义。旧 GPT 三项官方 NLTK 离线 G2P 资源 SHA256 已核。录音校对 180 字、训练和 ASR 中文基线不变。
- Qwen Base 参考档案逐段使用授权参考、Auto 中英混读，语速使用 FFmpeg atempo 保音高后处理。Qwen 0.6B 官方 CustomVoice 格式训练版仅自然语气，推理不接收/不要求逐段参考、不得接受非自然语气指令。CosyVoice3 参考档案使用实际参考；其部分层训练已独立完成工程验证，并且训练版仍需合法参考。新引擎训练均不可续训（取消从头重试）。不将参考克隆或冻结参数推理称为训练。

## 2. 锁定资源与独立运行环境

| 引擎 | 本地模型与运行时 | 官方模型修订 | 官方源码提交 |
|---|---|---|---|
| Qwen3-TTS 0.6B-Base (`qwen3-tts`) | `models/qwen3-tts`；`runtimes/qwen-tts/venv` | `5d83992436eae1d760afd27aff78a71d676296fc` | `022e286b98fbec7e1e916cb940cdf532cd9f488e` |
| Fun-CosyVoice3 0.5B (`cosyvoice3`) | `models/cosyvoice3`；`runtimes/cosyvoice3/venv` | `29e01c4e8d000f4bcd70751be16fa94bf3d85a18` | `06becc8476ae40d1cb9afe8143e7311e650a301c` |
| GPT-SoVITS v2Pro/v2 | 原有模型目录；`runtimes/py` | 原已有资源清单 | 原源代码保留 |

两套新基础权重已完整取得官方固定版本，SHA256 已校验；资源清单见 `backend/engines/protocol.py`、安装脚本及固定版本 model manifest。独立解释器、工作进程与依赖隔离，避免覆盖既有 GPT 环境。Qwen 运行 PyTorch 2.5.1+cu124、CUDA 12.4、Python 3.11.6、BF16/SDPA；CosyVoice3 在 Windows 使用其官方 ONNX CPU provider 提取参考特征，合成 LLM/DiT/HiFT 使用 CUDA（不是整引擎静默 CPU 回退）。模型加载、运行和业务生成使用本地资源，安装阶段与运行阶段分离。硬件：本机 NVIDIA GeForce RTX 4060 Laptop GPU，8 GiB VRAM。

## 3. 实际参考克隆 CUDA 烟测（AT-12/13 工程部分）

同一合法的 Windows SAPI 合成参考样本，两套新引擎分别由独立进程加载，实际在 `cuda:0` 生成 3 个逻辑段（中文、英文、混读）；WAV 为真实输出、24 kHz PCM16 单声道，marks 与原段对应。

| 实测项目 | 旧 GPT 中英文 | Qwen 0.6B Base | CosyVoice3 0.5B |
|---|---:|---:|---:|
| 原逻辑段数 | 4 | 3 | 3 |
| 音频时长 | 25.96 s | 14.88 s | 15.52 s |
| 实际采样率 | 32 kHz | 24 kHz | 24 kHz |
| 总壁钟时间（含加载） | 本轮未记录 | 35.67 s（初次 40.23 s） | 30.13 s |
| CUDA peak allocated | 本轮未记录 | 未记录 | 1.767 GiB |
| CUDA peak reserved | 本轮未记录 | 2.691 GiB | 1.877 GiB |
| 采样期整机最小空闲显存 | 本轮未记录 | 3.037 GiB（初次 3.001 GiB） | 3.809 GiB |
| 原逻辑段起始 marks（秒） | 原文及 marks 已保留 | 0.00 / 5.92 / 10.32 | 0.00 / 5.56 / 10.76 |
| 证据 | `runtimes/bilingual-qa/bilingual-output.wav` | `runtimes/engine-smoke/qwen3-tts/metrics.json`、`probe.log`、`reference.wav` | `runtimes/engine-smoke/cosyvoice3/metrics.json`、`probe.log`、`reference.wav` |

模型实际测试文本：

1. 清晨的海面很安静，我们一起沿着小路慢慢走。
2. Today is a good day. Let us enjoy the morning together.
3. 今天用 VoiceStudio 试试 English 和中文混读。

两套参考推理 marker 已写入 `runtimes/engine-ready/qwen3-tts.json`（最新 01:01:30 +08；初次 00:57:56）与 `runtimes/engine-ready/cosyvoice3.json`（00:57:04 +08），绑定实际 worker、模型及运行时指纹；文件或运行时改变后必须重新验证。参考已验证并不代表训练已验证；此处仅是工程可用性证明。上述内存为 PyTorch CUDA 进程分配/保留与整机最小空闲的分别记录，不可混为整机峰值；单次短烟测不能推定任意长稿、并发训练或其他显存条件的性能。

## 4. 真实训练与独立重载（AT-14）

**两个新引擎的真实部分层训练、checkpoint 及独立进程重载工程验证均已成功完成。Qwen 清理模型目录陈旧 .part 文件后重新完成参考推理与训练/独立重载验证，两个最新指纹均通过；初次实测证据仍予保留，当前就绪状态以最新 marker 为准。**

| 引擎 | 当前训练路径 | 当前验证状态 |
|---|---|---|
| Qwen | `qwen-official-sft-partial-layers`：官方 SFT 格式的部分层微调（非全参数 SFT）；自定义 speaker `voice_studio`；训练版自然语气 | 实际 CUDA 更新及独立 checkpoint 新进程验证通过，训练 marker 已写入并在指纹变化后复验通过；仅自然语气 |
| CosyVoice3 | `cosyvoice3-lm-partial-layers`：LM 部分层与解码器微调（非全参数训练）；训练版仍依赖合法参考 | 实际 CUDA 更新及训练 checkpoint 两次独立重载通过，训练 marker 已写入；仍需合法参考 |

Qwen 实测：6 条 Windows SAPI 合成训练片段、独立第7条留出样本，1 epoch、2 optimizer steps、144,721,664 个可训练参数；初始 SHA256 `9eb4c74d405a82bc93b7a92c2359f18cd5979b9b467ef484a37961012a75eba9`，更新后 SHA256 `434b471ee2545903b3e4f2ed54d770f13c291eb274b3d0d4517386e76f0cb99c`，两者不同。训练实际 peak allocated 3.260 GiB、reserved 3.338 GiB，训练+内部试听+独立重载总耗时 60.57 秒、整机最小空闲显存 2.353 GiB；内部试听峰值 reserved 2.287 GiB、第二个新进程实际重载 2.182 GiB，24 kHz 输出。真实 checkpoint、training-result.json、preview.wav、fresh-verify.wav、probe.log、marker.json 均位于 `runtimes/engine-smoke/qwen3-tts/training/20261227-005803-dd7ca6`。初次独立 `qwen3-tts.training.json`（00:59:04 +08）为 training=true、trainedToneReference=false；因清理陈旧 .part 文件引起指纹变化，再次真实训练及独立重载通过，训练步骤、可训练参数、前后权重 SHA256、峰值 allocated/reserved 和独立重载峰值均与初次一致。复验总耗时 58.88 秒、最小空闲显存 2.400 GiB；最新证据于 `runtimes/engine-smoke/qwen3-tts/training/20261227-010130-cc4df8`，最新训练 marker（01:02:29 +08）为 training=true、trainedToneReference=false 且绑定当前参考及训练指纹；此证据只说明真实局部层训练及独立重载，不代表全参数微调或真人克隆质量。

CosyVoice3 实测：6 条 Windows SAPI 合成训练片段及独立第7条留出参考，1 epoch、6 次真实 CE backward/Adam optimizer steps，20,970,240 可训练参数。初始 SHA256 `562d4743d10998df2d85cfcbab862c2ad503123b09a87a0b2dd88a39248f225e`，更新后 SHA256 `2d47a2349e00d1e2f3bcfa7615e6461ce4676e0c156562ac5f2b299667bc3ef8`；checkpoint LLM SHA256 `9647647e1cdb33b5f2df8e8d4d5daef09c1f3dd0162d899bc2767cebbbfbc31b`。训练 peak allocated 1.324 GiB、reserved 1.473 GiB，训练和重载总耗时 66.52 秒，NVML 最小空闲 3.85 GiB。第一次独立重载试听 6.76 秒，第二次独立进程生成 10.08 秒，两个逻辑段 marks 为 0 / 4.76 秒，实际 24 kHz，第二次 CUDA peak allocated 1.767、reserved 1.879 GiB。证据位于 `runtimes/engine-smoke/cosyvoice3/train-20261227-005917`（`cosyvoice3-trained/training.json`、`metrics.json`、`train.log`、`fresh.log`、`preview.wav`、`fresh.wav`）；`runtimes/engine-ready/cosyvoice3.training.json`（01:00:24 +08）验证 training=true、trainedToneReference=true。该证据表明 LM 部分层与解码器实际更新、独立重载成功，不代表全参数训练或真人语气质量。

训练放行需完整记录：实际 optimizer steps、可训练参数数、变化前后 SHA256、峰值 allocated/reserved、整机余量、独立产物及同一 checkpoint 新进程实际留出试听。训练 marker 单独校验当前 worker/源码、模型与运行时指纹。训练失败不得新增版本，取消只清理本任务临时资产；旧数据、默认设置与历史不受影响。真人授权说话人音色/口音/语气相似性后续依据 AT-14 盲听验证。

## 5. 原生设计稿与回归证据

- Figma V2.4 本地补稿文件（历史版本，已清理），在 V2.1/2.2 原设计上新增独立页面。明暗 × 1440/1280/960 三尺寸共 12 原生可编辑菜单态（默认4项、备用排除当前默认后3项），两张 Qwen 训练版语气限制明暗规范。示例的启用/禁用状态用于 UI 表达，不等于机器当前真实运行能力；旧原稿保留。
- 本轮 Flutter 测试实际通过 68 项，后端测试实际通过 30 项。包括多引擎能力状态、旧/新引擎切换与版本绑定、参考克隆、真实训练门槛、长文/中英文、响应式 UI 与不支持操作禁用等回归；这些自动测试不能替代真实 GPU/听感/重新加载验证。
- 旧 GPT 中英文另完成 9 项 CPU 回归与离线 G2P、自本机真实 CUDA 四段输出、原文及 marks 保留。三套语言路线均保留旧 ASR/训练中文边界。

## 6. 验收判定

| 验收编号 | 此次实际范围 | 后续门槛 |
|---|---|---|
| AT-12 | 旧 GPT 中英文实机与 CPU 路由、离线 G2P 工程验证通过 | 代表性真实授权音色、口音、长英文和混读的真人听感 |
| AT-13 | Qwen/CosyVoice3 独立本机 CUDA 三段参考烟测，实际 WAV/rate/marks、时延、显存与 marker 已取得 | 多真实参考语气、长稿、同授权人跨语言音色自然度与可懂度 |
| AT-14 | Qwen 和 CosyVoice3 真实部分层训练/独立重载工程验收通过；Qwen 指纹变化后真实复验亦通过 | 更长训练与真实授权音色质量 |
| AT-15 | 自动化兼容与能力门槛回归完成；当前既有默认不迁移 | 实际用户音色质量、异常中断恢复及更长时间压力测试；发布构建/启动原生 QA 已通过 |

实测并未比较两套新模型的真人克隆质量，也没有证明任何引擎具有更好的表达或相似度。优先选择策略以各引擎实际能力、资源预算和用户显式意愿为准，不能仅凭模型规格或本次短样本的耗时排序进行默认迁移。

## 7. 本机发布验收（2026-12-27 01:04）

- 发布候选明暗主题各 9 张原生页面渲染通过，无 Flutter 错误日志；真实 Windows 窗口拖拽、最大化/恢复、布局填充及交互命中检查通过。随后在独立测试库验证已部署版本的 9 页原生渲染，退出码 0。
- 已在原程序关闭后部署至 `desktop/VoiceStudio.exe`；逐个 SHA256 核对 102 个发布文件与 staging 一致。旧发布已完整备份至 `runtimes/desktop.before-v24-20261227-010416`，不修改实际用户数据库和默认引擎。
- 部署后 catalog 复核：v2Pro/v2/Qwen3-TTS/CosyVoice3 参考与训练入口均可用；v2Pro、Qwen、Cosy 训练已完成工程实测，v2 旧有训练入口未单独复验。Qwen 训练版仅自然语气；Cosy 训练版支持逐段真实参考。新引擎均使用独立本地 CUDA 工作进程，不静默降级。
- 实机样图：[浅色引擎页](./VoiceStudio-V2.4-多引擎实现与验收.asset/engines-light.png)、[深色引擎页](./VoiceStudio-V2.4-多引擎实现与验收.asset/engines-dark.png)、[已部署引擎页](./VoiceStudio-V2.4-多引擎实现与验收.asset/engines-deployed.png)。


> 2026-12-27 结构化校准与工程目录分组验收：[VoiceStudio-V2.4-结构化校准与工程分组验收](VoiceStudio-V2.4-结构化校准与工程分组验收.md)。
