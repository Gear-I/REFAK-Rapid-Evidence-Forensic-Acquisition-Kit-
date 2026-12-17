# Builds REFAK release editions and the SHA-256 release manifest.
#   Build-Release.ps1 -Source ..\REFAK_1.3 -Baseline ..\baseline\REFAK_Technician_v1.2.zip -Out ..\release
#   Build-Release.ps1 -Out ..\release -ManifestOnly     (re-hash after adding docs/results)
param([string]$Source,[string]$Baseline,[Parameter(Mandatory)][string]$Out,[switch]$ManifestOnly)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Write-Manifest([string]$dir,[string]$name,[string[]]$exclude) {
  $base = (Resolve-Path $dir).Path
  $lines = Get-ChildItem -LiteralPath $base -Recurse -File | Where-Object { $exclude -notcontains $_.Name } | Sort-Object FullName | ForEach-Object {
    '{0}  {1}' -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant(), $_.FullName.Substring($base.Length + 1).Replace('\','/') }
  [IO.File]::WriteAllLines((Join-Path $base $name), [string[]]$lines, (New-Object Text.UTF8Encoding $false))
}
if (-not $ManifestOnly) {
  $Source = (Resolve-Path $Source).Path
  $Baseline = (Resolve-Path $Baseline).Path
  # -Out is deleted below: refuse inputs that live inside it (they would be destroyed before being read).
  # Resolve -Out with PowerShell's own resolver (relative to the current PowerShell location, not the process
  # folder) and use that same absolute path for the check and for the deletion.
  $Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out).TrimEnd('\')
  if ($Out -notmatch '^[A-Za-z]:\\.+' ) { throw "-Out must be a folder below a drive root, not '$Out' (it is deleted first)." }
  $outFull = $Out + '\'
  foreach ($p in $Source,$Baseline) { if (($p.TrimEnd('\') + '\').StartsWith($outFull,[StringComparison]::OrdinalIgnoreCase)) { throw "Input $p is inside -Out $Out, which is deleted first. Copy it outside -Out." } }
  if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
  New-Item -ItemType Directory -Force $Out, "$Out\baseline", "$Out\docs", "$Out\results" | Out-Null
  $Out = (Resolve-Path $Out).Path
  $stage = Join-Path $env:TEMP ('refak_build_' + [guid]::NewGuid().ToString('N'))
  foreach ($ed in 'Portable','Local') {
    $pkg = Join-Path $stage "$ed\REFAK_1.3"
    New-Item -ItemType Directory -Force $pkg | Out-Null
    Copy-Item (Join-Path $Source '*') $pkg -Recurse
    [IO.File]::WriteAllText((Join-Path $pkg 'EDITION.txt'), "$ed`r`n", (New-Object Text.UTF8Encoding $false))
    Write-Manifest $pkg 'PACKAGE_SHA256.txt' @('PACKAGE_SHA256.txt')
    [IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $stage $ed), (Join-Path $Out "REFAK_1.3_$ed.zip"), 'Optimal', $false)
  }
  Remove-Item $stage -Recurse -Force
  Copy-Item $Baseline "$Out\baseline\"
  Copy-Item (Join-Path $Source 'docs\*') "$Out\docs\"
}
Write-Manifest $Out 'RELEASE_SHA256.txt' @('RELEASE_SHA256.txt')
Get-Content (Join-Path $Out 'RELEASE_SHA256.txt')
