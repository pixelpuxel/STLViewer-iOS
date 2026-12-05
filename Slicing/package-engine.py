"""Package only the statically linked FFF core and its actual dependencies."""
from pathlib import Path
import argparse,subprocess
root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--sdk',required=True,choices=['iphoneos','iphonesimulator']);args=p.parse_args()
suffix='ios' if args.sdk=='iphoneos' else 'simulator'
engine=root/f'build/bambu-engine-{suffix}';prefix=root/f'build/bambu-{suffix}-prefix/lib'
libraries=[x for x in engine.rglob('*.a') if 'CMakeFiles' not in x.parts]
needed=['liblibnoise_static.a','libtbb.a','libtbbmalloc.a','libpng.a','libassimp.a','libfreetype.a','libopencv_world.a','libgmp.a','libgmpxx.a','libmpfr.a','libnlopt.a']
for name in needed:
 file=prefix/name
 if not file.exists():raise SystemExit('Missing native dependency: '+name)
 libraries.append(file)
libraries += [x for x in prefix.glob('libboost_*.a') if not any(n in x.name for n in ['log','context','coroutine','fiber'])]
assert any(x.name=='libSTLViewerBambuBridge.a' for x in libraries),'Compile the real bridge before packaging'
output=root/f'Slicing/Artifacts/{args.sdk}/libSTLViewerBambu.a';output.parent.mkdir(parents=True,exist_ok=True)
subprocess.run(['xcrun','libtool','-static','-o',str(output),*[str(x) for x in libraries]],check=True)
print(output)
