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
    print(f"[âœ“] Wrote curated: {out}  (rows {len(df)})")

if __name__=='__main__':
    main()
