# 恢复 Flutter 字体资源，无需在 Git 中分发字体。
$ErrorActionPreference = 'Stop'
$fonts = Join-Path $PSScriptRoot 'assets\fonts'
$cache = Join-Path (Split-Path -Parent $PSScriptRoot) 'runtimes'
$archive = Join-Path $cache 'HarmonyOS-Sans.zip'
$digest = 'BA7DDF71FC4DEE33A7170869564AD76D421A2ED5C58E5AAC9A573C39945EF654'
# 使用已批准的 Figma 排版指定的拉丁字体，无需安装到系统。
$inter = Join-Path $fonts 'Inter_Design.ttf'
$interDigest = '29160A80FF49DDCAB2C97711247E08B1FAB27A484A329CE8B813D820DC559031'
if (!(Test-Path -LiteralPath $inter) -or (Get-FileHash -LiteralPath $inter).Hash -ne $interDigest) {
    New-Item -ItemType Directory -Force -Path $fonts | Out-Null
    Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/google/fonts/main/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf' -OutFile "$inter.part"
    if ((Get-FileHash -LiteralPath "$inter.part").Hash -ne $interDigest) {
        throw 'Inter design font changed; verify the upstream font before upgrading.'
    }
    Move-Item -LiteralPath "$inter.part" -Destination $inter -Force
}
$missing = @('Regular','Medium','Bold' | Where-Object {
    $file = Join-Path $fonts "HarmonyOS_Sans_SC_$_.ttf"
    !(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Item -LiteralPath $file).Length -eq 0
})
if (!$missing.Count) { return }
New-Item -ItemType Directory -Force -Path $fonts,$cache | Out-Null
if (!(Test-Path -LiteralPath $archive) -or (Get-FileHash -LiteralPath $archive).Hash -ne $digest) {
    $options = @{}
    if ($env:HTTPS_PROXY) { $options.Proxy = $env:HTTPS_PROXY }
    Invoke-WebRequest -Uri 'https://developer.huawei.com/images/download/next/HarmonyOS-Sans.zip' -OutFile "$archive.part" @options
    if ((Get-FileHash -LiteralPath "$archive.part").Hash -ne $digest) {
        throw 'HarmonyOS Sans archive changed. Verify the upstream release before updating the pinned hash.'
    }
    Move-Item -LiteralPath "$archive.part" -Destination $archive -Force
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($archive)
try {
    foreach ($weight in $missing) {
        $entry = $zip.GetEntry("HarmonyOS Sans/HarmonyOS_SansSC/HarmonyOS_SansSC_$weight.ttf")
        if (!$entry) { throw "Missing font: $weight" }
        $target = Join-Path $fonts "HarmonyOS_Sans_SC_$weight.ttf"
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, "$target.part", $true)
        Move-Item -LiteralPath "$target.part" -Destination $target -Force
    }
} finally { $zip.Dispose() }
