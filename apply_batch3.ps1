# apply_batch3.ps1 (ASCII-only)
$ErrorActionPreference = "Stop"

function Write-Text {
  param([Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$Content)
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  Set-Content -Path $Path -Value $Content -Encoding UTF8
  Write-Host "Wrote: $Path"
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host "Repo root: $root"

# Ensure expected folders exist
$dirs = @(
  "$root\data\raw\inbox",
  "$root\data\raw\Processed",
  "$root\data\processed\registry\curated",
  "$root\data\processed\epg",
  "$root\data\processed\translations",
  "$root\outputs\playlists",
  "$root\outputs\reports",
  "$root\outputs\epg",
  "$root\src"
)
foreach ($d in $dirs) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null; Write-Host "Created: $d" } }

# --- requirements.txt (append missing libs) ---
$reqLines = @"
PySide6>=6.9
pandas>=2.2
lxml>=5.2
PyYAML>=6.0
requests>=2.31
rapidfuzz>=3.5
jsonlines>=4.0
tzdata
"@
$reqPath = "$root\requirements.txt"
if (-not (Test-Path $reqPath)) {
  Write-Text $reqPath $reqLines
} else {
  # append only the ones not present
  $current = Get-Content $reqPath -ErrorAction SilentlyContinue
  $toAdd = @()
  foreach ($ln in $reqLines -split "`r?`n") {
    if ($ln.Trim().Length -gt 0 -and ($current -notcontains $ln)) { $toAdd += $ln }
  }
  if ($toAdd.Count -gt 0) {
    Add-Content -Path $reqPath -Value ($toAdd -join "`n")
    Write-Host "Updated: $reqPath (appended new lines)"
  } else {
    Write-Host "Kept: $reqPath (no changes)"
  }
}

# --- src\harvest_channel_ids.py ---
$harvestPy = @"
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from __future__ import annotations
import argparse, csv, gzip, io, json, sys, shutil
from pathlib import Path
from typing import Dict, Iterable, List, Tuple, Optional

try:
    import jsonlines
except Exception:
    jsonlines = None

INBOX_DEFAULT = Path('data/raw/inbox')
PROCESSED_DIR = Path('data/raw/Processed')
OUT_DIR = Path('data/processed/registry')

def sniff_format(p: Path) -> str:
    s = p.suffix.lower()
    if s in {'.m3u', '.m3u8'}: return 'm3u'
    if s in {'.csv'}: return 'csv'
    if s in {'.json', '.jsonl'}: return s[1:]
    if s in {'.xml', '.gz', '.xml.gz'}: return 'xmltv'
    if s in {'.xlsx', '.xls'}: return 'excel'
    if s in {'.txt'}: return 'txt'
    return 'unknown'

def parse_m3u(path: Path) -> List[Dict[str,str]]:
    rows, current = [], {}
    with path.open('r', encoding='utf-8', errors='ignore') as f:
        for line in f:
            line=line.strip()
            if not line: continue
            if line.startswith('#EXTINF'):
                current = {}
                meta = line.split(':',1)[1] if ':' in line else ''
                # crude attribute parse
                for part in meta.split(' '):
                    if '=' in part and '="' in part:
                        k,v = part.split('=',1)
                        v=v.strip('"')
                        current[k.strip('#').strip()] = v
                if ',' in meta:
                    current['channel_name'] = meta.split(',',1)[1].strip()
            elif not line.startswith('#'):
                current['url'] = line
                rows.append({
                    'source_file': str(path.name),
                    'tvg_id': current.get('tvg-id') or current.get('tvg_id') or '',
                    'channel_name': current.get('channel_name') or '',
                    'group_title': current.get('group-title') or current.get('group_title') or '',
                    'logo': current.get('tvg-logo') or current.get('logo') or '',
                    'url': current.get('url') or '',
                    'country': '',
                    'language': ''
                })
                current={}
    return rows

