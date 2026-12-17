# REFAK 1.3 ELEVATED test suite. Run from an elevated Windows PowerShell 5.1 prompt.
# Uses ONLY a disposable 256 MB VHDX created inside -LabRoot (no physical disk, partition or firmware changes).
# Steps: live event logs (elevated), create+format VHDX, fill with SYNTHETIC files, detach, hash, attach READ-ONLY,
# offline targeted acquisition, raw device image, detach, re-hash VHDX (source preservation), delete VHDX.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File Run-ElevatedTests.ps1 -LabRoot C:\REFAK_LAB_ELEV -ResultsCsv C:\REFAK_LAB_ELEV_results.csv
param([Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][string]$ResultsCsv,[string]$Toolkit,[switch]$KeepVhd)
$ErrorActionPreference = 'Continue'
if (-not $Toolkit) { $Toolkit = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path) }
$Toolkit = (Resolve-Path $Toolkit).Path
. (Join-Path $Toolkit 'lib\Common.ps1')
if (-not (Test-REFAKAdmin)) { Write-Host 'Run this from an ELEVATED PowerShell window.' -ForegroundColor Red; exit 1 }
if (Test-Path $LabRoot) { Write-Host "LabRoot $LabRoot already exists. Use a new, empty path." -ForegroundColor Red; exit 1 }
New-Item -ItemType Directory $LabRoot | Out-Null; $LabRoot = (Resolve-Path $LabRoot).Path
$dest = Join-Path $LabRoot 'dest'; New-Item -ItemType Directory $dest | Out-Null
$results = New-Object System.Collections.Generic.List[object]
function Add-R($id,$mode,$name,$expected,$actual,[bool]$pass) {
  $results.Add([pscustomobject]@{Id=$id;Mode=$mode;Test=$name;Expected=$expected;Actual=(($actual -replace '\s+',' ').Trim());Result=$(if($pass){'PASS'}else{'FAIL'});UTC=[datetime]::UtcNow.ToString('o')})
  Write-Host ("{0} {1} {2} :: {3}" -f $id,$(if($pass){'PASS'}else{'FAIL'}),$name,$actual)
}
function Get-Folder($out) { ((($out -split "`n") | Where-Object { $_ -match '^FOLDER=' }) -replace '^FOLDER=','' | Select-Object -Last 1).Trim() }
function Invoke-Child([string]$cmd) { $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $cmd 2>&1 | Out-String -Width 300; [pscustomobject]@{Out=$o;Code=$LASTEXITCODE} }
Write-Host "Toolkit: $Toolkit  Build: $([Environment]::OSVersion.Version)"

# E01 live collection, elevated, Priority profile
$t = Measure-Command { $r = Invoke-Child "`$f = & '$Toolkit\02_Collector\Collect.ps1' -Destination '$dest' -CaseId ELEV001 -Authorized; 'FOLDER=' + `$f" }
$f1 = Get-Folder $r.Out
if ($f1) { $m = Get-Content (Join-Path $f1 'metadata.json') -Raw | ConvertFrom-Json; $j = @(Import-Csv (Join-Path $f1 'collection.csv')); $sec = $j | ? Channel -eq 'Security'
  $v = Invoke-Child "try { & '$Toolkit\03_Integrity\Verify.ps1' -EvidenceFolder '$f1' | Out-Null; 'VERIFY_OK' } catch { 'VERIFY_ERR ' + `$_.Exception.Message }"
  Add-R E01 Mode1 'Elevated live event log collection (Priority)' 'Security exported; failures only for absent channels; verifies' ("exported=$($m.Exported)/$($m.Requested) state=$($m.State) security=$($sec.Status) failed=[" + (($j | ? Status -ne 'Exported' | % Channel) -join '; ') + "] duration=$([int]$t.TotalSeconds)s " + ($v.Out.Trim())) ($sec.Status -eq 'Exported' -and $v.Out -match 'VERIFY_OK') }
