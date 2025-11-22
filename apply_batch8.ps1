<#  apply_batch8.ps1
    Batch 8: Auto‑prune duplicates + Name‑style policy (GUI + persistence).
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

# --- Extend config defaults -------------------------------------------------
$cfgmod = Join-Path $ROOT "src\utils\config_manager.py"
Patch-InFile $cfgmod {
param($raw)
$raw = $raw -replace "DEFAULT\s*=\s*{([^\}]+)}","DEFAULT = {\$1,
  'dedupe': {'enable': True, 'key_order': ['tvg_id','epg_channel_id','channel_name'],
             'prefer_groups': ['Broadcast','News','Entertainment']},
  'name_style': 'network_first'
}"
return $raw
}

# --- Dedupe utility --------------------------------------------------------
W "src/utils/dedupe.py" @"
from __future__ import annotations
import pandas as pd

def _score(row, prefer_groups:set[str])->int:
    s = 0
    if (row.get('tvg_id') or '').strip(): s += 3
    if (row.get('epg_channel_id') or '').strip(): s += 3
    if (row.get('logo') or '').strip(): s += 1
    if (row.get('url') or '').strip(): s += 1
    g = (row.get('group_title') or '')
    if g in prefer_groups: s += 2
    # shorter name is often cleaner
    nm = (row.get('channel_name') or '')
    s += max(0, 20 - len(nm))
    return s

def dedupe(df: pd.DataFrame, key_order:list[str], prefer_groups:list[str]) -> pd.DataFrame:
    if df.empty: return df
    df = df.copy()
    # Build a normalized dedupe key using the first non-empty among key_order
    def pick_key(r):
        for k in key_order:
            v = (r.get(k) if isinstance(r, dict) else r.get(k, None)) if hasattr(r, 'get') else r[k] if k in r else ''
            v = (str(v) if v is not None else '').strip().lower()
            if v: return f"{k}:{v}"
        # fallback: name+country+language
        return f"name:{(str(r.get('channel_name','')).strip().lower())}|{str(r.get('country','')).upper()}|{str(r.get('language','')).lower()}"
    df['__dedupe_key'] = df.apply(pick_key, axis=1)
    pref = set(prefer_groups or [])
    # rank within groups
    df['__score'] = df.apply(lambda r: _score(r, pref), axis=1)
    # keep best per key
    best = (df.sort_values(['__dedupe_key','__score'], ascending=[True,False])
              .drop_duplicates(subset='__dedupe_key', keep='first')
              .drop(columns=['__dedupe_key','__score']))
    return best.reset_index(drop=True)
"@

# --- Name style utility ----------------------------------------------------
W "src/utils/name_style.py" @"
from __future__ import annotations

def format_display_name(row:dict, policy:str)->str:
    policy = (policy or 'network_first').lower()
    name     = (row.get('channel_name') or '').strip()
    network  = (row.get('network') or '').strip()
    callsign = (row.get('callsign') or '').strip()
    city     = (row.get('city') or '').strip()
    country  = (row.get('country') or '').upper()
    chnum    = (row.get('channel_number') or '').strip()

    # choose base a) network b) callsign c) name
    if policy == 'callsign_first':
        base = callsign or network or name
    else:
        base = network or callsign or name

    # suffixes to disambiguate
    suff = []
    if country and country not in base: suff.append(country)
    if city and city not in base and len(city) <= 18: suff.append(city)
    if chnum: suff.append(chnum)

    if suff:
        return f\"{base} ({' · '.join(suff)})\"
    return base or name
"@

# --- Settings dialog: add Name Style + Dedupe toggle -----------------------
$sett = Join-Path $ROOT "src\settings_dialog.py"
Patch-InFile $sett {
param($raw)
# Add widgets if not present
if($raw -notmatch "Name Style"){
  $raw = $raw -replace "self.epg = QtWidgets.QLineEdit\(.+?\)\)\s*",
@"
self.epg = QtWidgets.QLineEdit(','.join(cfg.get('epg_presets',[])))
self.nameStyle = QtWidgets.QComboBox(); self.nameStyle.addItems(['network_first','callsign_first'])
self.nameStyle.setCurrentText(str(cfg.get('name_style','network_first')))
self.dedupeBox = QtWidgets.QCheckBox('Enable auto‑prune duplicates'); self.dedupeBox.setChecked(bool(cfg.get('dedupe',{}).get('enable', True)))
"@
  $raw = $raw -replace "form = QtWidgets.QFormLayout\(\)\s*form.addRow\('Countries'.+?\)\s*form.addRow\('EPG Presets \(comma‑sep URLs/paths\)'.+?\)",
@"
form = QtWidgets.QFormLayout()
form.addRow('Countries', self.countries)
form.addRow('Languages', self.languages)
form.addRow('Exclude Groups (comma‑sep)', self.exclude)
form.addRow('EPG Presets (comma‑sep URLs/paths)', self.epg)
form.addRow('Name Style', self.nameStyle)
form.addRow('', self.dedupeBox)
"@
  $raw = $raw -replace "return \{'countries':sel_c or \['US','CA'\],\s*'languages':sel_l or \['en'\],\s*'exclude_groups':excl,\s*'epg_presets':epg\}",
@"
return {
  'countries': sel_c or ['US','CA'],
  'languages': sel_l or ['en'],
  'exclude_groups': excl,
  'epg_presets': epg,
  'name_style': self.nameStyle.currentText(),
  'dedupe': {'enable': self.dedupeBox.isChecked(), 'key_order': ['tvg_id','epg_channel_id','channel_name'],
             'prefer_groups': ['Broadcast','News','Entertainment']}
}
"@
}
return $raw
}

# --- Patch filter_registry.py to apply name style + dedupe -----------------
$filter = Join-Path $ROOT "src\filter_registry.py"
Patch-InFile $filter {
param($raw)
if($raw -notmatch "name_style"):
  $raw = $raw -replace "from utils.config_manager import load_cfg",
    "from utils.config_manager import load_cfg`nfrom utils.name_style import format_display_name`nfrom utils.dedupe import dedupe"
  # Insert application near end (before write)
  $raw = $raw -replace "outp\.parent\.mkdir\(parents=True, exist_ok=True\)\s*df\.to_csv\(outp, index=False, encoding='utf-8'\)",
@"
# Name style
style = str(cfg.get('name_style','network_first'))
if 'channel_name' in df.columns:
    df['display_name'] = df.apply(lambda r: format_display_name(r, style), axis=1)

# Dedupe
dconf = cfg.get('dedupe', {'enable': True})
if dconf.get('enable', True):
    df = dedupe(df, dconf.get('key_order',['tvg_id','epg_channel_id','channel_name']), dconf.get('prefer_groups',['Broadcast','News','Entertainment']))

outp.parent.mkdir(parents=True, exist_ok=True)
df.to_csv(outp, index=False, encoding='utf-8')
"
}
return $raw
}

Write-Host "`n[✓] Batch 8 applied:"
Write-Host "  • Settings now has Name Style + Dedupe toggle (persisted)."
Write-Host "  • Filter applies name formatting -> display_name and prunes dupes."
Write-Host "Open GUI → Settings, pick your style, run Filter."
