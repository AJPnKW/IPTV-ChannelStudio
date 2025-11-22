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
