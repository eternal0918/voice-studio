# 独立的 SAPI 合成参考音频和训练冒烟片段，不使用用户录音。
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$dir=Join-Path $root 'runtimes\engine-smoke\training-fixture'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$sentences=@(
'清晨走到海边，微风轻轻吹过来，远处有几只小船。',
'今天的阳光很温暖，树叶轻轻摇摆，我们继续向前走。',
'午后的公园非常安静，一群小鸟飞过蓝色的天空。',
'沿着石板小路慢慢前进，我们听见溪水流过的声音。',
'夜晚的街道明亮又宁静，回家的路上闻到淡淡花香。',
'周末我们来到山间，坐在长椅上看远处缓缓移动的云。',
'这是独立留出的试听录音，训练数据中不包含这句话。'
)
$voice=New-Object -ComObject SAPI.SpVoice
$voice.Voice=$voice.GetVoices("Language=804").Item(0)
$voice.Rate=-2
$rows=@()
for($i=0;$i -lt $sentences.Count;$i++){
  $path=Join-Path $dir ('fixture-{0:D2}.wav' -f ($i+1))
  $stream=New-Object -ComObject SAPI.SpFileStream
  $stream.Open($path,3,$false)
  try{$voice.AudioOutputStream=$stream;$voice.Speak($sentences[$i])|Out-Null}
  finally{$stream.Close()}
  $rows+=@{id=('synthetic-{0:D2}' -f ($i+1));path=$path;text=$sentences[$i];tone='自然'}
}
$manifest=@{items=@($rows[0..5]);holdout=$rows[6];source='Windows synthetic speech; engineering test only'}
[IO.File]::WriteAllText((Join-Path $dir 'manifest.json'),($manifest|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))