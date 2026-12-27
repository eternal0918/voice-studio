# VoiceStudio 模块与接口约定

从 VoiceStudio 根目录执行下列命令。保留桌面程序与后端的一键启动方式。原 app_flutter 目录迁入 frontend，原 engine_python 目录迁入 backend。

| 路径 | 职责 |
|---|---|
| [frontend/lib](../frontend/lib/) | Flutter 页面、组件、动效、主题与交互。界面通过 [StudioClient](../frontend/lib/data/studio_client.dart) 发起服务请求，组件测试可注入替代实现 |
| [frontend/host.cs](../frontend/host.cs) | Windows 窗口、文件选择、启动与关闭本机服务、向 Flutter 交付会话参数 |
| [backend/server.py](../backend/server.py) | 本机 HTTP 入口、鉴权、进程会话 |
| [backend/services/studio.py](../backend/services/studio.py) | 业务规则、授权、草稿、音色与版本、任务和数据持久化 |
| [backend/media/audio.py](../backend/media/audio.py)、[jobs.py](../backend/tasks/jobs.py)、[worker.py](../backend/worker.py) | 音频处理、资源预算、模型子进程 |
| [backend/tools](../backend/tools/) | 依赖下载、模型清单及初始化。依赖锁文件和 GPU 依赖清单位于 backend |
| [tests](../tests/) | 跨模块、原生窗口及需要完整运行环境的流程测试 |
| desktop、desktop.staging | 正式和临时构建产物 |
| models、runtimes | 原位复用大文件和虚拟环境，后端按工程根目录定位。用户库仍由 VS_HOME 或系统本地应用数据目录决定 |

## 交互边界

1. 宿主负责装配。以工程目录为工作目录，调用 runtimes 下的 Python 启动 backend/server.py。标准输入首行是临时令牌，标准输出首行是回环端口。宿主接收拖放文件后通过管道发送文件列表，关闭管道触发服务退出。
2. Flutter 从 VS_PORT 和 VS_TOKEN 取得连接参数。只有客户端处理 HTTP、JSON、令牌和超时。窗口、字体与外观由前端管理。音色库、训练文件、业务校验和模型状态由后端管理。
3. GET /status 返回轻量状态。POST /action 接受含 action 字段的 JSON 对象，例如 `{"action":"state"}` 获取完整状态。会话采用 Bearer 令牌，未授权返回 403，业务异常返回 400 和 error 字段。业务动作见 [Studio.command](../backend/services/studio.py)。
4. 修改动作名、参数或响应字段时，同时更新消费者和联调测试。页面不得直接访问 SQLite、模型文件或调用 Python 脚本。后端不依赖 Flutter 控件和页面布局。

## 独立开发与联调

前端可在没有 Python 服务的情况下构建、分析和执行组件测试。首次开发先通过构建脚本解析 Flutter 依赖。

```powershell
.\frontend\build.ps1 -Stage
Push-Location frontend
try {
    dart analyze lib test
    flutter --no-version-check test --no-pub
} finally { Pop-Location }
```

后端独立测试使用现有 Python 环境和本地模型目录，无需启动 Flutter。仅首次安装或修复时才需要运行 `.\backend\setup.ps1`，可选参数 `-ProxyPort 7897`。

```powershell
& .\runtimes\py\Scripts\python.exe -m unittest discover -s backend/tests -v
```

联调使用临时数据目录，首条命令直接连接真实 Python 服务，验证获取状态、创建音色、回读和关闭。第二条验证临时构建的原生窗口。

```powershell
dart tests/session.dart
& .\runtimes\py\Scripts\python.exe tests/window.py --stage
```

根目录 `build.ps1` 转发到前端构建，默认输出 desktop。`setup.ps1` 依次运行后端初始化和前端构建。其他回归场景见[运行记录](verification.md)。

## 当前工程目录（结构化校准版）

- `frontend/lib/main.dart`：启动入口；`app/` 为应用外壳与页面路由，`data/` 为本地 API 客户端，`platform/` 为 Windows 窗口适配，`ui/` 为主题、设计 Token、公共控件及图标，`features/` 按语音创作、音色、数据集、训练、历史和设置分目录，`qa/` 专门存放运行时布局采集。
- `backend/server.py`、`backend/worker.py` 保留进程入口；`services/` 管理业务状态和数据，`media/` 管理音频，`tasks/` 管理独立任务与资源保护，`engines/` 为模型适配，`tools/` 和 `tests/` 保留安装工具及独立测试。
- 布局采集入口为 `tests/layout_matrix.py`，校验器为 `tests/layout_check.py`；默认不捕获截图。详见结构化验收文档。


> 2026-12-27 结构化校准与工程目录分组验收：[VoiceStudio-V2.4-结构化校准与工程分组验收](VoiceStudio-V2.4-结构化校准与工程分组验收.md)。

### V2.5 原生设计落地

已完成六业务模块 Flutter 落地，共用按钮、状态、面板、响应式令牌及原资源统一管理，代码注释采用中文。详情见 [V2.5 原生设计落地与验收](./VoiceStudio-V2.5-原生设计落地与验收.md)，与唯一最新 Figma 稿对应；真实业务数据和模型训练不模拟。

### 公共组件与全自研源码中文注释（V2.5）

公共组件目录 `frontend/lib/ui/components/` 作为独立 Dart library，不依赖应用 `part`，公开通用按钮、面板、状态徽标、文字、图标及交互动效；业务专属功能仍按模块组织。新增/修改代码中的自然语言说明统一中文，保留技术指令和业务值。详见 [公共组件与中文注释重构验收](./VoiceStudio-V2.5-公共组件与中文注释重构验收.md)。
