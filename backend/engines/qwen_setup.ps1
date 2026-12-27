param(
    [switch]$Modern,
    [switch]$WithDemo,
    [string]$Python312 = '',
    [switch]$SkipModel
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$Runtime = Join-Path $Root 'runtimes\qwen-tts'
$Source = Join-Path $Runtime 'source'
$Venv = Join-Path $Runtime 'venv'
$Python = Join-Path $Venv 'Scripts\python.exe'
$Commit = '022e286b98fbec7e1e916cb940cdf532cd9f488e'
$Downloader = Join-Path $PSScriptRoot 'qwen_download.py'
$SystemPython = (Get-Command python -ErrorAction Stop).Source

if (!(Test-Path -LiteralPath $Runtime)) {
    New-Item -ItemType Directory -Path $Runtime | Out-Null
}
if (!(Test-Path -LiteralPath (Join-Path $Source '.git'))) {
    git clone --no-checkout https://github.com/QwenLM/Qwen3-TTS.git $Source
    if ($LASTEXITCODE) { throw 'Qwen official source clone failed' }
    git -C $Source checkout --detach $Commit
    if ($LASTEXITCODE) { throw 'Qwen pinned official commit missing' }
}
$ActualCommit = (git -C $Source rev-parse HEAD).Trim()
if ($ActualCommit -ne $Commit) { throw 'Qwen source revision mismatch' }

if (!$SkipModel) {
    & $SystemPython $Downloader model --workers 4
    if ($LASTEXITCODE) { throw 'Qwen official model download/verification failed' }
}

if (!(Test-Path -LiteralPath $Python)) {
    if ($Modern) {
        if (!$Python312) {
            $Candidates = Get-ChildItem -LiteralPath "$env:APPDATA\uv\python" -Directory -Filter 'cpython-3.12.*' -ErrorAction SilentlyContinue
            if ($Candidates) { $Python312 = Join-Path ($Candidates | Sort-Object Name -Descending | Select-Object -First 1).FullName 'python.exe' }
        }
        if (!$Python312 -or !(Test-Path -LiteralPath $Python312)) {
            throw 'Provide a locally installed Python 3.12 path; no global SDK installation is performed'
        }
        & $Python312 -c "import sys; assert sys.version_info[:2] == (3,12)"
        if ($LASTEXITCODE) { throw 'Python3.12 required for -Modern' }
        & $Python312 -m venv $Venv
    } else {
        $LegacyPython = Join-Path $Root 'runtimes\py\Scripts\python.exe'
        if (!(Test-Path -LiteralPath $LegacyPython)) {
            throw 'Verified legacy PyTorch runtime missing; use -Modern with existing Python3.12'
        }
        $Base311 = (& $LegacyPython -c "import sys; assert sys.version_info[:2]==(3,11); print(sys._base_executable)").Trim()
        if ($LASTEXITCODE -or !(Test-Path -LiteralPath $Base311)) { throw 'Python3.11 base unavailable' }
        & $Base311 -m venv $Venv
    }
    if ($LASTEXITCODE) { throw 'Qwen venv creation failed' }
}
if (!(Test-Path -LiteralPath $Python)) { throw 'Qwen isolated interpreter missing' }

if ($Modern) {
    & $Python -c "import sys; assert sys.version_info[:2]==(3,12)"
    if ($LASTEXITCODE) { throw 'Existing Qwen venv is not Python3.12; preserve it separately before switching' }
    & $SystemPython $Downloader wheels --workers 4
    if ($LASTEXITCODE) { throw 'Qwen CUDA wheel verification failed' }
    & $Python -m pip install --no-deps (Join-Path $Runtime 'wheels\torch-2.8.0+cu128-cp312-cp312-win_amd64.whl') (Join-Path $Runtime 'wheels\torchaudio-2.8.0+cu128-cp312-cp312-win_amd64.whl')
    if ($LASTEXITCODE) { throw 'PyTorch CUDA wheel installation failed' }
    $Torch = '2.8.0+cu128'
    $RuntimeMethod = 'verified-official-cuda-wheel'
} else {
    & $Python -c "import sys; assert sys.version_info[:2]==(3,11)"
    if ($LASTEXITCODE) { throw 'Existing Qwen venv is not Python3.11; preserve it separately before switching' }
    $LegacyPython = Join-Path $Root 'runtimes\py\Scripts\python.exe'
    & $LegacyPython -c "import importlib.metadata as m; assert m.version('torch')=='2.5.1+cu124' and m.version('torchaudio')=='2.5.1+cu124'"
    if ($LASTEXITCODE) { throw 'Existing verified official CUDA package versions do not match' }
    $Src = Join-Path $Root 'runtimes\py\Lib\site-packages'
    $Dst = Join-Path $Venv 'Lib\site-packages'
    $Names = @('torch','functorch','torchgen','torch-2.5.1+cu124.dist-info','torchaudio','torio','torchaudio-2.5.1+cu124.dist-info')
    foreach ($Name in $Names) {
        $From = Join-Path $Src $Name
        $To = Join-Path $Dst $Name
        if (!(Test-Path -LiteralPath $To)) {
            if (!(Test-Path -LiteralPath $From)) { throw "Verified distribution missing $Name" }
            # 仅使用物理副本，不创建指向旧环境的联接或硬链接。
            Copy-Item -LiteralPath $From -Destination $To -Recurse
        }
    }
    & $Python -c "import os,sys,importlib.metadata as m; assert m.version('torch')=='2.5.1+cu124' and m.version('torchaudio')=='2.5.1+cu124'; assert not os.path.samefile(sys.argv[1],sys.argv[2])" (Join-Path $Src 'torch\__init__.py') (Join-Path $Dst 'torch\__init__.py')
    if ($LASTEXITCODE) { throw 'Independent CUDA package installation verification failed' }
    $Torch = '2.5.1+cu124'
    $RuntimeMethod = 'verified-official-cuda-distribution-physical-copy'
    & $LegacyPython (Join-Path $PSScriptRoot 'qwen_copy_core.py') $Dst
    if ($LASTEXITCODE) { throw 'Qwen compatible installed dependency copy failed' }
}

# Qwen 固定版本源码锁定了 Transformers 和 Accelerate 版本。新版 Gradio 6
# 需要与其冲突的 HF Hub 1/2，而 NumPy 1.26 与现有 CUDA 包兼容。
# 固定上述依赖解析选项；工作进程不会启动 Gradio。
$Constraints = Join-Path $Runtime 'constraints.txt'
@"
numpy==1.26.4
torch==$Torch
torchaudio==$Torch
gradio==5.49.1
huggingface-hub==0.36.0
"@ | Set-Content -LiteralPath $Constraints -Encoding UTF8
$Cache = Join-Path $Runtime 'pip-cache'
if ($WithDemo) {
    & $Python -m pip install --index-url https://pypi.org/simple --cache-dir $Cache -c $Constraints -e $Source
    if ($LASTEXITCODE) { throw 'Qwen official dependency installation failed' }
} else {
    # VoiceStudio 运行 Python 工作进程，而非上游 Gradio 演示。
    & $Python -m pip install --index-url https://pypi.org/simple --cache-dir $Cache -c $Constraints transformers==4.57.3 accelerate==1.12.0 librosa soundfile sox onnxruntime einops
    if ($LASTEXITCODE) { throw 'Qwen core dependency installation failed' }
    & $Python -m pip install --no-deps -e $Source
    if ($LASTEXITCODE) { throw 'Qwen pinned source installation failed' }
}
$DependencyCheck = @(& $Python -m pip check)
$DependencyExit = $LASTEXITCODE
$DependencyCheck | Write-Host
if ($DependencyExit) {
    if ($WithDemo -or @($DependencyCheck | Where-Object { $_ -notmatch '^qwen-tts .* requires gradio, which is not installed\.$' }).Count -ne 0) {
        throw 'Qwen worker dependency tree invalid'
    }
}
& $Python -m pip freeze | Set-Content -LiteralPath (Join-Path $Runtime 'installed-versions.txt') -Encoding UTF8

# 在不使用 GPU 的情况下验证 CPU 实际加载本地 safetensors。
# 真实合成和训练仅由独立 GPU 探测验证通过后启用。
$env:CUDA_VISIBLE_DEVICES = ''
$env:HF_HUB_OFFLINE = '1'
$env:TRANSFORMERS_OFFLINE = '1'
$Model = Join-Path $Root 'models\qwen3-tts'
$Check = @'
import sys, json, importlib.util
from pathlib import Path
import torch, torchaudio, transformers, accelerate, safetensors
from qwen_tts import Qwen3TTSModel
torch.set_num_threads(4)
model = Qwen3TTSModel.from_pretrained(sys.argv[1], device_map="cpu",
    dtype=torch.bfloat16, attn_implementation="sdpa", local_files_only=True)
assert model.device.type == "cpu" and not torch.cuda.is_initialized()
assert model.model.tts_model_type == "base" and model.model.tts_model_size == "0b6"
marker = dict(source_commit=sys.argv[3], installation_method=sys.argv[4],
    python=sys.version.split()[0], torch=torch.__version__,
    torchaudio=torchaudio.__version__, cuda_runtime=torch.version.cuda,
    transformers=transformers.__version__, accelerate=accelerate.__version__,
    demo_installed=importlib.util.find_spec("gradio") is not None,
    cpu_safetensors_load=True, cpu_model_type="base", cpu_model_size="0b6",
    parameter_count=sum(p.numel() for p in model.model.parameters()),
    cuda_initialized=False, gpu_verified=False)
Path(sys.argv[2]).write_text(json.dumps(marker,indent=2),encoding="utf-8")
'@
& $Python -X utf8 -c $Check $Model (Join-Path $Runtime '.ready.json') $Commit $RuntimeMethod
if ($LASTEXITCODE) { throw 'Qwen CPU safetensors model verification failed' }
Write-Host 'Qwen isolated runtime and CPU loading verified; real GPU inference and training remain separately gated.'
