$ErrorActionPreference = 'Stop'
$repo = (Get-Location).Path
Write-Host '[1/4] Harvest' -ForegroundColor Cyan
python .\src\harvest_channel_ids.py

Write-Host '[2/4] Filter' -ForegroundColor Cyan
python .\src\filter_registry.py

Write-Host '[3/4] Build' -ForegroundColor Cyan
python .\src\build_playlist.py

Write-Host '[4/4] Compare (defaults)' -ForegroundColor Cyan
# uses YAML defaults
powershell -ExecutionPolicy Bypass -File .\compare.ps1 -M3U (Get-ChildItem .\outputs\playlists\curated_*.m3u | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
