from engine_source import upstream_source
"""Resolve bundled fallback printer profiles from the pinned Bambu sources."""
from pathlib import Path
import json,re
root=Path(__file__).resolve().parents[1]
source=upstream_source(root)/'resources/profiles/BBL';out=root/'STLViewer/SlicingProfiles';out.mkdir(exist_ok=True)
index={}
for p in source.rglob('*.json'):
 v=json.loads(p.read_text());index[p.stem]=v
 if 'name' in v:index[v['name']]=v

def resolve(name,seen=()):
 if name in seen:raise ValueError('Cyclic profile '+name)
 v=index[name];r=resolve(v['inherits'],seen+(name,)) if v.get('inherits') else {}
 for include in v.get('include',[]):r.update(resolve(include,seen+(name,)))
 r.update({k:x for k,x in v.items() if k not in ['inherits','include']});return r
catalog=[]
for p in sorted((source/'machine').glob('*.json')):
 v=json.loads(p.read_text());name=v.get('name','')
 if v.get('instantiation')!='true' or not any(x in name for x in ['H2C ','H2D ','X1 Carbon ','X2D ']):continue
 m=resolve(name);process=m['default_print_profile'];f=m['default_filament_profile'][0]
 merged={**resolve(process),**m,**resolve(f)}
 ignored=['type','from','instantiation','setting_id','filament_id','compatible_printers','compatible_printers_condition','compatible_prints','compatible_prints_condition','description','name']
 merged={k:x for k,x in merged.items() if k not in ignored}
 merged.update(name='project_settings',version='02.09.02.62',print_settings_id=process,printer_settings_id=name,filament_settings_id=[f],filament_ids=[resolve(f).get('filament_id','')])
 id=re.sub('[^a-z0-9]+','-',name.lower()).strip('-')
 (out/(id+'.json')).write_text(json.dumps(merged,ensure_ascii=False,indent=2)+'\n')
 catalog.append({'id':id,'name':name,'material':f,'process':process})
(out/'catalog.json').write_text(json.dumps(catalog,ensure_ascii=False,indent=2)+'\n')
print('Resolved fallback profiles:',len(catalog))

# Labels/help come from the same pinned upstream revision as the engine.
import ast
translations={};key=None;value='';kind=None
for line in (upstream_source(root)/'bbl/i18n/de/BambuStudio_de.po').read_text().splitlines()+['']:
 if line.startswith('msgid '):
  if key and value:translations[key]=value
  key=ast.literal_eval(line[6:]);value='';kind='key'
 elif line.startswith('msgstr '):value=ast.literal_eval(line[7:]);kind='value'
 elif line.startswith('"'):
  if kind=='key':key+=ast.literal_eval(line)
  elif kind=='value':value+=ast.literal_eval(line)
 elif not line and key and value:translations[key]=value
(out/'de.json').write_text(json.dumps(translations,ensure_ascii=False))
