param(
  [switch]$Apply  # Run with -Apply to make changes; without it this is a dry-run
)

$ErrorActionPreference = 'Stop'

function Write-Info([string]$Message) { Write-Host $Message -ForegroundColor Cyan }
function Write-Warn([string]$Message) { Write-Host $Message -ForegroundColor Yellow }

# -- 0) Repo root is the current working directory --
$RepoRoot = (Resolve-Path ".").Path
Write-Info ("Repo root: {0}" -f $RepoRoot)

# -- 1) Ensure standard folders exist --
$StandardDirs = @(
  "src",
  "data\raw\inbox",
  "data\raw\Processed",
  "data\processed\registry",
  "outputs\playlists",
  "outputs\epg",
  "outputs\reports",
  "logs"
)
foreach ($rel in $StandardDirs) {
  $full = Join-Path $RepoRoot $rel
  if (-not (Test-Path $full)) {
    Write-Info ("Create {0}" -f $rel)
    if ($Apply) { New-Item -ItemType Directory -Force -Path $full | Out-Null }
  }
}

# -- 2) Pick newest file helper --
function Get-NewestFile([System.IO.FileInfo[]]$Files) {
  if (-not $Files -or $Files.Count -eq 0) { return $null }
  return ($Files | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
}

# -- 3) Consolidate a python script name so only ONE exists at src\<Name> --
function Set-PythonScriptLocation {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory=$true)][string]$Name  # e.g., harvest_channel_ids.py
  )
  $all = Get-ChildItem -Recurse -File -Filter $Name -ErrorAction SilentlyContinue
  if (-not $all -or $all.Count -eq 0) {
    Write-Warn ("No {0} found anywhere" -f $Name)
    return
  }
  $newest = Get-NewestFile $all
  $dest   = Join-Path $RepoRoot ("src\{0}" -f $Name)

  if ($newest.FullName -ne $dest) {
    Write-Info ("Place newest {0} => src (`"{1}`" -> `"{2}`")" -f $Name, $newest.FullName, $dest)
    if ($Apply) {
      New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
      Copy-Item -LiteralPath $newest.FullName -Destination $dest -Force
    }
  } else {
    Write-Info ("{0} already at src (newest)" -f $Name)
  }

  foreach ($f in $all) {
    if ($f.FullName -ne $dest) {
      Write-Info ("Remove duplicate {0}: {1}" -f $Name, $f.FullName)
      if ($Apply) { Remove-Item -LiteralPath $f.FullName -Force }
    }
  }
}

Set-PythonScriptLocation -Name "harvest_channel_ids.py"
Set-PythonScriptLocation -Name "epg_compare.py"
Set-PythonScriptLocation -Name "build_playlist.py"
Set-PythonScriptLocation -Name "ChannelStudio.pyw"

# -- 4) Consolidate multiple “inbox-like” folders into data\raw\inbox --
$TargetInbox = Join-Path $RepoRoot "data\raw\inbox"
$InboxPatterns = @("inbox","inputs","input","ChannelStudio")

$Candidates = @()
Get-ChildItem -Recurse -Directory -ErrorAction SilentlyContinue | ForEach-Object {
  $n = $_.Name.ToLower()
  foreach ($pat in $InboxPatterns) {
    if ($n -like ("*{0}*" -f $pat)) {
      if ($_.FullName -ne $TargetInbox) { $Candidates += $_ }
      break
    }
  }
}

if ($Candidates.Count -gt 0) {
  Write-Info "Consolidating inbox-like folders into data\raw\inbox ..."
  foreach ($dir in $Candidates) {
    $files = Get-ChildItem -Path $dir.FullName -File -Recurse -ErrorAction SilentlyContinue
    foreach ($file in $files) {
      $dest = Join-Path $TargetInbox $file.Name
      Write-Info ("  Move {0} -> {1}" -f $file.FullName, $dest)
      if ($Apply) { Move-Item -LiteralPath $file.FullName -Destination $dest -Force }
    }
    # Remove dir if empty after move
    $remaining = Get-ChildItem -Path $dir.FullName -Recurse -Force -ErrorAction SilentlyContinue
    if (-not $remaining -or $remaining.Count -eq 0) {
      Write-Info ("  Remove empty dir {0}" -f $dir.FullName)
      if ($Apply) { Remove-Item -LiteralPath $dir.FullName -Force }
    }
  }
} else {
  Write-Info "No extra inbox/inputs folders detected."
}

# -- 5) Create launcher scripts (PowerShell) if missing --
function New-FileIfMissing {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][string]$Content
  )
  if (-not (Test-Path $Path)) {
    Write-Info ("Create {0}" -f (Split-Path -Leaf $Path))
    if ($Apply) { $Content | Set-Content -Encoding UTF8 -Path $Path }
  } else {
    Write-Info ("{0} exists (skip)" -f (Split-Path -Leaf $Path))
  }
}