def parse_csv(path: Path) -> List[Dict[str,str]]:
    out=[]
    with path.open('r', encoding='utf-8', errors='ignore', newline='') as f:
        rdr=csv.DictReader(f)
        for r in rdr:
            out.append({
                'source_file': path.name,
                'tvg_id': r.get('tvg_id','') or r.get('id',''),
                'channel_name': r.get('channel_name','') or r.get('name',''),
                'group_title': r.get('group_title','') or r.get('group',''),
                'logo': r.get('logo','') or r.get('logo_url',''),
                'url': r.get('url','') or r.get('stream_url',''),
                'country': r.get('country',''),
                'language': r.get('language','')
            })
    return out

def parse_xmltv_channels(path: Path) -> List[Dict[str,str]]:
    # fast channel list only
    from lxml import etree
    openf = gzip.open if str(path).endswith('.gz') else open
    with openf(path, 'rb') as fh:
        tree = etree.parse(fh)
    out=[]
    for ch in tree.findall('.//channel'):
        cid = ch.get('id') or ''
        name_el = ch.find('./display-name')
        name = name_el.text.strip() if name_el is not None and name_el.text else ''
        out.append({
            'source_file': path.name,
            'tvg_id': cid,
            'channel_name': name,
            'group_title': '',
            'logo': '',
            'url': '',
            'country': '',
            'language': ''
        })
    return out

def harvest(paths: Iterable[Path]) -> List[Dict[str,str]]:
    allrows=[]
    for p in paths:
        fmt = sniff_format(p)
        try:
            if fmt=='m3u':
                allrows += parse_m3u(p)
            elif fmt=='csv':
                allrows += parse_csv(p)
            elif fmt=='xmltv':
                allrows += parse_xmltv_channels(p)
            elif fmt=='jsonl' and jsonlines:
                with jsonlines.open(p) as r:
                    for obj in r:
                        allrows.append({
                            'source_file': p.name,
                            'tvg_id': obj.get('tvg_id',''),
                            'channel_name': obj.get('channel_name',''),
                            'group_title': obj.get('group_title',''),
                            'logo': obj.get('logo',''),
                            'url': obj.get('url',''),
                            'country': obj.get('country',''),
                            'language': obj.get('language','')
                        })
        except Exception as e:
            print(f"[!] Skip {p}: {e}", file=sys.stderr)
    return allrows

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--inbox', default=str(INBOX_DEFAULT))
    ap.add_argument('--also', action='append', default=[])
    ap.add_argument('--move-processed', action='store_true')
    ap.add_argument('--out', default='')
    args=ap.parse_args()

    inbox = Path(args.inbox)
    also = [Path(a) for a in args.also]
    inputs=[]
    for base in [inbox]+also:
        if base.exists():
            for p in base.glob('*'):
                if p.is_file():
                    inputs.append(p)

    rows = harvest(inputs)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out = Path(args.out) if args.out else OUT_DIR/('channel_registry_'+Path().cwd().name+'.csv')
    # if no explicit file name, add timestamp
    if out.name.endswith('.csv') and 'channel_registry_' in out.name and out.name.count('.')==1:
        from time import strftime
        out = OUT_DIR/('channel_registry_'+strftime('%Y%m%d_%H%M')+'.csv')

    cols=['source_file','tvg_id','channel_name','group_title','logo','url','country','language']
    with out.open('w', encoding='utf-8', newline='') as f:
        wr=csv.DictWriter(f, fieldnames=cols)
        wr.writeheader()
        for r in rows:
            wr.writerow({k:r.get(k,'') for k in cols})

    print(f"[✓] Wrote registry: {out}  ({len(rows)} rows)")

    if args.move_processed and inbox.exists():
        PROCESSED_DIR.mkdir(parents=True, exist_ok=True)
        for p in inbox.glob('*'):
            try:
                dest = PROCESSED_DIR/p.name
                shutil.move(str(p), str(dest))
            except Exception as e:
                print(f"[!] move {p} -> {dest}: {e}", file=sys.stderr)

if __name__=='__main__':
    main()
"@
Write-Text "$root\src\harvest_channel_ids.py" $harvestPy

# --- src\filter_registry.py ---
$filterPy = @"
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from __future__ import annotations
import argparse, csv, sys
from pathlib import Path
import pandas as pd
import yaml

CFG = Path('channelstudio.yaml')
GROUPS = Path('configs/groups.yaml')
NAMES = Path('configs/names.csv')
OUT_DIR = Path('data/processed/registry/curated')

