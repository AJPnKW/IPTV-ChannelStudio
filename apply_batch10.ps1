<#  apply_batch10.ps1
    Batch 10: Portal + rules preview + GUI log tee + Open Portal button.
#>
$ErrorActionPreference='Stop'
$ROOT = Convert-Path .

function Ensure-Dir([string]$rel){ $p = Join-Path $ROOT $rel; if(!(Test-Path $p)){ New-Item -ItemType Directory -Path $p | Out-Null }; return $p }
function W([string]$rel,[string]$txt){ $f=Join-Path $ROOT $rel; $dir=Split-Path $f -Parent; if($dir -and !(Test-Path $dir)){ New-Item -ItemType Directory -Path $dir | Out-Null }; Set-Content -Encoding UTF8 -Path $f -Value $txt }
function Patch-InFile([string]$rel,[scriptblock]$mut){
  $path = Join-Path $ROOT $rel
  if(!(Test-Path $path)){ Write-Host "[!] Missing $rel" -fg Yellow; return }
  $raw = Get-Content $path -Raw
  $new = & $mut $raw
  if($new -ne $raw){ Set-Content -Encoding UTF8 -Path $path -Value $new; Write-Host "[✓] Patched $rel" } else { Write-Host "[i] $rel already up-to-date" }
}

Ensure-Dir "portal"   | Out-Null
Ensure-Dir "logs"     | Out-Null
Ensure-Dir "outputs\reports" | Out-Null

# --- 1) Portal script --------------------------------------------------------
$portal_py = @'
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
portal.py — builds a simple HTML portal page listing key outputs/inputs/logs.
Usage:
  python src/portal.py           # regenerate portal\index.html
  python src/portal.py --open    # regenerate and open in default browser
  python src/portal.py --watch   # regenerate once; page has meta refresh
"""
from __future__ import annotations
import os, sys, time, html, webbrowser
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
OUT  = REPO / "portal" / "index.html"

SECTIONS = [
    ("Playlists", REPO / "outputs" / "playlists", (".m3u", ".m3u8")),
    ("Reports",   REPO / "outputs" / "reports",   (".csv", ".json", ".jsonl")),
    ("EPG",       REPO / "outputs" / "epg",       (".xml", ".xml.gz", ".json")),
    ("Registry (curated)", REPO / "data" / "processed" / "registry" / "curated", (".csv",)),
    ("Registry (all)",     REPO / "data" / "processed" / "registry",             (".csv",)),
    ("Processed EPG",      REPO / "data" / "processed" / "epg",                  (".csv",".json",".xml",".gz")),
    ("Raw Inbox",          REPO / "data" / "raw" / "inbox",                      None),
    ("Raw Processed",      REPO / "data" / "raw" / "Processed",                  None),
    ("Logs",               REPO / "logs",                                        None),
]

def list_files(root: Path, exts):
    if not root.exists(): return []
    files = []
    for p in sorted(root.rglob("*")):
        if p.is_file():
            if exts is None or p.suffix.lower() in exts or any(str(p).lower().endswith(e) for e in (exts or ())):
                files.append(p)
    return files

def rel(p: Path) -> str:
    return str(p.relative_to(REPO)).replace("\\","/")

def build_html() -> str:
    rows = []
    for title, folder, exts in SECTIONS:
        items = list_files(folder, exts)
        if not items:
            rows.append(f"<h2>{html.escape(title)}</h2><p><em>(empty)</em></p>")
            continue
        rows.append(f"<h2>{html.escape(title)}</h2><ul>")
        for f in reversed(sorted(items, key=lambda x: x.stat().st_mtime)):
            mtime = time.strftime("%Y-%m-%d %H:%M", time.localtime(f.stat().st_mtime))
            rows.append(f'<li><a href="../{html.escape(rel(f))}" target="_blank">{html.escape(rel(f))}</a> '
                        f'<span class="mtime">{mtime}</span> '
                        f'<span class="size">{f.stat().st_size:,} B</span></li>')
        rows.append("</ul>")
    body = "\n".join(rows)
    return f"""<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<title>📺 IPTV Channel Studio Portal</title>
