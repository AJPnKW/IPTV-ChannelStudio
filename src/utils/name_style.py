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
