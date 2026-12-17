# REFAK 1.3 storage inventory (Mode 2/3). Read-only: queries WMI/CIM only, writes nothing.
# Role: SYSTEM = backs the running OS volume; TOOLKIT = holds this toolkit; CANDIDATE = possible evidence source.
$ErrorActionPreference = 'Stop'
$tk = Split-Path -Parent $PSScriptRoot
. (Join-Path $tk 'lib\Common.ps1')
$sysIdx = Get-REFAKSystemDiskIndex
$tkVol = (Get-REFAKVolumeRoot $tk).TrimEnd('\')
foreach ($d in @(Get-CimInstance Win32_DiskDrive | Sort-Object Index)) {
  $letters = @()
  foreach ($p in @(Get-CimAssociatedInstance -InputObject $d -ResultClassName Win32_DiskPartition -ErrorAction SilentlyContinue)) {
    foreach ($l in @(Get-CimAssociatedInstance -InputObject $p -ResultClassName Win32_LogicalDisk -ErrorAction SilentlyContinue)) { $letters += $l.DeviceID }
  }
  $roles = @()
  if ($sysIdx -contains [int]$d.Index) { $roles += 'SYSTEM' }
  if ($letters -contains $tkVol) { $roles += 'TOOLKIT' }
  if (-not $roles.Count) { $roles += 'CANDIDATE' }
  [pscustomobject]@{
    Disk=[int]$d.Index; Device=$d.DeviceID; Role=($roles -join '+'); Model=$d.Model; Interface=$d.InterfaceType
    Media=$d.MediaType; SizeGB=[Math]::Round(([double]$d.Size)/1GB,1); Serial=([string]$d.SerialNumber).Trim()
    Volumes=(($letters | Select-Object -Unique) -join ',')
  }
}
