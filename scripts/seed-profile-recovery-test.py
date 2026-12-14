"""Seed a real native X2D package with its synthetic original for UI regression.
No account, network module or physical printer is used.
"""
from pathlib import Path
import hashlib,json,shutil,struct,subprocess,sys,uuid
root=Path(__file__).resolve().parents[1];device=sys.argv[1]
container=Path(subprocess.check_output(['xcrun','simctl','get_app_container',device,'info.schreiber.stlviewer','data'],text=True).strip())
folder=container/'Documents/Modelle'/('Profile-Recovery-QA-'+uuid.uuid4().hex[:8]);hidden=folder/'.transport';original=hidden/'source/Profilwechsel-Test.stl'
original.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(root/'STLViewerTests/SlicingFixtures/STL-Slicing-Test.stl',original)
code=folder/'Profilwechsel-Test-Platte-1.gcode'
fields=[original,root/'STLViewer/SlicingProfiles/bambu-lab-x2d-0-4-nozzle.json',0,code,folder,'Textured PEI Plate','{}',0]
wire=b''.join(struct.pack('<I',len(str(x).encode()))+str(x).encode() for x in fields)
worker=root/'build/native-package-smoke/native-slice'
result=subprocess.run(['xcrun','simctl','spawn','--standalone',device,str(worker),'--worker'],input=wire,capture_output=True,check=True,timeout=90)
status,length=struct.unpack('<II',result.stdout[:8]);assert status==0,result.stdout[8:].decode(errors='replace')
plan=json.loads(result.stdout[8:8+length]);package=Path(plan['package']);config=Path(plan['configuration']);target=hidden/config.name
shutil.move(config,target)
record={'gcode':code.name,'package':package.name,'configuration':target.name,'plate':1,'originalModel':original.name,'originalSHA256':hashlib.sha256(original.read_bytes()).hexdigest(),'sourcePlate':0}
if '--legacy' in sys.argv:
 for key in ['originalModel','originalSHA256','sourcePlate']:record.pop(key,None)
(hidden/'paths.json').write_text(json.dumps(record)+'\n')
print('REAL_X2D_PACKAGE_AND_SYNTHETIC_ORIGINAL_SEEDED=true')
