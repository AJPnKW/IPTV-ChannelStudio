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
self.nameStyle = QtWidgets.QComboBox(); self.nameStyle.addItems(['network_first','callsign_first'])
self.nameStyle.setCurrentText(str(cfg.get('name_style','network_first')))
self.dedupeBox = QtWidgets.QCheckBox('Enable auto‑prune duplicates'); self.dedupeBox.setChecked(bool(cfg.get('dedupe',{}).get('enable', True))))
self.nameStyle = QtWidgets.QComboBox(); self.nameStyle.addItems(['network_first','callsign_first'])
self.nameStyle.setCurrentText(str(cfg.get('name_style','network_first')))
self.dedupeBox = QtWidgets.QCheckBox('Enable auto‑prune duplicates'); self.dedupeBox.setChecked(bool(cfg.get('dedupe',{}).get('enable', True))))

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
        return {
  'countries': sel_c or ['US','CA'],
  'languages': sel_l or ['en'],
  'exclude_groups': excl,
  'epg_presets': epg,
  'name_style': self.nameStyle.currentText(),
  'dedupe': {'enable': self.dedupeBox.isChecked(), 'key_order': ['tvg_id','epg_channel_id','channel_name'],
             'prefer_groups': ['Broadcast','News','Entertainment']}
}

    @staticmethod
    def edit(parent=None)->bool:
        dlg = SettingsDialog(parent)
        if dlg.exec() == QtWidgets.QDialog.Accepted:
            save_cfg(dlg.get_values())
            return True
        return False


