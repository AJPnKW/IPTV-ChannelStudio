# apply_batch1.ps1 (fixed)
# Purpose: create baseline folders/files for ChannelStudio (ASCII-only, valid here-strings)

$ErrorActionPreference = "Stop"

function Write-Text {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$Content
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Set-Content -Path $Path -Value $Content -Encoding UTF8
    Write-Host "Wrote: $Path"
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host "Repo root: $root"

# Ensure folder layout
$folders = @(
    "$root\configs",
    "$root\logs",
    "$root\outputs\playlists",
    "$root\outputs\reports",
    "$root\outputs\epg",
    "$root\data\raw\inbox",
    "$root\data\raw\Processed",
    "$root\data\processed\registry\curated",
    "$root\data\processed\translations",
    "$root\src\utils"
)
foreach ($f in $folders) {
    if (-not (Test-Path $f)) { New-Item -ItemType Directory -Path $f -Force | Out-Null; Write-Host "Created: $f" }
}

# channelstudio.yaml (defaults) — only create if missing
$yamlPath = "$root\channelstudio.yaml"
if (-not (Test-Path $yamlPath)) {
$yaml = @"
countries:
  - US
  - CA
  - GB
  - AU
  - NZ
languages:
  - en
exclude_groups:
  - Sports
  - Religious
  - Cultural/Ethnic
defaults:
  playlist_name: curated.m3u
  epg_urls:
    - https://epg.pw/xmltv/epg_US.xml.gz
  fuzzy_threshold: 12
"@
    Write-Text $yamlPath $yaml
} else {
    Write-Host "channelstudio.yaml exists (kept)"
}

# configs/groups.yaml
$groupsYamlPath = "$root\configs\groups.yaml"
$groupsYaml = @"
# canonical_group: [aliases...]
News: [News, 24/7 News, Headlines]
Movies: [Movies, Film, Cinema]
Kids: [Kids, Children, Cartoon]
General: [General, Entertainment, Variety]
Documentary: [Documentary, Docs]
Music: [Music, Music TV]
"@
Write-Text $groupsYamlPath $groupsYaml

# configs/names.csv
$namesCsvPath = "$root\configs\names.csv"
$namesCsv = @"
raw_name,normalized_name
"@
Write-Text $namesCsvPath $namesCsv

# logs/README.txt (placeholder)
$logsReadme = @"
This folder will contain runtime and debug logs produced by the app and CLIs.
"@
Write-Text "$root\logs\README.txt" $logsReadme

# src/utils/logger.py
$loggerPy = @"
from __future__ import annotations
from pathlib import Path
import logging, sys

def get_logger(name: str = "ChannelStudio", level: int = logging.INFO) -> logging.Logger:
    log_dir = Path(__file__).resolve().parents[2] / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    logger = logging.getLogger(name)
    if logger.handlers:
        return logger
    logger.setLevel(level)
    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")

    fh = logging.FileHandler(log_dir / "app.log", encoding="utf-8")
    fh.setFormatter(fmt)
    fh.setLevel(level)
    logger.addHandler(fh)

    ch = logging.StreamHandler(sys.stdout)
    ch.setFormatter(fmt)
    ch.setLevel(level)
    logger.addHandler(ch)
    return logger
"@
Write-Text "$root\src\utils\logger.py" $loggerPy

# src/utils/config_manager.py
$configPy = @"
from __future__ import annotations
from pathlib import Path
import yaml

ROOT = Path(__file__).resolve().parents[2]

def load_config() -> dict:
    cfg_path = ROOT / "channelstudio.yaml"
    if cfg_path.exists():
        return yaml.safe_load(cfg_path.read_text(encoding="utf-8")) or {}
    return {}

def save_config(cfg: dict) -> None:
    cfg_path = ROOT / "channelstudio.yaml"
    cfg_path.write_text(yaml.safe_dump(cfg, sort_keys=False, allow_unicode=True), encoding="utf-8")
"@
Write-Text "$root\src\utils\config_manager.py" $configPy

# src/utils/translation_manager.py
$transPy = @"
from __future__ import annotations
from pathlib import Path
import csv, yaml

ROOT = Path(__file__).resolve().parents[2]
TX_DIR = ROOT / "data" / "processed" / "translations"

def load_group_map() -> dict[str, list[str]]:
    p = ROOT / "configs" / "groups.yaml"
    if p.exists():
        return yaml.safe_load(p.read_text(encoding="utf-8")) or {}
    return {}

def load_name_map() -> dict[str, str]:
    p = ROOT / "configs" / "names.csv"
    out = {}
    if p.exists():
        with p.open("r", encoding="utf-8", newline="") as f:
            for row in csv.DictReader(f):
                raw = (row.get("raw_name") or "").strip()
                norm = (row.get("normalized_name") or "").strip()
                if raw:
                    out[raw] = norm or raw
    return out
"@
Write-Text "$root\src\utils\translation_manager.py" $transPy

Write-Host "apply_batch1.ps1 completed successfully."
