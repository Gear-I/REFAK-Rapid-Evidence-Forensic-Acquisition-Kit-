# REFAK 1.3 preflight. Diagnostic mode never throws on findings; it reports them.
# Without -Diagnostic it throws on the first blocking finding (used by collectors).
param(
  [Parameter(Mandatory)][string]$Destination,
  [switch]$RequireAdmin,
  [switch]$Diagnostic,
  [long]$MinFreeBytes = 1GB
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\Common.ps1')

$findings = New-Object System.Collections.Generic.List[object]
function Add-Finding($check,$ok,$detail,[switch]$Blocking) { $findings.Add([pscustomobject]@{Check=$check;Status=$(if($ok){'OK'}elseif($Blocking){'BLOCK'}else{'WARN'});Detail=$detail}) }

$isAdmin = Test-REFAKAdmin
$ps = $PSVersionTable.PSVersion
Add-Finding 'PowerShell 5.1 x64' (($ps.Major -eq 5 -and $ps.Minor -ge 1) -and [Environment]::Is64BitProcess) ("{0} 64-bit={1}" -f $ps,[Environment]::Is64BitProcess) -Blocking
$build = [Environment]::OSVersion.Version.Build
Add-Finding 'Windows 11 (build >= 22000)' ($build -ge 22000) "Build $build" -Blocking
Add-Finding 'Administrator' $isAdmin $(if($isAdmin){'Elevated'}else{'Not elevated: Security log and raw device access unavailable'}) -Blocking:$RequireAdmin
Add-Finding 'wevtutil.exe present' (Test-Path -LiteralPath "$env:SystemRoot\System32\wevtutil.exe" -PathType Leaf) "$env:SystemRoot\System32\wevtutil.exe" -Blocking
Add-Finding 'Effective execution policy' $true ([string](Get-ExecutionPolicy))

$toolkit = $PSScriptRoot
$tkType = Get-REFAKDriveType $toolkit
Add-Finding 'Toolkit location' $true ("{0} ({1}); edition {2}" -f $toolkit,$tkType,(Get-REFAKEdition))

$destOk = $false; $destFull = $null; $free = $null
if ($Destination -notmatch '^[A-Za-z]:\\') {
  Add-Finding 'Destination format' $false 'Use an absolute drive-letter path (no UNC, no relative path).' -Blocking
} elseif (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
  Add-Finding 'Destination exists' $false "Folder not found: $Destination" -Blocking
} else {
  $destFull = (Get-Item -LiteralPath $Destination -Force).FullName
  $destOk = $true
  Add-Finding 'Destination exists' $true $destFull
  Add-Finding 'Destination not inside toolkit' (-not (Test-REFAKPathInside $destFull $toolkit)) 'Evidence must not be written into the toolkit folder.' -Blocking
  $budget = $script:REFAKMaxCaseRootLength - ($destFull.Length + 50)
  Add-Finding 'Destination path length' ($budget -ge 0) ("{0} chars; case folder name adds ~50; limit {1}" -f $destFull.Length,$script:REFAKMaxCaseRootLength) -Blocking
  $drv = New-Object IO.DriveInfo((Get-REFAKVolumeRoot $destFull))
  $free = $drv.AvailableFreeSpace
  Add-Finding 'Destination free space' ($free -ge $MinFreeBytes) ("{0:N1} GiB free; floor {1:N1} GiB (floor only, not a capacity estimate)" -f ($free/1GB),($MinFreeBytes/1GB)) -Blocking
  $onSystem = (Get-REFAKVolumeRoot $destFull) -eq (($env:SystemDrive + '\').ToUpperInvariant())
  Add-Finding 'Destination off system volume' (-not $onSystem) $(if($onSystem){'Destination is on the host OS volume: writes alter the host disk. Prefer external evidence media.'}else{'External/other volume'})
  # Write probe only when no blocking check has failed: a rejected destination is never written to.
  $preBlock = @($findings | Where-Object Status -eq 'BLOCK')
  $probe = Join-Path $destFull ('.refak_write_probe_' + [guid]::NewGuid().ToString('N'))
  if ($preBlock.Count) { Add-Finding 'Destination writable' $false 'Not probed: an earlier blocking check failed' }
  else { try { [IO.File]::WriteAllText($probe,'probe'); Remove-Item -LiteralPath $probe -Force; Add-Finding 'Destination writable' $true 'Probe file written and removed' }
  catch { Add-Finding 'Destination writable' $false $_.Exception.Message -Blocking } }
}

$blocking = @($findings | Where-Object Status -eq 'BLOCK')
if (-not $Diagnostic -and $blocking.Count) { throw ('Preflight blocked: ' + (($blocking | ForEach-Object { "$($_.Check): $($_.Detail)" }) -join '; ')) }

[pscustomobject]@{
  Destination=$destFull; FreeBytes=$free; IsAdmin=$isAdmin; ToolkitDriveType=$tkType
  PowerShell=$ps.ToString(); Ready=($blocking.Count -eq 0); Findings=$findings.ToArray()
}