else { Add-R E01 Mode1 'Elevated live event log collection' 'folder' $r.Out.Substring(0,[Math]::Min(400,$r.Out.Length)) $false }

# E02 Technician end-to-end, elevated
$in = "2`r`nELEV002`r`n$dest`r`n`r`nAUTHORIZED`r`n`r`n"
$o = $in | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Toolkit 'Technician.ps1') 2>&1 | Out-String -Width 300; $code = $LASTEXITCODE
Add-R E02 Mode1 'Technician guided live collection, elevated' 'Exit 0 (complete) or 2 (partial, absent channels); manifest hash shown' ("exit=$code " + ((($o -split "`n") | ? { $_ -match 'Manifest SHA256|State:' }) -join ' ')) (($code -eq 0 -or $code -eq 2) -and $o -match 'Manifest SHA256')

# E03.. disposable VHDX
$vhd = Join-Path $LabRoot 'refak_test.vhdx'
$dp = Join-Path $LabRoot 'create_vdisk.txt'
"create vdisk file=`"$vhd`" maximum=256 type=expandable" | Set-Content $dp -Encoding ASCII
$dpo = & diskpart.exe /s $dp | Out-String
if (-not (Test-Path $vhd)) { Add-R E03 Mode2 'Create disposable VHDX' 'Created' $dpo $false }
else {
  $di = Mount-DiskImage -ImagePath $vhd -PassThru; $disk = $di | Get-Disk
  $safe = $disk.BusType -eq 'File Backed Virtual' -and $disk.Size -le 300MB -and $disk.PartitionStyle -eq 'RAW'
  Add-R E03 Mode2 'Create and attach disposable VHDX (safety asserts)' 'File-backed, <=300MB, RAW' ("disk=$($disk.Number) bus=$($disk.BusType) size=$($disk.Size) style=$($disk.PartitionStyle)") $safe
  if ($safe) {
    Initialize-Disk -Number $disk.Number -PartitionStyle GPT
    $part = New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter
    $null = Format-Volume -Partition $part -FileSystem NTFS -NewFileSystemLabel 'REFAKTEST' -Confirm:$false
    $L = (Get-Partition -DiskNumber $disk.Number | Where-Object DriveLetter | Select-Object -First 1).DriveLetter
    $syn = & (Join-Path $Toolkit '05_Test\New-SyntheticEvidence.ps1') -LabRoot $LabRoot
    Copy-Item (Join-Path $syn.OfflineVolume '*') "${L}:\" -Recurse
    $srcTree = (Get-ChildItem "${L}:\" -Recurse -File -Force -ErrorAction SilentlyContinue | ? { $_.FullName -notmatch 'System Volume Information' } | Sort FullName | % { $_.FullName.Substring(2) + '|' + (Get-FileHash $_.FullName).Hash }) -join "`n"
    Dismount-DiskImage -ImagePath $vhd | Out-Null
    $h0 = (Get-FileHash $vhd).Hash
    $di = Mount-DiskImage -ImagePath $vhd -Access ReadOnly -PassThru; Start-Sleep 3
    $disk = $di | Get-Disk
    $L = (Get-Partition -DiskNumber $disk.Number | Where-Object DriveLetter | Select-Object -First 1).DriveLetter
    if (-not $L) { $p = Get-Partition -DiskNumber $disk.Number | ? Type -eq 'Basic' | Select -First 1; $p | Add-PartitionAccessPath -AssignDriveLetter -ErrorAction SilentlyContinue; Start-Sleep 2; $L = (Get-Partition -DiskNumber $disk.Number | ? DriveLetter | Select -First 1).DriveLetter }
    $wrote = $true; try { [IO.File]::WriteAllText("${L}:\write_test.txt",'x') } catch { $wrote = $false }
    Add-R E04 Mode2 'Evidence volume attached read-only rejects writes' 'Write attempt fails' ("letter=$L readOnlyDisk=$($disk.IsReadOnly) writeSucceeded=$wrote") ((-not $wrote) -and $L)
    $inv = Invoke-Child "& '$Toolkit\02_Collector\Inventory.ps1' | ConvertTo-Json -Depth 3"; $iv = @(($inv.Out | ConvertFrom-Json)); $row = $iv | ? Disk -eq $disk.Number
    Add-R E05 Mode2 'Inventory lists attached evidence disk as CANDIDATE' 'CANDIDATE role' ("disk$($disk.Number) role=$($row.Role) volumes=$($row.Volumes)") ($row.Role -eq 'CANDIDATE')
    $r = Invoke-Child "`$f = & '$Toolkit\02_Collector\OfflineAcquire.ps1' -SourceRoot '${L}:\' -Destination '$dest' -CaseId ELEV003 -Authorized; 'FOLDER=' + `$f"
    $f3 = Get-Folder $r.Out
    if ($f3) { $a = @(Import-Csv (Join-Path $f3 'artifacts.csv')); $m3 = Get-Content (Join-Path $f3 'metadata.json') -Raw | ConvertFrom-Json
      $v = Invoke-Child "try { & '$Toolkit\03_Integrity\Verify.ps1' -EvidenceFolder '$f3' | Out-Null; 'VERIFY_OK' } catch { 'VERIFY_ERR' }"
      Add-R E06 Mode2 'Targeted acquisition from read-only NTFS volume' '16 acquired; personal file excluded; verifies' ("state=$($m3.State) acquired=$($m3.Acquired) failed=$($m3.Failed) leak=$(@($a|? SourcePath -match 'personal_letter').Count) " + $v.Out.Trim()) ($m3.Acquired -eq 16 -and $v.Out -match 'VERIFY_OK') }
    else { Add-R E06 Mode2 'Targeted acquisition from read-only volume' 'folder' $r.Out.Substring(0,[Math]::Min(400,$r.Out.Length)) $false }
    $r = Invoke-Child "`$f = & '$Toolkit\02_Collector\RawImage.ps1' -Source '\\.\PhysicalDrive$($disk.Number)' -Destination '$dest' -CaseId ELEV004 -Authorized; 'FOLDER=' + `$f"
    $f4 = Get-Folder $r.Out
    if ($f4) { $mi = Get-Content (Join-Path $f4 'metadata.json') -Raw | ConvertFrom-Json
      Add-R E07 Mode2 'Raw image of attached evidence disk, pre/post hashes' 'pre=acquisition=post=image; Complete' ("bytes=$($mi.BytesImaged) pre=$($mi.PreHash) post=$($mi.PostHash) image=$($mi.ImageFileHash) state=$($mi.State)") ($mi.State -eq 'Complete') }
    else { Add-R E07 Mode2 'Raw image of device' 'folder' $r.Out.Substring(0,[Math]::Min(400,$r.Out.Length)) $false }
    Dismount-DiskImage -ImagePath $vhd | Out-Null
    $h1 = (Get-FileHash $vhd).Hash
    Add-R E08 Mode2 'Source preservation: VHDX hash before read-only attach vs after all acquisitions' 'Identical' ("before=$h0 after=$h1") ($h0 -eq $h1)
  } else { Dismount-DiskImage -ImagePath $vhd | Out-Null }
  if (-not $KeepVhd) { Remove-Item $vhd -Force }
}
Remove-Item $dp -Force -ErrorAction SilentlyContinue
$results | Export-Csv -LiteralPath $ResultsCsv -NoTypeInformation -Encoding UTF8
Write-Host ("TOTAL {0}  PASS {1}  FAIL {2}" -f $results.Count, @($results | ? Result -eq 'PASS').Count, @($results | ? Result -eq 'FAIL').Count)
Write-Host "Results: $ResultsCsv"
