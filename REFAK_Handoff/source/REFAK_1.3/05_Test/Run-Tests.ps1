# REFAK 1.3 automated test suite (runs WITHOUT elevation). Synthetic data only.
# Writes only under -LabRoot. Live event log tests export this host's system event logs into -LabRoot.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File Run-Tests.ps1 -LabRoot C:\REFAK_LAB -ResultsCsv C:\REFAK_LAB\results.csv
param([Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][string]$ResultsCsv,[string]$Toolkit)
$ErrorActionPreference = 'Continue'
if (-not $Toolkit) { $Toolkit = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path) }
$Toolkit = (Resolve-Path $Toolkit).Path
if (Test-Path $LabRoot) { Write-Host "LabRoot $LabRoot already exists. Use a new, empty path (nothing is deleted)." -ForegroundColor Red; exit 1 }
New-Item -ItemType Directory $LabRoot | Out-Null
$LabRoot = (Resolve-Path $LabRoot).Path
$dest = Join-Path $LabRoot 'dest'; New-Item -ItemType Directory $dest | Out-Null
$results = New-Object System.Collections.Generic.List[object]
function Add-R($id,$mode,$name,$expected,$actual,[bool]$pass) {
  $results.Add([pscustomobject]@{Id=$id;Mode=$mode;Test=$name;Expected=$expected;Actual=(([string]$actual -replace '\s+',' ').Trim());Result=$(if($pass){'PASS'}else{'FAIL'});UTC=[datetime]::UtcNow.ToString('o')})
  Write-Host ("{0} {1} {2}" -f $id,$(if($pass){'PASS'}else{'FAIL'}),$name)
}
function Invoke-Child([string]$cmd) { $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $cmd 2>&1 | Out-String -Width 300; [pscustomobject]@{Out=$o;Code=$LASTEXITCODE} }
function Invoke-Tech([string[]]$lines,[string]$launcher='Technician.ps1',[string]$tk=$Toolkit) {
  $in = ($lines -join "`r`n") + "`r`n`r`n`r`n"
  $o = $in | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tk $launcher) 2>&1 | Out-String -Width 300
  [pscustomobject]@{Out=$o;Code=$LASTEXITCODE}
}
function Get-TreeHash([string]$p) { (Get-ChildItem -LiteralPath $p -Recurse -File -Force | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($p.Length) + '|' + (Get-FileHash -LiteralPath $_.FullName).Hash + '|' + $_.LastWriteTimeUtc.Ticks }) -join "`n" }
function Count-Dest { @(Get-ChildItem -LiteralPath $dest -Force).Count }
function Line($o,$pat) { (($o -split "`n") | Where-Object { $_ -match $pat } | Select-Object -First 2) -join ' ' }
$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Write-Host "Toolkit: $Toolkit  Elevated: $isAdmin  Build: $([Environment]::OSVersion.Version)"
$tkHashBefore = Get-TreeHash $Toolkit
$synth = & (Join-Path $Toolkit '05_Test\New-SyntheticEvidence.ps1') -LabRoot $LabRoot

