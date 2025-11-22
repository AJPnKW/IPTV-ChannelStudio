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
