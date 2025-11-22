<#  apply_batch7.ps1
    Batch 7: GUI Settings (country/language/exclude groups),
             Group Manager, Name Normalizer, config persistence.
    Run from repo root.
#>
$ErrorActionPreference='Stop'
$ROOT = Convert-Path .

function Ensure-Dir([string]$p){
  $d = Join-Path $ROOT $p
  if(!(Test-Path $d)){ New-Item -ItemType Directory -Path $d | Out-Null }
  $d
}
function W([string]$rel,[string]$txt){
  $f   = Join-Path $ROOT $rel
  $dir = Split-Path $f -Parent
  if($dir){ if(!(Test-Path $dir)){ New-Item -ItemType Directory -Path $dir | Out-Null } }
  Set-Content -Path $f -Value $txt -Encoding UTF8
}
function WM([string]$rel,[string]$txt){ if(!(Test-Path (Join-Path $ROOT $rel))){ W $rel $txt } }

# --- Defaults --------------------------------------------------------------
WM "channelstudio.yaml" @"
countries: [US, CA, GB, AU, NZ]
languages: [en]
exclude_groups: ["Sports","Religious","Cultural/Ethnic"]
epg_presets: []
"@

Ensure-Dir "data/processed/translations"
WM "data/processed/translations/groups.yaml" @"
# group remaps (left -> right)
# Example:
# 'AMC UK': 'AMC (UK)'
"@
WM "data/processed/translations/names.csv" "old_name,new_name`n"
WM "data/processed/translations/sticky_ids.csv" "tvg_id,epg_channel_id,source`n"

# --- Utils: config manager -------------------------------------------------
W "src/utils/config_manager.py" @"
from __future__ import annotations
from pathlib import Path
import yaml

ROOT = Path(__file__).resolve().parents[2]
CFG  = ROOT / 'channelstudio.yaml'

DEFAULT = {
  'countries': ['US','CA','GB','AU','NZ'],
  'languages': ['en'],
  'exclude_groups': ['Sports','Religious','Cultural/Ethnic'],
  'epg_presets': []
}

def load_cfg()->dict:
    if CFG.exists():
        try:
            data = yaml.safe_load(CFG.read_text(encoding='utf-8')) or {}
            return {**DEFAULT, **data}
        except Exception:
            return DEFAULT.copy()
    return DEFAULT.copy()

def save_cfg(d:dict):
    for k,v in DEFAULT.items():
        d.setdefault(k, v)
    CFG.write_text(yaml.safe_dump(d, sort_keys=True, allow_unicode=True), encoding='utf-8')
"@

# --- Settings dialog -------------------------------------------------------
W "src/settings_dialog.py" @"
from __future__ import annotations
from pathlib import Path
from PySide6 import QtWidgets, QtCore
from utils.config_manager import load_cfg, save_cfg

COUNTRY_CHOICES = ['US','CA','GB','AU','NZ','IE']  # +IE handy
LANG_CHOICES    = ['en','fr','es']                # keep minimal; editable via YAML if needed

