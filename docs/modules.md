# VoiceStudio 模块与接口约定

从 VoiceStudio 根目录执行下列命令。保留桌面程序与后端的一键启动方式。原 app_flutter 目录迁入 frontend，原 engine_python 目录迁入 backend。

| 路径 | 职责 |
|---|---|
| [frontend/lib](../frontend/lib/) | Flutter 页面、组件、动效、主题与交互。界面通过 [StudioClient](../frontend/lib/studio_client.dart) 发起服务请求，组件测试可注入替代实现 |
| [frontend/host.cs](../frontend/host.cs) | Windows 窗口、文件选择、启动与关闭本机服务、向 Flutter 交付会话参数 |
| [backend/server.py](../backend/server.py) | 本机 HTTP 入口、鉴权、进程会话 |
| [backend/studio.py](../backend/studio.py) | 业务规则、授权、草稿、音色与版本、任务和数据持久化 |
| [backend/audio.py](../backend/audio.py)、[jobs.py](../backend/jobs.py)、[worker.py](../backend/worker.py) | 音频处理、资源预算、模型子进程 |
| [backend/tools](../backend/tools/) | 依赖下载、模型清单及初始化。依赖锁文件和 GPU 依赖清单位于 backend |
| [tests](../tests/) | 跨模块、原生窗口及需要完整运行环境的流程测试 |
| desktop、desktop.staging | 正式和临时构建产物 |
| models、runtimes | 原位复用大文件和虚拟环境，后端按工程根目录定位。用户库仍由 VS_HOME 或系统本地应用数据目录决定 |

## 交互边界

1. 宿主负责装配。以工程目录为工作目录，调用 runtimes 下的 Python 启动 backend/server.py。标准输入首行是临时令牌，标准输出首行是回环端口。宿主接收拖放文件后通过管道发送文件列表，关闭管道触发服务退出。
2. Flutter 从 VS_PORT 和 VS_TOKEN 取得连接参数。只有客户端处理 HTTP、JSON、令牌和超时。窗口、字体与外观由前端管理。音色库、训练文件、业务校验和模型状态由后端管理。
3. GET /status 返回轻量状态。POST /action 接受含 action 字段的 JSON 对象，例如 `{"action":"state"}` 获取完整状态。会话采用 Bearer 令牌，未授权返回 403，业务异常返回 400 和 error 字段。业务动作见 [Studio.command](../backend/studio.py)。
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
