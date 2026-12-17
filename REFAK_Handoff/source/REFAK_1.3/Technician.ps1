# REFAK 1.3 guided technician interface. Exit codes: 0 complete/passed, 1 failure, 2 partial.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\Common.ps1')

function Read-Dest { $d = Read-Host 'Existing approved evidence destination (full path, no quotes)'; return $d.Trim('"',' ') }
function Read-Case { return (Read-Host 'Incident or case reference (letters, numbers, hyphens, underscores)').Trim() }
function Confirm-Auth([string]$what) {
  Write-Host ''; Write-Host "ABOUT TO: $what" -ForegroundColor Yellow
  if ((Read-Host 'Confirm scope, authority, source and destination. Type AUTHORIZED to proceed') -cne 'AUTHORIZED') { throw 'Cancelled by technician.' }
}
function Finish-Case([string]$folder) {
  Write-Host "Evidence folder: $folder"
  $meta = Get-Content -LiteralPath (Join-Path $folder 'metadata.json') -Raw | ConvertFrom-Json
  $vOk = $true
  try { & (Join-Path $PSScriptRoot '03_Integrity\Verify.ps1') -EvidenceFolder $folder | Out-Null } catch { $vOk = $false; Write-Host "VERIFY FAILED: $($_.Exception.Message)" -ForegroundColor Red }
  Write-Host ('Manifest SHA256: ' + (Get-FileHash -LiteralPath (Join-Path $folder 'SHA256.csv') -Algorithm SHA256).Hash)
  Write-Host 'Record the manifest hash in the trusted case system and the chain-of-custody form.'
  Write-Host "State: $($meta.State)"
  if (-not $vOk) { throw 'Local verification failed. Preserve the folder and escalate.' }
  if ($meta.State -eq 'Failed') { throw 'Nothing acquired. Preserve the folder and escalate.' }
  if ($meta.State -ne 'Complete') { Write-Warning 'PARTIAL: preserve folder, report failed items (see CSV journal). Never rerun into the same folder.'; return 2 }
  Write-Host 'Requested items acquired and verified locally. This does not establish completeness. Analyst must independently verify.'
  return 0
}

