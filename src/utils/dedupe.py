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