class SettingsDialog(QtWidgets.QDialog):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setWindowTitle('Settings')
        self.setMinimumWidth(480)
        cfg = load_cfg()

        # Multi-select lists
        self.countries = QtWidgets.QListWidget()
        self.countries.setSelectionMode(QtWidgets.QAbstractItemView.MultiSelection)
        for c in COUNTRY_CHOICES:
            it = QtWidgets.QListWidgetItem(c); self.countries.addItem(it)
            if c in cfg.get('countries',[]): it.setSelected(True)

        self.languages = QtWidgets.QListWidget()
        self.languages.setSelectionMode(QtWidgets.QAbstractItemView.MultiSelection)
        for l in LANG_CHOICES:
            it = QtWidgets.QListWidgetItem(l); self.languages.addItem(it)
            if l in cfg.get('languages',[]): it.setSelected(True)

        self.exclude = QtWidgets.QLineEdit(','.join(cfg.get('exclude_groups',[])))
        self.epg = QtWidgets.QLineEdit(','.join(cfg.get('epg_presets',[])))

        form = QtWidgets.QFormLayout()
        form.addRow('Countries', self.countries)
        form.addRow('Languages', self.languages)
        form.addRow('Exclude Groups (comma‑sep)', self.exclude)
        form.addRow('EPG Presets (comma‑sep URLs/paths)', self.epg)

        btns = QtWidgets.QDialogButtonBox(QtWidgets.QDialogButtonBox.Save|QtWidgets.QDialogButtonBox.Cancel)
        btns.accepted.connect(self.accept); btns.rejected.connect(self.reject)

        v = QtWidgets.QVBoxLayout(self); v.addLayout(form); v.addWidget(btns)

    def get_values(self)->dict:
        sel_c = [i.text() for i in self.countries.selectedItems()]
        sel_l = [i.text() for i in self.languages.selectedItems()]
        excl  = [x.strip() for x in self.exclude.text().split(',') if x.strip()]
        epg   = [x.strip() for x in self.epg.text().split(',') if x.strip()]
        return {'countries':sel_c or ['US','CA'],
                'languages':sel_l or ['en'],
                'exclude_groups':excl,
                'epg_presets':epg}

    @staticmethod
    def edit(parent=None)->bool:
        dlg = SettingsDialog(parent)
        if dlg.exec() == QtWidgets.QDialog.Accepted:
            save_cfg(dlg.get_values())
            return True
        return False
"@

# --- Group Manager dialog --------------------------------------------------
W "src/group_manager.py" @"
from __future__ import annotations
from pathlib import Path
from PySide6 import QtWidgets
import yaml

ROOT = Path(__file__).resolve().parents[1]
MAPF = ROOT.parent/'data'/'processed'/'translations'/'groups.yaml'

class GroupManager(QtWidgets.QDialog):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setWindowTitle('Group Manager')
        self.setMinimumSize(560, 440)
        self.text = QtWidgets.QPlainTextEdit()
        self.text.setPlaceholderText("# 'From': 'To'")

        cur = {}
        if MAPF.exists():
            try:
                cur = yaml.safe_load(MAPF.read_text(encoding='utf-8')) or {}
            except Exception:
                cur = {}
        # pretty dump
        self.text.setPlainText(yaml.safe_dump(cur, allow_unicode=True, sort_keys=True))

        btns = QtWidgets.QDialogButtonBox(QtWidgets.QDialogButtonBox.Save|QtWidgets.QDialogButtonBox.Cancel)
        btns.accepted.connect(self.save); btns.rejected.connect(self.reject)

        v = QtWidgets.QVBoxLayout(self); v.addWidget(self.text,1); v.addWidget(btns)

    def save(self):
        try:
            data = yaml.safe_load(self.text.toPlainText()) or {}
            MAPF.parent.mkdir(parents=True, exist_ok=True)
            MAPF.write_text(yaml.safe_dump(data, allow_unicode=True, sort_keys=True), encoding='utf-8')
            self.accept()
        except Exception as e:
            QtWidgets.QMessageBox.critical(self, 'Save error', str(e))

    @staticmethod
    def open_dialog(parent=None)->bool:
        return GroupManager(parent).exec() == QtWidgets.QDialog.Accepted
"@

# --- Name Normalizer dialog ------------------------------------------------
W "src/name_normalizer.py" @"
from __future__ import annotations
from pathlib import Path
from PySide6 import QtWidgets
import csv

ROOT = Path(__file__).resolve().parents[1]
CSVF = ROOT.parent/'data'/'processed'/'translations'/'names.csv'

