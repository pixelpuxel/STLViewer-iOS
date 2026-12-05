"""Seed a synthetic multi-plate 3MF into an installed QA app's local library."""
from pathlib import Path
import subprocess,sys,zipfile
container=Path(subprocess.check_output(['xcrun','simctl','get_app_container',sys.argv[1],'info.schreiber.stlviewer','data'],text=True).strip())
folder=container/'Documents/Modelle/Support-QA';folder.mkdir(parents=True,exist_ok=True)
model='<model unit="millimeter"><resources><object id="1" type="model"><mesh><vertices><vertex x="0" y="0" z="0"/><vertex x="20" y="0" z="0"/><vertex x="0" y="20" z="0"/></vertices><triangles><triangle v1="0" v2="1" v3="2"/></triangles></mesh></object></resources><build><item objectid="1"/></build></model>'
code='M83\nG1 X0 Y0 Z0.2\n; FEATURE: Outer wall\nG1 X60 E1\nG1 Y60 E1\nG1 X0 E1\nG1 Y0 E1\n; FEATURE: Support\n' + ''.join(f'G1 X{x} Y10 E1\nG1 X{x} Y50 E1\n' for x in range(10,55,5)) + '; FEATURE: Outer wall\nG1 X0 Y0 Z0.4 E1\nG1 X60 E1\nG1 Y60 E1\nG1 X0 E1\nG1 Y0 E1\n'
with zipfile.ZipFile(folder/'Stuetzen-Test.3mf','w',zipfile.ZIP_DEFLATED) as z:
    z.writestr('3D/3dmodel.model',model)
    z.writestr('Metadata/plate_1.gcode',code)
    z.writestr('Metadata/plate_2.gcode',code.replace('X60','X80'))
print('Seeded synthetic support/export QA fixture.')
