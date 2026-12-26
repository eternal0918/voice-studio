param([int]$ProxyPort = 0)
$ErrorActionPreference = 'Stop'
if ((Test-Path -LiteralPath "$PSScriptRoot\.git") -and (Get-Command git -ErrorAction SilentlyContinue)) {
    $customHooks = git -C $PSScriptRoot config --get core.hooksPath
    $existing = @('pre-commit', 'pre-push') | Where-Object {
        Test-Path -LiteralPath "$PSScriptRoot\.git\hooks\$_"
    }
    if (!$customHooks -and !$existing) {
        git -C $PSScriptRoot config --local core.hooksPath .githooks
        if ($LASTEXITCODE) { throw 'Cannot enable repository size checks' }
    } elseif ($customHooks -ne '.githooks') {
        Write-Warning 'Existing Git hooks retained. See README for file size checks.'
    }
}
& "$PSScriptRoot\backend\setup.ps1" -ProxyPort $ProxyPort
& "$PSScriptRoot\build.ps1"
