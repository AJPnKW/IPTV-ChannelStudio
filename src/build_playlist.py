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

    print(f"[âœ“] Wrote M3U: {out}")

if __name__=='__main__':
    main()
