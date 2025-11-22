import gzip, io
try:
    from lxml import etree as ET
except Exception:
    import xml.etree.ElementTree as ET

def parse_xmltv_channels(xml_bytes):
    if xml_bytes[:2] == b"\x1f\x8b":
        xml_bytes = gzip.decompress(xml_bytes)
    ch_index = {}
    it = ET.iterparse(io.BytesIO(xml_bytes), events=("start","end")); _, root = next(it)
    cur = None
    for ev, el in it:
        if ev == "start" and el.tag == "channel":
            cur = {"id": el.attrib.get("id","").strip(), "names": [], "logos": []}
        elif ev == "end":
            if el.tag == "display-name" and cur is not None:
                t = (el.text or "").strip()
                if t: cur["names"].append(t)
            elif el.tag == "icon" and cur is not None:
                s = el.attrib.get("src","").strip()
                if s: cur["logos"].append(s)
            elif el.tag == "channel" and cur is not None:
                if cur["id"]: ch_index.setdefault(cur["id"], cur)
                cur = None; root.clear()
    return ch_index
