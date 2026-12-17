# REFAK 1.3 targeted artifact acquisition from an OFFLINE Windows volume (Mode 2 workstation / Mode 3 boot media).
# Source files are opened read-only (FileAccess.Read). This is a SOFTWARE control only: it does not stop the
# operating system from writing to a volume that is mounted read-write. Mount evidence read-only
# (e.g. Mount-DiskImage -Access ReadOnly) or use a validated hardware write blocker.
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$SourceRoot,       # root of the offline Windows volume, e.g. G:\
  [Parameter(Mandatory)][string]$Destination,
  [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_-]{1,64}$')][string]$CaseId,
  [switch]$Authorized,
  # Lab only: permit a source on the workstation's own system volume (synthetic test trees).
  [switch]$LabSource
)
$ErrorActionPreference = 'Stop'
$tk = Split-Path -Parent $PSScriptRoot
. (Join-Path $tk 'lib\Common.ps1')
if (-not $Authorized) { throw 'Explicit acquisition authorization required.' }
if (-not (Test-Path -LiteralPath $SourceRoot -PathType Container)) { throw "Source root not found: $SourceRoot" }
$src = (Get-Item -LiteralPath $SourceRoot -Force).FullName
$sysVol = ($env:SystemDrive + '\').ToUpperInvariant()
if ($src.TrimEnd('\') -ieq $env:SystemDrive -or $src -ieq $sysVol) { throw 'Source is the running OS system volume. Offline acquisition targets non-running volumes only; use Mode 1 for live collection.' }
if ((Get-REFAKVolumeRoot $src) -eq $sysVol -and -not $LabSource) { throw 'Source is on the workstation system volume. Use -LabSource only for synthetic lab trees.' }
if (-not (Test-Path -LiteralPath (Join-Path $src 'Windows') -PathType Container)) { Write-Warning 'No Windows folder at source root; is this the correct volume?' }
# Reject a destination on the source BEFORE Preflight, whose write probe would otherwise touch the evidence volume.
if ($Destination -match '^[A-Za-z]:\\' -and (Test-Path -LiteralPath $Destination -PathType Container)) {
  $d0 = (Get-Item -LiteralPath $Destination -Force).FullName
  if (Test-REFAKPathInside $d0 $src) { throw 'Destination is inside the source. Choose separate evidence media.' }
  if ((Get-REFAKVolumeRoot $d0) -eq (Get-REFAKVolumeRoot $src) -and -not $LabSource) { throw 'Destination is on the same volume as the source.' }
}
$pre = & (Join-Path $tk 'Preflight.ps1') -Destination $Destination
if (Test-REFAKPathInside $pre.Destination $src) { throw 'Destination is inside the source. Choose separate evidence media.' }
$sameVol = (Get-REFAKVolumeRoot $pre.Destination) -eq (Get-REFAKVolumeRoot $src)
if ($sameVol -and -not $LabSource) { throw 'Destination is on the same volume as the source.' }

# Targeted artifact set: system registry hives, event logs, execution and persistence artifacts, per-user registry hives.
# Deliberately excludes user documents and browser data. NOTE: SAM, SECURITY and SYSTEM together contain local
# account password hashes, cached domain logon data and other system secrets; the case folder is highly sensitive.
$targets = @(
  @{Rel='Windows\System32\config';Filter='SAM';Recurse=$false},
  @{Rel='Windows\System32\config';Filter='SECURITY';Recurse=$false},
  @{Rel='Windows\System32\config';Filter='SOFTWARE';Recurse=$false},
  @{Rel='Windows\System32\config';Filter='SYSTEM';Recurse=$false},
  @{Rel='Windows\System32\config';Filter='DEFAULT';Recurse=$false},
  @{Rel='Windows\System32\winevt\Logs';Filter='*.evtx';Recurse=$false},
  @{Rel='Windows\Prefetch';Filter='*.pf';Recurse=$false},
  @{Rel='Windows\AppCompat\Programs';Filter='Amcache.hve';Recurse=$false},
  @{Rel='Windows\System32\sru';Filter='SRUDB.dat';Recurse=$false},
  @{Rel='Windows\System32\Tasks';Filter='*';Recurse=$true}
)
$users = Join-Path $src 'Users'
$usersErr = @()
if (Test-Path -LiteralPath $users -PathType Container) {
  # An unreadable profile folder is recorded as Failed (not silently skipped): absent and unreadable are different.
  foreach ($u in @(Get-ChildItem -LiteralPath $users -Directory -Force -ErrorAction SilentlyContinue -ErrorVariable usersErr)) {
    $rel = $u.FullName.Substring($src.TrimEnd('\').Length + 1)
    $targets += @{Rel=$rel;Filter='NTUSER.DAT';Recurse=$false}
    $targets += @{Rel=(Join-Path $rel 'AppData\Local\Microsoft\Windows');Filter='UsrClass.dat';Recurse=$false}
  }
}

$root = New-REFAKCaseFolder -Destination $pre.Destination -CaseId $CaseId -Kind 'OFF'
Write-Host "Preserve case folder: $root"
Write-REFAKLog $root ("REFAK {0} offline targeted acquisition started. Source={1} LabSource={2} SameVolume={3}" -f $script:REFAKVersion,$src,[bool]$LabSource,$sameVol)
$start = [datetime]::UtcNow.ToString('o'); $journal = Join-Path $root 'artifacts.csv'; $n = 0; $rows = @(); $fatal = ''
function Add-ListError([string]$rel,$errs) {
  foreach ($e in @($errs)) {
    $p = [string]$e.TargetObject; if ($p.StartsWith($src.TrimEnd('\'),[StringComparison]::OrdinalIgnoreCase)) { $p = $p.Substring($src.TrimEnd('\').Length).TrimStart('\') }
    if (-not $p) { $p = $rel }
    $r = [pscustomobject]@{Seq='';File='';SourcePath=$p;Status='Failed';Bytes='';SourceSHA256='';DestSHA256='';CreatedUTC='';ModifiedUTC='';AccessedUTC='';Detail=('Cannot list folder: ' + $e.Exception.Message);UTC=[datetime]::UtcNow.ToString('o')}
    $r | Export-Csv -LiteralPath $journal -Append -NoTypeInformation -Encoding UTF8; $script:rows += $r
    Write-REFAKLog $root ("Failed to list {0}: {1}" -f $p,$e.Exception.Message) 'WARN'
  }
}
try {
  Add-ListError 'Users' $usersErr
  foreach ($t in $targets) {
    $dir = Join-Path $src $t.Rel
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
      $r = [pscustomobject]@{Seq='';File='';SourcePath=(Join-Path $t.Rel $t.Filter);Status='NotFound';Bytes='';SourceSHA256='';DestSHA256='';CreatedUTC='';ModifiedUTC='';AccessedUTC='';Detail='Folder absent';UTC=[datetime]::UtcNow.ToString('o')}
      $r | Export-Csv -LiteralPath $journal -Append -NoTypeInformation -Encoding UTF8; $rows += $r; continue
    }
    $listErr = @()
    $files = @(Get-ChildItem -LiteralPath $dir -Filter $t.Filter -File -Force -Recurse:$t.Recurse -ErrorAction SilentlyContinue -ErrorVariable listErr)
    if ($listErr.Count) { Add-ListError $t.Rel $listErr }
    if (-not $files.Count -and -not $listErr.Count) {
      $r = [pscustomobject]@{Seq='';File='';SourcePath=(Join-Path $t.Rel $t.Filter);Status='NotFound';Bytes='';SourceSHA256='';DestSHA256='';CreatedUTC='';ModifiedUTC='';AccessedUTC='';Detail='No match';UTC=[datetime]::UtcNow.ToString('o')}
      $r | Export-Csv -LiteralPath $journal -Append -NoTypeInformation -Encoding UTF8; $rows += $r; continue
    }
    foreach ($f in $files) {
      $n++; $ext = [IO.Path]::GetExtension($f.Name); if ($ext.Length -gt 8) { $ext = '' }
      $outName = ('art_{0:D5}{1}' -f $n, $ext); $out = Join-Path $root $outName
      $relPath = $f.FullName.Substring($src.TrimEnd('\').Length + 1)
      $status = 'Failed'; $detail = ''; $sh = ''; $dh = ''
      $c = $f.CreationTimeUtc.ToString('o'); $m = $f.LastWriteTimeUtc.ToString('o'); $a = $f.LastAccessTimeUtc.ToString('o')
      try {
        $sh = Copy-REFAKFileHashed -Source $f.FullName -Destination $out
        $dh = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash
        if ($sh -eq $dh) { $status = 'Acquired' } else { $detail = 'Source/destination hash mismatch' }
      } catch { $detail = $_.Exception.Message }
      $r = [pscustomobject]@{Seq=$n;File=$(if(Test-Path -LiteralPath $out){$outName}else{''});SourcePath=$relPath;Status=$status;Bytes=$f.Length;SourceSHA256=$sh;DestSHA256=$dh;CreatedUTC=$c;ModifiedUTC=$m;AccessedUTC=$a;Detail=$detail;UTC=[datetime]::UtcNow.ToString('o')}
      $r | Export-Csv -LiteralPath $journal -Append -NoTypeInformation -Encoding UTF8; $rows += $r
      if ($status -ne 'Acquired') { Write-REFAKLog $root ("Failed {0}: {1}" -f $relPath,$detail) 'WARN' }
    }
  }
} catch { $fatal = $_.Exception.Message; Write-REFAKLog $root "Fatal: $fatal" 'ERROR' }

$acq = @($rows | Where-Object Status -eq 'Acquired').Count
$fail = @($rows | Where-Object Status -eq 'Failed').Count
$nf = @($rows | Where-Object Status -eq 'NotFound').Count
$state = 'Complete'; if ($fail -or $fatal) { $state = 'Partial' }; if (-not $acq) { $state = 'Failed' }
[pscustomobject]@{
  Case=$CaseId; Kind='OfflineTargeted'; Source=$src; SourceDriveType=(Get-REFAKDriveType $src); LabSource=[bool]$LabSource
  Host=$env:COMPUTERNAME; Operator=[Security.Principal.WindowsIdentity]::GetCurrent().Name; Elevated=(Test-REFAKAdmin)
  StartUTC=$start; EndUTC=[datetime]::UtcNow.ToString('o'); ScriptVersion=$script:REFAKVersion
  Acquired=$acq; Failed=$fail; NotFound=$nf; Fatal=$fatal; State=$state
  ReadOnlyControl='Software (FileAccess.Read). Not a hardware write blocker.'
} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $root 'metadata.json') -Encoding UTF8
Add-REFAKCustody -CaseRoot $root -CaseId $CaseId -ItemId 'OFF-1' -Source "Offline volume $src" -Notes ("State={0}; acquired {1}, failed {2}, not found {3}" -f $state,$acq,$fail,$nf)
Write-REFAKLog $root ("Acquisition ended. State={0} Acquired={1} Failed={2} NotFound={3}" -f $state,$acq,$fail,$nf)
'Acquisition ended; metadata.json and SHA256.csv determine final status.' | Set-Content -LiteralPath (Join-Path $root 'INCOMPLETE.txt') -Encoding UTF8
$null = Write-REFAKManifest -CaseRoot $root
Write-Output $root