$harvestPs1 = @'
param(
  [string]$Inbox = ".\data\raw\inbox",
  [string[]]$Also = @(".\data\raw\ChannelStudio"),
  [switch]$MoveProcessed,
  [string]$OutCsv = ""
)
$opts = @("--inbox", $Inbox)
foreach ($a in $Also) { $opts += @("--also", $a) }
if ($MoveProcessed) { $opts += "--move-processed" }
if ($OutCsv) { $opts += @("--out-csv", $OutCsv) }
python .\src\harvest_channel_ids.py @opts
'@

$comparePs1 = @'
param(
  [string]$M3U,
  [string[]]$EpgUrls = @(),
  [switch]$FilteredXmltv
)
$opts = @("--m3u", $M3U)
foreach ($u in $EpgUrls) { $opts += @("--epg", $u) }
if ($FilteredXmltv) { $opts += "--filtered-xmltv" }
python .\src\epg_compare.py @opts
'@

$playlistPs1 = @'
param(
  [string]$InCsv,
  [string]$OutM3U = ".\outputs\playlists\my.custom.m3u"
)
python .\src\build_playlist.py --in $InCsv --out $OutM3U
'@

$studioPs1 = @'
python .\src\ChannelStudio.pyw
'@

New-FileIfMissing -Path (Join-Path $RepoRoot "harvest.ps1")  -Content $harvestPs1
New-FileIfMissing -Path (Join-Path $RepoRoot "compare.ps1")  -Content $comparePs1
New-FileIfMissing -Path (Join-Path $RepoRoot "playlist.ps1") -Content $playlistPs1
New-FileIfMissing -Path (Join-Path $RepoRoot "studio.ps1")   -Content $studioPs1

# -- 6) Placeholders for missing CLIs so launchers work without errors --
function New-PlaceholderFile {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory=$true)][string]$RelativePath,
    [Parameter(Mandatory=$true)][string]$Content
  )
  $abs = Join-Path $RepoRoot $RelativePath
  if (-not (Test-Path $abs)) {
    Write-Info ("Create placeholder {0}" -f $RelativePath)
    if ($Apply) { $Content | Set-Content -Encoding UTF8 -Path $abs }
  } else {
    Write-Info ("Found {0}" -f $RelativePath)
  }
}

$epgPlaceholder = @'
#!/usr/bin/env python3
import argparse, sys, gzip, io, csv, time
from pathlib import Path

def main():
    ap = argparse.ArgumentParser(description="EPG compare (placeholder).")
    ap.add_argument("--m3u", required=True)
    ap.add_argument("--epg", action="append", default=[])
    ap.add_argument("--filtered-xmltv", action="store_true")
    args = ap.parse_args()
    out = Path("outputs/reports/epg_match_report_{0}.csv".format(time.strftime("%m-%d-%Y_%H-%M-%S")))
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f); w.writerow(["status","note"])
        w.writerow(["OK","placeholder ran; TODO implement full compare"])
    print(f"[✓] Wrote placeholder report: {out}")

if __name__ == "__main__":
    main()
'@

$playlistPlaceholder = @'
#!/usr/bin/env python3
import argparse, csv, time
from pathlib import Path

def main():
    ap = argparse.ArgumentParser(description="Build playlist (placeholder).")
    ap.add_argument("--in", dest="in_csv", required=True)
    ap.add_argument("--out", dest="out_m3u", default="outputs/playlists/my.custom.m3u")
    args = ap.parse_args()
    Path(args.out_m3u).parent.mkdir(parents=True, exist_ok=True)
    with open(args.out_m3u, "w", encoding="utf-8") as f:
        f.write("#EXTM3U\n")
    print(f"[✓] Created placeholder M3U: {args.out_m3u}")

if __name__ == "__main__":
    main()
'@

New-PlaceholderFile -RelativePath "src\epg_compare.py"     -Content $epgPlaceholder
New-PlaceholderFile -RelativePath "src\build_playlist.py"  -Content $playlistPlaceholder

# -- 7) Minimal .gitignore / requirements.txt if missing --
$GitIgnoreContent = @'
__pycache__/
*.pyc
.venv/
logs/
outputs/
data/raw/Processed/
'@

$RequirementsContent = @'
pandas==2.3.0
requests==2.32.3
lxml==6.0.0
rapidfuzz==3.13.0
jsonlines==4.0.0
openpyxl==3.1.5
tzdata
'@

New-FileIfMissing -Path (Join-Path $RepoRoot ".gitignore")       -Content $GitIgnoreContent
New-FileIfMissing -Path (Join-Path $RepoRoot "requirements.txt") -Content $RequirementsContent

Write-Info "Repair script complete. Re-run with -Apply to execute changes."
