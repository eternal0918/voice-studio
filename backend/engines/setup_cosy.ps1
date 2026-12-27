# 可复现的独立官方基础模型推理环境，不修改 GPT/Python/CUDA 全局配置。
param([switch]$TrainingResources)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$rt=Join-Path $root 'runtimes\cosyvoice3'
$src=Join-Path $rt 'src'
$uv=Join-Path $root 'runtimes\py\Scripts\uv.exe'
$basePy=Join-Path $root 'runtimes\py\Scripts\python.exe'
$rev='06becc8476ae40d1cb9afe8143e7311e650a301c'
$matcha='dd9105b34bf2be2230f4aa1e4769fb586a3c824e'
if(!(Test-Path -LiteralPath $uv)){throw 'Missing existing uv installer; install baseline runtime first'}
New-Item -ItemType Directory -Path $rt -Force | Out-Null
$env:UV_CACHE_DIR=Join-Path $rt 'uv-cache'
$env:UV_PYTHON_INSTALL_DIR=Join-Path $rt 'python'
function Run-Checked {
    param([string]$Exe,[string[]]$Arguments)
    & $Exe @Arguments
    if($LASTEXITCODE -ne 0){throw "$Exe failed ($LASTEXITCODE)"}
}
if(!(Test-Path -LiteralPath $src)){
    Run-Checked 'git' @('init',$src)
    Run-Checked 'git' @('-C',$src,'remote','add','origin','https://github.com/FunAudioLLM/CosyVoice.git')
    Run-Checked 'git' @('-C',$src,'fetch','--depth','1','origin',$rev)
    Run-Checked 'git' @('-C',$src,'checkout','--detach','FETCH_HEAD')
}
if((& git -C $src rev-parse HEAD) -ne $rev){throw 'Unexpected CosyVoice source revision; preserving existing directory'}
Run-Checked 'git' @('-C',$src,'submodule','update','--init','--recursive','--depth','1')
if((& git -C (Join-Path $src 'third_party\Matcha-TTS') rev-parse HEAD) -ne $matcha){throw 'Unexpected Matcha-TTS revision'}
$venv=Join-Path $rt 'venv'
$python=Join-Path $venv 'Scripts\python.exe'
if(!(Test-Path -LiteralPath $python)){
    Run-Checked $uv @('python','install','3.10','--install-dir',$env:UV_PYTHON_INSTALL_DIR,'--no-bin')
    Run-Checked $uv @('venv',$venv,'--python','3.10','--python-preference','only-managed')
}
Run-Checked $python @('-c','import sys;assert sys.version_info[:2]==(3,10), "Existing environment is not upstream Python 3.10; use setup_cosy_compat.ps1 or a separate environment"')
Run-Checked $uv @('pip','install','--python',$python,'--index-url','https://download.pytorch.org/whl/cu121','torch==2.3.1+cu121','torchaudio==2.3.1+cu121')
Run-Checked $uv @('pip','install','--python',$python,'setuptools==75.8.0','wheel==0.45.1','--default-index','https://mirrors.aliyun.com/pypi/simple/')
Run-Checked $uv @('pip','install','--python',$python,'--no-build-isolation-package','openai-whisper','-r',(Join-Path $PSScriptRoot 'cosy_requirements.txt'),'--default-index','https://mirrors.aliyun.com/pypi/simple/')
Run-Checked $uv @('pip','check','--python',$python)
$downloadArgs=@((Join-Path $PSScriptRoot 'cosy_download.py'))
if($TrainingResources){$downloadArgs+='--training-resources'}
Run-Checked $basePy $downloadArgs
Run-Checked $python @((Join-Path $PSScriptRoot 'cosy_engine.py'),'--check')
Write-Output 'Installation checks complete. Reference GPU verification is separate; training remains disabled until independently validated.'