# ---------- Common / launcher ----------
$savedPol = $env:PSExecutionPolicyPreference; $env:PSExecutionPolicyPreference = $null
$o = cmd /c "(echo 1& echo $dest& echo.& echo.) | `"$Toolkit\START_HERE.cmd`"" 2>&1 | Out-String; $code = $LASTEXITCODE
$pol = (& powershell.exe -NoProfile -Command 'Get-ExecutionPolicy' | Out-String).Trim()
$env:PSExecutionPolicyPreference = $savedPol
if ($pol -in 'Restricted','AllSigned') { Add-R T02 Common 'START_HERE.cmd under host default policy' "Blocked by policy ($pol), exit 1, guidance shown" ("policy=$pol exit=$code " + (Line $o 'disabled|DEPLOYMENT')) ($code -eq 1 -and $o -match 'DEPLOYMENT') }
else { Add-R T02 Common 'START_HERE.cmd under host default policy' "Runs diagnostic (policy $pol)" ("policy=$pol exit=$code " + (Line $o 'Diagnostic:')) ($o -match 'Diagnostic:') }
$o = cmd /c "(echo 1& echo $dest& echo.& echo.) | `"$Toolkit\START_HERE_LAB.cmd`"" 2>&1 | Out-String; $code = $LASTEXITCODE
Add-R T03 Common 'START_HERE_LAB.cmd diagnostic' 'Runs; diagnostic result; exit 0 (no blocking findings)' ("exit=$code " + (Line $o 'Diagnostic:')) ($code -eq 0 -and $o -match 'no blocking')
$o = Invoke-Tech @('1',$dest)
$adm = Line $o.Out 'Administrator'
Add-R T04 Mode1 'Administrative privilege detection' $(if($isAdmin){'Administrator OK'}else{'Administrator WARN (not elevated)'}) $adm ($(if($isAdmin){$adm -match 'OK'}else{$adm -match 'WARN'}))
$r = Invoke-Child "try { & '$Toolkit\Preflight.ps1' -Destination '$LabRoot\nope' | Out-Null; 'NOBLOCK' } catch { `$_.Exception.Message }"
Add-R T05 Common 'Preflight: missing destination' 'Blocked' (Line $r.Out 'block|NOBLOCK') ($r.Out -match 'Destination exists')
$r = Invoke-Child "try { & '$Toolkit\Preflight.ps1' -Destination '\\server\share' | Out-Null; 'NOBLOCK' } catch { `$_.Exception.Message }"
Add-R T06 Common 'Preflight: UNC destination' 'Blocked' (Line $r.Out 'block|NOBLOCK') ($r.Out -match 'Destination format')
$r = Invoke-Child "try { & '$Toolkit\Preflight.ps1' -Destination '$Toolkit\05_Test' | Out-Null; 'NOBLOCK' } catch { `$_.Exception.Message }"
Add-R T07 Mode1 'Preflight: destination inside toolkit' 'Blocked' (Line $r.Out 'block|NOBLOCK') ($r.Out -match 'inside toolkit')
$deep = Join-Path $LabRoot ('d' * 60 + '\' + 'e' * 60); New-Item -ItemType Directory -Force $deep | Out-Null
$r = Invoke-Child "try { & '$Toolkit\Preflight.ps1' -Destination '$deep' | Out-Null; 'NOBLOCK' } catch { `$_.Exception.Message }"
Add-R T08 Common 'Preflight: destination path too long (v1.2 defect D4)' 'Blocked before any write' (Line $r.Out 'block|NOBLOCK') ($r.Out -match 'path length')
$r = Invoke-Child "try { & '$Toolkit\Preflight.ps1' -Destination '$dest' -MinFreeBytes 900000GB | Out-Null; 'NOBLOCK' } catch { `$_.Exception.Message }"
Add-R T09 Common 'Preflight: insufficient free space' 'Blocked' (Line $r.Out 'block|NOBLOCK') ($r.Out -match 'free space')

# ---------- Mode 1: live event logs ----------
$n0 = Count-Dest
$o = Invoke-Tech @('2','LAB001',$dest,'','AUTHORIZED')
if (-not $isAdmin) { Add-R T10 Mode1 'Technician live collection, not elevated' 'Exit 1, stop message, no output' ("exit=$($o.Code) new=$((Count-Dest)-$n0) " + (Line $o.Out 'STOP')) ($o.Code -eq 1 -and (Count-Dest) -eq $n0 -and $o.Out -match 'elevated') }
# Known input for T85: Windows logs this child's command line (Windows PowerShell event 400) before the live
# collection below, so the collection holds an event with a REFAK script path whatever the toolkit folder is called.
# The path is only text; nothing at that path is created or run.
$t85Marker = 'REFAK_T85_' + [guid]::NewGuid().ToString('N')
$null = & powershell.exe -NoProfile -Command "`$null = 'C:\$t85Marker\Technician.ps1'" 2>&1
$n0 = Count-Dest
$r = Invoke-Child "try { & '$Toolkit\02_Collector\Collect.ps1' -Destination '$dest' -CaseId LAB001 } catch { `$_.Exception.Message }"
Add-R T11 Mode1 'Collect without -Authorized' 'Refused, no output' ("new=$((Count-Dest)-$n0) " + (Line $r.Out 'authoriz')) ($r.Out -match 'authorization required' -and (Count-Dest) -eq $n0)
$r = Invoke-Child "try { & '$Toolkit\02_Collector\Collect.ps1' -Destination '$dest' -CaseId 'bad id!' -Authorized } catch { `$_.Exception.Message }"
Add-R T12 Common 'Invalid case ID' 'Parameter validation refuses' (Line $r.Out 'validate') ($r.Out -match 'Cannot validate')
$t = Measure-Command { $r = Invoke-Child "`$f = & '$Toolkit\02_Collector\Collect.ps1' -Destination '$dest' -CaseId LAB001 -Authorized -AllowNonAdmin; 'FOLDER=' + `$f" }
$evt1 = ((($r.Out -split "`n") | Where-Object { $_ -match '^FOLDER=' }) -replace '^FOLDER=','').Trim()
if ($evt1 -and (Test-Path $evt1)) {
  $m = Get-Content (Join-Path $evt1 'metadata.json') -Raw | ConvertFrom-Json
  $j = @(Import-Csv (Join-Path $evt1 'collection.csv'))
  $sec = $j | Where-Object Channel -eq 'Security'
  Add-R T13 Mode1 'Live event log acquisition (lab, -AllowNonAdmin)' 'Exports > 0; failures journaled; State Partial if any fail' ("exported=$($m.Exported)/$($m.Requested) failed=$($m.Failed) state=$($m.State) elevated=$($m.Elevated) duration=$([int]$t.TotalSeconds)s") ($m.Exported -gt 0 -and $j.Count -eq $m.Requested -and (($m.Failed -gt 0) -eq ($m.State -eq 'Partial')))
  Add-R T14 Mode1 'Failed channel records wevtutil exit code (v1.2 defect D3)' 'Non-empty ExitCode and detail on failed rows' ("Security: status=$($sec.Status) exit=$($sec.ExitCode) detail=$($sec.Detail)") ($(if($sec.Status -eq 'Exported'){$true}else{[string]$sec.ExitCode -ne '' -and $sec.Detail -ne ''}))
  $man = @(Import-Csv (Join-Path $evt1 'SHA256.csv'))
  $vr = Invoke-Child "try { & '$Toolkit\03_Integrity\Verify.ps1' -EvidenceFolder '$evt1' | Out-Null; 'VERIFY_OK' } catch { 'VERIFY_ERR ' + `$_.Exception.Message }"
  Add-R T15 Mode1 'Manifest excludes itself; fresh collection verifies (v1.2 defect D2)' 'No SHA256.csv row; Verify passes' ("selfRow=$(@($man|? File -eq 'SHA256.csv').Count) " + (Line $vr.Out 'VERIFY')) (@($man | Where-Object File -eq 'SHA256.csv').Count -eq 0 -and $vr.Out -match 'VERIFY_OK')
  $side = Test-Path ($evt1 + '.manifest-sha256.txt'); $coc = @(Import-Csv (Join-Path $evt1 'chain_of_custody.csv')); $log = Test-Path (Join-Path $evt1 'acquisition.log')
  Add-R T16 Common 'Acquisition log, custody record, manifest sidecar' 'All present' ("log=$log custodyRows=$($coc.Count) sidecar=$side") ($side -and $log -and $coc.Count -eq 1)
} else { Add-R T13 Mode1 'Live event log acquisition (lab)' 'Case folder created' ("no folder; " + $r.Out.Substring(0,[Math]::Min(300,$r.Out.Length))) $false }
$r2 = Invoke-Child "`$f = & '$Toolkit\02_Collector\Collect.ps1' -Destination '$dest' -CaseId LAB001 -Authorized -AllowNonAdmin; 'FOLDER=' + `$f"
$evt2 = ((($r2.Out -split "`n") | Where-Object { $_ -match '^FOLDER=' }) -replace '^FOLDER=','').Trim()
Add-R T17 Common 'Repeat case ID gets a new folder (no overwrite)' 'Distinct folders' "first=$(Split-Path -Leaf $evt1) second=$(Split-Path -Leaf $evt2)" ($evt1 -and $evt2 -and $evt1 -ne $evt2 -and (Test-Path $evt1) -and (Test-Path $evt2))

# ---------- Mode 2: devices and offline volume ----------
$inv = Invoke-Child "& '$Toolkit\02_Collector\Inventory.ps1' | ConvertTo-Json -Depth 3"
$invObj = @(); try { $invObj = @(($inv.Out | ConvertFrom-Json)) } catch {}
$sysRows = @($invObj | Where-Object { $_.Role -match 'SYSTEM' })
Add-R T20 Mode2 'Distinguish workstation OS disk from other disks' "Exactly one SYSTEM disk holding $env:SystemDrive" ("disks=$($invObj.Count) system=" + (($sysRows | ForEach-Object { "Disk$($_.Disk)[$($_.Volumes)]" }) -join ',') + " candidates=$(@($invObj|? Role -eq 'CANDIDATE').Count)") ($sysRows.Count -eq 1 -and $sysRows[0].Volumes -match [regex]::Escape($env:SystemDrive))
$srcBefore = Get-TreeHash $synth.OfflineVolume
$r = Invoke-Child "`$f = & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '$($synth.OfflineVolume)' -Destination '$dest' -CaseId LAB002 -Authorized -LabSource; 'FOLDER=' + `$f"
$off = ((($r.Out -split "`n") | Where-Object { $_ -match '^FOLDER=' }) -replace '^FOLDER=','').Trim()
if ($off -and (Test-Path $off)) {
  $a = @(Import-Csv (Join-Path $off 'artifacts.csv')); $acq = @($a | ? Status -eq 'Acquired')
  $leak = @($a | Where-Object { $_.SourcePath -match 'personal_letter|SYSTEM\.LOG1' })
  $hashOk = @($acq | Where-Object { $_.SourceSHA256 -ne $_.DestSHA256 -or -not $_.SourceSHA256 }).Count -eq 0
  Add-R T21 Mode2 'Targeted artifact acquisition (synthetic offline tree)' '16 targeted files acquired, SRUDB NotFound, non-targeted files excluded, src=dst hashes' ("acquired=$($acq.Count) notFound=$(@($a|? Status -eq 'NotFound').Count) excludedLeak=$($leak.Count) hashesMatch=$hashOk") ($acq.Count -eq 16 -and $leak.Count -eq 0 -and $hashOk -and @($a | ? { $_.Status -eq 'NotFound' -and $_.SourcePath -match 'SRUDB' }).Count -eq 1)
  Add-R T22 Mode2 'Source preserved (content + LastWriteTime unchanged)' 'Pre/post tree hash identical' ("identical=" + ($srcBefore -eq (Get-TreeHash $synth.OfflineVolume))) ($srcBefore -eq (Get-TreeHash $synth.OfflineVolume))
} else { Add-R T21 Mode2 'Targeted artifact acquisition' 'Case folder' ("no folder; " + $r.Out.Substring(0,[Math]::Min(300,$r.Out.Length))) $false }
$r = Invoke-Child "try { & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '$env:SystemDrive\' -Destination '$dest' -CaseId LAB002 -Authorized -LabSource } catch { `$_.Exception.Message }"
Add-R T23 Mode2 'Refuse running OS volume as offline source' 'Refused' (Line $r.Out 'running OS') ($r.Out -match 'running OS system volume')
$r = Invoke-Child "try { & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '$($synth.OfflineVolume)' -Destination '$dest' -CaseId LAB002 -Authorized } catch { `$_.Exception.Message }"
Add-R T24 Mode2 'Refuse system-volume source without -LabSource' 'Refused' (Line $r.Out 'LabSource') ($r.Out -match 'LabSource')
$inside = Join-Path $synth.OfflineVolume 'evid'; New-Item -ItemType Directory -Force $inside | Out-Null
$r = Invoke-Child "try { & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '$($synth.OfflineVolume)' -Destination '$inside' -CaseId LAB002 -Authorized -LabSource } catch { `$_.Exception.Message }"
Add-R T25 Mode2 'Refuse destination inside source' 'Refused' (Line $r.Out 'inside the source') ($r.Out -match 'inside the source'); Remove-Item $inside -Recurse -Force
$lockPath = Join-Path $synth.OfflineVolume 'Windows\System32\config\SAM'
$lock = [IO.File]::Open($lockPath,'Open','ReadWrite','None')
try { $r = Invoke-Child "`$f = & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '$($synth.OfflineVolume)' -Destination '$dest' -CaseId LAB003 -Authorized -LabSource; 'FOLDER=' + `$f" } finally { $lock.Dispose() }
$off3 = ((($r.Out -split "`n") | Where-Object { $_ -match '^FOLDER=' }) -replace '^FOLDER=','').Trim()
if ($off3) { $m3 = Get-Content (Join-Path $off3 'metadata.json') -Raw | ConvertFrom-Json; $samRow = @(Import-Csv (Join-Path $off3 'artifacts.csv')) | ? SourcePath -match '\\SAM$'
  $vr = Invoke-Child "try { & '$Toolkit\03_Integrity\Verify.ps1' -EvidenceFolder '$off3' | Out-Null; 'VERIFY_OK' } catch { 'VERIFY_ERR' }"
  Add-R T26 Mode2 'Error recovery: locked source file -> partial acquisition' 'SAM Failed with reason, others acquired, State Partial, folder still verifies' ("state=$($m3.State) acquired=$($m3.Acquired) failed=$($m3.Failed) SAM=$($samRow.Status): $($samRow.Detail) " + (Line $vr.Out 'VERIFY')) ($m3.State -eq 'Partial' -and $m3.Failed -eq 1 -and $samRow.Status -eq 'Failed' -and $vr.Out -match 'VERIFY_OK') }
else { Add-R T26 Mode2 'Locked file partial' 'folder' 'no folder' $false }
$imgBefore = (Get-FileHash $synth.RawImage).Hash
$r = Invoke-Child "`$f = & '$Toolkit\02_Collector\RawImage.ps1' -Source '$($synth.RawImage)' -Destination '$dest' -CaseId LAB004 -Authorized; 'FOLDER=' + `$f"
$img = ((($r.Out -split "`n") | Where-Object { $_ -match '^FOLDER=' }) -replace '^FOLDER=','').Trim()
if ($img) { $mi = Get-Content (Join-Path $img 'metadata.json') -Raw | ConvertFrom-Json
  Add-R T27 Mode2 'Raw image of known test media (image file) with pre/post hashes' 'pre=acquisition=post=image=known hash; Complete' ("known=$imgBefore pre=$($mi.PreHash) post=$($mi.PostHash) image=$($mi.ImageFileHash) state=$($mi.State)") ($mi.State -eq 'Complete' -and $mi.PreHash -eq $imgBefore -and $mi.PostHash -eq $imgBefore -and $mi.ImageFileHash -eq $imgBefore) }
else { Add-R T27 Mode2 'Raw image' 'folder' ($r.Out.Substring(0,[Math]::Min(300,$r.Out.Length))) $false }
if ($sysRows.Count -eq 1) {
  $r = Invoke-Child "try { & '$Toolkit\02_Collector\RawImage.ps1' -Source '\\.\PhysicalDrive$($sysRows[0].Disk)' -Destination '$dest' -CaseId LAB004 -Authorized } catch { `$_.Exception.Message }"
  Add-R T28 Mode2 'Refuse imaging the workstation system disk' 'Refused before opening device' (Line $r.Out 'Refusing') ($r.Out -match 'Refusing to image the workstation system disk')
}
if (-not $isAdmin) {
  $cand = @($invObj | Where-Object Role -eq 'CANDIDATE') | Select-Object -First 1
  if ($cand) { $r = Invoke-Child "try { & '$Toolkit\02_Collector\RawImage.ps1' -Source '\\.\PhysicalDrive$($cand.Disk)' -Destination '$dest' -CaseId LAB004 -Authorized } catch { `$_.Exception.Message }"
    Add-R T29 Mode2 'Raw device imaging when not elevated' 'Refused (elevation required) before opening device' (Line $r.Out 'elevat') ($r.Out -match 'requires an elevated session') }
}

# ---------- Mode 4: verification and reporting ----------
function Copy-Case($src,$name) { $d = Join-Path $LabRoot $name; if (Test-Path $d) { Remove-Item $d -Recurse -Force }; Copy-Item $src $d -Recurse; $d }
function Verify-Result($f) { (Invoke-Child "try { & '$Toolkit\03_Integrity\Verify.ps1' -EvidenceFolder '$f' | Out-Null; 'VERIFY_OK' } catch { 'VERIFY_ERR ' + `$_.Exception.Message }").Out }
if ($off) {
  $c = Copy-Case $off 'tamper_mod'; $x = Get-ChildItem $c -Filter 'art_*' | Select-Object -First 1; [IO.File]::AppendAllText($x.FullName,'X'); $v = Verify-Result $c
  Add-R T40 Mode4 'Verify detects modified evidence file' 'Fail' (Line $v 'VERIFY') ($v -match 'VERIFY_ERR')
  $c = Copy-Case $off 'tamper_del'; Remove-Item (Get-ChildItem $c -Filter 'art_*' | Select-Object -First 1).FullName; $v = Verify-Result $c
  Add-R T41 Mode4 'Verify detects missing evidence file' 'Fail' (Line $v 'VERIFY') ($v -match 'VERIFY_ERR')
  $c = Copy-Case $off 'tamper_add'; 'x' | Set-Content (Join-Path $c 'planted.txt'); $v = Verify-Result $c
  Add-R T42 Mode4 'Verify detects extra file' 'Fail' (Line $v 'VERIFY') ($v -match 'VERIFY_ERR.*Unexpected')
  $c = Copy-Case $off 'clean_copy'; $v = Verify-Result $c
  Add-R T43 Mode4 'Verify passes on a clean copy (transfer simulation)' 'Pass' (Line $v 'VERIFY') ($v -match 'VERIFY_OK')
  $o = Invoke-Tech @('7',$c)
  Add-R T44 Mode4 'Technician report on evidence folder' 'Report written beside folder; integrity PASS; exit 0' ("exit=$($o.Code) file=$(Test-Path ($c + '.report.txt')) " + (Line $o.Out 'Integrity verification')) ($o.Code -eq 0 -and (Test-Path ($c + '.report.txt')) -and $o.Out -match 'Integrity verification: PASS')
  $r = Invoke-Child "try { & '$Toolkit\03_Integrity\Report.ps1' -EvidenceFolder '$c' -OutFile '$c\r.txt' } catch { `$_.Exception.Message }"
  Add-R T45 Mode4 'Report refuses to write inside evidence folder' 'Refused' (Line $r.Out 'outside') ($r.Out -match 'outside the evidence folder')
  $o = Invoke-Tech @('6',(Join-Path $LabRoot 'tamper_mod'))
  Add-R T46 Mode4 'Technician verify on tampered folder' 'Exit 1, STOP message' ("exit=$($o.Code) " + (Line $o.Out 'STOP')) ($o.Code -eq 1)
}
$n0 = Count-Dest
$o = Invoke-Tech @('4',$synth.OfflineVolume,'LAB005',$dest,'no')
Add-R T47 Common 'Technician cancel at AUTHORIZED prompt' 'Exit 1, cancelled, no output' ("exit=$($o.Code) new=$((Count-Dest)-$n0) " + (Line $o.Out 'STOP')) ($o.Code -eq 1 -and $o.Out -match 'Cancelled' -and (Count-Dest) -eq $n0)
$o = Invoke-Tech @('5',$synth.RawImage,'LAB006',$dest,'wrong-confirmation')
Add-R T48 Common 'Warning + typed confirmation before imaging' 'Mismatched confirmation cancels' ("exit=$($o.Code) " + (Line $o.Out 'STOP')) ($o.Code -eq 1 -and $o.Out -match 'did not match')

# ---------- Mode 4: evidence-to-text conversion for AI review ----------
$conv = "$Toolkit\07_Analysis\ConvertTo-AIText.ps1"
function Tree-Hash2($p) { (Get-ChildItem -LiteralPath $p -Recurse -File -Force | Sort-Object FullName | ForEach-Object { $_.Name + '|' + (Get-FileHash -LiteralPath $_.FullName).Hash + '|' + $_.LastWriteTimeUtc.Ticks }) -join "`n" }
if ($evt1) {
  $c1 = Copy-Case $evt1 'conv_evt'; $pre = Tree-Hash2 $c1
  $r = Invoke-Child "`$o = & '$conv' -EvidenceFolder '$c1'; 'LOGS=' + `$o.LogsRead + ' UNREAD=' + `$o.Unreadable + ' KEY=' + `$o.KeyEventsWritten"
  $tx = "$c1.text"; $m = Get-Content (Join-Path $c1 'metadata.json') -Raw | ConvertFrom-Json
  $have = @('SUMMARY.md','PROMPT.txt','SHA256.csv' | Where-Object { Test-Path (Join-Path $tx $_) }).Count
  $keyF = @(Get-ChildItem $tx -Filter 'key_events*.txt' -ErrorAction SilentlyContinue)
  $vr = Verify-Result $c1
  Add-R T70 Mode4 'Convert live event log case to text (AI extract)' "All $($m.Exported) exported logs read; SUMMARY, PROMPT, key_events, SHA256 written beside folder; evidence unchanged and still verifies" ((Line $r.Out 'LOGS=') + " files=$have keyFiles=$($keyF.Count) unchanged=$($pre -eq (Tree-Hash2 $c1)) " + (Line $vr 'VERIFY')) ($r.Out -match ('LOGS=' + $m.Exported + ' UNREAD=0') -and $have -eq 3 -and $keyF.Count -ge 1 -and $pre -eq (Tree-Hash2 $c1) -and $vr -match 'VERIFY_OK')
  $bad = @(Import-Csv (Join-Path $tx 'SHA256.csv') | Where-Object { (Get-FileHash (Join-Path $tx $_.File)).Hash -ne $_.SHA256 }).Count
  Add-R T71 Mode4 'Text extract has its own hash manifest' 'All extract files match SHA256.csv' "mismatches=$bad" ($bad -eq 0)
  $oldBug = @(Select-String -Path (Join-Path $tx 'key_events*.txt') -Pattern '\| rec \d+ \| Data=').Count
  $named = @(Select-String -Path (Join-Path $tx 'key_events*.txt') -Pattern '\| rec \d+ \| [A-Za-z]+[A-Za-z0-9]*=' ).Count
  Add-R T72 Mode4 'Event fields carry their real names (not Data=)' 'No line starts its fields with bare Data=; named fields present' "bareDataLines=$oldBug namedLines=$named" ($oldBug -eq 0 -and $named -gt 0)
  $r = Invoke-Child "try { & '$conv' -EvidenceFolder '$c1' } catch { `$_.Exception.Message }"
  Add-R T73 Mode4 'Converter never overwrites an existing extract' 'Refused' (Line $r.Out 'exists') ($r.Out -match 'already exists')
  $r = Invoke-Child "try { & '$conv' -EvidenceFolder '$c1' -OutFolder '$c1\inside' } catch { `$_.Exception.Message }"
  Add-R T74 Mode4 'Converter refuses output inside evidence folder' 'Refused' (Line $r.Out 'outside') ($r.Out -match 'outside the evidence folder')
  $r = Invoke-Child "`$o = & '$conv' -EvidenceFolder '$c1' -OutFolder '$c1.small' -ChunkKB 50; 'PARTS=' + @(`$o.Files | ? { `$_ -like 'key_events*' }).Count"
  $big = @(Get-ChildItem "$c1.small" -Filter 'key_events*.txt' -ErrorAction SilentlyContinue | Where-Object Length -gt 51200).Count
  Add-R T75 Mode4 'Extract split into size-limited parts' 'Every key_events part <= 50 KB' ((Line $r.Out 'PARTS=') + " oversize=$big") ($big -eq 0 -and $r.Out -match 'PARTS=\d')
}
$c2 = Join-Path $LabRoot 'tamper_mod'
if (Test-Path $c2) { $r = Invoke-Child "try { & '$conv' -EvidenceFolder '$c2' } catch { `$_.Exception.Message }"
  Add-R T76 Mode4 'Converter refuses a folder that fails verification' 'Refused, no extract written' ((Line $r.Out 'verification') + " extract=$(Test-Path "$c2.text")") ($r.Out -match 'failed integrity verification' -and -not (Test-Path "$c2.text") -and -not (Test-Path "$c2.text.partial")) }
if ($off) { $c3 = Copy-Case $off 'conv_off'
  $r = Invoke-Child "`$o = & '$conv' -EvidenceFolder '$c3'; 'LOGS=' + `$o.LogsRead + ' UNREAD=' + `$o.Unreadable"
  $sum = Get-Content (Join-Path "$c3.text" 'SUMMARY.md') -Raw -ErrorAction SilentlyContinue
  Add-R T77 Mode4 'Unreadable .evtx (synthetic bytes) reported, no crash' 'Offline case: 4 evtx listed as unreadable in SUMMARY' (Line $r.Out 'LOGS=') ($r.Out -match 'LOGS=0 UNREAD=4' -and $sum -match 'could not be read') }
if ($evt1) { $c4 = Copy-Case $evt1 'conv_menu'; $o = Invoke-Tech @('8',$c4)
  Add-R T78 Mode4 'Technician option 8 (convert for AI review)' 'Exit 0, extract written, approved-tool warning shown' ("exit=$($o.Code) " + (Line $o.Out 'Logs read')) ($o.Code -eq 0 -and (Test-Path "$c4.text\SUMMARY.md") -and $o.Out -match 'approved AI tool') }

# ---------- Revision 4 review fixes ----------
# Records files created under $dir while $act runs (events are queued, so a child process is covered).
function Get-CreatedDuring([string]$dir,[scriptblock]$act) {
  $w = New-Object IO.FileSystemWatcher $dir; $w.IncludeSubdirectories = $true
  $sid = 'refak_watch_' + [guid]::NewGuid().ToString('N')
  $null = Register-ObjectEvent -InputObject $w -EventName Created -SourceIdentifier $sid
  $w.EnableRaisingEvents = $true
  try { $out = & $act } finally { Start-Sleep -Milliseconds 500; $w.EnableRaisingEvents = $false }
  $ev = @(Get-Event -SourceIdentifier $sid -ErrorAction SilentlyContinue)
  $ev | Remove-Event; Unregister-Event -SourceIdentifier $sid; $w.Dispose()
  [pscustomobject]@{ Out=$out; Created=@($ev | ForEach-Object { $_.SourceEventArgs.FullPath }) }
}
$d80 = Join-Path $LabRoot 'r4_blocked'; New-Item -ItemType Directory $d80 | Out-Null
$w = Get-CreatedDuring $d80 { Invoke-Child "(& '$Toolkit\Preflight.ps1' -Destination '$d80' -MinFreeBytes 1PB -Diagnostic).Findings | Format-Table -AutoSize | Out-String -Width 300" }
Add-R T80 Common 'Preflight writes no probe after a blocking finding' 'No file created in destination; finding Not probed' ("created=$($w.Created.Count) " + (Line $w.Out.Out 'Not probed')) ($w.Created.Count -eq 0 -and $w.Out.Out -match 'Not probed')

$d81 = Join-Path $synth.OfflineVolume 'r4_dest_inside'; New-Item -ItemType Directory $d81 | Out-Null
$w = Get-CreatedDuring $synth.OfflineVolume { Invoke-Child "try { & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '$($synth.OfflineVolume)' -Destination '$d81' -CaseId LAB081 -Authorized -LabSource } catch { `$_.Exception.Message }" }
Remove-Item -LiteralPath $d81
Add-R T81 Mode2 'Destination inside source refused before any write' 'Refused; no file created in the source tree' ("created=$($w.Created.Count) " + (Line $w.Out.Out 'inside the source')) ($w.Created.Count -eq 0 -and $w.Out.Out -match 'inside the source')

$r4 = Join-Path $LabRoot 'r4src'; New-Item -ItemType Directory $r4 | Out-Null
$syn4 = & (Join-Path $Toolkit '05_Test\New-SyntheticEvidence.ps1') -LabRoot $r4 -ImageMB 1
$d82 = Join-Path $LabRoot 'r4_dest'; New-Item -ItemType Directory $d82 | Out-Null
$me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$deny = @((Join-Path $syn4.OfflineVolume 'Windows\Prefetch'), (Join-Path $syn4.OfflineVolume 'Windows\System32\winevt\Logs'))
foreach ($p in $deny) { $null = & icacls.exe $p /deny "${me}:(RD)" }
try { $r = Invoke-Child "`$f = & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '$($syn4.OfflineVolume)' -Destination '$d82' -CaseId LAB082 -Authorized -LabSource; 'FOLDER=' + `$f" }
finally { foreach ($p in $deny) { $null = & icacls.exe $p /remove:d $me } }
$c82 = if ($r.Out -match 'FOLDER=(.+)') { $Matches[1].Trim() } else { $null }
if ($c82 -and (Test-Path $c82)) {
  $m82 = Get-Content (Join-Path $c82 'metadata.json') -Raw | ConvertFrom-Json
  $lf = @(Import-Csv (Join-Path $c82 'artifacts.csv') | Where-Object { $_.Status -eq 'Failed' -and $_.Detail -like 'Cannot list folder*' })
  $v82 = Verify-Result $c82
  Add-R T82 Mode2 'Unlistable folders recorded as Failed (case Partial)' '2 Failed "Cannot list folder" rows; State Partial; folder verifies' ("state=$($m82.State) listFailed=$($lf.Count) verify=$v82") ($m82.State -eq 'Partial' -and $lf.Count -eq 2 -and $v82 -match 'VERIFY_OK')
  $r = Invoke-Child "`$null = & '$conv' -EvidenceFolder '$c82'"
  $s82 = Get-Content (Join-Path "$c82.text" 'SUMMARY.md') -Raw -ErrorAction SilentlyContinue
  Add-R T83 Mode4 'Converter lists failed offline event logs as not available' 'winevt\Logs folder listed under Logs NOT available, with reason' ('line=' + ([string]($s82 -split "`n" | Where-Object { $_ -match 'winevt' } | Select-Object -First 1) -replace [regex]::Escape($LabRoot),'<LAB>')) ($s82 -match 'Event logs \(Windows\\System32\\winevt\\Logs\): not collected \(Failed: Cannot list folder')
} else { Add-R T82 Mode2 'Unlistable folders recorded as Failed (case Partial)' 'Case folder' ("no folder; " + $r.Out.Substring(0,[Math]::Min(300,$r.Out.Length))) $false }

if ($evt1) {
  $c84 = Copy-Case $evt1 'conv_bound'
  $null = Invoke-Child "`$null = & '$conv' -EvidenceFolder '$c84' -OutFolder '$c84.full' -MaxPerEventId 100000; `$null = & '$conv' -EvidenceFolder '$c84' -OutFolder '$c84.n2' -MaxPerEventId 2"
  # Parses key_events lines: UTC time | channel | ID description | level | provider | rec N | fields
  function Get-KeyRecs($d) {
    Get-ChildItem $d -Filter 'key_events*.txt' -ErrorAction SilentlyContinue | Get-Content | Where-Object { $_ -notmatch '^#' } | ForEach-Object {
      if ($_ -match '^(\S+) \| (.+?) \| (\d+) (.*?) \| (\w+) \| (.*?) \| rec (\d+) \| ?(.*)$') {
        [pscustomobject]@{T=$Matches[1];K=($Matches[2] + '|' + $Matches[3]);Ch=$Matches[2];Desc=$Matches[4];Rec=$Matches[7];Fields=$Matches[8];RK=($Matches[2] + '|' + $Matches[7])} } } }
  $full = @(Get-KeyRecs "$c84.full"); $n2 = @(Get-KeyRecs "$c84.n2"); $bad = 0
  # Compares record IDs, not just times. Events can share a timestamp (1 s resolution), so the expected set is: every
  # event newer than the 2nd-newest time, filled up from events at that time. Selected records must be distinct.
  foreach ($g in ($full | Group-Object K)) {
    $sorted = @($g.Group | Sort-Object T -Descending); $want = [Math]::Min(2,$sorted.Count); $thr = $sorted[$want - 1].T
    $got = @($n2 | Where-Object K -eq $g.Name); $fullRk = @($g.Group | ForEach-Object RK)
    $must = @($sorted | Where-Object { $_.T -gt $thr } | ForEach-Object RK)
    $ok = $got.Count -eq $want -and @($got.RK | Select-Object -Unique).Count -eq $got.Count -and
          @($got | Where-Object { $fullRk -notcontains $_.RK -or $_.T -lt $thr }).Count -eq 0 -and
          @($must | Where-Object { $got.RK -notcontains $_ }).Count -eq 0
    if (-not $ok) { $bad++ }
  }
  $fullIds = @($full | ForEach-Object K | Select-Object -Unique)
  $extraIds = @($n2 | ForEach-Object K | Select-Object -Unique | Where-Object { $fullIds -notcontains $_ }).Count
  Add-R T84 Mode4 'Bounded per-ID buffers keep the newest N events' '-MaxPerEventId 2 selects the newest 2 distinct records per event ID, same as an unbounded run' ("records=$($full.Count) ids=$(@($full | Group-Object K).Count) mismatchedIds=$bad extraIds=$extraIds") ($full.Count -gt 0 -and $bad -eq 0 -and $extraIds -eq 0)
  # The marker child started before the live collection guarantees at least one event that must carry the tag.
  $rx ='REFAK[^;]*\\(Technician|Preflight|Collect|Common|Inventory|OfflineAcquire|RawImage|Verify|Report|ConvertTo-AIText|Run-Tests|Run-ElevatedTests|New-SyntheticEvidence)\.ps1'
  $tag = '[mentions REFAK script path, unverified]'
  $shouldTag = @($full | Where-Object { $_.Ch -like '*PowerShell*' -and $_.Fields -match $rx })
  $missing = @($shouldTag | Where-Object { -not $_.Desc.StartsWith($tag) }).Count
  $extra = @($full | Where-Object { $_.Desc.StartsWith($tag) -and -not ($_.Ch -like '*PowerShell*' -and $_.Fields -match $rx) }).Count
  $markerRecs = @($full | Where-Object { $_.Fields -like "*$t85Marker*" })
  $markerUntagged = @($markerRecs | Where-Object { -not $_.Desc.StartsWith($tag) }).Count
  $txt = (Get-Content (@(Get-ChildItem "$c84.full" -Filter 'key_events*.txt' | ForEach-Object FullName) + "$c84.full\SUMMARY.md","$c84.full\PROMPT.txt") -Raw -ErrorAction SilentlyContinue) -join "`n"
  Add-R T85 Mode4 'REFAK path tag is marked unverified' 'Known marker event and every other key event with a REFAK script path tagged unverified, no other event tagged; no [REFAK self]; PROMPT says the tag is not proof' ("markerEvents=$($markerRecs.Count) markerUntagged=$markerUntagged expectedTagged=$($shouldTag.Count) untagged=$missing wronglyTagged=$extra selfTag=$($txt -match 'REFAK self') notProof=$($txt -match 'not proof')") ($markerRecs.Count -gt 0 -and $markerUntagged -eq 0 -and $shouldTag.Count -gt 0 -and $missing -eq 0 -and $extra -eq 0 -and $txt -notmatch 'REFAK self' -and $txt -match 'not proof')
}

$keep = Join-Path $LabRoot 'keep.txt'; 'keep' | Set-Content $keep
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Toolkit '05_Test\Run-Tests.ps1') -LabRoot $LabRoot -ResultsCsv (Join-Path $LabRoot 'nested.csv') -Toolkit $Toolkit 2>&1 | Out-String; $code = $LASTEXITCODE
Add-R T86 Common 'Run-Tests refuses an existing lab folder' 'Exit 1; existing files left in place' ("exit=$code keep=$(Test-Path $keep)") ($code -eq 1 -and (Test-Path $keep) -and $o -match 'already exists')

# ---------- Toolkit and host-write checks ----------
$tkHashAfter = Get-TreeHash $Toolkit
Add-R T50 Mode1 'Toolkit folder unchanged by all runs (no writes to toolkit)' 'Identical pre/post tree hash' ("identical=" + ($tkHashBefore -eq $tkHashAfter)) ($tkHashBefore -eq $tkHashAfter)
$stray = @(Get-ChildItem -LiteralPath $dest -Force | Where-Object { $_.Name -notmatch '^LAB\d{3}_(EVT|OFF|IMG)_\d{8}T\d{6}Z_[0-9a-f]{8}(\.manifest-sha256\.txt)?$' })
Add-R T51 Mode1 'Destination holds only case folders and their sidecars' 'No stray files (write probe removed)' ("stray=" + (($stray | % Name) -join ',')) ($stray.Count -eq 0)

$results | Export-Csv -LiteralPath $ResultsCsv -NoTypeInformation -Encoding UTF8
$p = @($results | ? Result -eq 'PASS').Count; $f = @($results | ? Result -eq 'FAIL').Count
Write-Host "TOTAL $($results.Count)  PASS $p  FAIL $f"
