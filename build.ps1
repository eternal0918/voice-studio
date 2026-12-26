param([switch]$Stage)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\frontend\build.ps1" -Stage:$Stage
