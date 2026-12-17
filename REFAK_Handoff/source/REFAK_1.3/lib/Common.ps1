# REFAK 1.3 shared helpers. Dot-source only: . (Join-Path $root 'lib\Common.ps1')
$script:REFAKVersion = '1.3.0-dev'
$script:REFAKMaxCaseRootLength = 180   # leaves room for file names under the 260-char MAX_PATH limit

function Test-REFAKAdmin {
  $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-REFAKToolkitRoot { Split-Path -Parent $PSScriptRoot }

function Get-REFAKEdition {
  $f = Join-Path (Split-Path -Parent $PSScriptRoot) 'EDITION.txt'
  if (Test-Path -LiteralPath $f -PathType Leaf) { return ((Get-Content -LiteralPath $f -TotalCount 1).Trim()) }
  return 'Development'
}

function Get-REFAKVolumeRoot([string]$Path) {
  # Returns e.g. 'C:\' for any absolute drive-letter path.
  return ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path))).ToUpperInvariant()
}

function Get-REFAKDriveType([string]$Path) {
  $root = Get-REFAKVolumeRoot $Path
  $ld = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $root.TrimEnd('\')) -ErrorAction SilentlyContinue
  if ($null -eq $ld) { return 'Unknown' }
  switch ([int]$ld.DriveType) { 2 {'Removable'} 3 {'Fixed'} 4 {'Network'} 5 {'Optical'} 6 {'RAM'} default {'Unknown'} }
}

function Write-REFAKLog {
  param([Parameter(Mandatory)][string]$CaseRoot,[Parameter(Mandatory)][string]$Message,[ValidateSet('INFO','WARN','ERROR')][string]$Level='INFO')
  $line = '{0} [{1}] {2}' -f [datetime]::UtcNow.ToString('o'), $Level, $Message
  Add-Content -LiteralPath (Join-Path $CaseRoot 'acquisition.log') -Value $line -Encoding UTF8
}

function New-REFAKCaseFolder {
  param([Parameter(Mandatory)][string]$Destination,[Parameter(Mandatory)][string]$CaseId,[string]$Kind='EVT')
  $name = '{0}_{1}_{2}' -f $CaseId, $Kind, ([datetime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '_' + ([guid]::NewGuid().ToString('N').Substring(0,8)))
  $root = Join-Path $Destination $name
  if ($root.Length -gt $script:REFAKMaxCaseRootLength) { throw ("Destination path too long ({0} chars; limit {1}). Use a shorter destination folder." -f $root.Length, $script:REFAKMaxCaseRootLength) }
  if (Test-Path -LiteralPath $root) { throw "Case folder already exists: $root" }
  New-Item -ItemType Directory -Path $root | Out-Null
  'Acquisition in progress; do not treat as finalized.' | Set-Content -LiteralPath (Join-Path $root 'INCOMPLETE.txt') -Encoding UTF8
  return $root
}

function Write-REFAKManifest {
  # Fix for v1.2 defect D2: enumerate fully BEFORE creating SHA256.csv so the manifest never lists itself.
  param([Parameter(Mandatory)][string]$CaseRoot)
  $items = @(Get-ChildItem -LiteralPath $CaseRoot -File -Force | Where-Object { $_.Name -ne 'SHA256.csv' })
  $rows = @(foreach ($f in $items) { [pscustomobject]@{ File=$f.Name; Bytes=$f.Length; SHA256=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash } })
  $rows | Export-Csv -LiteralPath (Join-Path $CaseRoot 'SHA256.csv') -NoTypeInformation -Encoding UTF8
  $mh = (Get-FileHash -LiteralPath (Join-Path $CaseRoot 'SHA256.csv') -Algorithm SHA256).Hash
  # Sidecar outside the case folder (inside the destination) so the hash can be recorded without altering the manifest set.
  ('{0}  {1}\SHA256.csv  (recorded {2})' -f $mh, (Split-Path -Leaf $CaseRoot), [datetime]::UtcNow.ToString('o')) | Set-Content -LiteralPath ($CaseRoot + '.manifest-sha256.txt') -Encoding UTF8
  return $mh
}

function Add-REFAKCustody {
  param([Parameter(Mandatory)][string]$CaseRoot,[string]$CaseId,[string]$ItemId,[string]$Source,[string]$Notes)
  $f = Join-Path $CaseRoot 'chain_of_custody.csv'
  [pscustomobject]@{
    CaseID=$CaseId; ItemID=$ItemId; Source=$Source; CollectedUTC=[datetime]::UtcNow.ToString('o')
    Operator=[Security.Principal.WindowsIdentity]::GetCurrent().Name; Hash='See SHA256.csv; manifest hash in sidecar .manifest-sha256.txt'
    Storage=(Split-Path -Parent $CaseRoot); TransferUTC=''; ReleasedBy=''; ReceivedBy=''; Purpose='Initial acquisition'; Notes=$Notes
  } | Export-Csv -LiteralPath $f -Append -NoTypeInformation -Encoding UTF8
}

function Get-REFAKSystemDiskIndex {
  # Physical disk index(es) backing the running OS volume.
  return @(Get-REFAKDiskIndex ($env:SystemDrive + '\'))
}

function Get-REFAKDiskIndex([string]$Path) {
  # Physical disk index(es) backing the volume that holds Path (empty if unknown).
  $sys = (Get-REFAKVolumeRoot $Path).TrimEnd('\')
  $idx = @()
  $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sys'" -ErrorAction SilentlyContinue
  if ($ld) {
    foreach ($part in @(Get-CimAssociatedInstance -InputObject $ld -ResultClassName Win32_DiskPartition -ErrorAction SilentlyContinue)) {
      foreach ($d in @(Get-CimAssociatedInstance -InputObject $part -ResultClassName Win32_DiskDrive -ErrorAction SilentlyContinue)) { $idx += [int]$d.Index }
    }
  }
  return @($idx | Select-Object -Unique)
}

function Copy-REFAKFileHashed {
  # Reads Source with FileAccess.Read (sharing allowed), writes Destination (CreateNew: never overwrites),
  # returns the SHA-256 of the bytes read from Source.
  param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Destination)
  $sha = [Security.Cryptography.SHA256]::Create()
  $in = [IO.File]::Open($Source,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
  try {
    $out = [IO.File]::Open($Destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
      $buf = New-Object byte[] (4MB)
      while (($n = $in.Read($buf,0,$buf.Length)) -gt 0) { [void]$sha.TransformBlock($buf,0,$n,$null,0); $out.Write($buf,0,$n) }
      [void]$sha.TransformFinalBlock($buf,0,0)
    } finally { $out.Dispose() }
  } finally { $in.Dispose() }
  return ([BitConverter]::ToString($sha.Hash) -replace '-','')
}

function Test-REFAKPathInside([string]$Child,[string]$Parent) {
  $c = [IO.Path]::GetFullPath($Child).TrimEnd('\') + '\'
  $p = [IO.Path]::GetFullPath($Parent).TrimEnd('\') + '\'
  return $c.StartsWith($p, [StringComparison]::OrdinalIgnoreCase)
}
