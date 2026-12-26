# Restore the Flutter font assets without distributing fonts in Git.
$ErrorActionPreference = 'Stop'
$fonts = Join-Path $PSScriptRoot 'assets\fonts'
$cache = Join-Path (Split-Path -Parent $PSScriptRoot) 'runtimes'
$archive = Join-Path $cache 'HarmonyOS-Sans.zip'
$digest = 'BA7DDF71FC4DEE33A7170869564AD76D421A2ED5C58E5AAC9A573C39945EF654'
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
