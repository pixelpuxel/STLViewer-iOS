"""Synthetic, closed triangulated models for on-device slicing QA; no user files."""
from pathlib import Path
import zipfile,json
root=Path(__file__).resolve().parents[1]
triangles=[(0,2,1),(0,3,2),(4,5,6),(4,6,7),(0,1,5),(0,5,4),(1,2,6),(1,6,5),(2,3,7),(2,7,6),(3,0,4),(3,4,7)]
def box(x,y,z,w,d,h):
 return [(x,y,z),(x+w,y,z),(x+w,y+d,z),(x,y+d,z),(x,y,z+h),(x+w,y,z+h),(x+w,y+d,z+h),(x,y+d,z+h)]
def mesh(boxes):
 vertices=[];faces=[]
 for b in boxes:
  offset=len(vertices);vertices+=box(*b);faces += [tuple(offset+i for i in t) for t in triangles]
 return '<mesh><vertices>'+''.join(f'<vertex x="{x}" y="{y}" z="{z}"/>' for x,y,z in vertices)+'</vertices><triangles>'+''.join(f'<triangle v1="{a}" v2="{b}" v3="{c}"/>' for a,b,c in faces)+'</triangles></mesh>'
def write(path,boxes,profile=None):
 metadata='<metadata name="Application">BambuStudio-02.09.02.62</metadata><metadata name="BambuStudio:3mfVersion">1</metadata>' if profile else ''
 model='<?xml version="1.0"?><model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><resources><object id="1" type="model">'+mesh(boxes)+'</object></resources><build><item objectid="1" transform="1 0 0 0 1 0 0 0 1 118 118 0"/></build></model>'
 model=model.replace('<resources>',metadata+'<resources>',1)
 with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED) as z:
  z.writestr('[Content_Types].xml','<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>')
  z.writestr('_rels/.rels','<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>')
  z.writestr('3D/3dmodel.model',model)
  if profile:z.writestr('Metadata/project_settings.config',json.dumps(profile))
folder=root/'build/slicing-fixtures';folder.mkdir(exist_ok=True)
write(folder/'Slicing-Test.3mf',[(0,0,0,20,20,1)])
profile=json.loads((root/'STLViewer/SlicingProfiles/bambu-lab-x1-carbon-0-4-nozzle.json').read_text())
profile['enable_support']='1';profile['support_type']='normal(auto)'
write(folder/'Stuetzen-Slicing-Test.3mf',[(8,8,0,4,4,4),(0,0,4,20,20,1)],profile)
print('Created closed cube and overhang 3MF fixtures.')
# Two desktop-arranged Bambu plates: second bed starts at 256 mm * 1.2.
profile2=dict(profile)
profile2.update(machine_start_gcode='G90\nM83\n',machine_end_gcode='M400\n',enable_support='0',enable_prime_tower='0',brim_width='0',skirt_loops='0')
model2='<?xml version="1.0"?><model unit="millimeter" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><metadata name="Application">BambuStudio-02.09.02.62</metadata><metadata name="BambuStudio:3mfVersion">1</metadata><resources>'
for id,size in [(1,20),(2,5)]:model2+=f'<object id="{id}" type="model">'+mesh([(0,0,0,size,size,1)])+'</object>'
model2+='</resources><build><item objectid="1" transform="1 0 0 0 1 0 0 0 1 118 118 0"/><item objectid="2" transform="1 0 0 0 1 0 0 0 1 425.2 118 0"/></build></model>'
settings='<config>'
for id in [1,2]:settings+=f'<plate><metadata key="plater_id" value="{id}"/><metadata key="plater_name" value="Platte {id}"/><model_instance><metadata key="object_id" value="{id}"/><metadata key="instance_id" value="0"/><metadata key="identify_id" value="{id}"/></model_instance></plate>'
settings+='</config>'
with zipfile.ZipFile(folder/'Mehrplatten-Slicing-Test.3mf','w',zipfile.ZIP_DEFLATED) as z:
 with zipfile.ZipFile(folder/'Slicing-Test.3mf') as reference:
  for name in ['[Content_Types].xml','_rels/.rels']:z.writestr(name,reference.read(name))
 z.writestr('3D/3dmodel.model',model2)
 z.writestr('Metadata/project_settings.config',json.dumps(profile2))
 z.writestr('Metadata/model_settings.config',settings)

# Deliberately offset raw geometry: placement must preserve dimensions, not the offset.
points=box(-13,-7,25,20,10,2)
obj='\n'.join('v '+' '.join(str(v) for v in point) for point in points)+'\n'
obj+='\n'.join('f '+' '.join(str(i+1) for i in triangle) for triangle in triangles)+'\n'
(folder/'OBJ-Slicing-Test.obj').write_text(obj)
lines=['solid QA']
for triangle in triangles:
 lines+=['facet normal 0 0 0','outer loop']+['vertex '+' '.join(str(v) for v in points[i]) for i in triangle]+['endloop','endfacet']
lines+=['endsolid QA']
(folder/'STL-Slicing-Test.stl').write_text('\n'.join(lines))
with zipfile.ZipFile(folder/'OBJ-Slicing-Test.zip','w',zipfile.ZIP_DEFLATED) as z:z.writestr('Modell/Geometrie.obj',obj)