try {
  $edition = Get-REFAKEdition
  Write-Host "REFAK $($script:REFAKVersion) - $edition edition"
  Write-Host 'Do not reboot, clear logs, change containment, or disable security controls.'
  Write-Host 'If volatile evidence (memory) is required, stop and contact the incident lead first.'
  Write-Host ("Session: {0}" -f $(if (Test-REFAKAdmin) {'ELEVATED'} else {'NOT elevated'}))
  Write-Host ''
  Write-Host ' 1  Diagnostic only (no collection)'
  Write-Host ' 2  Live event log collection from THIS computer        [Mode 1]'
  Write-Host ' 3  List storage devices (system vs evidence)           [Mode 2/3]'
  Write-Host ' 4  Targeted acquisition from an OFFLINE Windows volume [Mode 2/3]'
  Write-Host ' 5  Raw image of a device or image file                 [Mode 2/3]'
  Write-Host ' 6  Verify an evidence folder                           [all]'
  Write-Host ' 7  Report on an evidence folder                        [Mode 4]'
  Write-Host ' 8  Convert evidence logs to text for AI review        [Mode 4]'
  Write-Host ' Q  Quit'
  $default = if ($edition -eq 'Local') {'6'} else {'1'}
  $choice = (Read-Host "Choice [$default]").Trim(); if (-not $choice) { $choice = $default }
  if ($choice -ceq 'CHECK') { $choice = '1' }   # v1.2 compatibility
  switch ($choice.ToUpperInvariant()) {
    '1' {
      $r = & (Join-Path $PSScriptRoot 'Preflight.ps1') -Destination (Read-Dest) -Diagnostic
      $r.Findings | Format-Table Check,Status,Detail -AutoSize -Wrap | Out-String -Width 200 | Write-Host
      if ($r.Ready) { Write-Host 'Diagnostic: no blocking findings for collection.'; exit 0 }
      Write-Host 'Diagnostic: blocking findings present (see BLOCK rows).' -ForegroundColor Red; exit 1
    }
    '2' {
      $id = Read-Case; $dest = Read-Dest
      $profile_ = 'Priority'
      if ((Read-Host 'Use expanded AllEnabled profile ONLY if specifically authorized? Type YES or press Enter') -ceq 'YES') { $profile_ = 'AllEnabled' }
      if (-not (Test-REFAKAdmin)) { throw 'Approved elevated session required. Contact incident lead; do not bypass controls.' }
      Confirm-Auth "collect $profile_ event logs from $env:COMPUTERNAME into $dest"
      $folder = & (Join-Path $PSScriptRoot '02_Collector\Collect.ps1') -Destination $dest -CaseId $id -Profile $profile_ -Authorized
      exit (Finish-Case $folder)
    }
    '3' {
      & (Join-Path $PSScriptRoot '02_Collector\Inventory.ps1') | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
      Write-Host 'SYSTEM = this workstation OS disk (never an evidence source). CANDIDATE = possible evidence. Confirm by serial number and labels.'
      exit 0
    }
    '4' {
      Write-Host 'The source volume must be mounted READ-ONLY or behind a write blocker. Software read-only handles do not stop OS writes to a read-write mount.' -ForegroundColor Yellow
      Write-Host 'This copies the SAM, SECURITY and SYSTEM registry hives, which contain password hashes. Treat the case folder as highly sensitive.' -ForegroundColor Yellow
      $src = (Read-Host 'Offline Windows volume root (e.g. G:\)').Trim('"',' '); $id = Read-Case; $dest = Read-Dest
      Confirm-Auth "copy targeted artifacts from $src into $dest"
      $folder = & (Join-Path $PSScriptRoot '02_Collector\OfflineAcquire.ps1') -SourceRoot $src -Destination $dest -CaseId $id -Authorized
      exit (Finish-Case $folder)
    }
    '5' {
      & (Join-Path $PSScriptRoot '02_Collector\Inventory.ps1') | Format-Table Disk,Device,Role,Model,SizeGB,Serial,Volumes -AutoSize | Out-String -Width 200 | Write-Host
      $src = (Read-Host 'Source: \\.\PhysicalDriveN or full path of an image file').Trim('"',' ')
      $id = Read-Case; $dest = Read-Dest
      Write-Host 'Imaging reads the whole source three times (pre-hash, image, post-hash) and needs free space equal to the source size.' -ForegroundColor Yellow
      if ((Read-Host "Type the source exactly as entered to confirm it is the intended evidence source") -cne $src) { throw 'Source confirmation did not match. Cancelled.' }
      Confirm-Auth "raw-image $src into $dest"
      $folder = & (Join-Path $PSScriptRoot '02_Collector\RawImage.ps1') -Source $src -Destination $dest -CaseId $id -Authorized
      exit (Finish-Case $folder)
    }
    '6' {
      $f = (Read-Host 'Evidence folder to verify').Trim('"',' ')
      & (Join-Path $PSScriptRoot '03_Integrity\Verify.ps1') -EvidenceFolder $f | Format-Table -AutoSize | Out-String | Write-Host
      Write-Host 'VERIFIED: all manifest entries match; no unexpected files.' -ForegroundColor Green; exit 0
    }
    '7' {
      $f = (Read-Host 'Evidence folder').Trim('"',' ').TrimEnd('\')
      $out = $f + '.report.txt'
      & (Join-Path $PSScriptRoot '03_Integrity\Report.ps1') -EvidenceFolder $f -OutFile $out | Write-Host
      Write-Host "Report saved beside the folder: $out"; exit $LASTEXITCODE
    }
    '8' {
      $f = (Read-Host 'Evidence folder to convert').Trim('"',' ').TrimEnd('\')
      $r = & (Join-Path $PSScriptRoot '07_Analysis\ConvertTo-AIText.ps1') -EvidenceFolder $f
      Write-Host "Text extract written beside the evidence folder: $($r.OutFolder)"
      Write-Host "Logs read: $($r.LogsRead)   Unreadable: $($r.Unreadable)   Key events written: $($r.KeyEventsWritten)"
      Write-Host 'Give SUMMARY.md, PROMPT.txt and the key_events file(s) ONLY to your organization''s approved AI tool.' -ForegroundColor Yellow
      Write-Host 'AI output is a lead to confirm against the original evidence, not a finding.'
      exit 0
    }
    'Q' { exit 0 }
    default { throw "Unknown choice '$choice'." }
  }
} catch { Write-Host "STOP / ESCALATE: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
