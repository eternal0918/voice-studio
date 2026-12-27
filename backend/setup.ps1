# 仅用于新工作区或修复；安装后的应用离线启动。
param([int]$ProxyPort=0)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $root
try {
    $env:PYTHONUTF8='1'
    if($ProxyPort -gt 0){
        $env:HTTPS_PROXY="http://127.0.0.1:$ProxyPort"
        $env:HTTP_PROXY=$env:HTTPS_PROXY
        $env:NO_PROXY='127.0.0.1,localhost'
    }
    $env:UV_CACHE_DIR=Join-Path $root 'runtimes\uv'
    $py=Join-Path $root 'runtimes\py\Scripts\python.exe'
    $uv=Join-Path $root 'runtimes\py\Scripts\uv.exe'
    if(!(Test-Path -LiteralPath $py)){
        python -c "import sys;assert sys.version_info[:2]==(3,11) and sys.maxsize>2**32"
        if($LASTEXITCODE){throw 'Requires x64 Python 3.11'}
        python -m venv runtimes\py
        if($LASTEXITCODE){throw 'venv failed'}
    }
    if(!(Test-Path -LiteralPath $uv)){
        & $py -m pip install uv==0.14.0 -i https://pypi.org/simple
        if($LASTEXITCODE){throw 'uv failed'}
    }
    $torch = & $py -c "from importlib.metadata import distributions; print(next((d.version for d in distributions() if d.name.lower() == 'torch'), 'missing'))"
    $torchSpec = 'torch==2.5.1+cu124'
    if ($torch -ne '2.5.1+cu124') {
        & $py "$PSScriptRoot\tools\torch_wheel.py"
        if($LASTEXITCODE){throw 'PyTorch download interrupted. Re-run to resume.'}
        $torchSpec = 'runtimes\torch-2.5.1+cu124-cp311-cp311-win_amd64.whl'
    }
    & $uv pip install --python $py $torchSpec -r "$PSScriptRoot\requirements.lock.txt" -r "$PSScriptRoot\gpu.txt" --default-index https://pypi.org/simple
    if($LASTEXITCODE){throw 'Dependencies failed'}
    & $py "$PSScriptRoot\tools\prepare.py"
    if($LASTEXITCODE){throw 'Model preparation failed'}
    & $py "$PSScriptRoot\tools\nltk_setup.py"
    if($LASTEXITCODE){throw 'English pronunciation data setup failed'}
    & $uv pip check --python $py
    if($LASTEXITCODE){throw 'Conflicting dependencies'}
} finally { Pop-Location }
