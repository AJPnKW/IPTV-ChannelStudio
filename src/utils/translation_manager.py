from __future__ import annotations
from pathlib import Path
import csv, yaml

ROOT = Path(__file__).resolve().parents[2]
TX_DIR = ROOT / "data" / "processed" / "translations"

def load_group_map() -> dict[str, list[str]]:
    p = ROOT / "configs" / "groups.yaml"
    if p.exists():
        return yaml.safe_load(p.read_text(encoding="utf-8")) or {}
    return {}

def load_name_map() -> dict[str, str]:
    p = ROOT / "configs" / "names.csv"
    out = {}
    if p.exists():
        with p.open("r", encoding="utf-8", newline="") as f:
            for row in csv.DictReader(f):
                raw = (row.get("raw_name") or "").strip()
                norm = (row.get("normalized_name") or "").strip()
                if raw:
                    out[raw] = norm or raw
    return out
