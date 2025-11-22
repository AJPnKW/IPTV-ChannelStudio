from __future__ import annotations
import webbrowser, html
from pathlib import Path
from datetime import datetime

SECTIONS = [
    ('Playlists', 'outputs/playlists', ['.m3u']),
    ('EPG (filtered)', 'outputs/epg', ['.xml', '.gz']),
    ('Reports', 'outputs/reports', ['.csv', '.txt']),
    ('Curated registries', 'data/processed/registry/curated', ['.csv']),
    ('Logs', 'logs', ['.log', '.txt'])
]

def list_files(root: Path, rel: str, exts: list[str]) -> list[tuple[str,str,str]]:
    base = root / rel
    items = []
    if not base.exists(): return items
    for p in sorted(base.rglob('*'), key=lambda x: x.stat().st_mtime, reverse=True):
        if p.is_file() and (p.suffix.lower() in exts or "".join(p.suffixes).lower().endswith(tuple(exts))):
            relp = p.relative_to(root).as_posix()
            ts = datetime.fromtimestamp(p.stat().st_mtime).strftime('%Y-%m-%d %H:%M')
            items.append((p.name, relp, ts))
    return items[:50]

def render(root: Path) -> str:
    cards = []
    for title, rel, exts in SECTIONS:
        files = list_files(root, rel, exts)
        lis = '\n'.join(f'<li><a href="../{html.escape(path)}">{html.escape(name)}</a> <span class="badge">{html.escape(ts)}</span></li>' for name, path, ts in files) or '<li><small>None yet</small></li>'
        cards.append(f'<div class="card"><h2>{html.escape(title)}</h2><ul>{lis}</ul></div>')
    grid = '<div class="grid">' + "\n".join(cards) + '</div>'
    return grid

def main():
    root = Path(__file__).resolve().parents[1]
    portal = root / 'portal' / 'index.html'
    html_txt = portal.read_text(encoding='utf-8')
    new = html_txt.replace('<div id="content">Generating… run <code>python src/portal.py</code> to refresh.</div>',
                           '<div id="content">' + render(root) + '</div>')
    portal.write_text(new, encoding='utf-8')
    webbrowser.open_new_tab((portal).as_uri())

if __name__ == '__main__':
    main()

