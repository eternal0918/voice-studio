param([switch]$Stage)
$ErrorActionPreference="Stop"
$root=Split-Path -Parent $PSScriptRoot
$flutter=(Get-Command flutter.bat).Source
$env:FLUTTER_SUPPRESS_ANALYTICS='true'
$assets=Join-Path (Split-Path $flutter) 'cache\artifacts\engine'
$dst=Join-Path $root 'desktop'
if($Stage){$dst=Join-Path $root 'desktop.staging'}
New-Item -Path $dst -ItemType Directory -Force | Out-Null
Push-Location -LiteralPath $PSScriptRoot
try {
    & "$PSScriptRoot\fonts.ps1"
    if (!(Test-Path -LiteralPath "$assets\windows-x64-release\flutter_windows.dll") -or
        !(Test-Path -LiteralPath "$assets\windows-x64\icudtl.dat")) {
        & $flutter --no-version-check precache --windows
        if ($LASTEXITCODE) { throw 'Flutter Windows engine download failed' }
    }
    & $flutter --no-version-check pub get --offline
    if($LASTEXITCODE){& $flutter --no-version-check pub get}
    if($LASTEXITCODE){throw 'pub get failed'}
    & $flutter --no-version-check assemble --output=build -dTargetPlatform=windows-x64 -dBuildMode=release '-dTargetFile=lib/main.dart' -dTreeShakeIcons=false -dTrackWidgetCreation=false -dDartObfuscation=false release_bundle_windows_assets
    if($LASTEXITCODE){throw 'Flutter build failed'}
    Copy-Item -Path 'build\flutter_assets' -Destination $dst -Recurse -Force
    Copy-Item -Path 'build\windows\app.so' -Destination $dst -Force
    Copy-Item -LiteralPath "$assets\windows-x64-release\flutter_windows.dll","$assets\windows-x64\icudtl.dat" -Destination $dst -Force
    & "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "/out:$dst\VoiceStudio.exe" host.cs
    if($LASTEXITCODE){throw 'Host build failed'}
} finally { Pop-Location }
