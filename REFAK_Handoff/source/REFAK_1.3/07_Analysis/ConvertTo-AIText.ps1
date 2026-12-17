# REFAK 1.3 - convert the .evtx files in a VERIFIED evidence folder into plain text for an
# organization-approved AI tool (or a human reviewer).
# - Never writes inside the evidence folder. Output goes to a new folder (default: <evidence folder>.text).
# - Refuses a folder that fails integrity verification.
# - Output is an extract, not evidence. AI conclusions are leads to confirm, not findings.
# Works on live event log cases (collection.csv) and offline cases (artifacts.csv; .evtx artifacts only).
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$EvidenceFolder,
  [string]$OutFolder,
  [ValidateRange(1,100000)][int]$MaxPerEventId = 100,     # newest N kept per event ID in key_events; totals always reported
  [ValidateRange(100,100000)][int]$MaxFieldChars = 1500,  # long values (e.g. PowerShell script blocks) are truncated
  [ValidateRange(50,100000)][int]$ChunkKB = 300,          # max size of each text part (~75k tokens); split for AI upload limits
  [datetime]$Since,                                       # optional: ignore events before this time (UTC)
  [switch]$IncludeAllEvents                               # also write every event as a short one-line record
)
$ErrorActionPreference = 'Stop'
$tk = Split-Path -Parent $PSScriptRoot
. (Join-Path $tk 'lib\Common.ps1')

