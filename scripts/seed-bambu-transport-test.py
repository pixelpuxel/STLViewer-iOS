"""Seed a synthetic sliced archive for UI tests; never dispatch this fixture."""
from pathlib import Path
import hashlib,json,subprocess,sys,zipfile
container=Path(subprocess.check_output(['xcrun','simctl','get_app_container',sys.argv[1],'info.schreiber.stlviewer','data'],text=True).strip())
folder=container/'Documents/Modelle/Transport-QA';folder.mkdir(parents=True,exist_ok=True)
code=b'M83\nG90\nG0 X0 Y0 Z0.2\n; FEATURE: Outer wall\nG1 X20 Y0 E1\nG1 X20 Y20 E1\nG1 X0 Y20 E1\nG1 X0 Y0 E1\n'
settings={'printer_model':'Bambu Lab X1 Carbon','curr_bed_type':'Textured PEI Plate','nozzle_diameter':['0.4'],'filament_type':['PLA'],'filament_colour':['#FF4050']}
with zipfile.ZipFile(folder/'Transport-Test.3mf','w',zipfile.ZIP_DEFLATED) as z:
 z.writestr('3D/3dmodel.model','<model xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><resources/><build/></model>')
 z.writestr('Metadata/project_settings.config',json.dumps(settings))
 z.writestr('Metadata/model_settings.config','<config><plate><metadata key="plater_id" value="1"/><metadata key="gcode_file" value="Metadata/plate_1.gcode"/></plate></config>')
 z.writestr('Metadata/slice_info.config','<config><plate><metadata key="index" value="1"/><filament id="1" type="PLA" color="#FF4050"/></plate></config>')
 z.writestr('Metadata/plate_1.gcode',code)
 z.writestr('Metadata/plate_1.gcode.md5',hashlib.md5(code).hexdigest())
print('Seeded synthetic sliced Bambu transport fixture.')
