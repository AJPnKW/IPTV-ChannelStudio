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
