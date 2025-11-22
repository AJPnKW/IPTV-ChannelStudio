<#  apply_batch5.ps1
    Batch 5: Dedupe + Name Style + Rules Engine + Normalization + GUI hooks + reports.
    Run from repo root:  powershell -ExecutionPolicy Bypass -File .\apply_batch5.ps1
#>
$ErrorActionPreference='Stop'
$root = Convert-Path .
function Ensure-Dir([string]$p){$d=Join-Path $root $p; if(!(Test-Path $d)){New-Item -ItemType Directory -Path $d|Out-Null}; $d}
function W([string]$rel,[string]$txt){$f=Join-Path $root $rel; $dir=[System.IO.Path]::GetDirectoryName($f); if($dir){Ensure-Dir ($dir -replace [regex]::Escape($root+'\'), '')}; Set-Content -Path $f -Value $txt -Encoding UTF8}
function WM([string]$rel,[string]$txt){$f=Join-Path $root $rel; if(!(Test-Path $f)){W $rel $txt}}

# --- folders --------------------------------------------------------------
Ensure-Dir "src"
Ensure-Dir "src\utils"
Ensure-Dir "data\rules"
Ensure-Dir "logs\rules"
Ensure-Dir "outputs\reports"

# --- utils: normalization --------------------------------------------------
W "src/utils/normalization.py" @"
from __future__ import annotations
from pathlib import Path
import re

COUNTRY_MAP = {
    'usa':'US','us':'US','united states':'US',
    'canada':'CA','ca':'CA',
    'united kingdom':'GB','uk':'GB','gb':'GB',
    'australia':'AU','au':'AU',
    'new zealand':'NZ','nz':'NZ',
}
LANG_MAP = {
    'en':'en','eng':'en','english':'en',
    'fr':'fr','fra':'fr','french':'fr',
    'es':'es','spa':'es','spanish':'es',
}

def norm_country(v:str|None)->str:
    s=(v or '').strip().lower()
    return COUNTRY_MAP.get(s, (v or '').strip() or '')

def norm_lang(v:str|None)->str:
    s=(v or '').strip().lower()
    return LANG_MAP.get(s, (v or '').strip().lower() or '')

def clean_name(v:str|None)->str:
    s=(v or '').strip()
    s=re.sub(r'\s+',' ',s)
    return s

def make_display_name(row:dict, style:str='network-first')->str:
    name = clean_name(row.get('channel_name') or row.get('tvg_name') or '')
    callsign = clean_name(row.get('callsign') or '')
    network  = clean_name(row.get('network')  or '')
    city     = clean_name(row.get('city')     or '')
    if style=='callsign-first' and callsign:
        base=callsign
        if network and network.lower()!=callsign.lower():
            base=f"{base} / {network}"
    else:
        base=network or name or callsign
        if not base: base=name or callsign
    if city and city.lower() not in base.lower():
        base=f"{base} ({city})"
    return clean_name(base)

def canonical_key(row:dict)->tuple:
    # used for dedupe when tvg_id is missing
    return (
        (row.get('tvg_id') or '').strip().lower(),
        (row.get('country') or '').strip().upper(),
        (row.get('language') or '').strip().lower(),
        clean_name(row.get('normalized_name') or row.get('channel_name') or '').lower()
    )
"@

# --- utils: dedupe heuristics ---------------------------------------------
W "src/utils/dedupe.py" @"
from __future__ import annotations
import pandas as pd
from .normalization import canonical_key

def _score(row:pd.Series)->int:
    s=0
    url=(row.get('url') or '') + (row.get('tvg_url') or '')
    if (row.get('tvg_id') or ''): s+=50
    if (row.get('epg_channel_id') or ''): s+=20
    if 'https://' in url: s+=10
    if '.m3u8' in url: s+=10
    bad=('test','sample','offline')
    if any(b in url.lower() for b in bad): s-=15
    return s

def dedupe(df:pd.DataFrame)->pd.DataFrame:
    if df.empty: return df
    # build normalized key
    df = df.copy()
    key_cols = ['tvg_id','country','language','normalized_name']
    for c in key_cols:
        if c not in df.columns: df[c]=''
    # group: prefer same tvg_id; else fallback to composite
    def group_key(row):
        tvg=(row['tvg_id'] or '').strip().lower()
        if tvg: return ('id', tvg)
        return ('combo', canonical_key(row))
    df['_gkey']=df.apply(group_key, axis=1)
    winners=[]
    for g,chunk in df.groupby('_gkey', dropna=False):
        if len(chunk)==1:
            winners.append(chunk.iloc[0])
            continue
        # pick best by score
        sc = chunk.apply(_score, axis=1)
        winner = chunk.iloc[sc.idxmax()]
        winners.append(winner)
    out = pd.DataFrame(winners).drop(columns=['_gkey'])
    return out.reset_index(drop=True)
"@

# --- rules engine ----------------------------------------------------------
W "src/rules_engine.py" @"
from __future__ import annotations
from pathlib import Path
import csv, re

class Rules:
    def __init__(self, base:Path):
        self.base = base
        self.group_rules = self._load_csv('group_rules.csv')      # source_group,normalized_group
        self.name_rules  = self._load_csv('name_rules.csv')       # pattern,replacement,mode
        self.id_rules    = self._load_csv('id_rules.csv')         # tvg_id,new_tvg_id
        self.tr_rules    = self._load_csv('translation_rules.csv')# source,normalized,field

    def _load_csv(self, name:str)->list[dict]:
        p = self.base / name
        if not p.exists(): return []
        with p.open('r',encoding='utf-8',newline='') as f:
            return list(csv.DictReader(f))

    def apply_preview(self, rows:list[dict])->tuple[list[dict], list[dict]]:
        changes=[]
        def track(idx, field, old, new, rulefile, rule):
            if (old or '')!=(new or ''):
                changes.append({'row':idx,'field':field,'old':old,'new':new,'rulefile':rulefile,'rule':rule})
            return new

        out=[]
        for i,row in enumerate(rows):
            r=dict(row)

            # id rules
            tid=r.get('tvg_id') or ''
            for rr in self.id_rules:
                if (rr.get('tvg_id') or '')==tid and (rr.get('new_tvg_id') or ''):
                    r['tvg_id']=track(i,'tvg_id',tid,rr['new_tvg_id'],'id_rules.csv',rr)

            # group rules
            sg=r.get('group_title') or ''
            for rr in self.group_rules:
                if (rr.get('source_group') or '')==sg and rr.get('normalized_group'):
                    r['group_title']=track(i,'group_title',sg,rr['normalized_group'],'group_rules.csv',rr)

            # name rules
            name=r.get('channel_name') or r.get('tvg_name') or ''
            for rr in self.name_rules:
                pat=(rr.get('pattern') or '')
                rep=(rr.get('replacement') or '')
                mode=(rr.get('mode') or 'exact').lower()
                new=name
                if mode=='exact' and name==pat: new=rep
                elif mode=='startswith' and name.startswith(pat): new=rep + name[len(pat):]
                elif mode=='contains' and pat in name: new=name.replace(pat,rep)
                elif mode=='regex':
                    try: new=re.sub(pat,rep,name)
                    except: pass
                if new!=name:
                    name=track(i,'channel_name',name,new,'name_rules.csv',rr)
            r['channel_name']=name

            # translation rules (generic field mapping)
            for rr in self.tr_rules:
                fld=(rr.get('field') or '').strip()
                src=(rr.get('source') or '')
                norm=(rr.get('normalized') or '')
                if fld and r.get(fld)==src:
                    r[fld]=track(i,fld,src,norm,'translation_rules.csv',rr)

            out.append(r)
        return out, changes
"@

W "src/rules_cli.py" @"
from __future__ import annotations
import argparse, csv
from pathlib import Path
from datetime import datetime
from rules_engine import Rules

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--in', dest='incsv', required=True)
    ap.add_argument('--apply', action='store_true', help='write transformed CSV')
    args=ap.parse_args()
    root=Path(__file__).resolve().parents[1]
    rules=Rules(root/'data'/'rules')
    rows=list(csv.DictReader(open(args.incsv,'r',encoding='utf-8',newline='')))
    out_rows, changes = rules.apply_preview(rows)

    ts=datetime.now().strftime('%Y%m%d_%H%M')
    rep = root/'outputs'/'reports'/f'rules_preview_{ts}.csv'
    with rep.open('w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f, fieldnames=['row','field','old','new','rulefile','rule']); w.writeheader(); w.writerows(changes)
    print(f'[✓] Rules preview: {rep}')

    if args.apply:
        outp = Path(args.incsv).with_name(Path(args.incsv).stem + f'_rules_{ts}.csv')
        with outp.open('w',encoding='utf-8',newline='') as f:
            w=csv.DictWriter(f, fieldnames=out_rows[0].keys()); w.writeheader(); w.writerows(out_rows)
        print(f'[✓] Rules applied: {outp}')

if __name__=='__main__': main()
"@

# --- rules CSV skeletons ---------------------------------------------------
WM "data/rules/README.txt" "CSV rules here: group_rules.csv, name_rules.csv, id_rules.csv, translation_rules.csv"
WM "data/rules/group_rules.csv" "source_group,normalized_group`n"
WM "data/rules/name_rules.csv" "pattern,replacement,mode`n"
WM "data/rules/id_rules.csv" "tvg_id,new_tvg_id`n"
WM "data/rules/translation_rules.csv" "field,source,normalized`n"
WM "logs/rules/README.txt" "Rule previews and apply logs land here."

# --- update filter_registry to use normalization + translations + rules + dedupe
W "src/filter_registry.py" @"
from __future__ import annotations
import argparse, csv
from pathlib import Path
from datetime import datetime
import pandas as pd

from utils.normalization import norm_country, norm_lang, make_display_name
from utils.dedupe import dedupe
from utils.config_manager import load_cfg
from utils.translation_manager import Translations
from rules_engine import Rules

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--in', dest='incsv', required=True)
    args=ap.parse_args()
    root=Path(__file__).resolve().parents[1]
    cfg=load_cfg(root)

    df=pd.read_csv(args.incsv, dtype=str).fillna('')
    # normalize country/lang
    if 'country' in df.columns: df['country']=df['country'].map(norm_country)
    else: df['country']=''
    if 'language' in df.columns: df['language']=df['language'].map(norm_lang)
    else: df['language']=''

    # translations (groups/names/sticky)
    tr=Translations(root/cfg['groups_yaml'], root/cfg['names_csv'], root/cfg['sticky_ids_csv'])
    if 'group_title' in df.columns:
        df['group_title']=df['group_title'].map(lambda g: tr.groups.get(g,g) if g else g)
    # apply sticky EPG by tvg_id when missing
    if 'tvg_id' in df.columns:
        def fill_epg(row):
            if (row.get('epg_channel_id') or ''): return row['epg_channel_id']
            tid=(row.get('tvg_id') or '')
            return tr.sticky.get(tid,'')
        if 'epg_channel_id' not in df.columns: df['epg_channel_id']=''
        df['epg_channel_id']=df.apply(fill_epg,axis=1)

    # Name normalization
    src_name=df['channel_name'] if 'channel_name' in df.columns else (df['tvg_name'] if 'tvg_name' in df.columns else pd.Series(['']*len(df)))
    df['channel_name']=src_name.map(lambda s: tr.names.get(s,s))

    # Name style
    style=cfg.get('name_style','network-first')
    df['normalized_name']=df.apply(lambda r: make_display_name(r, style), axis=1)
    # Dedupe if enabled
    if cfg.get('auto_prune_duplicates', True):
        before=len(df)
        df=dedupe(df)
        print(f'[i] Auto-pruned duplicates: kept {len(df)} / {before}')

    # Country/Language filters from cfg
    keep_countries=set([c.upper() for c in (cfg.get('countries') or [])])
    keep_langs=set([(l or '').lower() for l in (cfg.get('languages') or [])])
    if keep_countries: df=df[df['country'].str.upper().isin(keep_countries)]
    if keep_langs: df=df[df['language'].str.lower().isin(keep_langs)]

    # Exclude groups
    excl=set([g.strip() for g in (cfg.get('exclude_groups') or []) if g.strip()])
    if excl and 'group_title' in df.columns:
        df=df[~df['group_title'].isin(excl)]

    # Rules preview (and apply) – non-destructive preview into reports
    rules=Rules(root/'data'/'rules')
    rows=df.to_dict(orient='records')
    rows2, changes = rules.apply_preview(rows)
    ts=datetime.now().strftime('%Y%m%d_%H%M')
    rep = root/'outputs'/'reports'/f'rules_preview_{ts}.csv'
    with rep.open('w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f, fieldnames=['row','field','old','new','rulefile','rule']); w.writeheader(); w.writerows(changes)
    print(f'[✓] Rules preview: {rep}')
    # keep transformed rows for curated output (we apply rules here)
    df=pd.DataFrame(rows2)

    # Write curated & mini report
    out = root/'data'/'processed'/'registry'/'curated'/f'curated_registry_{ts}.csv'
    df.to_csv(out, index=False, encoding='utf-8')
    print(f'[✓] Curated: {out}')
    mini = root/'outputs'/'reports'/f'curation_report_{ts}.csv'
    keep_cols=[c for c in ['channel_name','tvg_id','epg_channel_id','group_title','country','language'] if c in df.columns]
    df[keep_cols].head(2000).to_csv(mini, index=False, encoding='utf-8')
    print(f'[✓] Curation report: {mini}')

if __name__=='__main__': main()
"@

# --- GUI: add Rules buttons (overwrite with extended hooks)
# only patch if GUI exists; otherwise skip
$gui = Join-Path $root "src\ChannelStudio.pyw"
if (Test-Path $gui) {
  $content = Get-Content $gui -Raw
  if ($content -notmatch "Rules Preview") {
    # Re-write with two extra buttons and handlers by appending a small patch note in log instructions.
    $content = $content -replace "self.btnPipeline=QtWidgets.QPushButton\(\"Run Pipeline\"\)",
      "self.btnPipeline=QtWidgets.QPushButton(\"Run Pipeline\")`n        self.btnRulesPrev=QtWidgets.QPushButton(\"Rules Preview\")`n        self.btnRulesApply=QtWidgets.QPushButton(\"Apply Rules (CLI)\")"
    $content = $content -replace "for b in \(self.btnHarvest,self.btnFilter,self.btnBuild,self.btnCompare\): tool.addWidget\(b\)",
      "for b in (self.btnHarvest,self.btnFilter,self.btnBuild,self.btnCompare,self.btnRulesPrev,self.btnRulesApply): tool.addWidget(b)"
    $content = $content -replace "self.btnPipeline.clicked.connect\(self.do_pipeline\)",
      "self.btnPipeline.clicked.connect(self.do_pipeline)`n        self.btnRulesPrev.clicked.connect(self.do_rules_preview)`n        self.btnRulesApply.clicked.connect(self.do_rules_apply)"
    $content = $content -replace "def do_compare\(self\):",
      "def do_rules_preview(self):`n        cur = sorted((REPO_ROOT/\"data\"/\"processed\"/\"registry\"/\"curated\").glob(\"curated_registry_*.csv\"), key=lambda p:p.stat().st_mtime, reverse=True)`n        if not cur: self.append_log(\"[!] No curated registry. Run Filter first.\"); return`n        self.run([self.python, str(REPO_ROOT/\"src\"/\"rules_cli.py\"), \"--in\", str(cur[0])])`n`n    def do_rules_apply(self):`n        cur = sorted((REPO_ROOT/\"data\"/\"processed\"/\"registry\"/\"curated\").glob(\"curated_registry_*.csv\"), key=lambda p:p.stat().st_mtime, reverse=True)`n        if not cur: self.append_log(\"[!] No curated registry. Run Filter first.\"); return`n        self.run([self.python, str(REPO_ROOT/\"src\"/\"rules_cli.py\"), \"--in\", str(cur[0]), \"--apply\"])`n`n    def do_compare(self):"
    Set-Content $gui $content -Encoding UTF8
    Write-Host "[✓] GUI patched with Rules Preview/Apply buttons."
  } else {
    Write-Host "[i] GUI already includes Rules buttons; leaving as-is."
  }
} else {
  Write-Host "[i] GUI not found; skipping GUI patch."
}

# --- portal: include rule reports -----------------------------------------
$portal = Join-Path $root "src\portal.py"
if (Test-Path $portal) {
  $p = Get-Content $portal -Raw
  if ($p -notmatch "Rules Reports") {
    $p = $p -replace "logs      = sorted\(\(ROOT/'logs'\).glob\('\*\.log'\)",
      "logs      = sorted((ROOT/'logs').glob('*.log'), key=lambda p:p.stat().st_mtime, reverse=True)`n    rulesrep = sorted((ROOT/'outputs'/'reports').glob('rules_*.csv'), key=lambda p:p.stat().st_mtime, reverse=True)"
    $p = $p -replace "\{section\('Logs'.*\)\}",
      "{section('Logs',      [linkify(p) for p in logs[:40]])}`n    {section('Rules Reports', [linkify(p) for p in rulesrep[:40]])}"
    Set-Content $portal $p -Encoding UTF8
    Write-Host "[✓] Portal updated with Rules Reports."
  } else {
    Write-Host "[i] Portal already lists Rules Reports."
  }
}

Write-Host "`n[✓] Batch 5 applied."
Write-Host "Next:"
Write-Host "  1) Run: python .\src\ChannelStudio.pyw  (Filter now normalizes + dedupes + applies rules)"
Write-Host "  2) In GUI: Filter → (optional) Rules Preview/Apply → Build"
Write-Host "  3) Portal: python .\src\portal.py  then Open Portal"
