"""Build and package the actual on-device FFF core for iOS or Simulator."""
from pathlib import Path
import argparse,subprocess,sys,hashlib,json
from engine_source import upstream_source,REVISION
root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--sdk',required=True,choices=['iphoneos','iphonesimulator']);p.add_argument('--jobs',type=int,default=2);args=p.parse_args()
upstream_source(root)
suffix='ios' if args.sdk=='iphoneos' else 'simulator';prefix=root/f'build/bambu-{suffix}-prefix'
cmake=root/'build/slicer-tools/bin/cmake'
if not cmake.exists():
 subprocess.run([sys.executable,'-m','venv',str(root/'build/slicer-tools')],check=True)
 subprocess.run([str(root/'build/slicer-tools/bin/pip'),'install','cmake==3.31.6'],check=True)
def run(*command):subprocess.run([str(x) for x in command],cwd=root,check=True)
inputs=[REVISION,args.sdk,subprocess.check_output(['xcrun','--sdk',args.sdk,'--show-sdk-version'],text=True)]
for name in ['build-dependencies.py','build-core-dependencies.py','build-exact-arithmetic.py','iOS.cmake']:
 inputs.append((root/'Slicing'/name).read_text())
fingerprint=hashlib.sha256(json.dumps(inputs).encode()).hexdigest()
marker=prefix/'.stlviewer-dependencies'
if not marker.exists() or marker.read_text()!=fingerprint:
 run(sys.executable,'Slicing/build-dependencies.py','--sdk',args.sdk)
 run(sys.executable,'Slicing/build-exact-arithmetic.py','--sdk',args.sdk)
 run(sys.executable,'Slicing/build-core-dependencies.py','--sdk',args.sdk)
 marker.write_text(fingerprint)
# Header-only Boost libraries used directly by the engine are not component installs.
import shutil
for include in (root/'build/bambu-dependencies/boost-1.84.0/libs').glob('*/include'):
 shutil.copytree(include,prefix/'include',dirs_exist_ok=True)
run(sys.executable,'Slicing/prepare-engine.py')
build=root/f'build/bambu-engine-{suffix}'
run(cmake,'-S',root/'Slicing/Core','-B',build,'-G','Unix Makefiles',
 '-DCMAKE_TOOLCHAIN_FILE='+str(root/'Slicing/iOS.cmake'),'-DCMAKE_OSX_SYSROOT='+args.sdk,
 '-DCMAKE_INSTALL_PREFIX='+str(prefix),'-DCMAKE_PREFIX_PATH='+str(prefix),'-DCMAKE_FIND_ROOT_PATH='+str(prefix),'-DCMAKE_BUILD_TYPE=Release')
run(cmake,'--build',build,'--target','STLViewerBambuBridge','--parallel',str(args.jobs))
run(sys.executable,'Slicing/package-engine.py','--sdk',args.sdk)
run(sys.executable,'Slicing/prepare-profiles.py')
run(sys.executable,'Slicing/prepare-licenses.py')
print('Packaged native slicing core for '+args.sdk)
