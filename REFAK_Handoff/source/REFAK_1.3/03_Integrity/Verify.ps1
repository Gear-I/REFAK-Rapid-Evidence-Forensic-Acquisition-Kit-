param([Parameter(Mandatory)][string]$EvidenceFolder)
$ErrorActionPreference='Stop'
$rows=@(Import-Csv -LiteralPath (Join-Path $EvidenceFolder 'SHA256.csv'))
if ($rows.Count -eq 0) {throw 'Empty manifest'}
$seen=@{}; $failed=$false
foreach($r in $rows){
 if (-not $r.File -or $r.File -ne [IO.Path]::GetFileName($r.File) -or $seen.ContainsKey($r.File) -or $r.File -match '[:\\/]' -or $r.File -in @('.','..','SHA256.csv') -or $r.SHA256 -notmatch '^[0-9a-fA-F]{64}$') {throw 'Invalid manifest entry'}
 $seen[$r.File]=$true
 $p=Join-Path $EvidenceFolder $r.File
 $ok=(Test-Path -LiteralPath $p -PathType Leaf) -and ((Get-Item -LiteralPath $p -Force).Length -eq [long]$r.Bytes) -and ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -eq $r.SHA256)
 if(-not $ok){$failed=$true}; [pscustomobject]@{File=$r.File;Match=$ok}
}
foreach($f in Get-ChildItem -LiteralPath $EvidenceFolder -Force){if ($f.Name -ne 'SHA256.csv' -and -not $seen.ContainsKey($f.Name)){throw "Unexpected evidence item: $($f.Name)"}}
if($failed){throw 'Evidence verification failed'}
