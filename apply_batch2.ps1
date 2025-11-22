# apply_batch2.ps1 (ASCII-only, correct here-strings)
# Adds: src\gui\ui_strings.json, Launch-ChannelStudio.bat, and helper wrapper scripts

$ErrorActionPreference = "Stop"

function Write-Text {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$Content
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Set-Content -Path $Path -Value $Content -Encoding UTF8
    Write-Host "Wrote: $Path"
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host "Repo root: $root"

# Ensure folders used in this batch exist
$need = @(
  "$root\src\gui"
)
foreach ($p in $need) {
  if (-not (Test-Path $p)) {
    New-Item -ItemType Directory -Path $p -Force | Out-Null
    Write-Host "Created: $p"
  }
}

# --- src\gui\ui_strings.json ---
$uiJson = @"
{
  "app_title": "IPTV ChannelStudio",
  "buttons": {
    "harvest": "1) Harvest to Registry",
    "filter": "2) Filter & Dedupe",
    "build": "3) Build Playlist",
    "compare": "4) EPG Compare",
    "pipeline": "Run Full Pipeline"
  },
  "labels": {
    "playlist_out": "Playlist Out",
    "preview_title": "Curated Preview (first rows)",
    "log_title": "Log"
  },
  "menu": {
    "group_manager": "Group Manager",
    "name_normalizer": "Name Normalizer"
  }
}
"@
Write-Text "$root\src\gui\ui_strings.json" $uiJson

# --- Launch-ChannelStudio.bat ---
$bat = @"
@echo off
setlocal
cd /d "%~dp0"
if not exist ".venv\Scripts\pythonw.exe" (
  echo [!] Please create and activate the venv, then install requirements.
  echo     Example:
  echo     python -m venv .venv
  echo     .\.venv\Scripts\Activate.ps1
  echo     pip install -r requirements.txt
  pause
  exit /b 1
)
".venv\Scripts\pythonw.exe" ".\src\ChannelStudio.pyw"
endlocal
"@
Write-Text "$root\Launch-ChannelStudio.bat" $bat

# --- harvest.ps1 (wrapper) ---
$harvestPs1 = @"
param(
  [string]$Inbox = ".\data\raw\inbox",
  [string[]]$Also = @(),
  [switch]$MoveProcessed,
  [string]$OutCsv = ""
)
$ErrorActionPreference = "Stop"
$py = Join-Path (Get-Location) "src\harvest_channel_ids.py"
$opts = @("--inbox", $Inbox)
foreach ($a in $Also) { $opts += @("--also", $a) }
if ($MoveProcessed) { $opts += "--move-processed" }
if ($OutCsv) { $opts += @("--out", $OutCsv) }
python $py @opts
"@
Write-Text "$root\harvest.ps1" $harvestPs1

# --- compare.ps1 (wrapper) ---
$comparePs1 = @"
param(
  [string]$M3U,
  [string[]]$EpgUrls = @(),
  [switch]$FilteredXmltv,
  [int]$Fuzzy = -1
)
$ErrorActionPreference = "Stop"
$py = Join-Path (Get-Location) "src\epg_compare.py"
$opts = @("--m3u", $M3U)
foreach ($u in $EpgUrls) { $opts += @("--epg", $u) }
if ($FilteredXmltv) { $opts += "--filtered-xmltv" }
if ($Fuzzy -ge 0) { $opts += @("--fuzzy", $Fuzzy) }
python $py @opts
"@
Write-Text "$root\compare.ps1" $comparePs1

# --- playlist.ps1 (wrapper) ---
$playlistPs1 = @"
param(
  [string]$InCsv,
  [string]$OutM3U = ".\outputs\playlists\curated.m3u"
)
$ErrorActionPreference = "Stop"
$py = Join-Path (Get-Location) "src\build_playlist.py"
python $py --in $InCsv --out $OutM3U
"@
Write-Text "$root\playlist.ps1" $playlistPs1

# --- studio.ps1 (launch via pythonw if available) ---
$studioPs1 = @"
$ErrorActionPreference = "Stop"
$pyw = Join-Path (Get-Location) "src\ChannelStudio.pyw"
$pythonw = ".\.venv\Scripts\pythonw.exe"
if (Test-Path $pythonw) {
  & $pythonw $pyw
} else {
  Write-Host "[i] pythonw not found, using console python"
  python $pyw
}
"@
Write-Text "$root\studio.ps1" $studioPs1

Write-Host "apply_batch2.ps1 completed successfully."
