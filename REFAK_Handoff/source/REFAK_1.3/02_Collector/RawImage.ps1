# REFAK 1.3 raw (dd-style) imaging with pre- and post-acquisition source hashing (Mode 2/3).
# Source: a physical device (\\.\PhysicalDriveN, requires elevation) or an existing image/virtual-disk FILE.
# E01 output is NOT implemented; use the examiner-directed FTK Imager procedure for E01.
# The source is opened read-only (software control). It is never written by this script.
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Source,
  [Parameter(Mandatory)][string]$Destination,
  [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_-]{1,64}$')][string]$CaseId,
  [switch]$Authorized,
  [ValidateRange(1,64)][int]$ChunkMB = 4,
  [switch]$SkipPreHash   # pre-hash pass doubles read time on large media; skipping is recorded in metadata
)
$ErrorActionPreference = 'Stop'
$tk = Split-Path -Parent $PSScriptRoot
. (Join-Path $tk 'lib\Common.ps1')
if (-not $Authorized) { throw 'Explicit acquisition authorization required.' }

if (-not ('REFAK.RawDevice' -as [type])) {
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles;
namespace REFAK {
 public static class RawDevice {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern SafeFileHandle CreateFile(string n, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr inB, uint inS, out long outB, uint outS, out uint ret, IntPtr ov);
  const uint GENERIC_READ = 0x80000000, SHARE_RW = 3, OPEN_EXISTING = 3, IOCTL_DISK_GET_LENGTH_INFO = 0x7405C;
  public static FileStream OpenRead(string device, out long length) {
   SafeFileHandle h = CreateFile(device, GENERIC_READ, SHARE_RW, IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
   if (h.IsInvalid) throw new IOException("Cannot open " + device + " (Win32 error " + Marshal.GetLastWin32Error() + "). Elevation required.");
   uint r; long len;
   if (!DeviceIoControl(h, IOCTL_DISK_GET_LENGTH_INFO, IntPtr.Zero, 0, out len, 8, out r, IntPtr.Zero)) { h.Dispose(); throw new IOException("Cannot read device length (Win32 error " + Marshal.GetLastWin32Error() + ")."); }
   length = len;
   return new FileStream(h, FileAccess.Read, 1, false); // bufferSize 1 = unbuffered; 0 throws on .NET Framework
  }
 }
}
'@
}

$isDevice = $Source -match '^\\\\\.\\PhysicalDrive(\d+)$'
if ($isDevice) {
  $idx = [int]$Matches[1]
  if ((Get-REFAKSystemDiskIndex) -contains $idx) { throw "PhysicalDrive$idx backs the running OS. Refusing to image the workstation system disk." }
  if (-not (Test-REFAKAdmin)) { throw 'Raw device access requires an elevated session.' }
} else {
  if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) { throw "Source file not found: $Source" }
  $Source = (Get-Item -LiteralPath $Source -Force).FullName
}

function Open-Src { param([ref]$Len)
  if ($isDevice) { $l = 0L; $s = [REFAK.RawDevice]::OpenRead($Source,[ref]$l); $Len.Value = $l; return $s }
  $s = [IO.File]::Open($Source,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read); $Len.Value = $s.Length; return $s
}
function Get-SrcHash {
  $len = 0L; $s = Open-Src ([ref]$len); $sha = [Security.Cryptography.SHA256]::Create(); $buf = New-Object byte[] ($ChunkMB*1MB); $tot = 0L
  try { while ($tot -lt $len -and ($n = $s.Read($buf,0,[int][Math]::Min($buf.Length,$len-$tot))) -gt 0) { [void]$sha.TransformBlock($buf,0,$n,$null,0); $tot += $n } ; [void]$sha.TransformFinalBlock($buf,0,0) } finally { $s.Dispose() }
  [pscustomobject]@{ Hash=([BitConverter]::ToString($sha.Hash) -replace '-',''); Bytes=$tot; Length=$len }
}

$probeLen = 0L; $ps0 = Open-Src ([ref]$probeLen); $ps0.Dispose()
# Reject a destination on the disk being imaged BEFORE Preflight, whose write probe would otherwise touch it.
if ($isDevice -and $Destination -match '^[A-Za-z]:\\' -and (Test-Path -LiteralPath $Destination -PathType Container)) {
  if ((Get-REFAKDiskIndex $Destination) -contains $idx) { throw "Destination is on PhysicalDrive$idx, the disk being imaged. Choose separate evidence media." }
}
$pre = & (Join-Path $tk 'Preflight.ps1') -Destination $Destination -MinFreeBytes ([long]$probeLen + 256MB)
if (-not $isDevice -and (Get-REFAKVolumeRoot $pre.Destination) -eq (Get-REFAKVolumeRoot $Source)) { Write-Warning 'Image destination is on the same volume as the source image file.' }