class NameNormalizer(QtWidgets.QDialog):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setWindowTitle('Name Normalizer')
        self.setMinimumSize(560, 440)
        self.table = QtWidgets.QTableWidget(0,2)
        self.table.setHorizontalHeaderLabels(['old_name','new_name'])
        self.table.horizontalHeader().setStretchLastSection(True)

        rows=[]
        if CSVF.exists():
            with CSVF.open('r',encoding='utf-8',newline='') as f:
                r=csv.DictReader(f)
                for row in r:
                    rows.append((row.get('old_name',''), row.get('new_name','')))
        self.table.setRowCount(len(rows))
        for i,(a,b) in enumerate(rows):
            self.table.setItem(i,0, QtWidgets.QTableWidgetItem(a))
            self.table.setItem(i,1, QtWidgets.QTableWidgetItem(b))

        addBtn = QtWidgets.QPushButton('Add Row')
        addBtn.clicked.connect(self.add_row)

        btns = QtWidgets.QDialogButtonBox(QtWidgets.QDialogButtonBox.Save|QtWidgets.QDialogButtonBox.Cancel)
        btns.accepted.connect(self.save); btns.rejected.connect(self.reject)

        v = QtWidgets.QVBoxLayout(self)
        v.addWidget(self.table,1)
        v.addWidget(addBtn,0)
        v.addWidget(btns,0)

    def add_row(self):
        r = self.table.rowCount()
        self.table.insertRow(r)
        self.table.setItem(r,0, QtWidgets.QTableWidgetItem(''))
        self.table.setItem(r,1, QtWidgets.QTableWidgetItem(''))

    def save(self):
        CSVF.parent.mkdir(parents=True, exist_ok=True)
        with CSVF.open('w',encoding='utf-8',newline='') as f:
            w=csv.writer(f); w.writerow(['old_name','new_name'])
            for r in range(self.table.rowCount()):
                a = self.table.item(r,0).text() if self.table.item(r,0) else ''
                b = self.table.item(r,1).text() if self.table.item(r,1) else ''
                if a.strip():
                    w.writerow([a.strip(), b.strip()])
        self.accept()

    @staticmethod
    def open_dialog(parent=None)->bool:
        return NameNormalizer(parent).exec() == QtWidgets.QDialog.Accepted
"@

# --- Patch ChannelStudio.pyw (menu + actions) ------------------------------
$gui = Join-Path $ROOT "src\ChannelStudio.pyw"
if (!(Test-Path $gui)) {
  Write-Host "[!] src\ChannelStudio.pyw not found. Skipping GUI patch." -ForegroundColor Yellow
} else {
  $c = Get-Content $gui -Raw

  if ($c -notmatch "SettingsDialog") {
    $c = $c -replace "from PySide6 import QtCore, QtWidgets",
      "from PySide6 import QtCore, QtWidgets`nfrom settings_dialog import SettingsDialog`nfrom group_manager import GroupManager`nfrom name_normalizer import NameNormalizer"
  }
  if ($c -notmatch "menuBar") {
    # Inject a simple menu bar with Settings/Groups/Names
    $c = $c -replace "self.setMinimumSize\(.*\)\s*\n",
@"
self.setMinimumSize(980, 700)

# Menu
menubar = QtWidgets.QMenuBar(self)
mSettings = menubar.addMenu('Settings')
actPrefs  = mSettings.addAction('Preferences…')
actGroups = mSettings.addAction('Group Manager…')
actNames  = mSettings.addAction('Name Normalizer…')
actPrefs.triggered.connect(self.open_settings)
actGroups.triggered.connect(self.open_groups)
actNames.triggered.connect(self.open_names)
layout = QtWidgets.QVBoxLayout(self)
layout.setMenuBar(menubar)
"@
    # Also replace later v = QVBoxLayout(self) usage
    $c = $c -replace "v = QVBoxLayout\(self\)", "v = layout"
  }
  if ($c -notmatch "def open_settings") {
$c += @"

    # Settings & managers
    def open_settings(self):
        if SettingsDialog.edit(self):
            self.append_log('[i] Settings saved to channelstudio.yaml.')

    def open_groups(self):
        if GroupManager.open_dialog(self):
            self.append_log('[i] Group mappings saved.')

    def open_names(self):
        if NameNormalizer.open_dialog(self):
            self.append_log('[i] Name mappings saved.')
"@
  }
  Set-Content $gui $c -Encoding UTF8
  Write-Host "[✓] GUI patched with Settings + Managers."
}

