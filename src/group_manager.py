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
