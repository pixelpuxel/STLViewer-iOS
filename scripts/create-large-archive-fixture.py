"""Synthetic, small ZIP with >1 GB declared/real expanded contents.
Only the 257 MB model XML is needed; its geometry is exactly one coloured face.
Unused G-code must never be inflated merely to show this model.
"""
from pathlib import Path
import zipfile
root=Path(__file__).resolve().parents[1]
path=root/'STLViewerTests/SlicingFixtures/Large-Streaming.3mf'
with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as archive:
 with archive.open('3D/3dmodel.model','w') as stream:
  stream.write(b'<model unit="millimeter"><resources>')
  comment=b'<!--'+b' '*(65536-8)+b'-->\n'
  for _ in range(257*16):stream.write(comment)
  stream.write(b'<basematerials id="7"><base displaycolor="#FF2255"/></basematerials><object id="1" pid="7"><mesh><vertices><vertex x="0" y="0" z="0"/><vertex x="20" y="0" z="0"/><vertex x="0" y="15" z="0"/></vertices><triangles><triangle v1="0" v2="1" v3="2"/></triangles></mesh></object></resources><build><item objectid="1"/></build></model>')
 with archive.open('Metadata/unused_plate.gcode','w') as stream:
  chunk=b'; unused alternate plate data\n'*32768
  for _ in range(900):stream.write(chunk)
print('SYNTHETIC_LARGE_ARCHIVE_BYTES='+str(path.stat().st_size))
