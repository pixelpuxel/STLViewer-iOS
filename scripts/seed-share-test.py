"""Seed a real STL in Files on a running simulator, without importing it.

Usage: python3 scripts/seed-share-test.py SIMULATOR_UUID
The app must already be installed from a simulator build with signing enabled.
"""
from pathlib import Path
import json
import subprocess
import sys

if len(sys.argv) != 2:
    raise SystemExit(__doc__)
r = subprocess.run(['xcrun', 'simctl', 'get_app_container', sys.argv[1],
                    'info.schreiber.stlviewer', 'data'],
                   check=True, capture_output=True, text=True, timeout=30)
container = Path(r.stdout.strip())
content = b'solid ShareQA\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 20 0 0\nvertex 0 20 0\nendloop\nendfacet\nendsolid ShareQA\n'
fixture = container / 'Documents/Senden-an-Test.stl'
if fixture.exists() and fixture.read_bytes() != content:
    raise SystemExit('Existing file differs; refusing to overwrite it.')
fixture.parent.mkdir(exist_ok=True)
if not fixture.exists():
    fixture.write_bytes(content)
library = container / 'Documents/Modelle'
print(json.dumps({'fixture': fixture.name, 'bytes': len(content),
                  'alreadyImported': len(list(library.rglob(fixture.name)))}, indent=2))
