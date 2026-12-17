# REFAK 1.3 live Windows event log collection (Mode 1 / Mode 4 lab).
# Outputs the case folder path. Exit status is derived by the caller from metadata.json State.
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Destination,
  [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_-]{1,64}$')][string]$CaseId,
  [ValidateSet('Priority','AllEnabled')][string]$Profile='Priority',
  [switch]$Authorized,
  # Lab use only: run without elevation. Security (and some other) channels will fail; recorded as Elevated=false.
  [switch]$AllowNonAdmin
)
$ErrorActionPreference = 'Stop'
$tk = Split-Path -Parent $PSScriptRoot
. (Join-Path $tk 'lib\Common.ps1')
if (-not $Authorized) { throw 'Explicit collection authorization required.' }
$pre = & (Join-Path $tk 'Preflight.ps1') -Destination $Destination -RequireAdmin:(-not $AllowNonAdmin)

$root = New-REFAKCaseFolder -Destination $pre.Destination -CaseId $CaseId -Kind 'EVT'
Write-Host "Preserve case folder: $root"
Write-REFAKLog $root ("REFAK {0} live event log collection started. Profile={1} Elevated={2} Host={3}" -f $script:REFAKVersion,$Profile,$pre.IsAdmin,$env:COMPUTERNAME)
$start = [datetime]::UtcNow.ToString('o'); $rows = @(); $i = 0; $discovery = @(); $fatal = ''
$journal = Join-Path $root 'collection.csv'
$channels = @('System','Application','Security','Windows PowerShell','Microsoft-Windows-PowerShell/Operational','Microsoft-Windows-Windows Defender/Operational','Microsoft-Windows-Sysmon/Operational','Microsoft-Windows-TaskScheduler/Operational','Microsoft-Windows-WMI-Activity/Operational','Microsoft-Windows-CodeIntegrity/Operational','Microsoft-Windows-AppLocker/EXE and DLL','Microsoft-Windows-AppLocker/MSI and Script','Microsoft-Windows-DNS-Client/Operational','Microsoft-Windows-Windows Firewall With Advanced Security/Firewall')
$wevt = "$env:SystemRoot\System32\wevtutil.exe"
try {
  if ($Profile -eq 'AllEnabled') {
    $channels = @(Get-WinEvent -ListLog * -ErrorAction SilentlyContinue -ErrorVariable +discovery | Where-Object IsEnabled | Select-Object -ExpandProperty LogName)
    Write-REFAKLog $root ("AllEnabled enumeration: {0} channels, {1} discovery errors" -f $channels.Count,$discovery.Count)
  }
  foreach ($channel in $channels) {
    $i++; $file = ('log_{0:D4}.evtx' -f $i); $path = Join-Path $root $file
    $status = 'Failed'; $detail = ''; $code = $null
    try {
      $drv = New-Object IO.DriveInfo((Get-REFAKVolumeRoot $root))
      if ($drv.AvailableFreeSpace -lt 256MB) { throw 'Destination below 256 MiB free; stopping further exports.' }
      # Fix for v1.2 defect D3: capture stderr and exit code without EAP=Stop turning stderr into an exception.
      $prevEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
      $detail = (& $wevt epl $channel $path '/ow:false' 2>&1 | ForEach-Object { "$_" }) -join ' '
      $code = $LASTEXITCODE
      $ErrorActionPreference = $prevEap
      if ($code -eq 0 -and (Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Item -LiteralPath $path).Length -gt 0) { $status = 'Exported' }
    } catch { $ErrorActionPreference = 'Stop'; $detail = $_.Exception.Message; if ($detail -match '256 MiB') { $fatal = $detail } }
    $row = [pscustomobject]@{Channel=$channel;File=$file;Status=$status;ExitCode=$code;Detail=$detail.Trim();UTC=[datetime]::UtcNow.ToString('o')}
    $row | Export-Csv -LiteralPath $journal -Append -NoTypeInformation -Encoding UTF8
    $rows += $row
    Write-REFAKLog $root ("{0} {1} exit={2} {3}" -f $status,$channel,$code,$detail.Trim()) $(if($status -eq 'Exported'){'INFO'}else{'WARN'})
    if ($fatal) { break }
  }
} catch { $fatal = $_.Exception.Message; Write-REFAKLog $root "Fatal: $fatal" 'ERROR' }

$exported = @($rows | Where-Object Status -eq 'Exported').Count
$failed = @($rows | Where-Object Status -ne 'Exported').Count
$notAttempted = [Math]::Max(0, $channels.Count - $rows.Count)
$state = 'Complete'; if ($failed -or $notAttempted -or $discovery.Count -or $fatal) { $state = 'Partial' }; if (-not $exported) { $state = 'Failed' }
[pscustomobject]@{
  Case=$CaseId; Kind='LiveEventLogs'; Host=$env:COMPUTERNAME; Operator=[Security.Principal.WindowsIdentity]::GetCurrent().Name
  Elevated=$pre.IsAdmin; StartUTC=$start; EndUTC=[datetime]::UtcNow.ToString('o'); Profile=$Profile; ScriptVersion=$script:REFAKVersion
  Requested=$channels.Count; Exported=$exported; Failed=$failed; NotAttempted=$notAttempted
  DiscoveryErrors=@($discovery | ForEach-Object { $_.ToString() }); Fatal=$fatal; State=$state
} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $root 'metadata.json') -Encoding UTF8
Add-REFAKCustody -CaseRoot $root -CaseId $CaseId -ItemId 'EVT-1' -Source ("Live event logs, host {0}" -f $env:COMPUTERNAME) -Notes ("State={0}; exported {1}/{2}" -f $state,$exported,$channels.Count)
Write-REFAKLog $root ("Collection ended. State={0} Exported={1} Failed={2} NotAttempted={3}" -f $state,$exported,$failed,$notAttempted)
'Acquisition ended; metadata.json and SHA256.csv determine final status.' | Set-Content -LiteralPath (Join-Path $root 'INCOMPLETE.txt') -Encoding UTF8
$null = Write-REFAKManifest -CaseRoot $root
Write-Output $root