$ef = (Get-Item -LiteralPath $EvidenceFolder -Force).FullName.TrimEnd('\')
if (-not $OutFolder) { $OutFolder = $ef + '.text' }
$OutFolder = [IO.Path]::GetFullPath($OutFolder)
if (Test-REFAKPathInside $OutFolder $ef) { throw 'Output must be outside the evidence folder.' }
$FinalOut = $OutFolder; $OutFolder = $FinalOut + '.partial'
foreach ($p in $FinalOut,$OutFolder) { if (Test-Path -LiteralPath $p) { throw "Output folder already exists: $p (choose a new one or remove the leftover; nothing is overwritten)." } }
try { $null = & (Join-Path $tk '03_Integrity\Verify.ps1') -EvidenceFolder $ef } catch { throw "Evidence folder failed integrity verification ($($_.Exception.Message)). Not converting." }
$srcManifestHash = (Get-FileHash -LiteralPath (Join-Path $ef 'SHA256.csv') -Algorithm SHA256).Hash
$meta = Get-Content -LiteralPath (Join-Path $ef 'metadata.json') -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Path $OutFolder | Out-Null

# ---- Which files to read, and what channel each came from ----
$inputs = @(); $notCollected = @()
$cj = Join-Path $ef 'collection.csv'; $aj = Join-Path $ef 'artifacts.csv'
if (Test-Path -LiteralPath $cj) {
  foreach ($r in @(Import-Csv -LiteralPath $cj)) {
    if ($r.Status -eq 'Exported') { $inputs += [pscustomobject]@{File=$r.File;Channel=$r.Channel} }
    else { $notCollected += [pscustomobject]@{Channel=$r.Channel;Reason=("exit {0}: {1}" -f $r.ExitCode,$r.Detail)} }
  }
}
if (Test-Path -LiteralPath $aj) {
  foreach ($r in @(Import-Csv -LiteralPath $aj | Where-Object { $_.SourcePath -like '*.evtx' -or $_.SourcePath -like 'Windows\System32\winevt\Logs*' })) {
    if ($r.Status -eq 'Acquired' -and $r.File -like '*.evtx') {
      $inputs += [pscustomobject]@{File=$r.File;Channel=([IO.Path]::GetFileNameWithoutExtension($r.SourcePath) -replace '%4','/')}
    } else {
      # Failed, missing or unlistable event logs are reported, never dropped.
      $chn = if ($r.SourcePath -like '*.evtx' -and $r.SourcePath -notlike '*`**') { [IO.Path]::GetFileNameWithoutExtension($r.SourcePath) -replace '%4','/' } else { "Event logs ($($r.SourcePath))" }
      $notCollected += [pscustomobject]@{Channel=$chn;Reason=("{0}: {1}" -f $r.Status,$r.Detail)}
    }
  }
}

# ---- Security-relevant event IDs by channel (curated; extend as needed) ----
$KeyCatalog = @{
 'Security' = @{1102='Security audit log cleared';4624='Logon succeeded';4625='Logon failed';4648='Logon with explicit credentials';4672='Special privileges assigned to new logon';4688='Process created';4697='Service installed';4698='Scheduled task created';4699='Scheduled task deleted';4702='Scheduled task updated';4719='Audit policy changed';4720='User account created';4722='User account enabled';4724='Password reset attempted';4726='User account deleted';4728='Member added to global group';4732='Member added to local group';4738='User account changed';4740='Account locked out';4756='Member added to universal group';4776='NTLM credential validation';5140='Network share accessed'}
 'System' = @{104='Event log cleared';7045='Service installed';7040='Service start type changed';6005='Event log service started (boot)';6006='Event log service stopped (shutdown)';6008='Unexpected shutdown';1074='Shutdown/restart initiated';41='Kernel-Power: rebooted without clean shutdown'}
 'Application' = @{1000='Application crash';1033='MSI product installed';1034='MSI product removed';11707='MSI install succeeded';11724='MSI uninstall succeeded'}
 'Windows PowerShell' = @{400='PowerShell engine started';800='PowerShell pipeline executed'}
 'Microsoft-Windows-PowerShell/Operational' = @{4103='PowerShell module logging';4104='PowerShell script block'}
 'Microsoft-Windows-Windows Defender/Operational' = @{1006='Malware detected (legacy)';1007='Action taken (legacy)';1015='Suspicious behavior detected';1116='Malware detected';1117='Action taken on malware';1118='Remediation failed';1119='Remediation critical failure';5001='Real-time protection disabled';5007='Defender configuration changed';5010='Spyware scanning disabled';5012='Virus scanning disabled';5013='Tamper protection blocked a change'}
 'Microsoft-Windows-Sysmon/Operational' = @{1='Process created';3='Network connection';8='CreateRemoteThread';10='Process accessed';11='File created';12='Registry object added/deleted';13='Registry value set';22='DNS query'}
 'Microsoft-Windows-TaskScheduler/Operational' = @{106='Scheduled task registered';140='Scheduled task updated';141='Scheduled task deleted';200='Scheduled task action started'}
 'Microsoft-Windows-WMI-Activity/Operational' = @{5860='WMI temporary event consumer';5861='WMI permanent event consumer (persistence)'}
 'Microsoft-Windows-CodeIntegrity/Operational' = @{3004='File hash invalid';3033='Image did not meet signing level';3077='Code integrity policy blocked image'}
 'Microsoft-Windows-AppLocker/EXE and DLL' = @{8003='AppLocker: would have blocked (audit)';8004='AppLocker: blocked'}
 'Microsoft-Windows-AppLocker/MSI and Script' = @{8006='AppLocker: would have blocked script/MSI (audit)';8007='AppLocker: blocked script/MSI'}
 'Microsoft-Windows-Windows Firewall With Advanced Security/Firewall' = @{2004='Firewall rule added';2005='Firewall rule modified';2006='Firewall rule deleted';2033='All firewall rules deleted';2097='Firewall rule added';2099='Firewall rule modified';2052='Firewall rule deleted'}
}
$logonTypes = @{'2'='Interactive';'3'='Network';'4'='Batch';'5'='Service';'7'='Unlock';'8'='NetworkCleartext';'9'='NewCredentials';'10'='RemoteInteractive (RDP)';'11'='CachedInteractive'}
$levelName = @{0='Info';1='Critical';2='Error';3='Warning';4='Info';5='Verbose'}

function Format-Value([string]$v) {
  if ($null -eq $v) { return '' }
  $v = ($v -replace "[`r`n`t]+",' ').Trim()
  if ($v.Length -gt $MaxFieldChars) { $v = $v.Substring(0,$MaxFieldChars) + " [TRUNCATED, $($v.Length) chars total]" }
  return $v
}
function Get-Fields($rec) {
  $x = [xml]$rec.ToXml(); $pairs = New-Object System.Collections.Generic.List[string]; $map = @{}
  $nodes = @()
  if ($x.Event.EventData) { $nodes += @($x.Event.EventData.ChildNodes) }
  if ($x.Event.UserData) { foreach ($c in @($x.Event.UserData.ChildNodes)) { $nodes += @($c.ChildNodes) } }
  $i = 0
  foreach ($n in $nodes) {
    if ($n.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
    # Use LocalName: PowerShell's XML adapter returns the Name ATTRIBUTE for $n.Name.
    $attr = $n.GetAttribute('Name')
    $name = if ($n.LocalName -eq 'Data' -and $attr) { $attr } elseif ($n.LocalName -eq 'Data') { 'Data' + ($i++) } else { $n.LocalName }
    $val = Format-Value $n.InnerText
    if ($val -ne '' -and $val -ne '-') { $pairs.Add("$name=$val"); $map[$name] = $val }
  }
  [pscustomobject]@{ Text=($pairs -join '; '); Map=$map }
}
function Write-Chunked([string]$base,[System.Collections.Generic.List[string]]$header,[System.Collections.Generic.List[string]]$lines) {
  $u8 = New-Object Text.UTF8Encoding $false; $limit = $ChunkKB * 1KB - 1KB   # leave room for the part header
  if ($lines.Count -eq 0) { $p = Join-Path $OutFolder "$base.txt"; [IO.File]::WriteAllLines($p,[string[]]($header + '(none)'),$u8); return @($p) }
  $groups = New-Object System.Collections.Generic.List[object]; $cur = New-Object System.Collections.Generic.List[string]; $size = 0
  foreach ($ln in $lines) {
    $b = $u8.GetByteCount($ln) + 2
    if ($cur.Count -and ($size + $b) -gt $limit) { $groups.Add($cur); $cur = New-Object System.Collections.Generic.List[string]; $size = 0 }
    $cur.Add($ln); $size += $b
  }
  $groups.Add($cur)
  $files = @(); $start = 1; $parts = $groups.Count
  for ($g = 0; $g -lt $parts; $g++) {
    $slice = $groups[$g]
    $name = if ($parts -eq 1) { "$base.txt" } else { '{0}_part{1:D3}_of_{2:D3}.txt' -f $base,($g+1),$parts }
    $h = New-Object System.Collections.Generic.List[string]; $h.AddRange($header); $h.Add("# Part $($g+1) of $parts, lines $start-$($start+$slice.Count-1) of $($lines.Count)"); $h.Add('')
    [IO.File]::WriteAllLines((Join-Path $OutFolder $name),[string[]]($h + $slice),$u8); $files += (Join-Path $OutFolder $name); $start += $slice.Count
  }
  return $files
}
# ---- Read every log once ----
$sinceUtc = if ($PSBoundParameters.ContainsKey('Since')) { $Since.ToUniversalTime() } else { $null }
$logStats = @(); $keyBuf = @{}; $allLines = New-Object System.Collections.Generic.List[string]
$keyTotals = @{}; $unreadable = @(); $selfCount = 0; $warn4104 = 0; $warn4104Path = 0
# Keeps at most ~2x MaxPerEventId records per event ID while reading (memory stays bounded on huge logs);
# totals are counted separately in $keyTotals.
function Add-KeyRec([string]$k,$rec) {
  if (-not $keyBuf.ContainsKey($k)) { $keyBuf[$k] = New-Object System.Collections.Generic.List[object] }
  $l = $keyBuf[$k]; $l.Add($rec)
  if ($l.Count -ge 2 * $MaxPerEventId) { $keep = @($l | Sort-Object Time -Descending | Select-Object -First $MaxPerEventId); $l.Clear(); $l.AddRange([object[]]$keep) }
}
$logons = @{}; $fails = @{}
foreach ($in in $inputs) {
  $path = Join-Path $ef $in.File
  $n = 0; $kept = 0; $first = $null; $last = $null; $ch = $in.Channel; $catalog = $KeyCatalog[$ch]
  try {
    $q = New-Object System.Diagnostics.Eventing.Reader.EventLogQuery($path,[System.Diagnostics.Eventing.Reader.PathType]::FilePath)
    $reader = New-Object System.Diagnostics.Eventing.Reader.EventLogReader($q)
    try {
      while ($null -ne ($e = $reader.ReadEvent())) {
        try {
          $n++
          $t = if ($e.TimeCreated) { $e.TimeCreated.ToUniversalTime() } else { $null }
          if ($t) { if (-not $first -or $t -lt $first) { $first = $t }; if (-not $last -or $t -gt $last) { $last = $t } }
          if ($sinceUtc -and $t -and $t -lt $sinceUtc) { continue }
          $kept++
          $isKey = $catalog -and $catalog.ContainsKey([int]$e.Id)
          $fields = $null
          if ($isKey) {
            $k = "$ch|$($e.Id)"; $keyTotals[$k] = 1 + [int]$keyTotals[$k]
            $fields = Get-Fields $e
            $self = ($ch -like '*PowerShell*') -and ($fields.Text -match 'REFAK[^;]*\\(Technician|Preflight|Collect|Common|Inventory|OfflineAcquire|RawImage|Verify|Report|ConvertTo-AIText|Run-Tests|Run-ElevatedTests|New-SyntheticEvidence)\.ps1')
            # Text match only, not proof of origin: any script can contain a REFAK path. Never used to suppress warnings.
            if ($self) { $selfCount++ }
            $lvl = $levelName[[int]$e.Level]
            if ($k -eq 'Microsoft-Windows-PowerShell/Operational|4104' -and $lvl -eq 'Warning') { $warn4104++; if ($self) { $warn4104Path++ } }
            Add-KeyRec $k ([pscustomobject]@{Time=$t;Channel=$ch;Id=[int]$e.Id;Desc=$(if($self){'[mentions REFAK script path, unverified] '}else{''}) + $catalog[[int]$e.Id];Provider=$e.ProviderName;Level=$lvl;RecordId=$e.RecordId;Fields=$fields.Text;Key=$k})
            if ($ch -eq 'Security' -and $e.Id -eq 4624) {
              $m = $fields.Map; $lt = [string]$m['LogonType']; $g = '{0}\{1}|{2}|{3}|{4}' -f $m['TargetDomainName'],$m['TargetUserName'],$lt,$m['IpAddress'],$m['WorkstationName']
              if (-not $logons.ContainsKey($g)) { $logons[$g] = [pscustomobject]@{Account=('{0}\{1}' -f $m['TargetDomainName'],$m['TargetUserName']);Type=$(if($logonTypes[$lt]){"$lt $($logonTypes[$lt])"}else{$lt});Source=$m['IpAddress'];Workstation=$m['WorkstationName'];Count=0;First=$t;Last=$t} }
              $o = $logons[$g]; $o.Count++; if ($t -lt $o.First) { $o.First = $t }; if ($t -gt $o.Last) { $o.Last = $t }
            }
            if ($ch -eq 'Security' -and $e.Id -eq 4625) {
              $m = $fields.Map; $g = '{0}\{1}|{2}|{3}|{4}' -f $m['TargetDomainName'],$m['TargetUserName'],$m['LogonType'],$m['IpAddress'],$m['SubStatus']
              if (-not $fails.ContainsKey($g)) { $fails[$g] = [pscustomobject]@{Account=('{0}\{1}' -f $m['TargetDomainName'],$m['TargetUserName']);Type=$m['LogonType'];Source=$m['IpAddress'];SubStatus=$m['SubStatus'];Count=0;First=$t;Last=$t} }
              $o = $fails[$g]; $o.Count++; if ($t -lt $o.First) { $o.First = $t }; if ($t -gt $o.Last) { $o.Last = $t }
            }
          }
          if ($IncludeAllEvents) {
            $ft = if ($fields) { $fields.Text } else { (Get-Fields $e).Text }
            if ($ft.Length -gt 300) { $ft = $ft.Substring(0,300) + ' [TRUNCATED]' }
            $allLines.Add(('{0} | {1} | {2} | {3} | {4} | {5}' -f $(if($t){$t.ToString('yyyy-MM-ddTHH:mm:ssZ')}else{'?'}),$ch,$e.Id,$levelName[[int]$e.Level],$e.ProviderName,$ft))
          }
        } finally { $e.Dispose() }
      }
    } finally { $reader.Dispose() }
    $logStats += [pscustomobject]@{Channel=$ch;File=$in.File;Events=$n;InRange=$kept;FirstUTC=$first;LastUTC=$last}
  } catch { $unreadable += [pscustomobject]@{Channel=$ch;File=$in.File;Error=$_.Exception.Message} }
}

# ---- key_events: newest MaxPerEventId per ID, then sorted oldest -> newest ----
$selected = @($keyBuf.Values | ForEach-Object { $_ | Sort-Object Time -Descending | Select-Object -First $MaxPerEventId }) | Sort-Object Time, Channel, RecordId
$keyLines = New-Object System.Collections.Generic.List[string]
foreach ($r in $selected) { $keyLines.Add(('{0} | {1} | {2} {3} | {4} | {5} | rec {6} | {7}' -f $(if($r.Time){$r.Time.ToString('yyyy-MM-ddTHH:mm:ssZ')}else{'?'}),$r.Channel,$r.Id,$r.Desc,$r.Level,$r.Provider,$r.RecordId,$r.Fields)) }
$hdr = New-Object System.Collections.Generic.List[string]
$hdr.Add("# REFAK key events extract | case $($meta.Case) | host $($meta.Host) | source manifest SHA256 $srcManifestHash")
$hdr.Add("# Format: UTC time | channel | event ID meaning | level | provider | record ID | event fields (name=value)")
$hdr.Add("# Up to $MaxPerEventId newest events per event ID; totals are in SUMMARY.md. Values over $MaxFieldChars chars are truncated. [mentions REFAK script path, unverified] = event text contains a REFAK script path; a text match, not proof that REFAK caused it.")
$keyFiles = Write-Chunked 'key_events' $hdr $keyLines
$allFiles = @()
if ($IncludeAllEvents) {
  $h2 = New-Object System.Collections.Generic.List[string]; $h2.Add("# REFAK all events (one line each, fields truncated to 300 chars) | case $($meta.Case) | source manifest SHA256 $srcManifestHash"); $h2.Add('# Format: UTC time | channel | event ID | level | provider | fields')
  $allFiles = Write-Chunked 'all_events' $h2 $allLines
}

# ---- SUMMARY.md ----
$S = New-Object System.Collections.Generic.List[string]
function F([object]$t) { if ($t) { ([datetime]$t).ToString('yyyy-MM-dd HH:mm:ss') + 'Z' } else { '-' } }
$S.Add("# Event log summary: case $($meta.Case)"); $S.Add('')
$S.Add("Generated by REFAK $($script:REFAKVersion) at $([datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss'))Z from evidence folder ``$(Split-Path -Leaf $ef)``.")
$S.Add("Evidence integrity verified before conversion. Source manifest SHA-256: ``$srcManifestHash``.")
$S.Add("Collection: kind $($meta.Kind), host $($meta.Host), state $($meta.State), elevated $($meta.Elevated), collected $($meta.StartUTC).")
if ($sinceUtc) { $S.Add("Filter: only events on or after $(F $sinceUtc)."); }
$S.Add(''); $S.Add('This is an extract for review. It is not the evidence. Conclusions must be checked against the original logs.'); $S.Add('')
$S.Add('## Logs read'); $S.Add(''); $S.Add('| Channel | Events | In range | Oldest event | Newest event |'); $S.Add('|---|---|---|---|---|')
foreach ($l in $logStats) { $S.Add("| $($l.Channel) | $($l.Events) | $($l.InRange) | $(F $l.FirstUTC) | $(F $l.LastUTC) |") }
$S.Add(''); $S.Add('The oldest event shows how far back each log reaches. Older activity may have been overwritten.')
if ($notCollected.Count -or $unreadable.Count) {
  $S.Add(''); $S.Add('## Logs NOT available (absence of events here proves nothing)'); $S.Add('')
  foreach ($x in $notCollected) { $S.Add("- $($x.Channel): not collected ($($x.Reason))") }
  foreach ($x in $unreadable) { $S.Add("- $($x.Channel) ($($x.File)): could not be read: $($x.Error)") }
}
$S.Add(''); $S.Add('## Security-relevant event counts'); $S.Add(''); $S.Add('| Channel | ID | Meaning | Total | In key_events |'); $S.Add('|---|---|---|---|---|')
foreach ($k in @($keyTotals.Keys | Sort-Object)) { $c,$i = $k -split '\|'; $S.Add("| $c | $i | $($KeyCatalog[$c][[int]$i]) | $($keyTotals[$k]) | $([Math]::Min($keyTotals[$k],$MaxPerEventId)) |") }
if (-not $keyTotals.Count) { $S.Add('| - | - | none found | 0 | 0 |') }
$review = @()
foreach ($rule in @(
  @{K=@('Security|1102','System|104');T='Event log cleared'},
  @{K=@('Security|4720','Security|4726','Security|4728','Security|4732','Security|4756');T='Account created/deleted or added to a group'},
  @{K=@('System|7045','Security|4697');T='New service installed'},
  @{K=@('Security|4698','Microsoft-Windows-TaskScheduler/Operational|106');T='Scheduled task created'},
  @{K=@('Microsoft-Windows-Windows Defender/Operational|1116','Microsoft-Windows-Windows Defender/Operational|1117','Microsoft-Windows-Windows Defender/Operational|1006','Microsoft-Windows-Windows Defender/Operational|1015');T='Defender detection'},
  @{K=@('Microsoft-Windows-Windows Defender/Operational|5001','Microsoft-Windows-Windows Defender/Operational|5010','Microsoft-Windows-Windows Defender/Operational|5012');T='Defender protection disabled'},
  @{K=@('Microsoft-Windows-WMI-Activity/Operational|5861');T='WMI permanent event consumer'},
  @{K=@('Security|4719');T='Audit policy changed'},
  @{K=@('Security|4625','Security|4740');T='Failed logons / lockouts'}
)) { $tot = 0; foreach ($k in $rule.K) { $tot += [int]$keyTotals[$k] }; if ($tot) { $review += "- $($rule.T): $tot event(s)" } }
if ($warn4104) { $review += "- PowerShell script blocks flagged by Windows as suspicious (4104 Warning): $warn4104 (of which $warn4104Path mention a REFAK script path; that text match does not prove origin)" }
$rdp = @($logons.Values | Where-Object { $_.Type -like '10 *' }).Count
if ($rdp) { $review += "- Remote Desktop logons (type 10): $rdp distinct account/source combination(s)" }
if ($selfCount) { $review += "- Note: $selfCount PowerShell event(s) mention a REFAK script path, tagged [mentions REFAK script path, unverified] in key_events. Many are likely REFAK's own collection, but a hostile script can contain the same text: review them like any other event." }
$S.Add(''); $S.Add('## Items to review (counts only, not conclusions)'); $S.Add('')
if ($review.Count) { $review | ForEach-Object { $S.Add($_) } } else { $S.Add('- None of the listed patterns found in the collected logs.') }
if ($logons.Count) {
  $S.Add(''); $S.Add('## Successful logons (4624) grouped'); $S.Add(''); $S.Add('| Account | Logon type | Source IP | Workstation | Count | First | Last |'); $S.Add('|---|---|---|---|---|---|---|')
  foreach ($o in @($logons.Values | Sort-Object Count -Descending | Select-Object -First 100)) { $S.Add("| $($o.Account) | $($o.Type) | $($o.Source) | $($o.Workstation) | $($o.Count) | $(F $o.First) | $(F $o.Last) |") }
  if ($logons.Count -gt 100) { $S.Add("($($logons.Count - 100) more groups not shown)") }
}
if ($fails.Count) {
  $S.Add(''); $S.Add('## Failed logons (4625) grouped'); $S.Add(''); $S.Add('| Account | Logon type | Source IP | SubStatus | Count | First | Last |'); $S.Add('|---|---|---|---|---|---|---|')
  foreach ($o in @($fails.Values | Sort-Object Count -Descending | Select-Object -First 100)) { $S.Add("| $($o.Account) | $($o.Type) | $($o.Source) | $($o.SubStatus) | $($o.Count) | $(F $o.First) | $(F $o.Last) |") }
}
$S.Add(''); $S.Add('## Files in this extract'); $S.Add('')
$S.Add('- `SUMMARY.md` (this file), `PROMPT.txt` (suggested instructions for the AI tool)')
foreach ($f in @($keyFiles + $allFiles)) { $S.Add("- ``$(Split-Path -Leaf $f)``") }
$S.Add('- `SHA256.csv` (hashes of this extract)')
[IO.File]::WriteAllLines((Join-Path $OutFolder 'SUMMARY.md'),[string[]]$S,(New-Object Text.UTF8Encoding $false))

$prompt = @"
You are assisting an incident responder. The attached files are a text extract of Windows event logs collected by
REFAK from one computer (host $($meta.Host), case $($meta.Case)) that was isolated from the network because of a suspected compromise.
Start with SUMMARY.md, then key_events*.txt$(if($IncludeAllEvents){' and all_events*.txt'}).

Please:
1. Say whether the logs show signs of compromise. Answer one of: Likely compromised / Suspicious, needs investigation /
   No indicators found in these logs. Give your confidence and the reasons.
2. List each suspicious item with the exact line(s) it comes from (time, channel, event ID, record ID).
3. Build a short timeline of the relevant activity in UTC.
4. Say what these logs CANNOT show: logs that were not collected, logs that only reach back a short time, logs that may have been cleared,
   and activity Windows does not log by default.
5. Recommend next steps for a technician who is not a forensic specialist, and say when to escalate.

Do not invent events. If something is not in the files, say so. Treat absence of evidence as inconclusive. Lines tagged [mentions REFAK script path, unverified] only contain the path of a REFAK script: often the collection tool itself, but this is a text match, not proof. Do not treat them as safe; judge them on their content.
"@
[IO.File]::WriteAllText((Join-Path $OutFolder 'PROMPT.txt'),$prompt,(New-Object Text.UTF8Encoding $false))

$rows = @(Get-ChildItem -LiteralPath $OutFolder -File | ForEach-Object { [pscustomobject]@{File=$_.Name;Bytes=$_.Length;SHA256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash} })
$rows | Export-Csv -LiteralPath (Join-Path $OutFolder 'SHA256.csv') -NoTypeInformation -Encoding UTF8
Rename-Item -LiteralPath $OutFolder -NewName (Split-Path -Leaf $FinalOut)
[pscustomobject]@{ OutFolder=$FinalOut; LogsRead=$logStats.Count; Unreadable=$unreadable.Count; KeyEventsWritten=$keyLines.Count; KeyEventTypes=$keyTotals.Count; Files=@($rows.File) }