$root = New-REFAKCaseFolder -Destination $pre.Destination -CaseId $CaseId -Kind 'IMG'
Write-Host "Preserve case folder: $root"
Write-REFAKLog $root ("REFAK {0} raw imaging started. Source={1} Length={2} Device={3}" -f $script:REFAKVersion,$Source,$probeLen,$isDevice)
$start = [datetime]::UtcNow.ToString('o'); $fatal = ''; $preH = $null; $postH = $null; $acqHash = ''; $written = 0L
$img = Join-Path $root 'image.raw'
try {
  if (-not $SkipPreHash) { $preH = Get-SrcHash; Write-REFAKLog $root ("Pre-acquisition source SHA256 {0} ({1} bytes)" -f $preH.Hash,$preH.Bytes) }
  $len = 0L; $s = Open-Src ([ref]$len); $sha = [Security.Cryptography.SHA256]::Create(); $buf = New-Object byte[] ($ChunkMB*1MB)
  $o = [IO.File]::Open($img,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
  try {
    while ($written -lt $len) {
      $n = $s.Read($buf,0,[int][Math]::Min($buf.Length,$len-$written)); if ($n -le 0) { throw "Short read at offset $written" }
      [void]$sha.TransformBlock($buf,0,$n,$null,0); $o.Write($buf,0,$n); $written += $n
    }
    [void]$sha.TransformFinalBlock($buf,0,0); $acqHash = [BitConverter]::ToString($sha.Hash) -replace '-',''
  } finally { $o.Dispose(); $s.Dispose() }
  Write-REFAKLog $root ("Acquisition-stream SHA256 {0} ({1} bytes)" -f $acqHash,$written)
  $postH = Get-SrcHash; Write-REFAKLog $root ("Post-acquisition source SHA256 {0}" -f $postH.Hash)
} catch { $fatal = $_.Exception.Message; Write-REFAKLog $root "Fatal: $fatal" 'ERROR' }

$imgHash = if (Test-Path -LiteralPath $img) { (Get-FileHash -LiteralPath $img -Algorithm SHA256).Hash } else { '' }
$srcUnchanged = ($null -ne $postH) -and (($null -eq $preH) -or $preH.Hash -eq $postH.Hash) -and $postH.Hash -eq $acqHash
$imageMatches = $imgHash -and $imgHash -eq $acqHash
$state = if ($fatal) { if ($written -gt 0) {'Partial'} else {'Failed'} } elseif ($srcUnchanged -and $imageMatches) {'Complete'} else {'Partial'}
[pscustomobject]@{
  Case=$CaseId; Kind='RawImage'; Format='raw'; Source=$Source; SourceIsDevice=$isDevice; SourceLength=$probeLen; BytesImaged=$written
  PreHash=$(if($preH){$preH.Hash}else{'SKIPPED'}); AcquisitionHash=$acqHash; PostHash=$(if($postH){$postH.Hash}else{''}); ImageFileHash=$imgHash
  SourceUnchanged=$srcUnchanged; ImageMatchesSource=[bool]$imageMatches
  Host=$env:COMPUTERNAME; Operator=[Security.Principal.WindowsIdentity]::GetCurrent().Name; StartUTC=$start; EndUTC=[datetime]::UtcNow.ToString('o')
  ScriptVersion=$script:REFAKVersion; Fatal=$fatal; State=$state; ReadOnlyControl='Software (read-only handle). Not a hardware write blocker.'
} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $root 'metadata.json') -Encoding UTF8
Add-REFAKCustody -CaseRoot $root -CaseId $CaseId -ItemId 'IMG-1' -Source $Source -Notes ("State={0}; image SHA256 {1}" -f $state,$imgHash)
Write-REFAKLog $root ("Imaging ended. State={0} SourceUnchanged={1} ImageMatches={2}" -f $state,$srcUnchanged,[bool]$imageMatches)
'Acquisition ended; metadata.json and SHA256.csv determine final status.' | Set-Content -LiteralPath (Join-Path $root 'INCOMPLETE.txt') -Encoding UTF8
$null = Write-REFAKManifest -CaseRoot $root
Write-Output $root
