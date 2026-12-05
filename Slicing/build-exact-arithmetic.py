"""Build GMP/MPFR and CGAL for the local iOS slicer; no host library substitution."""
from pathlib import Path
import hashlib,subprocess,urllib.request,tarfile,zipfile,os,shutil,argparse
root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser();parser.add_argument('--sdk',choices=['iphoneos','iphonesimulator'],default='iphoneos');args=parser.parse_args()
platform=args.sdk;suffix='ios' if platform=='iphoneos' else 'simulator'
base=Path.home()/'.cache/stlviewer-slicing';base.mkdir(parents=True,exist_ok=True)
prefix=base/('arithmetic-prefix' if suffix=='ios' else 'arithmetic-simulator-prefix')
prefix.mkdir(exist_ok=True)
cmake=root/'build/slicer-tools/bin/cmake'
sdk=subprocess.check_output(['xcrun','--sdk',platform,'--show-sdk-path'],text=True).strip()
env=os.environ.copy();target='arm64-apple-ios17.0'+('-simulator' if suffix=='simulator' else '')
env=os.environ.copy();flags=f'-target {target} -isysroot {sdk} -O2 -fPIC'
env.update(CC='clang',CXX='clang++',CFLAGS=flags,CXXFLAGS=flags,LDFLAGS=flags)
def fetch(name,url,digest):
 a=base/(name+('.zip' if url.endswith('.zip') else '.tar.gz'))
 if not a.exists():urllib.request.urlretrieve(url,a)
 assert hashlib.sha256(a.read_bytes()).hexdigest()==digest
 dst=base/(name+'-source')
 if not dst.exists():
  tmp=base/(name+'-extract');tmp.mkdir(exist_ok=True)
  if url.endswith('.zip'):
   with zipfile.ZipFile(a) as z:z.extractall(tmp)
  else:
   with tarfile.open(a) as t:t.extractall(tmp)
  entries=list(tmp.iterdir());assert len(entries)==1;entries[0].rename(dst)
 return dst
for name,url,digest,extra in [
 ('gmp','https://github.com/bambulab/gmp/archive/refs/tags/6.2.1.tar.gz','705ae57ee2014b2c6fc0f572c85ee43276b99b6b256ee16c1a9d3a8c4e3609d5',['--enable-cxx','--disable-assembly']),
 ('mpfr','https://www.mpfr.org/mpfr-3.1.6/mpfr-3.1.6.tar.bz2','cf4f4b2d80abb79e820e78c8077b6725bbbb4e8f41896783c899087be0e94068',[f'--with-gmp={prefix}'])]:
 src=fetch(name,url,digest);build=base/(name+'-'+suffix);build.mkdir(exist_ok=True)
 with (root/f'build/bambu-{name}-{suffix}.log').open('w') as log:
  subprocess.run([str(src/'configure'),'--host=aarch64-apple-darwin','--build=x86_64-apple-darwin',f'--prefix={prefix}','--disable-shared','--enable-static',*extra],cwd=build,env=env,stdout=log,stderr=log,check=True)
  subprocess.run(['make','-j2'],cwd=build,env=env,stdout=log,stderr=log,check=True)
  subprocess.run(['make','install'],cwd=build,env=env,stdout=log,stderr=log,check=True)
 shutil.copytree(prefix,root/f'build/bambu-{suffix}-prefix',dirs_exist_ok=True)
 print(name+': built',flush=True)
src=fetch('cgal','https://github.com/CGAL/cgal/archive/refs/tags/v5.4.zip','d7605e0a5a5ca17da7547592f6f6e4a59430a0bc861948974254d0de43eab4c0')
marker=src/'.clang19-patch'
if not marker.exists():
 with (root.parent/'BambuStudio/deps/CGAL/0001-clang19.patch').open('rb') as p:subprocess.run(['patch','-p1','--forward'],cwd=src,stdin=p,check=True)
 marker.touch()
with (root/f'build/bambu-cgal-{suffix}.log').open('w') as log:
 subprocess.run([str(cmake),'-S',str(src),'-B',str(base/('cgal-'+suffix)),'-G','Unix Makefiles',f'-DCMAKE_TOOLCHAIN_FILE={root}/Slicing/iOS.cmake',f'-DCMAKE_OSX_SYSROOT={platform}',f'-DCMAKE_INSTALL_PREFIX={prefix}',f'-DCMAKE_PREFIX_PATH={prefix}',f'-DCMAKE_FIND_ROOT_PATH={prefix}','-DCGAL_HEADER_ONLY=ON','-DWITH_GMP=ON','-DWITH_MPFR=ON','-DCMAKE_BUILD_TYPE=Release'],stdout=log,stderr=log,check=True)
 subprocess.run([str(cmake),'--build',str(base/('cgal-'+suffix)),'--target','install','--parallel','2'],stdout=log,stderr=log,check=True)
shutil.copytree(prefix,root/f'build/bambu-{suffix}-prefix',dirs_exist_ok=True)
print('CGAL: built',flush=True)
