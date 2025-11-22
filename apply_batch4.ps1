<#  apply_batch4.ps1
    Batch 4: GUI Settings, Group/Name/Sticky managers, logs, timestamped outputs, portal hooks.
    Run from repo root:  powershell -ExecutionPolicy Bypass -File .\apply_batch4.ps1
#>

$ErrorActionPreference = 'Stop'
$root = Convert-Path .
function Ensure-Dir([string]$p){ $full = Join-Path $root $p; if(!(Test-Path $full)){ New-Item -ItemType Directory -Path $full | Out-Null }; return $full }
function Write-Text([string]$rel,[string]$content){ $dest = Join-Path $root $rel; Ensure-Dir ([System.IO.Path]::GetDirectoryName($dest) -replace [System.Text.RegularExpressions.Regex]::Escape($root+'\\'),''); Set-Content -Path $dest -Value $content -Encoding UTF8 }
function Write-IfMissing([string]$rel,[string]$content){ $dest = Join-Path $root $rel; if(!(Test-Path $dest)){ Write-Text $rel $content } }

# --- Folders --------------------------------------------------------------
Ensure-Dir "src"
Ensure-Dir "src\utils"
Ensure-Dir "configs"
Ensure-Dir "logs"
Ensure-Dir "outputs\playlists"
Ensure-Dir "outputs\reports"
Ensure-Dir "outputs\epg"
Ensure-Dir "data\raw\inbox"
Ensure-Dir "data\raw\Processed"
Ensure-Dir "data\processed\epg"
Ensure-Dir "data\processed\registry\curated"
Ensure-Dir "data\processed\translations"
Ensure-Dir "portal"

# --- Configs & samples ----------------------------------------------------
Write-IfMissing "channelstudio.yaml" @"
# ChannelStudio runtime configuration
countries: [US, CA, GB, AU, NZ]
languages: [en]
exclude_groups: ["Sports","Religious","Cultural/Ethnic"]
name_style: "network-first"     # or "callsign-first"
auto_prune_duplicates: true
epg_urls:
  - https://epg.pw/xmltv/epg_US.xml.gz
sticky_ids_csv: data/processed/translations/sticky_ids.csv
groups_yaml:    configs/groups.yaml
names_csv:      configs/names.csv
logs_dir:       logs
"@

Write-IfMissing "configs/groups.yaml" @"
# Map incoming group labels to normalized groups
# left: source label  right: normalized
News: News
Movies: Movies
Entertainment: Entertainment
Kids: Kids
Documentary: Documentary
General: General
"@

Write-IfMissing "configs/names.csv" @"
source_name,normalized_name
CBC Toronto (CBLT),CBC (Toronto)
ABC 7 WABC,ABC (WABC)
"@

Write-IfMissing "data/processed/translations/sticky_ids.csv" @"
tvg_id,epg_channel_id,notes
cbc.toronto.ca,cbc.ca,manual align
"@

Write-IfMissing "logs/README.txt" "Runtime logs will appear here (one file per operation and a rolling GUI log)."

# --- Utils: config + translations + logger --------------------------------
Write-Text "src/utils/config_manager.py" @"
from __future__ import annotations
import yaml, os
from pathlib import Path
DEFAULTS = {
  "countries":["US","CA","GB","AU","NZ"],
  "languages":["en"],
  "exclude_groups":["Sports","Religious","Cultural/Ethnic"],
  "name_style":"network-first",
  "auto_prune_duplicates": True,
  "epg_urls":["https://epg.pw/xmltv/epg_US.xml.gz"],
  "sticky_ids_csv":"data/processed/translations/sticky_ids.csv",
  "groups_yaml":"configs/groups.yaml",
  "names_csv":"configs/names.csv",
  "logs_dir":"logs",
}
def load_cfg(repo_root: Path) -> dict:
    p = repo_root / "channelstudio.yaml"
    if p.exists():
        with p.open("r", encoding="utf-8") as f:
            data = yaml.safe_load(f) or {}
    else:
        data = {}
    # merge defaults
    merged = {**DEFAULTS, **(data or {})}
    return merged