def load_cfg():
    if CFG.exists():
        with CFG.open('r', encoding='utf-8') as f:
            return yaml.safe_load(f) or {}
    return {}

def normalize(df: pd.DataFrame) -> pd.DataFrame:
    for col in ['channel_name','tvg_id','group_title','country','language']:
        if col not in df.columns: df[col]=''
    df['channel_name']=df['channel_name'].fillna('').astype(str).str.strip()
    df['tvg_id']=df['tvg_id'].fillna('').astype(str).str.strip()
    df['group_title']=df['group_title'].fillna('').astype(str).str.strip()
    df['country']=df['country'].fillna('').astype(str).str.upper().str.strip()
    df['language']=df['language'].fillna('').astype(str).str.lower().str.strip()
    return df

def apply_name_map(df: pd.DataFrame) -> pd.DataFrame:
    if NAMES.exists():
        m = pd.read_csv(NAMES)
        if {'raw_name','normalized_name'}.issubset(m.columns):
            df = df.merge(m, how='left', left_on='channel_name', right_on='raw_name')
            df['channel_name'] = df['normalized_name'].fillna(df['channel_name'])
            df.drop(columns=[c for c in ['raw_name','normalized_name'] if c in df.columns], inplace=True)
    return df

def apply_group_map(df: pd.DataFrame) -> pd.DataFrame:
    if GROUPS.exists():
        y = yaml.safe_load(GROUPS.read_text(encoding='utf-8')) or {}
        rules = y.get('rules',[])
        for r in rules:
            match = r.get('match','')
            to = r.get('group','')
            if not match or not to: continue
            mask = df['group_title'].str.contains(match, case=False, na=False) | df['channel_name'].str.contains(match, case=False, na=False)
            df.loc[mask, 'group_title']=to
    return df

def country_lang_filter(df: pd.DataFrame, cfg: dict) -> pd.DataFrame:
    countries = set((cfg.get('countries') or []))
    languages = set((cfg.get('languages') or []))
    if countries:
        df = df[df['country'].isin(countries) | df['tvg_id'].str.contains('|'.join(countries), case=False, na=False)]
    if languages:
        df = df[df['language'].isin(languages)]
    return df

def exclude_groups(df: pd.DataFrame, cfg: dict) -> pd.DataFrame:
    ex = set((cfg.get('exclude_groups') or []))
    if ex:
        df = df[~df['group_title'].isin(ex)]
    return df

def dedupe(df: pd.DataFrame) -> pd.DataFrame:
    keys = ['tvg_id','channel_name','url']
    seen=set()
    keep=[]
    for _,row in df.iterrows():
        k=(row.get('tvg_id',''), row.get('channel_name',''), row.get('url',''))
        if k in seen: continue
        seen.add(k); keep.append(row)
    return pd.DataFrame(keep)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--in', dest='incsv', required=True)
    ap.add_argument('--out', dest='outcsv', default='')
    args=ap.parse_args()

    df = pd.read_csv(args.incsv)
    df = normalize(df)
    df = apply_name_map(df)
    df = apply_group_map(df)

    cfg = load_cfg()
    df = country_lang_filter(df, cfg)
    df = exclude_groups(df, cfg)
    df = dedupe(df)

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out = Path(args.outcsv) if args.outcsv else OUT_DIR/('curated_registry_'+__import__('time').strftime('%Y%m%d_%H%M')+'.csv')
    df.to_csv(out, index=False, quoting=csv.QUOTE_MINIMAL, encoding='utf-8')
    print(f"[✓] Wrote curated: {out}  (rows {len(df)})")

if __name__=='__main__':
    main()
"@
Write-Text "$root\src\filter_registry.py" $filterPy

