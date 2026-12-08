"""Compile and inspect representative local Bambu projects and sliced plates.

Optional arguments replace the default fixture list. Original files are read only.
A documented geometry resource limit is reported separately from parser errors.
"""
from pathlib import Path
import json
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
base = root.parent / 'Exports/DruckWerk/T-Stuecke-2026-11-04'
files = [base / 'T-Stueck-X1C-Standardfarben.3mf',
         base / 'T-Stueck-X1C-Standardfarben-sortiert.3mf']
for name in ['kurz-rot-schwarz-03', 'kurz-weiss-schwarz-02',
             'lang-pink-weiss-01', 'kurz-schwarz-08']:
    folder = base / 'Einzelplatten' / name
    files += [folder / f'T-Stueck-{name}-{kind}.3mf'
              for kind in ['Projekt', 'Gesliced']]
files += [root.parent / 'Exports/DruckWerk/SnapKey-2026-11-04/Gesliced' /
          f'SnapKey-25-{color}.3mf'
          for color in ['rot-schwarz', 'pink-weiss', 'schwarz', 'weiss-schwarz']]
if len(sys.argv) > 1:
    files = [Path(p).resolve() for p in sys.argv[1:]]
missing = [p.name for p in files if not p.is_file()]
if missing:
    raise SystemExit('Missing local fixtures: ' + ', '.join(missing))
(root / 'build').mkdir(exist_ok=True)
sources = ['Archive', 'Model', 'GCode', 'ThreeMF', 'PaintSelector', 'SharedImport']
subprocess.run(['xcrun', 'swiftc', '-O', '-import-objc-header', 'STLViewer/Bridge.h',
                '-lz', *[f'STLViewer/{name}.swift' for name in sources],
                'scripts/VerifyBambuCorpus.swift', '-o', 'build/verify-bambu-corpus'],
               cwd=root, check=True)
subprocess.run(['build/verify-bambu-corpus', *map(str, files)], cwd=root, check=True)
