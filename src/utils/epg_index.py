from __future__ import annotations
import gzip, io, urllib.request, xml.etree.ElementTree as ET
from typing import Iterable, Dict, List

def _open_any(url_or_path:str)->io.BytesIO:
    if url_or_path.startswith(('http://','https://')):
        with urllib.request.urlopen(url_or_path) as r:
            data = r.read()
    else:
        with open(url_or_path,'rb') as f:
            data = f.read()
    if url_or_path.endswith('.gz'):
        data = gzip.decompress(data)
    return io.BytesIO(data)

def load_epg_channels(sources:Iterable[str])->List[Dict]:
    out=[]
    for src in sources:
        try:
            bio = _open_any(src)
            tree = ET.parse(bio)
            root = tree.getroot()
            for ch in root.findall('channel'):
                cid  = (ch.get('id') or '').strip()
                name = ''
                lang = ''
                for d in ch.findall('display-name'):
                    text = (d.text or '').strip()
                    if text and not name:
                        name = text
                    if not lang:
                        lang = (d.get('{http://www.w3.org/XML/1998/namespace}lang') or '').strip().lower()
                # xmltv has no standard country element in channel; leave blank
                out.append({'epg_id':cid, 'name':name, 'language':lang, 'country':''})
        except Exception as e:
            # best-effort; skip bad sources
            pass
    return out
