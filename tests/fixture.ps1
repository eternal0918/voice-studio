# Synthetic Windows speech fixture only, isolated from the application library.
$ErrorActionPreference='Stop'
$dir=Join-Path (Split-Path $PSScriptRoot) 'runtimes\smoke'
New-Item -Path $dir -ItemType Directory -Force | Out-Null
$voice=New-Object -ComObject SAPI.SpVoice
$voice.Voice=$voice.GetVoices("Language=804").Item(0)
$stream=New-Object -ComObject SAPI.SpFileStream
$stream.Open((Join-Path $dir 'ref.wav'),3,$false)
try {
    $voice.AudioOutputStream=$stream
    $voice.Rate=-1
    $voice.Speak('今天的风很轻，适合出去走走。沿着小路，我们来到了海边。')|Out-Null
} finally { $stream.Close() }
