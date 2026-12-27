# VoiceStudio 多引擎选型与验收

日期：2026-12-27；对应 [PRD V1.6](VoiceStudio-产品需求文档-PRD.md)、[详细设计 V1.6](VoiceStudio-详细设计文档.md)。

**决策与边界**：按用户确认新增 Qwen3-TTS-12Hz-0.6B-Base + Fun-CosyVoice3-0.5B-2512，保留 GPT-SoVITS v2Pro/v2。模型选择是产品目标，下载、安装、代码接入和参考试听不等于真实训练通过；用户现有默认设置、音色及历史不自动迁移。

## 1. 官方模型与适配取舍

| 模型 / 内部 key | 官方能力与依据 | VoiceStudio 目标与限制 |
|---|---|---|
| Qwen3-TTS-12Hz-0.6B-Base / `qwen3-tts` | 上游 Base 支持短参考语音克隆；官方项目覆盖中文、英文、日语、韩语、德语、法语、俄语、葡萄牙语、西班牙语、意大利语，提供单说话人微调说明。参见 [模型卡](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-Base)、[Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS)、[单说话人微调](https://github.com/QwenLM/Qwen3-TTS/blob/main/finetuning/README.md)。 | 先验中文、英文、中英混读及同一授权说话人真实参考克隆；Base 的参考模型不是 CustomVoice 固定 speaker 或 VoiceDesign。Base 逐段使用真实参考，Auto 路径用于中英混读；官方单说话人 SFT 输出 CustomVoice，自定义 speaker 推理只允许自然语气、不读取逐段参考且 0.6B 不支持语气指令（`instruct=None`）。语速使用 FFmpeg atempo 保音高后处理，不是原生 speed_factor；本机推理尚待验证。 |
| Fun-CosyVoice3-0.5B-2512 / `cosyvoice3` | 上游支持参考、跨语种合成与指令式控制，覆盖中、英、日、韩、德、西、法、意、俄九种语言，并提供训练/推理代码。参见 [模型卡](https://huggingface.co/FunAudioLLM/Fun-CosyVoice3-0.5B-2512)、[官方项目](https://github.com/FunAudioLLM/CosyVoice)、[技术示例](https://funaudiollm.github.io/cosyvoice3/)。 | 优先验证参考合成及中英混读；指令式语气/速度若确有本机实测再逐项开放，不能由于有 API 就承诺每种情感都准确。仅接入用户指定 Base 版本，不私自替换成 RL 或别的模型。 |
| GPT-SoVITS / `v2Pro`, `v2` | 既有 [运行验证](verification.md) 记录本机短样本 32 kHz 推理和 v2Pro 工程训练，既有中文/长文证据独立保留。 | 老音色、旧权重、历史兼容；V1.5 合成中英文路由继续保留。模型和版本必须逐次核对，不静默 fallback 成兼容引擎。 |

上游语言清单不代表本应用已经开放对应语言。首轮产品验证限中文、英文、中英混读；如果某一引擎单语可用而混读或语气未通过，应明确标注实际边界，而非宣传十种/九种语言全部可用。两官方模型卡标记 Apache-2.0；权重、代码、tokenizer、配套运行依赖及用户录音授权仍需逐项核对，不以主库许可代替数据/输出使用要求。

### 参考克隆和真实训练是两个产品能力

- **参考档案**：使用同一已授权说话人的实际短音频、准确参考文字及语气输入，模型只推理、不更新权重。可缓存该引擎真实参考特征（如支持），但缓存、参考 profile、生成 WAV 均不是训练 checkpoint。没有对应语气参考或指令效果未验收时，不能伪造自然/温柔/开心等标签当前可用。沿用数据集现有 3.1–9.9 秒合格参考作为初测输入，其他参考长度仅在引擎验证后调整。
- **训练版**：必须真实执行模型自身支持的单说话人训练/微调，产生独立 checkpoint，并由同一模型/引擎重新加载、通过独立留出试听才登记唯一版本。Qwen 官方流程以录音、文本和参考音频为训练数据，先生成语音码，再做单说话人 SFT；训练后的 speaker 必须使用实际验证的推理路径。VoiceStudio 采用部分层真实微调、官方格式 CustomVoice checkpoint，而非全参数 SFT；记录实际更新参数、更新步数、权重哈希变化及 CUDA 峰值，取消后从头重试。训练版仅自然语气、不要求逐段参考。CosyVoice3 必须另证训练脚本、权重格式、训练产物与原引擎重载链路。
- **语气适配**：先尝试同一说话人的真实指定语气参考；训练后的 speaker/指令也要分别验证音色相似度、语气可辨性和自然度；Qwen 0.6B CustomVoice 仅自然语气，禁止以自然语气替代用户指定非自然语气。参考可用、训练通过、表达控制通过三个维度独立。音色相似度与跨语种口音并非一回事，不保证 100% 复刻或母语级英文。

## 2. 本机 RTX 4060 Laptop 8 GiB 可行性判断

目标本机：Ryzen 9 7945HX，64 GB RAM，NVIDIA RTX 4060 Laptop 8 GiB；实际 free VRAM 随桌面应用变化。本项目既有资源护栏（历史 GPT cap 最大 4.5 GiB 等）不能直接推定新模型可行。

| 阶段 | 理论估算/风险 | 必须取得的实际证据 |
|---|---|---|
| 模型权重与磁盘 | 若只按标称主模型参数 × 2 bytes，0.6B 与 0.5B 各约 1.12 与 0.93 GiB；这不是整套权重或推理显存。已定义文件清单中 Qwen 大权重合计约 2.51 GB、CosyVoice3 大权重合计约 5.42 GB（`backend/engines/protocol.py` 的精确文件长度求和，不含配置、环境和临时文件）。 | 核对模型修订、文件清单与精确长度/hash、本机可用磁盘、runtime 依赖和真实加载路径；记录 CUDA 设备与 PyTorch allocated/reserved、设备 VRAM peak/free、RAM、首包与总耗时。 |
| 参考推理 | tokenizer、声学/流模型、vocoder、激活、KV cache、混合精度、驱动及工作区会改变实际预算；不把下载文件大小当显存。 | 单引擎单重任务运行，验证模板短参考、中文/英文/混读、长文、取消。先短输入，逐步增加；超安全预算即拒绝，不静默 CPU 或改引擎，不同时常驻双模型。 |
| 训练微调 | 粗略混合精度 AdamW 全量每可训练参数约 12–16 bytes（权重、梯度、优化器与可能的主权重），仅主模型约 Qwen 6.7–8.9 GiB、Cosy 5.6–7.45 GiB，尚未计激活、其他组件和驱动。实际参数可训练比例及优化器实现会改变数值。8 GiB 下全量 SFT 高风险，不据此宣称必定成功或必定不可能。 | 优先验证官方单说话人路径的最小可复现训练；可训练参数、真实前向/反向、optimizer step 和权重差异、保存 checkpoint、独立重载及留出试听、真实峰值设备余量。仅在引擎确认支持且验证可重载时考虑冻结/低秩适配/梯度累积等低显存策略。若不可安全完成，明确训练不可用，仍可开放已验证参考克隆。 |

## 3. 本机集成协议及状态快照

`backend/engines/protocol.py` 当前已定义模型 key、独立进程入口、安装文件清单、就绪证据及 worker JSON 契约。新引擎各自使用独立环境：

| 引擎 | 本机模型目录 | 本机环境 | 锁定模型修订 |
|---|---|---|---|
| qwen3-tts | `models/qwen3-tts` | `runtimes/qwen-tts/venv` | `5d83992436eae1d760afd27aff78a71d676296fc` |
| cosyvoice3 | `models/cosyvoice3` | `runtimes/cosyvoice3/venv` | `29e01c4e8d000f4bcd70751be16fa94bf3d85a18` |
| v2Pro / v2 兼容 | 原 GPT 模型目录 | 原 `runtimes/py` | 既有清单 |

初始化允许从官方来源下载并核验固定资源，日常业务必须本机离线；不得在失败时隐式联网、替换引擎、改用户默认或上传用户素材。`installed` 与 `ready/inference/reference` 不等同；后者要求真实本机 CUDA smoke 证据 `runtimes/engine-ready/<key>.json` 与当前 worker、模型与解释器指纹匹配。训练能力与参考推理独立，训练放行另要求 `runtimes/engine-ready/<key>.training.json`，`training=false` 必须显式反馈未验收或失败原因。catalog 已定义 `trainingMethod`、`trainingMethodLabel`、`trainedToneReference`、`trainingResume`、`speedControl`；旧 GPT 的前述两项布尔能力为 true，Qwen 均 false；CosyVoice3 trainedToneReference 在独立训练通过且 requires_reference 为真才启用，trainingResume=false；Qwen speedControl=postprocess（atempo），其他 native。Qwen 真实方法 key 为 `qwen-official-sft-partial-layers`，独立训练验证前不发布可训练能力；CosyVoice3 真实部分层方法 key 为 `cosyvoice3-lm-partial-layers`，参考与训练独立验收均已取得工程证据，训练版仍要求合法参考；当前可选状态以各自最新 marker 为准。

**状态快照（2026-12-27 00:35:50 +08，只读 catalog 查询，不代表之后安装进度）**：`v2Pro/v2` 均 installed/ready/reference/training=true、sampleRate=32000（旧兼容能力标志；不等于所有引擎的真人训练质量均已实测）；`qwen3-tts`、`cosyvoice3` 此时 installed=false、ready/inference/reference/training=false、sampleRate=null，原因运行环境或模型尚未完整安装，真实训练及同引擎试听未验证。随着安装和实测按实际 catalog 更新，不用此快照代替运行状态。

**V1.6 后续已取得证据**：双新基础模型锁定的官方权重均完整下载、SHA256 核验通过；随后各自独立环境及真实 CUDA 参考克隆三段已通过并写入各自 marker；Qwen 与 CosyVoice3 实际部分层训练与新进程重载均通过；Qwen 清理陈旧 .part 后参考和训练均已完成真实复验，运行状态以最新 catalog 为准。完整证据与最新状态见 [V2.4 工程验收](VoiceStudio-V2.4-多引擎实现与验收.md)。旧 GPT 已在真实 CUDA 生成中英文混合四段、25.96 秒音频，原文及原段 marks 保留，9 项 CPU 回归和离线 G2P 通过，三项官方 NLTK 资源 SHA256 已核（见 `backend/tools/nltk_setup.py`）；未将工程生成成功等同于真人口音/听感验收。

输出 PCM16 单声道 WAV，依据实际 header 记录 `rate`；旧 GPT 实测 32 kHz，新引擎预期 24 kHz 不能在 smoke 前当成实测。每逻辑用户段一个 mark，逐段真实时长，源文稿及参数保留；只拼接相同引擎/版本/兼容采样率的未改 PCM，禁止跨引擎静默混拼。训练版必须绑定 engine、原基础模型修订及独立 checkpoint 身份；GPT 旧成对权重路径不改，新的 checkpoint-dir 只在原引擎真实训练并重载验收后登记。参考引擎可显式选择已 ready 选项，已有默认与训练版本不自动迁移。

## 4. 放行次序与非破坏回退（AT-13～15）

| 门槛 | 具体判定 | 失败行为 |
|---|---|---|
| M0 安装 | 精确模型与依赖完整；断开网络后从本地加载；初始 catalog 可区分未安装与未实测。 | 显示缺项与修复路径，不以下载进度伪造 ready。 |
| M1 参考克隆 | 每引擎分别真实 CUDA smoke、有效 WAV、语言及资源记录；固定同一合法参考，用未训练的中/英/混读文本试听；原文及实际语气不篡改；Qwen 参考档案可选合法的逐段语气参考，CustomVoice 训练版只接受自然语气。 | 缺项/显存保护/音频错误明确拒绝，未验证能力不可选；保留旧引擎及旧草稿。 |
| M2 语气与质量 | 同一授权说话人留出录音，中文/英文/混读可懂度、发音/口音、语气可辨、音色相似与自然度分开评价；盲听对照参考克隆与真实训练版。 | 不把接口/参数支持当听感已验证；语气、语言能力按单项真实开放。 |
| M3 真实训练 | 每引擎独立通过实际权重更新、可读 checkpoint、同引擎独立进程重载、留出样本试听及 8 GiB 资源测量。 | 失败/取消清理仅本任务临时产物，训练仍 unavailable，不新增版本；不会删除或覆盖旧资产。 |
| M4 兼容与回退 | 旧 v2Pro/v2 音色/训练版本与历史/草稿、导出独立文件可读；改变默认不改训练版本；显式同引擎候选单段替换保留 A/C PCM、重算 marks；新参考/训练版采用需用户确认。 | 引擎不可用时说明原因，用户显式选旧版或重新生成；不自动迁移、不混用权重、不静默降级。 |

只有 Qwen 实际参考推理及微调均通过之后，才可推荐用户将 Qwen 用于新音色；推荐不等于修改已有默认。CosyVoice3 同样按实测能力使用，历史 GPT 成对权重及旧训练版本保留。任何未通过项目均保持可见、可追踪的未验收状态。

- 多引擎实际设计补稿：Figma V2.4 本地原生文件（历史版本，已清理）。独立新增12个默认/备用引擎菜单态（明暗、三尺寸）+2张Qwen训练版自然语气限制说明，保留原稿；菜单可用状态是设计示例，不代表实际本机运行状态。

- 最新 V2.4 本机工程证据、Figma 原生补稿、真实参考及训练验收状态见 [VoiceStudio V2.4 多引擎实现与验收](VoiceStudio-V2.4-多引擎实现与验收.md)。
