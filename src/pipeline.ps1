<#
pipeline.ps1 — One-button pipeline for IPTV-ChannelStudio

Steps:
1. Harvest all source M3Us → registry CSV
2. Filter registry (dedupe + scope by country/language/group)
3. Build curated playlist (M3U)
4. Run compare.ps1 with curated playlist & EPG sources

Defaults:
- Countries: US,CA,GB,AU,NZ
- Languages: ENGLISH
- Exclude Groups: Sports,Religious,Cultural/Ethnic
#>

param (
    [string]$HarvestOut = ".\data\processed\registry\channel_registry_$(Get-Date -f 'MM-dd-yyyy_HH-mm-ss').csv",
    [string]$CuratedCsv = "",
    [string]$CuratedM3U = ".\outputs\playlists\curated.m3u"
)

Write-Host "=== IPTV Pipeline starting ===" -ForegroundColor Cyan

# 1. Harvest (calls your existing harvest_channel_ids.py)
Write-Host "[1/4] Harvesting channel registry..." -ForegroundColor Yellow
python .\src\harvest_channel_ids.py --out $HarvestOut
if (!(Test-Path $HarvestOut)) { throw "Harvest failed: $HarvestOut not found" }

# 2. Filter registry (dedupe, scope)
Write-Host "[2/4] Filtering registry..." -ForegroundColor Yellow
python .\src\filter_registry.py `
    --in $HarvestOut `
    --countries US,CA,GB,AU,NZ `
    --languages ENGLISH `
    --exclude-groups "Sports,Religious,Cultural/Ethnic"

# pick the most recent curated file
$CuratedCsv = Get-ChildItem .\data\processed\registry\curated\curated_registry_*.csv |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1

if (-not $CuratedCsv) { throw "Curated registry not found" }

# 3. Build curated playlist
Write-Host "[3/4] Building curated playlist..." -ForegroundColor Yellow
.\playlist.ps1 -InCsv $CuratedCsv.FullName -OutM3U $CuratedM3U

# 4. Compare against EPG sources (multi-English regions)
Write-Host "[4/4] Running compare.ps1..." -ForegroundColor Yellow
.\compare.ps1 -M3U $CuratedM3U `
    -EpgUrls https://epg.pw/xmltv/epg_US.xml.gz `
    -EpgUrls https://epg.pw/xmltv/epg_CA.xml.gz `
    -EpgUrls https://epg.pw/xmltv/epg_GB.xml.gz `
    -EpgUrls https://epg.pw/xmltv/epg_AU.xml.gz `
    -EpgUrls https://epg.pw/xmltv/epg_NZ.xml.gz `
    -FilteredXmltv `
    -Fuzzy 12

Write-Host "=== Pipeline complete! ===" -ForegroundColor Green
Write-Host "Curated Playlist: $CuratedM3U"