# --- src\build_playlist.py ---
$buildPy = @"
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from __future__ import annotations
import argparse, csv
from pathlib import Path
import pandas as pd
from time import strftime

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--in', dest='incsv', required=True)
    ap.add_argument('--out', dest='outm3u', required=True)
    args=ap.parse_args()

    df = pd.read_csv(args.incsv)
    df.fillna('', inplace=True)
    out = Path(args.outm3u)
    out.parent.mkdir(parents=True, exist_ok=True)
    # Add timestamp if target is default curated.m3u
    if out.name.lower()=='curated.m3u':
        out = out.with_name('curated_'+strftime('%Y%m%d_%H%M')+'.m3u')

    with out.open('w', encoding='utf-8', newline='\n') as f:
        f.write('#EXTM3U\n')
        for _,r in df.iterrows():
            tvg_id=r.get('tvg_id',''); name=r.get('channel_name',''); logo=r.get('logo',''); group=r.get('group_title',''); url=r.get('url','')
            attrs=[]
            if tvg_id: attrs.append(f'tvg-id="{tvg_id}"')
            if logo: attrs.append(f'tvg-logo="{logo}"')
            if group: attrs.append(f'group-title="{group}"')
            meta=' '.join(attrs)
            f.write(f'#EXTINF:-1 {meta},{name}\n')
            f.write(f'{url}\n')

    print(f"[✓] Wrote M3U: {out}")

if __name__=='__main__':
    main()
"@
Write-Text "$root\src\build_playlist.py" $buildPy

# --- src\epg_compare.py ---
$comparePy = @"
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from __future__ import annotations
import argparse, csv, gzip
from pathlib import Path
from time import strftime
from lxml import etree

def parse_m3u(m3u: Path):
    out=[]
    cur={}
    for ln in m3u.read_text(encoding='utf-8', errors='ignore').splitlines():
        s=ln.strip()
        if not s: continue
        if s.startswith('#EXTINF'):
            cur={}
            meta = s.split(':',1)[1] if ':' in s else ''
            if ',' in meta:
                cur['name']=meta.split(',',1)[1].strip()
            # tvg-id
            for part in meta.split(' '):
                if part.startswith('tvg-id='):
                    cur['tvg_id']=part.split('=',1)[1].strip('\"')
        elif not s.startswith('#'):
            cur['url']=s
            out.append({'tvg_id':cur.get('tvg_id',''), 'name':cur.get('name',''), 'url':cur.get('url','')})
            cur={}
    return out

def parse_xmltv_channels(epg_path: Path):
    openf = gzip.open if str(epg_path).endswith('.gz') else open
    with openf(epg_path, 'rb') as fh:
        tree = etree.parse(fh)
    ids=set()
    for ch in tree.findall('.//channel'):
        cid = ch.get('id')
        if cid: ids.add(cid)
    return ids

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--m3u', required=True)
    ap.add_argument('--epg', action='append', default=[])
    ap.add_argument('--filtered-xmltv', action='store_true')
    ap.add_argument('--fuzzy', type=int, default=-1)
    args=ap.parse_args()

    playlist = Path(args.m3u)
    rows = parse_m3u(playlist)

    epg_ids=set()
    for url in args.epg:
        p = Path(url)
        if p.exists():
            ids = parse_xmltv_channels(p)
            epg_ids |= ids

    matched=0
    for r in rows:
        if r['tvg_id'] and r['tvg_id'] in epg_ids:
            matched+=1

    report_dir = Path('outputs/reports'); report_dir.mkdir(parents=True, exist_ok=True)
    ts = strftime('%Y%m%d_%H%M')
    report = report_dir / f'epg_match_report_{ts}.csv'
    with report.open('w', encoding='utf-8', newline='') as f:
        wr=csv.writer(f); wr.writerow(['total_playlist','matched_by_tvg_id','unmatched'])
        wr.writerow([len(rows), matched, len(rows)-matched])

    print(f"[✓] Report: {report}")

    if args.filtered-xmltv:  # placeholder stub: would build a filtered EPG
        epg_dir = Path('outputs/epg'); epg_dir.mkdir(parents=True, exist_ok=True)
        out = epg_dir / f'filtered_epg_{ts}.xml.gz'
        with gzip.open(out, 'wb') as gz:
            gz.write(b'<?xml version="1.0" encoding="UTF-8"?><tv></tv>')
        print(f"[✓] Filtered XMLTV: {out}")

if __name__=='__main__':
    main()
"@
Write-Text "$root\src\epg_compare.py" $comparePy

Write-Host "apply_batch3.ps1 completed successfully."
