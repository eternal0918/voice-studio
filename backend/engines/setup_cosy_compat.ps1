# 固定版本官方 CosyVoice3 源码的 Windows 独立兼容运行环境。
# 使用 VoiceStudio 基线中已在本地验证的官方 cp311 torch/torchaudio 包，
# 仅物理复制，不链接或修改原环境。
param([switch]$TrainingResources)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$rt=Join-Path $root 'runtimes\cosyvoice3'
$src=Join-Path $rt 'src'
$base=Join-Path $root 'runtimes\py'
$uv=Join-Path $base 'Scripts\uv.exe'
$basePy=Join-Path $base 'Scripts\python.exe'
$rev='06becc8476ae40d1cb9afe8143e7311e650a301c'
$matcha='dd9105b34bf2be2230f4aa1e4769fb586a3c824e'
$venv=Join-Path $rt 'venv'
$python=Join-Path $venv 'Scripts\python.exe'
$copyNames=@('torch','torch-2.5.1+cu124.dist-info','functorch','torchgen','torchaudio','torchaudio-2.5.1+cu124.dist-info','torio')
New-Item -ItemType Directory -Path $rt -Force|Out-Null
$env:UV_CACHE_DIR=Join-Path $rt 'uv-cache'
function Run-Checked {
    param([string]$Exe,[string[]]$Arguments)
    & $Exe @Arguments
    if($LASTEXITCODE -ne 0){throw "$Exe failed ($LASTEXITCODE)"}
}
if(!(Test-Path -LiteralPath $uv)){throw 'Missing baseline approved official runtime'}
if(!(Test-Path -LiteralPath $src)){
    Run-Checked 'git' @('init',$src)
    Run-Checked 'git' @('-C',$src,'remote','add','origin','https://github.com/FunAudioLLM/CosyVoice.git')
    Run-Checked 'git' @('-C',$src,'fetch','--depth','1','origin',$rev)
    Run-Checked 'git' @('-C',$src,'checkout','--detach','FETCH_HEAD')
}
if((& git -C $src rev-parse HEAD) -ne $rev){throw 'Unexpected source revision'}
Run-Checked 'git' @('-C',$src,'submodule','update','--init','--recursive','--depth','1')
if((& git -C (Join-Path $src 'third_party\Matcha-TTS') rev-parse HEAD) -ne $matcha){throw 'Unexpected Matcha-TTS revision'}
if(!(Test-Path -LiteralPath $python)){
    $nativePython=& $basePy -c "import sys,struct;assert sys.version_info[:2]==(3,11) and struct.calcsize('P')==8;print(sys._base_executable)"
    if($LASTEXITCODE -or !(Test-Path -LiteralPath $nativePython)){throw 'Baseline Python3.11 x64 not found'}
    Run-Checked $nativePython @('-m','venv','--without-pip',$venv)
}
Run-Checked $python @('-c','import sys,struct;assert sys.version_info[:2]==(3,11) and struct.calcsize("P")==8, "Use an independent Python 3.11 x64 venv"')
$source=Join-Path $base 'Lib\site-packages'
$target=Join-Path $venv 'Lib\site-packages'
foreach($name in $copyNames){
    $from=Join-Path $source $name; $to=Join-Path $target $name
    if(!(Test-Path -LiteralPath $from)){throw "Missing validated baseline package $name"}
    if(!(Test-Path -LiteralPath $to)){
        Copy-Item -LiteralPath $from -Destination $to -Recurse -Force -ErrorAction Stop
    }
}
Run-Checked $uv @('pip','install','--python',$python,'setuptools==75.8.0','wheel==0.45.1','--default-index','https://mirrors.aliyun.com/pypi/simple/')
Run-Checked $uv @('pip','install','--python',$python,'-r',(Join-Path $PSScriptRoot 'cosy_compat.lock.txt'),'--constraint',(Join-Path $PSScriptRoot 'cosy_compat_constraints.txt'),'--no-build-isolation-package','openai-whisper','--default-index','https://mirrors.aliyun.com/pypi/simple/','filelock','typing-extensions>=4.8.0','sympy==1.13.1','jinja2','fsspec')
Run-Checked $uv @('pip','check','--python',$python)
Run-Checked $python @('-c','import torch,torchaudio;assert torch.__version__==torchaudio.__version__=="2.5.1+cu124";assert torch.ones(1).item()==1; print(torch.__version__,torchaudio.__version__,torch.version.cuda,torch.__file__)')
$argsDownload=@((Join-Path $PSScriptRoot 'cosy_download.py'))
if($TrainingResources){$argsDownload+='--training-resources'}
Run-Checked $basePy $argsDownload
Run-Checked $python @((Join-Path $PSScriptRoot 'cosy_engine.py'),'--check')
Write-Output 'Compatible isolated setup complete. GPU reference/training verification remains a separate step.'
