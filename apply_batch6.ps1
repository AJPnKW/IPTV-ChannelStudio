<#  apply_batch6.ps1
    Batch 6: EPG Aide (missing-match suggestions), sticky mapping export,
             GUI button, Portal links.
    Run from repo root.
#>
$ErrorActionPreference='Stop'
$ROOT = Convert-Path .

function Ensure-Dir([string]$p){
  $d = Join-Path $ROOT $p
  if(!(Test-Path $d)){ New-Item -ItemType Directory -Path $d | Out-Null }
  $d
}
function W([string]$rel,[string]$txt){
  $f   = Join-Path $ROOT $rel
  $dir = Split-Path $f -Parent
  if($dir){ Ensure-Dir ($dir.Substring($ROOT.Length+1)) }
  Set-Content -Path $f -Value $txt -Encoding UTF8
}
function WM([string]$rel,[string]$txt){ if(!(Test-Path (Join-Path $ROOT $rel))){ W $rel $txt } }

# --- Folders required ------------------------------------------------------
Ensure-Dir "src"
Ensure-Dir "src\utils"
Ensure-Dir "outputs\reports"
Ensure-Dir "data\processed\translations"

# --- Utils: EPG indexer (pure stdlib) -------------------------------------
W "src/utils/epg_index.py" @"
from __future__ import annotations
import gzip, io, urllib.request, xml.etree.ElementTree as ET
from typing import Iterable, Dict, List

def _open_any(url_or_path:str)->io.BytesIO:
    if url_or_path.startswith(('http://','https://')):
        with urllib.request.urlopen(url_or_path) as r:
            data = r.read()
    else:
        with open(url_or_path,'rb') as f:
            data = f.read()
    if url_or_path.endswith('.gz'):
        data = gzip.decompress(data)
    return io.BytesIO(data)

def load_epg_channels(sources:Iterable[str])->List[Dict]:
    out=[]
    for src in sources:
        try:
            bio = _open_any(src)
            tree = ET.parse(bio)
            root = tree.getroot()
            for ch in root.findall('channel'):
                cid  = (ch.get('id') or '').strip()
                name = ''
                lang = ''
                for d in ch.findall('display-name'):
                    text = (d.text or '').strip()
                    if text and not name:
                        name = text
                    if not lang:
                        lang = (d.get('{http://www.w3.org/XML/1998/namespace}lang') or '').strip().lower()
                # xmltv has no standard country element in channel; leave blank
                out.append({'epg_id':cid, 'name':name, 'language':lang, 'country':''})
        except Exception as e:
            # best-effort; skip bad sources
            pass
    return out
"@

# --- EPG Aide CLI ----------------------------------------------------------
W "src/epg_aide.py" @"
from __future__ import annotations
import argparse, csv, re
from pathlib import Path
from datetime import datetime
from utils.epg_index import load_epg_channels

def parse_m3u(path:Path):
    rows=[]
    if not path.exists(): return rows
    tvg_re = re.compile(r'tvg-id=""?([^"",]+)""?')
    name_re= re.compile(r'#EXTINF:[^,]*,(.*)$')
    group_re=re.compile(r'group-title=""?([^"",]+)""?')
    lang_re =re.compile(r'tvg-language=""?([^"",]+)""?')
    country_re=re.compile(r'tvg-country=""?([^"",]+)""?')
    with path.open('r',encoding='utf-8',errors='ignore') as f:
        cur={}
        for line in f:
            line=line.rstrip('\n')
            if line.startswith('#EXTINF:'):
                cur={'tvg_id':'','channel_name':'','group_title':'','language':'','country':''}
                m=tvg_re.search(line);     cur['tvg_id']=m.group(1).strip() if m else ''
                m=group_re.search(line);   cur['group_title']=m.group(1).strip() if m else ''
                m=lang_re.search(line);    cur['language']= (m.group(1) or '').lower().strip() if m else ''
                m=country_re.search(line); cur['country']= (m.group(1) or '').upper().strip() if m else ''
                m=name_re.search(line);    cur['channel_name']=m.group(1).strip() if m else ''
            elif line and not line.startswith('#'):
                if cur: 
                    cur['url']=line.strip()
                    rows.append(cur); cur={}
    return rows

