import re
ATTR_RE = re.compile(r'([\w\-]+)="([^"]*)"')
EXTINF_RE = re.compile(r"#EXTINF:(?P<dur>-?\d+)\s*(?P<attrs>[^,]*)\s*,\s*(?P<title>.*)$")

def parse_m3u_text(text, src):
    lines = [ln.rstrip("\n") for ln in text.splitlines()]
    idx, rows = 0, []
    while idx < len(lines):
        line = lines[idx].strip()
        if not line.startswith("#EXTINF:"):
            idx += 1; continue
        m = EXTINF_RE.match(line); attrs, title = {}, ""
        if m:
            s = m.group("attrs").strip(); title = m.group("title").strip()
            if s: attrs = dict(ATTR_RE.findall(s))
        url, j = "", idx + 1
        while j < len(lines):
            nxt = lines[j].strip()
            if nxt.startswith("#EXTINF:"): break
            if re.match(r"^(https?|rtmp|rtsp)://", nxt, re.I):
                url = nxt; break
            j += 1
        rows.append({
            "source_file": src,
            "channel_name": title or attrs.get("tvg-name",""),
            "url": url,
            "tvg_id": attrs.get("tvg-id",""),
            "tvg_name": attrs.get("tvg-name",""),
            "group_title": attrs.get("group-title",""),
        })
        idx = j + 1
    return rows
