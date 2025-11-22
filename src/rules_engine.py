from __future__ import annotations
from pathlib import Path
import csv, re

class Rules:
    def __init__(self, base:Path):
        self.base = base
        self.group_rules = self._load_csv('group_rules.csv')      # source_group,normalized_group
        self.name_rules  = self._load_csv('name_rules.csv')       # pattern,replacement,mode
        self.id_rules    = self._load_csv('id_rules.csv')         # tvg_id,new_tvg_id
        self.tr_rules    = self._load_csv('translation_rules.csv')# source,normalized,field

    def _load_csv(self, name:str)->list[dict]:
        p = self.base / name
        if not p.exists(): return []
        with p.open('r',encoding='utf-8',newline='') as f:
            return list(csv.DictReader(f))

    def apply_preview(self, rows:list[dict])->tuple[list[dict], list[dict]]:
        changes=[]
        def track(idx, field, old, new, rulefile, rule):
            if (old or '')!=(new or ''):
                changes.append({'row':idx,'field':field,'old':old,'new':new,'rulefile':rulefile,'rule':rule})
            return new

        out=[]
        for i,row in enumerate(rows):
            r=dict(row)

            # id rules
            tid=r.get('tvg_id') or ''
            for rr in self.id_rules:
                if (rr.get('tvg_id') or '')==tid and (rr.get('new_tvg_id') or ''):
                    r['tvg_id']=track(i,'tvg_id',tid,rr['new_tvg_id'],'id_rules.csv',rr)

            # group rules
            sg=r.get('group_title') or ''
            for rr in self.group_rules:
                if (rr.get('source_group') or '')==sg and rr.get('normalized_group'):
                    r['group_title']=track(i,'group_title',sg,rr['normalized_group'],'group_rules.csv',rr)

            # name rules
            name=r.get('channel_name') or r.get('tvg_name') or ''
            for rr in self.name_rules:
                pat=(rr.get('pattern') or '')
                rep=(rr.get('replacement') or '')
                mode=(rr.get('mode') or 'exact').lower()
                new=name
                if mode=='exact' and name==pat: new=rep
                elif mode=='startswith' and name.startswith(pat): new=rep + name[len(pat):]
                elif mode=='contains' and pat in name: new=name.replace(pat,rep)
                elif mode=='regex':
                    try: new=re.sub(pat,rep,name)
                    except: pass
                if new!=name:
                    name=track(i,'channel_name',name,new,'name_rules.csv',rr)
            r['channel_name']=name

            # translation rules (generic field mapping)
            for rr in self.tr_rules:
                fld=(rr.get('field') or '').strip()
                src=(rr.get('source') or '')
                norm=(rr.get('normalized') or '')
                if fld and r.get(fld)==src:
                    r[fld]=track(i,fld,src,norm,'translation_rules.csv',rr)

            out.append(r)
        return out, changes