def simple_ratio(a:str,b:str)->int:
    if not a or not b: return 0
    a=a.lower(); b=b.lower()
    # token sort ratio (very simple)
    at=' '.join(sorted(a.split()))
    bt=' '.join(sorted(b.split()))
    # overlap
    same=sum(1 for x,y in zip(at,bt) if x==y)
    return int(100 * same / max(len(at),len(bt)))

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--m3u', required=True, help='playlist to analyze')
    ap.add_argument('--epg', action='append', default=[], help='EPG xml/xml.gz (repeatable)')
    ap.add_argument('--fuzzy', type=int, default=12, help='min score to suggest (0-100, simple)')
    ap.add_argument('--write-sticky', action='store_true', help='append suggested matches into sticky_ids.csv')
    args=ap.parse_args()

    root=Path(__file__).resolve().parents[1]
    m3u_rows = parse_m3u(Path(args.m3u))
    epg_rows = load_epg_channels(args.epg)

    # indexes
    epg_by_id  = {r['epg_id']:r for r in epg_rows}
    epg_by_name= {}
    for r in epg_rows:
        nm=(r['name'] or '').lower().strip()
        if nm: epg_by_name.setdefault(nm, []).append(r)

    miss=[]
    sugg=[]
    for r in m3u_rows:
        tid=r.get('tvg_id') or ''
        name=r.get('channel_name') or ''
        if tid and tid in epg_by_id:
            continue
        # no id match; try name
        nm=name.lower().strip()
        candidates=[]
        # exact lower
        for c in epg_by_name.get(nm, []):
            candidates.append((100, c))
        # naive fuzzy against small subset (same first token)
        first = nm.split(' ')[0] if nm else ''
        if first:
            for e in epg_rows:
                en = (e['name'] or '').lower()
                if not en or first not in en: 
                    continue
                score = simple_ratio(nm, en)
                if score >= args.fuzzy:
                    candidates.append((score, e))
        if candidates:
            candidates.sort(key=lambda x:x[0], reverse=True)
            top = candidates[:5]
            for sc, e in top:
                sugg.append({
                    'playlist_name': name,
                    'playlist_tvg_id': tid,
                    'candidate_epg_id': e['epg_id'],
                    'candidate_name': e['name'],
                    'score': sc
                })
        else:
            miss.append({'playlist_name':name,'playlist_tvg_id':tid})

    ts = datetime.now().strftime('%Y%m%d_%H%M')
    rep = root/'outputs'/'reports'/f'epg_aide_{ts}.csv'
    with rep.open('w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f, fieldnames=['playlist_name','playlist_tvg_id','candidate_epg_id','candidate_name','score'])
        w.writeheader(); w.writerows(sugg)
    print(f'[✓] EPG Aide suggestions: {rep}')

    missp = root/'outputs'/'reports'/f'epg_missing_{ts}.csv'
    with missp.open('w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f, fieldnames=['playlist_name','playlist_tvg_id'])
        w.writeheader(); w.writerows(miss)
    print(f'[✓] EPG Missing list: {missp}')

    if args.write_sticky and sugg:
        sticky = root/'data'/'processed'/'translations'/'sticky_ids.csv'
        header = 'tvg_id,epg_channel_id,source\n'
        if not sticky.exists():
            sticky.parent.mkdir(parents=True, exist_ok=True)
            sticky.write_text(header, encoding='utf-8')
        with sticky.open('a',encoding='utf-8',newline='') as f:
            w=csv.writer(f)
            for s in sugg:
                # only take top‑1 for each playlist_tvg_id if present
                if s['playlist_tvg_id']:
                    w.writerow([s['playlist_tvg_id'], s['candidate_epg_id'], f'epg_aide_{ts}'])
        print(f'[✓] Appended sticky IDs: {sticky}')

if __name__=='__main__': main()
"@

# --- Sticky template (if missing) -----------------------------------------
WM "data/processed/translations/sticky_ids.csv" "tvg_id,epg_channel_id,source`n"

# --- GUI: add EPG Aide button & handler -----------------------------------
$gui = Join-Path $ROOT "src\ChannelStudio.pyw"
if (Test-Path $gui) {
  $c = Get-Content $gui -Raw

  if ($c -notmatch "btnEpgAide") {
    # Add button in toolbar row (keep consistent with prior patch style)
    $c = $c -replace "(self.btnCompare\))",
      "`$1`n        self.btnEpgAide = QtWidgets.QPushButton('EPG Aide')"
    $c = $c -replace "for b in \(([^)]+)\): tool\.addWidget\(b\)",
      "for b in (\$1, self.btnEpgAide): tool.addWidget(b)"
    $c = $c -replace "self\.btnCompare\.clicked\.connect\(self\.do_compare\)",
      "self.btnCompare.clicked.connect(self.do_compare)`n        self.btnEpgAide.clicked.connect(self.do_epg_aide)"
    # Add handler
    $c = $c -replace "def do_compare\(self\):",
@"
def do_epg_aide(self):
        # Use current playlist path; prompt if missing
        m3u = Path(self.outPlaylist.text().strip() or str(REPO_ROOT / 'outputs' / 'playlists' / 'curated.m3u'))
        if not m3u.exists():
            self.append_log(f'[!] Playlist not found: {m3u}. Build it first or pick a file.')
            return
        # read EPG presets from channelstudio.yaml (if any), else let user pick
        epg_list = []
        try:
            import yaml
            cfg = yaml.safe_load((REPO_ROOT / 'channelstudio.yaml').read_text(encoding='utf-8')) or {}
            epg_list = cfg.get('epg_presets', []) or []
        except Exception:
            pass
        if not epg_list:
            from PySide6.QtWidgets import QFileDialog
            epg_paths, _ = QFileDialog.getOpenFileNames(self, 'Pick EPG files (xml/xml.gz)', str(REPO_ROOT), 'XMLTV (*.xml *.gz)')
            epg_list = epg_paths
        if not epg_list:
            self.append_log('[!] No EPG sources selected.')
            return
        args = [self.python, str(REPO_ROOT/'src'/'epg_aide.py'), '--m3u', str(m3u)]
        for e in epg_list: args += ['--epg', str(e)]
        args += ['--write-sticky']
        self.run(args)

    def do_compare(self):
"@
    Set-Content $gui $c -Encoding UTF8
    Write-Host "[✓] GUI patched with EPG Aide button."
  } else {
    Write-Host "[i] GUI already has EPG Aide; skipping."
  }
} else {
  Write-Host "[i] GUI not found; skipping GUI patch."
}

# --- Portal: list EPG aide outputs ----------------------------------------
$portal = Join-Path $ROOT "src\portal.py"
if (Test-Path $portal)) {
  $p = Get-Content $portal -Raw
  if ($p -notmatch "EPG Aide") {
    $p = $p -replace "reports   = .*", "reports   = sorted((ROOT/'outputs'/'reports').glob('*.csv'), key=lambda p:p.stat().st_mtime, reverse=True)"
    $p = $p -replace "\{section\('Reports'.*\)\}",
      "{section('Reports', [linkify(p) for p in reports[:80]])}"
    Set-Content $portal $p -Encoding UTF8
    Write-Host "[✓] Portal updated to include EPG Aide reports."
  } else {
    Write-Host "[i] Portal already lists EPG Aide reports."
  }
} else {
  Write-Host "[i] Portal not present; nothing to patch."
}

Write-Host "`n[✓] Batch 6 applied."
Write-Host "Quick start:"
Write-Host "  1) GUI → EPG Aide: suggests EPG IDs for playlist channels; writes sticky_ids.csv (append)."
Write-Host "  2) Re-run Filter to apply sticky IDs; Build to regenerate playlist."
Write-Host "  3) See reports in outputs\\reports\\epg_aide_*.csv and epg_missing_*.csv."