def save_cfg(repo_root: Path, cfg: dict)->None:
    p = repo_root / "channelstudio.yaml"
    with p.open("w", encoding="utf-8") as f:
        yaml.safe_dump(cfg, f, sort_keys=False, allow_unicode=True)
"@

Write-Text "src/utils/translation_manager.py" @"
from __future__ import annotations
from pathlib import Path
import csv, yaml
class Translations:
    def __init__(self, groups_yaml: Path, names_csv: Path, sticky_csv: Path):
        self.groups = {}
        self.names = {}
        self.sticky = {}
        self._groups_yaml = groups_yaml
        self._names_csv = names_csv
        self._sticky_csv = sticky_csv
        self.reload()
    def reload(self):
        # groups
        if self._groups_yaml.exists():
            self.groups = yaml.safe_load(self._groups_yaml.read_text(encoding='utf-8')) or {}
        # names
        self.names = {}
        if self._names_csv.exists():
            with self._names_csv.open("r", encoding="utf-8", newline="") as f:
                for row in csv.DictReader(f):
                    self.names[(row.get("source_name","") or "").strip()] = (row.get("normalized_name","") or "").strip()
        # sticky
        self.sticky = {}
        if self._sticky_csv.exists():
            with self._sticky_csv.open("r", encoding="utf-8", newline="") as f:
                for row in csv.DictReader(f):
                    tvg_id=(row.get("tvg_id","") or "").strip()
                    epg   =(row.get("epg_channel_id","") or "").strip()
                    if tvg_id: self.sticky[tvg_id]=epg
    def save_groups(self, mapping: dict):
        import yaml
        with self._groups_yaml.open("w", encoding="utf-8") as f:
            yaml.safe_dump(mapping, f, sort_keys=True, allow_unicode=True)
        self.groups = mapping
    def save_names(self, rows: list[tuple[str,str]]):
        with self._names_csv.open("w", encoding="utf-8", newline="") as f:
            w=csv.writer(f); w.writerow(["source_name","normalized_name"]); w.writerows(rows)
        self.names = {a:b for a,b in rows}
    def save_sticky(self, rows: list[tuple[str,str,str]]):
        with self._sticky_csv.open("w", encoding="utf-8", newline="") as f:
            w=csv.writer(f); w.writerow(["tvg_id","epg_channel_id","notes"]); w.writerows(rows)
        self.sticky = {t:e for (t,e,_) in rows if t}
"@

Write-Text "src/utils/logger.py" @"
from __future__ import annotations
from pathlib import Path
from datetime import datetime
class Logger:
    def __init__(self, log_dir: Path, base_name: str):
        self.log_dir = log_dir; self.base = base_name
        self.log_dir.mkdir(parents=True, exist_ok=True)
        ts = datetime.now().strftime('%Y%m%d_%H%M%S')
        self.path = self.log_dir / f'{self.base}_{ts}.log'
    def write(self, msg: str):
        self.path.write_text(self.path.read_text(encoding='utf-8')+msg+'\n' if self.path.exists() else msg+'\n', encoding='utf-8')
"@

# --- GUI (ChannelStudio.pyw) ----------------------------------------------
Write-Text "src/ChannelStudio.pyw" @"
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
\"\"\"
ChannelStudio.pyw — GUI with Settings, Group/Name/Sticky managers, logs, timestamped outputs.
Run: python .\\src\\ChannelStudio.pyw
\"\"\"
from __future__ import annotations
import sys, subprocess, threading, time, csv, os, webbrowser
from pathlib import Path
from datetime import datetime

from PySide6 import QtCore, QtWidgets, QtGui
from PySide6.QtCore import Qt

from utils.config_manager import load_cfg, save_cfg
from utils.translation_manager import Translations
from utils.logger import Logger

REPO_ROOT = Path(__file__).resolve().parents[1]

def tsfile(stem: str, ext: str, folder: Path) -> Path:
    return folder / f\"{stem}_{datetime.now().strftime('%Y%m%d_%H%M')}.{ext}\"

