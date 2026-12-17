# Creates SYNTHETIC lab data only: a fake offline-Windows folder tree and a raw test image file.
# Contents are deterministic pseudo-random bytes labelled SYNTHETIC; no real artifacts are copied.
param([Parameter(Mandatory)][string]$LabRoot,[int]$ImageMB=8)
$ErrorActionPreference = 'Stop'
$rng = New-Object Random 1337
function New-SynthFile([string]$path,[int]$bytes) {
  New-Item -ItemType Directory -Force (Split-Path -Parent $path) | Out-Null
  $b = New-Object byte[] $bytes; $rng.NextBytes($b)
  $tag = [Text.Encoding]::ASCII.GetBytes('REFAK-SYNTHETIC-TEST-DATA'); [Array]::Copy($tag,$b,[Math]::Min($tag.Length,$bytes))
  [IO.File]::WriteAllBytes($path,$b)
}
$vol = Join-Path $LabRoot 'offline_volume'
if (Test-Path $vol) { Remove-Item $vol -Recurse -Force }
foreach ($h in 'SAM','SECURITY','SOFTWARE','SYSTEM','DEFAULT') { New-SynthFile (Join-Path $vol "Windows\System32\config\$h") 65536 }
New-SynthFile (Join-Path $vol 'Windows\System32\config\SYSTEM.LOG1') 4096          # must NOT be collected (not targeted)
foreach ($e in 'System','Application','Security','Microsoft-Windows-TaskScheduler%4Operational') { New-SynthFile (Join-Path $vol "Windows\System32\winevt\Logs\$e.evtx") 69632 }
foreach ($p in 'CMD.EXE-0BD30981.pf','POWERSHELL.EXE-022A1004.pf') { New-SynthFile (Join-Path $vol "Windows\Prefetch\$p") 8192 }
New-SynthFile (Join-Path $vol 'Windows\AppCompat\Programs\Amcache.hve') 32768
# SRUDB.dat intentionally absent -> expect NotFound row
New-SynthFile (Join-Path $vol 'Windows\System32\Tasks\SynthTask') 1024
New-SynthFile (Join-Path $vol 'Windows\System32\Tasks\Microsoft\Windows\SynthSub\Nested') 1024
New-SynthFile (Join-Path $vol 'Users\labuser\NTUSER.DAT') 65536
New-SynthFile (Join-Path $vol 'Users\labuser\AppData\Local\Microsoft\Windows\UsrClass.dat') 32768
New-SynthFile (Join-Path $vol 'Users\labuser\Documents\personal_letter.txt') 512   # must NOT be collected
$img = Join-Path $LabRoot 'synthetic_disk.img'
if (Test-Path $img) { Remove-Item $img -Force }
New-SynthFile $img ($ImageMB * 1MB)
[pscustomobject]@{ OfflineVolume=$vol; RawImage=$img }
