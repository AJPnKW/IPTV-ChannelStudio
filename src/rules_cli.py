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
