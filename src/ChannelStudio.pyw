#!/usr/bin/env python3
# -*- coding: utf-8 -*-
from __future__ import annotations
import sys, subprocess, threading, time, json, webbrowser
from pathlib import Path
from typing import List

from PySide6 import QtCore, QtWidgets
from PySide6.QtWidgets import (
    QApplication, QWidget, QVBoxLayout, QHBoxLayout, QPushButton, QTextEdit,
    QFileDialog, QLabel, QLineEdit, QTableWidget, QTableWidgetItem, QMenuBar,
    QMessageBox, QDialog, QFormLayout, QDialogButtonBox
)
from PySide6.QtGui import QTextCursor

# lazy yaml/pandas
try:
    import yaml
except Exception:
    yaml = None
try:
    import pandas as pd
except Exception:
    pd = None

REPO_ROOT = Path(__file__).resolve().parents[1]

def load_ui_strings():
    p = REPO_ROOT / 'src' / 'gui' / 'ui_strings.json'
    try: return json.loads(p.read_text(encoding='utf-8'))
    except Exception: return {}

def load_yaml(path: Path) -> dict:
    if yaml and path.exists():
        try: return yaml.safe_load(path.read_text(encoding='utf-8')) or {}
        except Exception: return {}
    return {}

def save_yaml(path: Path, data: dict):
    if not yaml: return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(yaml.safe_dump(data, sort_keys=False, allow_unicode=True), encoding='utf-8')

class Runner(QtCore.QObject):
    line = QtCore.Signal(str)
    done = QtCore.Signal(int)
    def run_proc(self, args: List[str], cwd: Path|None=None):
        def _work():
            try:
                p = subprocess.Popen(args, cwd=str(cwd) if cwd else None,
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                    text=True, encoding='utf-8')
                for ln in p.stdout: self.line.emit(ln.rstrip('\n'))
                p.wait(); self.done.emit(p.returncode or 0)
            except Exception as e:
                self.line.emit(f"[!] Error: {e}"); self.done.emit(1)
        threading.Thread(target=_work, daemon=True).start()

class SettingsDialog(QDialog):
    def __init__(self, parent=None):
        super().__init__(parent); self.setWindowTitle('Settings')
        self.resize(520, 240)
        self.cfg_path = REPO_ROOT / 'channelstudio.yaml'
        self.cfg = load_yaml(self.cfg_path)

        form = QFormLayout(self)
        def v(key, default): return ','.join(self.cfg.get(key, default))
        self.countries = QLineEdit(v('countries',['US','CA','GB','AU','NZ']))
        self.languages = QLineEdit(v('languages',['en']))
        self.exclude  = QLineEdit(','.join(self.cfg.get('exclude_groups',['Sports','Religious','Cultural/Ethnic'])))
        self.name_style = QLineEdit(self.cfg.get('name_style','network-first'))

        form.addRow('Countries (comma list):', self.countries)
        form.addRow('Languages (comma list):', self.languages)
        form.addRow('Exclude groups (comma list):', self.exclude)
        form.addRow('Name style (network-first|callsign-first):', self.name_style)

        bb = QDialogButtonBox(QDialogButtonBox.Save|QDialogButtonBox.Cancel)
        bb.accepted.connect(self.do_save); bb.rejected.connect(self.reject)
        form.addRow(bb)

    def do_save(self):
        def split(s): return [x.strip() for x in s.split(',') if x.strip()]
        self.cfg['countries'] = split(self.countries.text())
        self.cfg['languages'] = split(self.languages.text())
        self.cfg['exclude_groups'] = split(self.exclude.text())
        self.cfg['name_style'] = (self.name_style.text().strip() or 'network-first')
        save_yaml(self.cfg_path, self.cfg)
        self.accept()

