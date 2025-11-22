<#  apply_batch9.ps1
    Batch 9: Prefer display_name in playlists + timestamped filenames (config + GUI).
#>
$ErrorActionPreference='Stop'
$ROOT = Convert-Path .

function Ensure-Dir([string]$p){ $d = Join-Path $ROOT $p; if(!(Test-Path $d)){ New-Item -ItemType Directory -Path $d | Out-Null }; $d }
function W([string]$rel,[string]$txt){ $f=Join-Path $ROOT $rel; $dir=Split-Path $f -Parent; if($dir -and !(Test-Path $dir)){ New-Item -ItemType Directory -Path $dir | Out-Null }; Set-Content -Path $f -Value $txt -Encoding UTF8 }
function Patch-InFile([string]$path,[scriptblock]$mut){
  if(!(Test-Path $path)){ Write-Host "[!] Missing $path" -fg Yellow; return }
  $raw = Get-Content $path -Raw
  $new = & $mut $raw
  if($new -ne $raw){ Set-Content $path $new -Encoding UTF8; Write-Host "[✓] Patched $path" } else { Write-Host "[i] $path already up-to-date" }
}

# --- 1) Config defaults: add playlist section --------------------------------
$cfgmod = Join-Path $ROOT "src\utils\config_manager.py"
Patch-InFile $cfgmod {
param($raw)
if($raw -notmatch "'playlist'"):
  $raw = $raw -replace "DEFAULT\s*=\s*{","DEFAULT = {`n  'playlist': {'use_display_name': True, 'timestamp_output': True, 'pattern': 'curated_%Y%m%d_%H%M.m3u'},"
}
return $raw
}

# --- 2) Settings dialog: add playlist toggles --------------------------------
$sett = Join-Path $ROOT "src\settings_dialog.py"
Patch-InFile $sett {
param($raw)
# add widgets
if($raw -notmatch "Use Display Name"):
  $raw = $raw -replace "self.epg = QtWidgets.QLineEdit\(.+?\)","self.epg = QtWidgets.QLineEdit(','.join(cfg.get('epg_presets',[])))"
  $raw = $raw -replace "form\.addRow\('EPG Presets.+?\)\)","form.addRow('EPG Presets (comma‑sep URLs/paths)', self.epg)"
  # inject new controls just after EPG row
  $raw = $raw -replace "form\.addRow\('EPG Presets \(comma‑sep URLs/paths\)'.+?\)\s*",
"form.addRow('EPG Presets (comma‑sep URLs/paths)', self.epg)
self.useDisp = QtWidgets.QCheckBox('Use Display Name (if available)')
self.useDisp.setChecked(bool(cfg.get('playlist',{}).get('use_display_name', True)))
self.tsOut = QtWidgets.QCheckBox('Timestamp playlist filename')
self.tsOut.setChecked(bool(cfg.get('playlist',{}).get('timestamp_output', True)))
self.pattern = QtWidgets.QLineEdit(str(cfg.get('playlist',{}).get('pattern','curated_%Y%m%d_%H%M.m3u')))
form.addRow('', self.useDisp)
form.addRow('', self.tsOut)
form.addRow('Filename Pattern', self.pattern)
"
  # persist new fields
  $raw = $raw -replace "return \{\s*'countries':.+?}\s*$",
"return {
  'countries': sel_c or ['US','CA'],
  'languages': sel_l or ['en'],
  'exclude_groups': excl,
  'epg_presets': epg,
  'name_style': self.nameStyle.currentText() if hasattr(self,'nameStyle') else 'network_first',
  'dedupe': cfg.get('dedupe', {'enable': True, 'key_order': ['tvg_id','epg_channel_id','channel_name'],
                               'prefer_groups': ['Broadcast','News','Entertainment']}),
  'playlist': {
    'use_display_name': self.useDisp.isChecked() if hasattr(self,'useDisp') else True,
    'timestamp_output': self.tsOut.isChecked() if hasattr(self,'tsOut') else True,
    'pattern': self.pattern.text().strip() if hasattr(self,'pattern') else 'curated_%Y%m%d_%H%M.m3u'
  }
}"
}
return $raw
}

# --- 3) build_playlist: honor display_name + timestamp output ----------------
$builder = Join-Path $ROOT "src\build_playlist.py"
Patch-InFile $builder {
param($raw)
# import cfg
if($raw -notmatch "load_cfg"):
  $raw = "from utils.config_manager import load_cfg`n"+$raw
}
# choose name
if($raw -notmatch "def pick_name"):
  $raw = $raw -replace "import sys","import sys`nfrom datetime import datetime`nfrom pathlib import Path"
  $raw = $raw -replace "def main\(\):","""
def pick_name(row, cfg):
    use_disp = bool(cfg.get('playlist',{}).get('use_display_name', True))
    dn = (str(row.get('display_name') or '').strip())
    nm = (str(row.get('channel_name') or '').strip())
    return dn if (use_disp and dn) else nm or dn

def stamp_output(out_path:str, cfg)->str:
    p = Path(out_path)
    ts_on = bool(cfg.get('playlist',{}).get('timestamp_output', True))
    pattern = str(cfg.get('playlist',{}).get('pattern','curated_%Y%m%d_%H%M.m3u'))
    if not ts_on:
        return str(p)
    ts = datetime.now().strftime('%Y%m%d_%H%M')
    if p.is_dir():
        return str(p / pattern.Replace('%','%').Replace('%Y','%Y'))  # noop guard
    # if user gave a filename, inject _YYYYMMDD_HHMM before extension
    stem = p.stem; ext = p.suffix or '.m3u'
    return str(p.with_name(f"{stem}_{ts}{ext}"))

def main():
"""
}
# swap EXTINF name usage
if($raw -match "EXTINF" -and $raw -notmatch "pick_name"):
  $raw = $raw -replace "name\s*=\s*row\.get\('channel_name'.+?\)","name = pick_name(row, cfg)"
}
# stamp output path at write
if($raw -notmatch "stamp_output"):
  $raw = $raw -replace "out_path\s*=\s*args\.out\s*","cfg = load_cfg(); out_path = stamp_output(args.out, cfg)"
}
return $raw
}

# --- 4) GUI build step: respect timestamp default, no UI breakage ------------
$gui = Join-Path $ROOT "src\ChannelStudio.pyw"
Patch-InFile $gui {
param($raw)
# ensure we import yaml cfg loader where needed (we already load in file; only tweak args passed)
if($raw -match "def do_build\(\):"){
  $raw = $raw -replace "def do_build\(\):","def do_build(self):"
}
# keep user's chosen path but let builder decide filename stamping
$raw = $raw -replace "self\.run\(\[self\.python, str\(REPO_ROOT / \"src\" / \"build_playlist\.py\"\),\s*\"--in\", str\(curated\), \"--out\", str\(out\)\]\)",
"self.run([self.python, str(REPO_ROOT / 'src' / 'build_playlist.py'),
          '--in', str(curated), '--out', str(out)])"
return $raw
}

Write-Host "`n[✓] Batch 9 applied:"
Write-Host "  • Config + Settings for display_name and timestamped filenames."
Write-Host "  • Builder now uses display_name (when enabled) and stamps filenames."
Write-Host "GUI → Settings to adjust; Build step will honor choices."