<meta http-equiv="refresh" content="30">
<style>
body{{font-family:system-ui,-apple-system,Segoe UI,Roboto,Arial,sans-serif;margin:24px;}}
h1{{margin-top:0}}
h2{{margin:24px 0 8px}}
ul{{margin:0 0 16px 20px}}
li{{margin:2px 0}}
.mtime,.size{{color:#666;margin-left:8px;font-size:.9em}}
.topbar{{display:flex;gap:12px;align-items:center;margin-bottom:12px}}
.topbar a.button{{background:#0b6efd;color:#fff;padding:6px 10px;border-radius:6px;text-decoration:none}}
.note{{color:#555}}
</style>
</head><body>
<div class="topbar">
  <h1>📺 IPTV Channel Studio Portal</h1>
  <a class="button" href="../channelstudio.yaml" target="_blank">Open Config</a>
  <a class="button" href="../logs/app.log" target="_blank">Open App Log</a>
</div>
<p class="note">Auto-refreshes every 30s. Use your file explorer for local paths if the browser blocks some links.</p>
{body}
</body></html>"""

def main():
    html_str = build_html()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(html_str, encoding="utf-8")
    if "--open" in sys.argv:
        webbrowser.open(OUT.as_uri())

if __name__ == "__main__":
    main()
'@
W "src\portal.py" $portal_py
Write-Host "[✓] Wrote src\portal.py"

# --- 2) GUI: add 'Open Portal' button and log tee ----------------------------
Patch-InFile "src\ChannelStudio.pyw" {
param($raw)
# Add imports for logging to file
if($raw -notmatch "from pathlib import Path"):
  $raw = $raw -replace "import sys, subprocess, threading, io, time, glob","import sys, subprocess, threading, io, time, glob, os`nfrom pathlib import Path"
# Ensure logs directory
if($raw -notmatch "LOG_FILE"):
  $raw = $raw -replace "REPO_ROOT = Path\(__file__\)\.resolve\(\)\.parents\[1\]",
"REPO_ROOT = Path(__file__).resolve().parents[1]
LOG_DIR   = REPO_ROOT / 'logs'
LOG_DIR.mkdir(parents=True, exist_ok=True)
LOG_FILE  = LOG_DIR / 'app.log'"
# Add Open Portal button
if($raw -notmatch "btnPortal"):
  $raw = $raw -replace "self\.btnPipeline= QPushButton\(\"Run Full Pipeline\"\)",
"self.btnPipeline= QPushButton(\"Run Full Pipeline\")
        self.btnPortal  = QPushButton(\"Open Portal\")"
  $raw = $raw -replace "top\.addWidget\(self\.btnPipeline\)","top.addWidget(self.btnPipeline); top.addWidget(self.btnPortal)"
  $raw = $raw -replace "self\.btnPipeline\.clicked\.connect\(self\.do_pipeline\)",
"self.btnPipeline.clicked.connect(self.do_pipeline)
        self.btnPortal.clicked.connect(self.do_portal)"
# Tee process output to logs/app.log
if($raw -notmatch "class Runner"):
  return $raw
$raw = $raw -replace "for ln in proc\.stdout:\s+self\.line\.emit\(ln\.rstrip\(\"\\n\"\)\)",
"for ln in proc.stdout:
                    line = ln.rstrip('\\n')
                    try:
                        with open(LOG_FILE, 'a', encoding='utf-8') as lf:
                            lf.write(line + '\\n')
                    except Exception:
                        pass
                    self.line.emit(line)"
# Add do_portal
if($raw -notmatch "def do_portal"):
  $raw = $raw -replace "def do_pipeline\(self\):","""
def do_portal(self):
        self.run([self.python, str(REPO_ROOT / 'src' / 'portal.py'), '--open'])

    def do_pipeline(self):
"""
return $raw
}

# --- 3) Filter: write a rules preview snapshot -------------------------------
Patch-InFile "src\filter_registry.py" {
param($raw)
if($raw -notmatch "rules_preview"):
  # very light-touch: after writing curated CSV, emit a snapshot CSV with main columns
  $raw = $raw -replace "(?s)(#\s*write curated.+?to_csv\(.+?\)\))",
"$1
    # rules preview snapshot
    try:
        import time, os
        prev_cols = [c for c in ['tvg_id','epg_channel_id','channel_name','display_name','group_title','country','language'] if c in curated.columns]
        snap = curated[prev_cols].copy()
        ts = time.strftime('%Y%m%d_%H%M')
        outp = (Path(__file__).resolve().parents[1] / 'outputs' / 'reports' / f'rules_preview_{ts}.csv')
        outp.parent.mkdir(parents=True, exist_ok=True)
        snap.to_csv(outp, index=False, encoding='utf-8')
        print(f'[✓] Rules preview: {outp}')
    except Exception as e:
        print(f'[!] Rules preview failed: {e}')
"
}
return $raw
}

# --- 4) Pipeline: refresh portal after runs ----------------------------------
Patch-InFile "pipeline.ps1" {
param($raw)
if($raw -notmatch "portal\.py"){
  $raw += "`n`n# Regenerate portal`npython .\\src\\portal.py`n"
}
return $raw
}

# --- 5) Initial portal build --------------------------------------------------
& (Join-Path $ROOT "scripts\pythonw.bat") 2>$null | Out-Null  # ignore if missing
python - <<'PY'
from pathlib import Path
import subprocess, sys
root = Path('.').resolve()
p = root/'src'/'portal.py'
if p.exists():
    subprocess.run([sys.executable, str(p)], check=False)
PY

Write-Host "`n[✓] Batch 10 applied:"
Write-Host "  • src/portal.py + portal/index.html generator"
Write-Host "  • GUI: Open Portal button + log tee to logs/app.log"
Write-Host "  • Filter: rules preview CSV under outputs/reports/"
Write-Host "  • pipeline.ps1 regenerates portal at end"
