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

    print(f"[âœ“] Wrote registry: {out}  ({len(rows)} rows)")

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