class Runner(QtCore.QObject):
    line = QtCore.Signal(str); done = QtCore.Signal(int)
    def run_proc(self, args: list[str], cwd: Path | None = None):
        def _work():
            try:
                p = subprocess.Popen(args, cwd=str(cwd) if cwd else None,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     text=True, encoding=\"utf-8\")
                for ln in p.stdout: self.line.emit(ln.rstrip(\"\\n\"))
                p.wait(); self.done.emit(p.returncode or 0)
            except Exception as e:
                self.line.emit(f\"[!] Error: {e}\"); self.done.emit(1)
        threading.Thread(target=_work, daemon=True).start()

# ---- Editors (Groups / Names / Sticky) -----------------------------------
class SimpleTableEditor(QtWidgets.QDialog):
    def __init__(self, title: str, headers: list[str], rows: list[list[str]]):
        super().__init__(); self.setWindowTitle(title); self.resize(700, 420)
        self.table = QtWidgets.QTableWidget(len(rows), len(headers)); self.table.setHorizontalHeaderLabels(headers)
        for r,row in enumerate(rows):
            for c,val in enumerate(row):
                self.table.setItem(r,c,QtWidgets.QTableWidgetItem(val))
        self.table.horizontalHeader().setStretchLastSection(True)
        btnAdd = QtWidgets.QPushButton(\"Add Row\"); btnDel = QtWidgets.QPushButton(\"Delete Row\")
        btnOk = QtWidgets.QPushButton(\"Save\"); btnCancel = QtWidgets.QPushButton(\"Cancel\")
        btnOk.clicked.connect(self.accept); btnCancel.clicked.connect(self.reject)
        btnAdd.clicked.connect(self.add_row); btnDel.clicked.connect(self.del_row)
        hl = QtWidgets.QHBoxLayout(); hl.addWidget(btnAdd); hl.addWidget(btnDel); hl.addStretch(1); hl.addWidget(btnOk); hl.addWidget(btnCancel)
        v = QtWidgets.QVBoxLayout(self); v.addWidget(self.table); v.addLayout(hl)
    def add_row(self):
        r = self.table.rowCount(); self.table.insertRow(r)
        for c in range(self.table.columnCount()): self.table.setItem(r,c,QtWidgets.QTableWidgetItem(\"\")) 
    def del_row(self):
        r = self.table.currentRow()
        if r >= 0: self.table.removeRow(r)
    def values(self)->list[list[str]]:
        out=[]
        for r in range(self.table.rowCount()):
            out.append([self.table.item(r,c).text() if self.table.item(r,c) else \"\" for c in range(self.table.columnCount())])
        return out

# ---- Main UI --------------------------------------------------------------
class StudioUI(QtWidgets.QWidget):
    def __init__(self):
        super().__init__(); self.setWindowTitle(\"IPTV ChannelStudio\"); self.resize(1100, 760)
        self.cfg = load_cfg(REPO_ROOT)
        self.tr = Translations(REPO_ROOT/self.cfg['groups_yaml'], REPO_ROOT/self.cfg['names_csv'], REPO_ROOT/self.cfg['sticky_ids_csv'])
        self.python = sys.executable
        self.gui_logger = Logger(REPO_ROOT/ (self.cfg.get('logs_dir') or 'logs'), 'gui')

        # Top toolbar
        self.btnHarvest=QtWidgets.QPushButton(\"1) Harvest\")
        self.btnFilter =QtWidgets.QPushButton(\"2) Filter\")
        self.btnBuild  =QtWidgets.QPushButton(\"3) Build\")
        self.btnCompare=QtWidgets.QPushButton(\"4) EPG Compare\")
        self.btnPipeline=QtWidgets.QPushButton(\"Run Pipeline\")
        self.btnPortal =QtWidgets.QPushButton(\"Open Portal\")
        self.btnRefreshPortal =QtWidgets.QPushButton(\"Refresh Portal\")
        for b in (self.btnHarvest,self.btnFilter,self.btnBuild,self.btnCompare,self.btnPipeline,self.btnPortal,self.btnRefreshPortal):
            b.setMinimumHeight(34)

        tool = QtWidgets.QHBoxLayout()
        for b in (self.btnHarvest,self.btnFilter,self.btnBuild,self.btnCompare): tool.addWidget(b)
        tool.addStretch(1); tool.addWidget(self.btnPipeline); tool.addWidget(self.btnPortal); tool.addWidget(self.btnRefreshPortal)

        # Settings panel
        gb = QtWidgets.QGroupBox(\"Settings\"); gl = QtWidgets.QGridLayout(gb)
        # Countries
        self.countryChecks={}
        row=0; gl.addWidget(QtWidgets.QLabel(\"Countries:\"), row,0)
        cwrap=QtWidgets.QHBoxLayout(); 
        for code in [\"US\",\"CA\",\"GB\",\"AU\",\"NZ\"]:
            cb=QtWidgets.QCheckBox(code); cb.setChecked(code in self.cfg['countries']); self.countryChecks[code]=cb; cwrap.addWidget(cb)
        cw=QtWidgets.QWidget(); cw.setLayout(cwrap); gl.addWidget(cw,row,1)
        # Language
        row+=1; gl.addWidget(QtWidgets.QLabel(\"Languages:\"),row,0)
        self.langEdit=QtWidgets.QLineEdit(\",\".join(self.cfg['languages'])); gl.addWidget(self.langEdit,row,1)
        # Exclude groups
        row+=1; gl.addWidget(QtWidgets.QLabel(\"Exclude Groups:\"),row,0)
        self.exclEdit=QtWidgets.QLineEdit(\",\".join(self.cfg['exclude_groups'])); gl.addWidget(self.exclEdit,row,1)
        # Name style
        row+=1; gl.addWidget(QtWidgets.QLabel(\"Name Style:\"),row,0)
        self.nameStyle=QtWidgets.QComboBox(); self.nameStyle.addItems([\"network-first\",\"callsign-first\"])
        self.nameStyle.setCurrentText(self.cfg['name_style']); gl.addWidget(self.nameStyle,row,1)
        # Auto prune
        row+=1; self.autoPrune=QtWidgets.QCheckBox(\"Auto-prune duplicates\"); self.autoPrune.setChecked(bool(self.cfg.get('auto_prune_duplicates',True)))
        gl.addWidget(self.autoPrune,row,1,1,1)
        # Save settings
        row+=1; self.btnSaveCfg=QtWidgets.QPushButton(\"Save Settings\"); gl.addWidget(self.btnSaveCfg,row,1)

        # Managers
        mgr = QtWidgets.QHBoxLayout()
        self.btnGroups = QtWidgets.QPushButton(\"Group Manager\")
        self.btnNames  = QtWidgets.QPushButton(\"Name Normalizer\")
        self.btnSticky = QtWidgets.QPushButton(\"Sticky IDs\")
        for b in (self.btnGroups,self.btnNames,self.btnSticky): b.setMinimumHeight(32); mgr.addWidget(b)
        mgr.addStretch(1)

        # Outputs
        outBox = QtWidgets.QGroupBox(\"Playlist Output\"); ol=QtWidgets.QHBoxLayout(outBox)
        default_out = tsfile(\"curated\",\"m3u\", REPO_ROOT/\"outputs\"/\"playlists\")
        self.outPath=QtWidgets.QLineEdit(str(default_out)); self.btnPickOut=QtWidgets.QPushButton(\"…\"); self.btnOpenOut=QtWidgets.QPushButton(\"Open folder\")
        self.btnPickOut.setFixedWidth(36); ol.addWidget(self.outPath,1); ol.addWidget(self.btnPickOut); ol.addWidget(self.btnOpenOut)

        # Center: preview + stats
        self.table = QtWidgets.QTableWidget(0,6); self.table.setHorizontalHeaderLabels([\"channel_name\",\"tvg_id\",\"epg_channel_id\",\"group_title\",\"country\",\"language\"])
        self.table.horizontalHeader().setStretchLastSection(True)
        self.stats = QtWidgets.QLabel(\"Ready.\"); self.stats.setStyleSheet(\"color:#4a4;\")

        # Log
        self.log = QtWidgets.QTextEdit(); self.log.setReadOnly(True); self.log.setLineWrapMode(QtWidgets.QTextEdit.NoWrap)

        # Layout
        v = QtWidgets.QVBoxLayout(self)
        v.addLayout(tool); v.addWidget(gb); v.addLayout(mgr); v.addWidget(outBox)
        v.addWidget(QtWidgets.QLabel(\"Curated Preview (first rows):\")); v.addWidget(self.table,2)
        v.addWidget(self.stats); v.addWidget(QtWidgets.QLabel(\"Log:\")); v.addWidget(self.log,3)

        # Wire
        self.runner=Runner(); self.runner.line.connect(self.on_line); self.runner.done.connect(self.on_done)
        self.btnSaveCfg.clicked.connect(self.save_cfg_clicked)
        self.btnGroups.clicked.connect(self.edit_groups)
        self.btnNames.clicked.connect(self.edit_names)
        self.btnSticky.clicked.connect(self.edit_sticky)
        self.btnPickOut.clicked.connect(self.pick_out); self.btnOpenOut.clicked.connect(lambda: os.startfile(str(Path(self.outPath.text()).parent)))
        self.btnPortal.clicked.connect(self.open_portal); self.btnRefreshPortal.clicked.connect(self.refresh_portal)

        self.btnHarvest.clicked.connect(self.do_harvest)
        self.btnFilter.clicked.connect(self.do_filter)
        self.btnBuild.clicked.connect(self.do_build)
        self.btnCompare.clicked.connect(self.do_compare)
        self.btnPipeline.clicked.connect(self.do_pipeline)

        QtCore.QTimer.singleShot(600, self.refresh_preview)

    # --- helpers
    def append_log(self, txt: str):
        self.log.append(txt)
        self.log.moveCursor(QtGui.QTextCursor.End)

    def save_cfg_clicked(self):
        cfg = load_cfg(REPO_ROOT)
        cfg['countries']=[c for c,cb in self.countryChecks.items() if cb.isChecked()]
        cfg['languages']=[s.strip() for s in self.langEdit.text().split(',') if s.strip()]
        cfg['exclude_groups']=[s.strip() for s in self.exclEdit.text().split(',') if s.strip()]
        cfg['name_style']=self.nameStyle.currentText()
        cfg['auto_prune_duplicates']=self.autoPrune.isChecked()
        save_cfg(REPO_ROOT,cfg)
        self.cfg = cfg
        self.append_log(\"[✓] Settings saved.\")

    def refresh_preview(self):
        import pandas as pd
        cur = sorted((REPO_ROOT/\"data\"/\"processed\"/\"registry\"/\"curated\").glob(\"curated_registry_*.csv\"), key=lambda p:p.stat().st_mtime, reverse=True)
        if not cur: return
        try:
            df = pd.read_csv(cur[0]); cols=[c for c in [\"channel_name\",\"tvg_id\",\"epg_channel_id\",\"group_title\",\"country\",\"language\"] if c in df.columns]
            df=df[cols].head(250); self.table.setRowCount(len(df)); self.table.setColumnCount(len(cols)); self.table.setHorizontalHeaderLabels(cols)
            for r,row in df.iterrows():
                for c,cl in enumerate(cols): self.table.setItem(r,c,QtWidgets.QTableWidgetItem(str(row.get(cl,\"\"))))
        except Exception as e:
            self.append_log(f\"[!] Preview error: {e}\")

    def run(self, args: list[str]):
        self.log.clear(); self.append_log(\" \".join(args)); self.gui_logger.write(\"RUN \" + \" \".join(args))
        self.runner.run_proc(args, cwd=REPO_ROOT)

    # --- managers
    def edit_groups(self):
        m=self.tr.groups or {}
        rows=[[k,str(v)] for k,v in sorted(m.items())]
        dlg=SimpleTableEditor(\"Group Manager\",[\"source_label\",\"normalized_group\"],rows)
        if dlg.exec()==QtWidgets.QDialog.Accepted:
            vals=dlg.values()
            mapping={a:b for a,b in vals if a}
            self.tr.save_groups(mapping)
            self.append_log(\"[✓] groups.yaml updated.\")

    def edit_names(self):
        rows=[[a,b] for a,b in sorted(self.tr.names.items())]
        dlg=SimpleTableEditor(\"Name Normalizer\",[\"source_name\",\"normalized_name\"],rows)
        if dlg.exec()==QtWidgets.QDialog.Accepted:
            vals=dlg.values()
            self.tr.save_names([(a,b) for a,b in vals if a])
            self.append_log(\"[✓] names.csv updated.\")

    def edit_sticky(self):
        rows=[]
        for tvg,epg in self.tr.sticky.items(): rows.append([tvg,epg,\"\"])
        dlg=SimpleTableEditor(\"Sticky IDs\",[\"tvg_id\",\"epg_channel_id\",\"notes\"],rows)
        if dlg.exec()==QtWidgets.QDialog.Accepted:
            vals=dlg.values()
            self.tr.save_sticky([(a,b,(c or \"\")) for a,b,c in vals if a])
            self.append_log(\"[✓] sticky_ids.csv updated.\")

    # --- actions
    def do_harvest(self):
        out = REPO_ROOT/\"data\"/\"processed\"/\"registry\"/f\"channel_registry_{datetime.now().strftime('%Y%m%d_%H%M')}.csv\"
        self.run([self.python, str(REPO_ROOT/\"src\"/\"harvest_channel_ids.py\"), \"--out\", str(out)])

    def do_filter(self):
        latest = sorted((REPO_ROOT/\"data\"/\"processed\"/\"registry\").glob(\"channel_registry_*.csv\"), key=lambda p:p.stat().st_mtime, reverse=True)
        if not latest: self.append_log(\"[!] No harvested registry. Run Harvest first.\"); return
        self.run([self.python, str(REPO_ROOT/\"src\"/\"filter_registry.py\"), \"--in\", str(latest[0])])

    def do_build(self):
        cur = sorted((REPO_ROOT/\"data\"/\"processed\"/\"registry\"/\"curated\").glob(\"curated_registry_*.csv\"), key=lambda p:p.stat().st_mtime, reverse=True)
        if not cur: self.append_log(\"[!] No curated registry. Run Filter first.\"); return
        out = Path(self.outPath.text().strip()) if self.outPath.text().strip() else tsfile(\"curated\",\"m3u\", REPO_ROOT/\"outputs\"/\"playlists\")
        self.run([self.python, str(REPO_ROOT/\"src\"/\"build_playlist.py\"), \"--in\", str(cur[0]), \"--out\", str(out)])

    def do_compare(self):
        m3u = Path(self.outPath.text().strip())
        if not m3u.exists(): self.append_log(f\"[!] Playlist not found: {m3u}\"); return
        # Compare using python script directly (reads epg from YAML or CLI)
        args=[self.python, str(REPO_ROOT/\"src\"/\"epg_compare.py\"), \"--m3u\", str(m3u)]
        self.run(args)

    def do_pipeline(self):
        ps1 = REPO_ROOT/\"pipeline.ps1\"
        if ps1.exists(): self.run([\"powershell\",\"-ExecutionPolicy\",\"Bypass\",\"-File\",str(ps1)])
        else: self.append_log(\"[!] pipeline.ps1 not found.\")

    def on_line(self, text: str):
        self.append_log(text)
        # quick epg stats if line hints a report path
        if text.strip().startswith(\"[✓] Report:\"):
            try:
                rp = Path(text.split(\":\",1)[1].strip())
                # very small summary (matches/missing) by reading first lines
                if rp.exists():
                    import pandas as pd
                    df=pd.read_csv(rp)
                    total=len(df); matched=(df['match_type']!='missing').sum() if 'match_type' in df.columns else 0
                    self.stats.setText(f\"Match: {matched}/{total}\")
            except Exception: pass

    def on_done(self, code: int):
        self.append_log(f\"\\n[exit code {code}]\")
        self.refresh_preview()

    def pick_out(self):
        fn,_=QtWidgets.QFileDialog.getSaveFileName(self,\"Playlist Output\",str(self.outPath.text() or REPO_ROOT/\"outputs\"/\"playlists\"),\"M3U (*.m3u)\")
        if fn: self.outPath.setText(fn)

    def open_portal(self):
        p = REPO_ROOT/\"portal\"/\"index.html\"
        if p.exists(): webbrowser.open(p.as_uri())
        else: self.append_log(\"[!] portal/index.html not found.\")

    def refresh_portal(self):
        py = REPO_ROOT/\"src\"/\"portal.py\"
        if py.exists(): self.run([self.python, str(py)])
        else: self.append_log(\"[!] src/portal.py not found.\")

def main():
    app=QtWidgets.QApplication(sys.argv); ui=StudioUI(); ui.show(); sys.exit(app.exec())

if __name__==\"__main__\": main()
"@

# --- Minimal portal generator ---------------------------------------------
Write-IfMissing "src/portal.py" @"
from pathlib import Path
from datetime import datetime
import html
ROOT = Path(__file__).resolve().parents[1]
def linkify(p: Path)->str:
    rel = p.relative_to(ROOT).as_posix()
    return f'<li><a href="" onclick=""window.open(\"file:///{p.as_posix()}\");return false;"">{html.escape(rel)}</a></li>'
def section(title, items):
    return f'<h2>{html.escape(title)}</h2><ul>' + ''.join(items) + '</ul>'
def main():
    out = ROOT/'portal'/'index.html'; out.parent.mkdir(parents=True, exist_ok=True)
    playlists = sorted((ROOT/'outputs'/'playlists').glob('*.m3u'), key=lambda p:p.stat().st_mtime, reverse=True)
    reports   = sorted((ROOT/'outputs'/'reports').glob('*.csv'), key=lambda p:p.stat().st_mtime, reverse=True)
    epg       = sorted((ROOT/'outputs'/'epg').glob('*.xml*'), key=lambda p:p.stat().st_mtime, reverse=True)
    logs      = sorted((ROOT/'logs').glob('*.log'), key=lambda p:p.stat().st_mtime, reverse=True)
    html_doc = f'''<!doctype html><meta charset="utf-8"><title>IPTV Channel Studio Portal</title>
    <style>body{{font:14px system-ui;margin:24px}} h1{{margin:0 0 8px}} h2{{margin:18px 0 6px}}
    .hint{{color:#666}} ul{{margin:8px 0 18px}} a{{text-decoration:none}}</style>
    <h1>📺 IPTV Channel Studio Portal</h1>
    <div class="hint">Generated {datetime.now().strftime('%Y-%m-%d %H:%M')}</div>
    {section('Playlists', [linkify(p) for p in playlists[:40]])}
    {section('Reports',   [linkify(p) for p in reports[:40]])}
    {section('EPG Files', [linkify(p) for p in epg[:40]])}
    {section('Logs',      [linkify(p) for p in logs[:40]])}
    '''
    out.write_text(html_doc, encoding='utf-8')
if __name__ == '__main__': main()
"@

# --- Launcher --------------------------------------------------------------
Write-Text "Launch-ChannelStudio.bat" @"
@echo off
cd /d %~dp0
if not exist .venv\Scripts\python.exe (
  echo [!] Please create/activate .venv and install requirements.
  exit /b 1
)
.\.venv\Scripts\python.exe .\src\ChannelStudio.pyw
"@

# --- Done -----------------------------------------------------------------
Write-IfMissing "README_UI.md" @"
# ChannelStudio GUI (Batch 4)
- Settings pane: Countries, Languages, Exclude Groups, Name Style, Auto-prune.
- Managers: Groups (configs/groups.yaml), Names (configs/names.csv), Sticky IDs (data/processed/translations/sticky_ids.csv).
- Timestamped default playlist outputs.
- Portal: \`src/portal.py\` generates \`portal/index.html\`.
- Logs: per-run GUI logs in \`logs\`.
"@

Write-Host "`n[✓] Batch 4 applied. Next:"
Write-Host "1) Activate venv and ensure PySide6 installed."
Write-Host "2) Run:    python .\src\ChannelStudio.pyw"
Write-Host "3) (Optional) Generate portal now:  python .\src\portal.py"