class SimpleMapDialog(QDialog):
    """Tiny editor for configs/names.csv or configs/groups.yaml"""
    def __init__(self, mode='names', parent=None):
        super().__init__(parent)
        self.mode = mode
        self.setWindowTitle('Name Normalizer' if mode=='names' else 'Group Manager')
        self.resize(640, 420)
        v = QVBoxLayout(self)
        self.table = QTableWidget(0, 2); v.addWidget(self.table,1)
        self.table.setHorizontalHeaderLabels(['raw', 'normalized'])
        btns = QHBoxLayout(); v.addLayout(btns)
        bAdd = QPushButton('Add'); bSave=QPushButton('Save'); bCancel=QPushButton('Close')
        btns.addWidget(bAdd); btns.addStretch(1); btns.addWidget(bSave); btns.addWidget(bCancel)
        bAdd.clicked.connect(self.add_row); bSave.clicked.connect(self.save); bCancel.clicked.connect(self.reject)
        self.load()

    def load(self):
        if self.mode=='names':
            p = REPO_ROOT/'configs'/'names.csv'
            rows=[]
            if p.exists():
                import csv
                with p.open('r', encoding='utf-8') as f:
                    for r in csv.DictReader(f):
                        rows.append((r.get('raw_name',''), r.get('normalized_name','')))
            self.table.setRowCount(len(rows))
            for i,(a,b) in enumerate(rows):
                self.table.setItem(i,0,QTableWidgetItem(a)); self.table.setItem(i,1,QTableWidgetItem(b))
        else:
            p = REPO_ROOT/'configs'/'groups.yaml'
            mp = {}
            if p.exists() and yaml:
                mp = yaml.safe_load(p.read_text(encoding='utf-8')) or {}
            rows = list(mp.items())
            self.table.setRowCount(len(rows))
            for i,(a,b) in enumerate(rows):
                self.table.setItem(i,0,QTableWidgetItem(a)); self.table.setItem(i,1,QTableWidgetItem(b))

    def add_row(self):
        r = self.table.rowCount(); self.table.insertRow(r)
        self.table.setItem(r,0,QTableWidgetItem('')); self.table.setItem(r,1,QTableWidgetItem(''))

    def save(self):
        if self.mode=='names':
            p = REPO_ROOT/'configs'/'names.csv'
            import csv
            with p.open('w', encoding='utf-8', newline='') as f:
                w = csv.writer(f); w.writerow(['raw_name','normalized_name'])
                for r in range(self.table.rowCount()):
                    a = self.table.item(r,0).text() if self.table.item(r,0) else ''
                    b = self.table.item(r,1).text() if self.table.item(r,1) else ''
                    if a or b: w.writerow([a,b])
        else:
            p = REPO_ROOT/'configs'/'groups.yaml'
            mp={}
            for r in range(self.table.rowCount()):
                a = self.table.item(r,0).text() if self.table.item(r,0) else ''
                b = self.table.item(r,1).text() if self.table.item(r,1) else ''
                if a: mp[a]=b or a
            if yaml:
                p.write_text(yaml.safe_dump(mp, sort_keys=True, allow_unicode=True), encoding='utf-8')
        QMessageBox.information(self, 'Saved', 'Changes written.')

