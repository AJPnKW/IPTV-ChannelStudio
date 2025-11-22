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

    print(f"[âœ“] Report: {report}")

    if args.filtered-xmltv:  # placeholder stub: would build a filtered EPG
        epg_dir = Path('outputs/epg'); epg_dir.mkdir(parents=True, exist_ok=True)
        out = epg_dir / f'filtered_epg_{ts}.xml.gz'
        with gzip.open(out, 'wb') as gz:
            gz.write(b'<?xml version="1.0" encoding="UTF-8"?><tv></tv>')
        print(f"[âœ“] Filtered XMLTV: {out}")

if __name__=='__main__':
    main()
