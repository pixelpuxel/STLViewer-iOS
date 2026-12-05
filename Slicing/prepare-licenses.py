from engine_source import upstream_source
"""Assemble redistributed notices for the actual native slicing dependencies."""
from pathlib import Path
import shutil,re,urllib.request
root=Path(__file__).resolve().parents[1];upstream=upstream_source(root);cache=root/'build/bambu-dependencies'
out=root/'STLViewer/SlicingLicenses';out.mkdir(exist_ok=True)
shutil.copyfile(root/'Slicing/LICENSE-AGPL-3.0.txt',out/'AGPL-3.0.txt')
for name,url in [('MPL-2.0','https://www.mozilla.org/media/MPL/2.0/index.txt'),('GPL-3.0','https://www.gnu.org/licenses/gpl-3.0.txt'),('LGPL-2.1','https://www.gnu.org/licenses/lgpl-2.1.txt'),('LGPL-3.0','https://www.gnu.org/licenses/lgpl-3.0.txt')]:
 p=out/(name+'.txt')
 if not p.exists():
  local={'LGPL-2.1':root/'build/bambu-dependencies/libnoise-1.0.0/COPYING.txt','LGPL-3.0':Path.home()/'.cache/stlviewer-slicing/gmp-source/COPYING.LESSERv3'}
  if name in local:shutil.copyfile(local[name],p)
  else:
   with urllib.request.urlopen(url,timeout=20) as response:p.write_bytes(response.read())
packages={
 'BambuStudio':upstream/'src/libslic3r',
 'Boost':cache/'boost-1.84.0', 'TBB':cache/'oneTBB-2021.5.0',
 'Cereal':cache/'cereal-1.3.0','NLopt':cache/'nlopt-2.5.0','libnoise':cache/'libnoise-1.0.0',
 'FreeType':cache/'freetype-VER-2-12-1','libpng':cache/'libpng-1.6.35',
 'Assimp':cache/'assimp-5.4.3','OpenCV':cache/'opencv-4.6.0',
 'GMP':Path.home()/'.cache/stlviewer-slicing/gmp-source',
 'MPFR':Path.home()/'.cache/stlviewer-slicing/mpfr-source',
 'CGAL':Path.home()/'.cache/stlviewer-slicing/cgal-source',
}
for component in ['eigen','libigl','admesh','clipper','clipper2','miniz','minilzo','glu-libtess','qhull','semver','mcut','Shiny','expat','nlohmann','libnest2d','nanosvg']:
 packages[component]=upstream/'src'/component
for name,folder in packages.items():
 if not folder.exists():continue
 notices=set()
 # Standalone license/copyright texts at all levels retain their original wording.
 for path in folder.rglob('*'):
  if not path.is_file() or path.suffix.lower() in ['.html','.pdf']:continue
  lower=path.name.lower()
  if lower.startswith(('license','copying','copyright')):
   data=path.read_text(errors='replace')
   if len(data)<250000:notices.add(data)
 # Preserve copyright and permission banners from compiled/vendored sources too.
 for pattern in ['*.h','*.hpp','*.c','*.cpp']:
  for path in folder.rglob(pattern):
   if not path.is_file():continue
   chunk=path.read_text(errors='replace')[:16384]
   for match in re.finditer(r'/\*.*?\*/|(?://[^\n]*\n)+',chunk,re.S):
    text=match.group()
    if re.search(r'copyright|permission is hereby|software license|licensed under',text,re.I):notices.add(text)
 (out/(name+'-Notices.txt')).write_text(name+'\n\n'+'\n\n---\n\n'.join(sorted(notices))+'\n')
shutil.copyfile(root/'Slicing/THIRD_PARTY_NOTICES.md',out/'Port-Attribution.txt')
print('Prepared license texts and copyright notices:',len(list(out.iterdir())))