class StudioUI(QWidget):
    def __init__(self):
        super().__init__()
        self.labels = load_ui_strings()
        self.setWindowTitle(self.labels.get('app_title','IPTV ChannelStudio'))
        self.setMinimumSize(1000, 720)

        self.python = sys.executable
        # menu
        mb = QMenuBar(self)
        mTools = mb.addMenu('Tools')
        actPortal = mTools.addAction(self.labels.get('open_portal','Open Portal'))
        actSettings = mTools.addAction(self.labels.get('settings','Settings'))
        mTools.addSeparator()
        actGroups = mTools.addAction(self.labels.get('group_manager','Group Manager'))
        actNames  = mTools.addAction(self.labels.get('name_normalizer','Name Normalizer'))

        # controls
        self.btnHarvest = QPushButton(self.labels.get('harvest','Collect'))
        self.btnFilter  = QPushButton(self.labels.get('filter','Filter'))
        self.btnBuild   = QPushButton(self.labels.get('build','Build'))
        self.btnCompare = QPushButton(self.labels.get('compare','Compare'))
        self.btnPipeline= QPushButton(self.labels.get('pipeline','Run all'))
        for b in (self.btnHarvest,self.btnFilter,self.btnBuild,self.btnCompare,self.btnPipeline):
            b.setMinimumHeight(36)

        self.outPlaylist = QLineEdit(str(REPO_ROOT / "outputs" / "playlists" / "curated.m3u"))
        self.btnPickOut  = QPushButton("…"); self.btnPickOut.setFixedWidth(36)

        self.table = QTableWidget(0, 6)
        self.table.setHorizontalHeaderLabels(["channel_name","tvg_id","epg_channel_id","group_title","country","language"])
        self.table.horizontalHeader().setStretchLastSection(True)

        self.log = QTextEdit(); self.log.setReadOnly(True); self.log.setLineWrapMode(QTextEdit.NoWrap)

        # layout
        v = QVBoxLayout(self)
        v.setMenuBar(mb)
        row = QHBoxLayout()
        for b in (self.btnHarvest,self.btnFilter,self.btnBuild,self.btnCompare)
        self.btnEpgAide = QtWidgets.QPushButton('EPG Aide'):
            row.addWidget(b)
        row.addStretch(1); row.addWidget(self.btnPipeline)
        v.addLayout(row)

        prow = QHBoxLayout()
        prow.addWidget(QLabel(self.labels.get('playlist_out','Playlist Output')+':')); prow.addWidget(self.outPlaylist,1); prow.addWidget(self.btnPickOut)
        v.addLayout(prow)

        v.addWidget(QLabel(self.labels.get('preview_title','Preview (first rows)')+':'))
        v.addWidget(self.table,2)
        v.addWidget(QLabel(self.labels.get('log_title','Activity')+':'))
        v.addWidget(self.log,3)

        # runner
        self.runner = Runner(); self.runner.line.connect(self.on_line); self.runner.done.connect(self.on_done)

        # signals
        self.btnHarvest.clicked.connect(self.do_harvest)
        self.btnFilter.clicked.connect(self.do_filter)
        self.btnBuild .clicked.connect(self.do_build)
        self.btnCompare.clicked.connect(self.do_compare)
        self.btnEpgAide.clicked.connect(self.do_epg_aide)
        self.btnPipeline.clicked.connect(self.do_pipeline)
        self.btnPickOut.clicked.connect(self.pick_out)
        actSettings.triggered.connect(self.open_settings)
        actPortal  .triggered.connect(self.open_portal)
        actGroups  .triggered.connect(lambda: SimpleMapDialog('groups', self).exec())
        actNames   .triggered.connect(lambda: SimpleMapDialog('names',  self).exec())

        QtCore.QTimer.singleShot(600, self.refresh_preview)

    # helpers
    def append_log(self, txt: str):
        self.log.append(txt); self.log.moveCursor(QTextCursor.End)

    def find_latest_curated(self) -> Path|None:
        p = REPO_ROOT / "data" / "processed" / "registry" / "curated"
        if not p.exists(): return None
        cs = sorted(p.glob("curated_registry_*.csv"), key=lambda x: x.stat().st_mtime, reverse=True)
        return cs[0] if cs else None

    def refresh_preview(self):
        csv_path = self.find_latest_curated()
        if not csv_path or not pd: return
        try:
            df = pd.read_csv(csv_path)
            cols = [c for c in ["channel_name","tvg_id","epg_channel_id","group_title","country","language"] if c in df.columns]
            df = df[cols].head(250)
            self.table.setRowCount(len(df)); self.table.setColumnCount(len(cols)); self.table.setHorizontalHeaderLabels(cols)
            for r, row in df.iterrows():
                for c, col in enumerate(cols):
                    self.table.setItem(r,c, QTableWidgetItem(str(row.get(col,''))))
        except Exception as e:
            self.append_log(f"[!] Preview error: {e}")

    def run(self, args: List[str]):
        self.log.clear(); self.append_log(" ".join(args))
        self.runner.run_proc(args, cwd=REPO_ROOT)

    # actions
    def do_harvest(self):
        self.run([sys.executable, str(REPO_ROOT/'src'/'harvest_channel_ids.py')])

    def do_filter(self):
        self.run([sys.executable, str(REPO_ROOT/'src'/'filter_registry.py')])

    def do_build(self):
        # let builder write timestamped curated_YYYYMMDD_HHMM.m3u
        self.run([sys.executable, str(REPO_ROOT/'src'/'build_playlist.py')])

    def do_epg_aide(self):
        # Use current playlist path; prompt if missing
        m3u = Path(self.outPlaylist.text().strip() or str(REPO_ROOT / 'outputs' / 'playlists' / 'curated.m3u'))
        if not m3u.exists():
            self.append_log(f'[!] Playlist not found: {m3u}. Build it first or pick a file.')
            return
        # read EPG presets from channelstudio.yaml (if any), else let user pick
        epg_list = []
        try:
            import yaml
            cfg = yaml.safe_load((REPO_ROOT / 'channelstudio.yaml').read_text(encoding='utf-8')) or {}
            epg_list = cfg.get('epg_presets', []) or []
        except Exception:
            pass
        if not epg_list:
            from PySide6.QtWidgets import QFileDialog
            epg_paths, _ = QFileDialog.getOpenFileNames(self, 'Pick EPG files (xml/xml.gz)', str(REPO_ROOT), 'XMLTV (*.xml *.gz)')
            epg_list = epg_paths
        if not epg_list:
            self.append_log('[!] No EPG sources selected.')
            return
        args = [self.python, str(REPO_ROOT/'src'/'epg_aide.py'), '--m3u', str(m3u)]
        for e in epg_list: args += ['--epg', str(e)]
        args += ['--write-sticky']
        self.run(args)

    def do_compare(self):
        m3u = Path(self.outPlaylist.text().strip() or str(REPO_ROOT / "outputs" / "playlists" / "curated.m3u"))
        ps1 = REPO_ROOT / 'compare.ps1'
        if ps1.exists():
            self.run(['powershell','-ExecutionPolicy','Bypass','-File',str(ps1),'-M3U',str(m3u)])
        else:
            self.run([sys.executable, str(REPO_ROOT/'src'/'epg_compare.py'),'--m3u',str(m3u)])

    def do_pipeline(self):
        ps1 = REPO_ROOT / 'pipeline.ps1'
        if ps1.exists():
            self.run(['powershell','-ExecutionPolicy','Bypass','-File',str(ps1)])
        else:
            # fallback
            self.do_harvest(); time.sleep(0.2)
            self.do_filter(); time.sleep(0.2)
            self.do_build()

    def pick_out(self):
        fn, _ = QFileDialog.getSaveFileName(self, "Playlist Output", str(self.outPlaylist.text()), "M3U (*.m3u)")
        if fn: self.outPlaylist.setText(fn)

    def open_settings(self):
        dlg = SettingsDialog(self)
        if dlg.exec(): self.append_log("[i] Settings saved.")

    def open_portal(self):
        py = REPO_ROOT/'src'/'portal.py'
        if py.exists():
            subprocess.Popen([sys.executable, str(py)], cwd=str(REPO_ROOT))
        else:
            webbrowser.open_new_tab((REPO_ROOT/'portal'/'index.html').as_uri())

    # callbacks
    def on_line(self, text: str): self.append_log(text)
    def on_done(self, code: int):
        self.append_log(f"\n[exit code {code}]")
        self.refresh_preview()

def main():
    app = QApplication(sys.argv); ui = StudioUI(); ui.show(); sys.exit(app.exec())

if __name__ == '__main__': main()


