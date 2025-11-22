# C:\Users\Lenovo\PROJECTS\scaffold_channelstudio.ps1
param(
  [string]$Root = "C:\Users\Lenovo\PROJECTS",
  [string]$Name = "IPTV-ChannelStudio",
  [switch]$NoVenv
)

$ErrorActionPreference = 'Stop'
$proj = Join-Path $Root $Name
if (Test-Path $proj) { Write-Host "Updating existing $proj ..." } else { New-Item -ItemType Directory -Force -Path $proj | Out-Null }

# --- folders per Repo Standard ---
$dirs = @(
  "src\channelstudio","scripts","tests","config","secrets",
  "data\raw\inbox","data\raw\ChannelStudio","data\raw\Processed",
  "data\processed\registry","data\processed\epg",
  "outputs\playlists","outputs\epg","outputs\reports",
  "results","logs","cache","tmp","docs","webapp","archive","backups"
)
$dirs | ForEach-Object { New-Item -ItemType Directory -Force -Path (Join-Path $proj $_) | Out-Null }

# --- .gitignore ---
@'
# Python
__pycache__/
*.pyc
.venv/
venv/
# Project caches
logs/
cache/
tmp/
data/raw/Processed/
data/raw/inbox/
data/raw/ChannelStudio/
data/processed/
outputs/
results/
backups/
secrets/*
!secrets/*.example.*
'@ | Set-Content -Encoding UTF8 (Join-Path $proj ".gitignore")

# --- requirements ---
@'
pandas==2.3.0
requests==2.32.3
lxml==6.0.0
rapidfuzz==3.13.0
tzdata
'@ | Set-Content -Encoding UTF8 (Join-Path $proj "requirements.txt")

# --- config ---
@'
epg_urls:
  - https://epg.pw/xmltv/epg_US.xml.gz
  - https://epg.pw/xmltv/epg_CA.xml.gz
  - https://epg.pw/xmltv/epg_GB.xml.gz
  - https://epg.pw/xmltv/epg_AU.xml.gz
  - https://epg.pw/xmltv/epg_NZ.xml.gz
countries: [US, CA, GB, AU, NZ]
match:
  fuzzy: true
  fuzzy_threshold: 60.0
registry:
  db_path: data/processed/registry/channel_registry.db
'@ | Set-Content -Encoding UTF8 (Join-Path $proj "config\default.yaml")

# --- README.md (flat, tight per Authoring Standard) ---
@'
# IPTV Channel Studio
## Purpose
Normalize IPTV/EPG data, maintain a channel registry, and export curated M3U + filtered XMLTV.

## Quick Start
create venv and install deps
python -m venv .venv
..venv\Scripts\pip install -r requirements.txt
harvest IDs from inbox and move processed
python .\scripts\harvest_channel_ids.py --inbox .\data\raw\inbox --also .\data\raw\ChannelStudio --move-processed

## Outputs
- `outputs/playlists/` curated M3U
- `outputs/epg/` scoped XMLTV
- `outputs/reports/` match reports
'@ | Set-Content -Encoding UTF8 (Join-Path $proj "README.md")

# --- src package skeletons ---
@"
__all__ = []
"@ | Set-Content -Encoding UTF8 (Join-Path $proj "src\channelstudio\__init__.py")

# Minimal helpers (m3u, epg) – tiny parsers used by the harvester
@'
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
'@ | Set-Content -Encoding UTF8 (Join-Path $proj "src\channelstudio\m3u.py")

@'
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
'@ | Set-Content -Encoding UTF8 (Join-Path $proj "src\channelstudio\epg.py")

# --- main utility: harvest_channel_ids.py ---
@'
#!/usr/bin/env python3
import argparse, csv, gzip, io, json, jsonlines, os, re, shutil, sys, time, zlib
from pathlib import Path
import pandas as pd
import requests
from channelstudio.m3u import parse_m3u_text
from channelstudio.epg import parse_xmltv_channels

# safe CSV reader
def safe_read_csv(path):
    encs = ["utf-8","utf-8-sig","latin-1","cp1252"]
    for e in encs:
        try:
            try:
                df = pd.read_csv(path, dtype=str, encoding=e, encoding_errors="ignore")
            except TypeError:
                df = pd.read_csv(path, dtype=str, encoding=e)
            return df.fillna("")
        except Exception:
            continue
    raise RuntimeError(f"Failed to read CSV: {path}")

def read_text(p: Path):
    return p.read_text(encoding="utf-8", errors="ignore")

def read_bytes(p: Path):
    return p.read_bytes()

def now_stamp():
    return time.strftime("%m-%d-%Y_%H-%M-%S")  # per Repo timestamp policy

def derive_numeric_id(slug: str) -> int:
    if not slug: return 0
    return int.from_bytes(zlib.crc32(slug.encode("utf-8")).to_bytes(4,"big"), "big")

CANDIDATE_KEYS = ["api_id","tvg_id","epg_channel_id","xmltv_id","id","channel_id","callsign"]

def harvest_file(path: Path):
    ext = path.suffix.lower()
    rows = []
    try:
        if ext in (".m3u",".m3u8"):
            rows = parse_m3u_text(read_text(path), path.name)
        elif ext in (".xml",".gz"):
            idx = parse_xmltv_channels(read_bytes(path))
            for cid, meta in idx.items():
                nm = meta["names"][0] if meta.get("names") else ""
                rows.append({"source_file": path.name, "tvg_id": "", "tvg_name": nm, "channel_name": nm,
                             "epg_channel_id": cid, "url": "", "group_title": ""})
        elif ext in (".csv",".txt"):
            df = safe_read_csv(path)
            cols = {c.lower():c for c in df.columns}
            def pick(r, *names):
                for n in names:
                    c = cols.get(n.lower())
                    if c and str(r[c]).strip(): return str(r[c]).strip()
                return ""
            for _, r in df.iterrows():
                rows.append({
                    "source_file": path.name,
                    "tvg_id": pick(r,"tvg_id","tvg-id","id"),
                    "tvg_name": pick(r,"tvg_name","tvg-name","name","channel"),
                    "channel_name": pick(r,"channel_name","name","Title"),
                    "epg_channel_id": pick(r,"epg_channel_id","xmltv_id"),
                    "url": pick(r,"url","stream_url","link"),
                    "group_title": pick(r,"group_title","group-title","group")
                })
        elif ext in (".json",".jsonl"):
            if ext == ".jsonl":
                import jsonlines as jl
                with jl.open(str(path)) as reader:
                    for obj in reader:
                        rows.append(flatten_json(obj, path.name))
            else:
                obj = json.loads(read_text(path))
                if isinstance(obj, list):
                    for o in obj: rows.append(flatten_json(o, path.name))
                elif isinstance(obj, dict):
                    rows.append(flatten_json(obj, path.name))
        elif ext in (".xls",".xlsx"):
            df = pd.read_excel(path, dtype=str).fillna("")
            for _, r in df.iterrows():
                d = {k:str(v).strip() for k,v in r.items()}
                rows.append({
                    "source_file": path.name,
                    "tvg_id": d.get("tvg_id") or d.get("tvg-id") or d.get("id",""),
                    "tvg_name": d.get("tvg_name") or d.get("tvg-name") or d.get("name") or d.get("channel",""),
                    "channel_name": d.get("channel_name") or d.get("name") or d.get("Title",""),
                    "epg_channel_id": d.get("epg_channel_id") or d.get("xmltv_id",""),
                    "url": d.get("url") or d.get("stream_url") or d.get("link",""),
                    "group_title": d.get("group_title") or d.get("group-title") or d.get("group","")
                })
        else:
            return []
    except Exception as e:
        print(f"[!] Failed to parse {path}: {e}")
    return rows

def flatten_json(o, srcname):
    d = {}
    if isinstance(o, dict):
        for k,v in o.items():
            if isinstance(v, (dict,list)): continue
            d[k]=v
    d["source_file"]=srcname
    d.setdefault("tvg_id", d.get("tvg-id",""))
    d.setdefault("tvg_name", d.get("tvg-name",""))
    d.setdefault("channel_name", d.get("name",""))
    d.setdefault("epg_channel_id", d.get("xmltv_id",""))
    d.setdefault("url", d.get("url",""))
    d.setdefault("group_title", d.get("group",""))
    return d

def main():
    ap = argparse.ArgumentParser(description="Harvest channel IDs from mixed inputs.")
    ap.add_argument("--inbox", default="data/raw/inbox", help="Primary inbox folder to scan")
    ap.add_argument("--also", action="append", default=[], help="Additional folders to scan")
    ap.add_argument("--move-processed", action="store_true", help="Move successfully processed files to data/raw/Processed/<timestamp>")
    ap.add_argument("--out-csv", default=None, help="Optional output CSV path")
    args = ap.parse_args()

    root = Path(".")
    inbox = root / args.inbox
    folders = [inbox] + [root/Path(p) for p in args.also]
    exts = {".m3u",".m3u8",".xml",".gz",".csv",".txt",".json",".jsonl",".xls",".xlsx"}
    files = []
    for f in folders:
        if f.exists():
            for p in f.rglob("*"):
                if p.is_file() and p.suffix.lower() in exts:
                    files.append(p)

    all_rows = []
    for p in files:
        rows = harvest_file(p)
        for r in rows:
            # choose canonical slug if we have any id-like value
            slug = r.get("tvg_id") or r.get("epg_channel_id") or r.get("channel_name") or r.get("tvg_name")
            slug = str(slug or "").strip()
            r["cs_channel_id"] = slug.lower().replace(" ","-") if slug else ""
            r["cs_channel_numeric"] = derive_numeric_id(r["cs_channel_id"]) if r["cs_channel_id"] else 0
        all_rows.extend(rows)

    stamp = now_stamp()
    outdir = Path("data/processed/registry")
    outdir.mkdir(parents=True, exist_ok=True)
    out_csv = Path(args.out_csv) if args.out_csv else outdir / f"channel_registry_{stamp}.csv"

    # write CSV
    cols = ["source_file","url","channel_name","tvg_name","tvg_id","epg_channel_id",
            "group_title","cs_channel_id","cs_channel_numeric"]
    with out_csv.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=cols)
        w.writeheader()
        for r in all_rows:
            w.writerow({c: r.get(c,"") for c in cols})
    print(f"[✓] Registry CSV: {out_csv}  ({len(all_rows)} rows)")

    # move processed
    if args.move_processed:
        proc = Path("data/raw/Processed") / stamp
        proc.mkdir(parents=True, exist_ok=True)
        for p in files:
            rel = p.relative_to(root)
            dest = proc / rel.name
            try:
                shutil.move(str(p), str(dest))
            except Exception as e:
                print(f"[!] Move failed {p} -> {dest}: {e}")

if __name__ == "__main__":
    main()
'@ | Set-Content -Encoding UTF8 (Join-Path $proj "scripts\harvest_channel_ids.py")

# --- OPTIONAL cross-platform runner ---
@'
#!/usr/bin/env python3
import subprocess, sys, os
subprocess.check_call([sys.executable, "-m", "venv", ".venv"])
pip = os.path.join(".venv","Scripts","pip.exe") if os.name=="nt" else ".venv/bin/pip"
subprocess.check_call([pip, "install", "-r", "requirements.txt"])
print("Venv ready. Next:\n  python .\\scripts\\harvest_channel_ids.py --inbox .\\data\\raw\\inbox --also .\\data\\raw\\ChannelStudio --move-processed")
'@ | Set-Content -Encoding UTF8 (Join-Path $proj "scripts\setup_env.py")

# --- finish: create venv unless disabled ---
Set-Location $proj
if (-not $NoVenv) {
  python -m venv .venv
  .\.venv\Scripts\pip install -r requirements.txt
  Write-Host "Virtual env ready."
}
Write-Host "`nDone. Project scaffolded at $proj"
3.2 Cross platform option scaffold_channelstudio.py
# C:\Users\Lenovo\PROJECTS\scaffold_channelstudio.py
# Thin wrapper that just invokes the PowerShell logic on Windows
import os, sys, subprocess, platform, textwrap, pathlib

ROOT = r"C:\Users\Lenovo\PROJECTS"
NAME = "IPTV-ChannelStudio"
ps1 = os.path.join(ROOT, "scaffold_channelstudio.ps1")

if platform.system()=="Windows":
    subprocess.check_call(["powershell","-ExecutionPolicy","Bypass","-File", ps1, "-Root", ROOT, "-Name", NAME])
else:
    print("On Linux/macOS, create the same folders and run scripts/setup_env.py inside the project.")