# --- Update filter_registry.py to use settings + translations --------------
$filter = Join-Path $ROOT "src\filter_registry.py"
if (Test-Path $filter) {
  $f = Get-Content $filter -Raw
  if ($f -notmatch "config_manager") {
    $f = $f -replace "from pathlib import Path",
      "from pathlib import Path`nfrom utils.config_manager import load_cfg"
    $f = $f -replace "def main\(\):",
@"
def main():
    import argparse, csv
    ap=argparse.ArgumentParser()
    ap.add_argument('--in', dest='inp', required=True)
    ap.add_argument('--out', dest='outp', default='')
    args=ap.parse_args()

    cfg = load_cfg()
    want_countries = set([x.upper() for x in cfg.get('countries',[])])
    want_langs     = set([x.lower() for x in cfg.get('languages',[])])
    excl_groups    = set(cfg.get('exclude_groups',[]))

    from pathlib import Path
    import pandas as pd, yaml, csv

    inp = Path(args.inp)
    outp= Path(args.outp) if args.outp else (inp.parent/'curated'/('curated_'+inp.name))

    df = pd.read_csv(inp)
    # normalize blanks
    for col in ['country','language','group_title','channel_name','tvg_id']:
        if col in df.columns: df[col] = df[col].fillna('')

    # Apply name mappings
    import csv
    names_csv = Path(__file__).resolve().parents[1]/'data'/'processed'/'translations'/'names.csv'
    if names_csv.exists():
        m={}
        with names_csv.open('r',encoding='utf-8',newline='') as f:
            r=csv.DictReader(f)
            for row in r:
                a=(row.get('old_name') or '').strip()
                b=(row.get('new_name') or '').strip()
                if a and b: m[a]=b
        if 'channel_name' in df.columns:
            df['channel_name'] = df['channel_name'].apply(lambda x: m.get(x, x))

    # Apply group mappings
    import yaml
    groups_yaml = Path(__file__).resolve().parents[1]/'data'/'processed'/'translations'/'groups.yaml'
    gmap = {}
    if groups_yaml.exists():
        try: gmap = yaml.safe_load(groups_yaml.read_text(encoding='utf-8')) or {}
        except Exception: gmap = {}
    if 'group_title' in df.columns:
        df['group_title'] = df['group_title'].apply(lambda x: gmap.get(x, x))

    # Filter by country/language
    if 'country' in df.columns and want_countries:
        df = df[df['country'].str.upper().isin(want_countries)]
    if 'language' in df.columns and want_langs:
        df = df[df['language'].str.lower().isin(want_langs)]

    # Exclude groups
    if 'group_title' in df.columns and excl_groups:
        df = df[~df['group_title'].isin(excl_groups)]

    outp.parent.mkdir(parents=True, exist_ok=True)
    df.to_csv(outp, index=False, encoding='utf-8')
    print(f'[✓] Curated registry: {outp}  (rows: {len(df)})')
"@
    Set-Content $filter $f -Encoding UTF8
    Write-Host "[✓] filter_registry.py updated to use settings + translations."
  } else {
    Write-Host "[i] filter_registry.py already patched."
  }
} else {
  Write-Host "[!] src\filter_registry.py not found."
}

Write-Host "`n[✓] Batch 7 applied."
Write-Host "Open GUI → menu 'Settings' to pick Countries/Languages/Exclude Groups."
Write-Host "Use 'Group Manager' and 'Name Normalizer' to maintain translations."
