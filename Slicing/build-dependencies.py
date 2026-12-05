"""Build the two verified Bambu dependencies for iOS; this does NOT build a slicer.
Run from any directory. No global installation and no changes to BambuStudio.
"""
from pathlib import Path
import argparse,hashlib,subprocess,urllib.request,zipfile,tarfile

root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--sdk',choices=['iphoneos','iphonesimulator'],default='iphoneos')
args=parser.parse_args()
cmake=root/'build/slicer-tools/bin/cmake'
if not cmake.exists():
    raise SystemExit('Create build/slicer-tools with python3 -m venv, then install cmake==3.31.6 into that environment.')
cache=root/'build/bambu-dependencies';cache.mkdir(parents=True,exist_ok=True)
suffix='ios' if args.sdk=='iphoneos' else 'simulator'
prefix=root/f'build/bambu-{suffix}-prefix'

def source(name,url,digest,folder):
    archive=cache/name
    if not archive.exists(): urllib.request.urlretrieve(url,archive)
    if hashlib.sha256(archive.read_bytes()).hexdigest()!=digest:
        raise SystemExit(f'SHA-256 mismatch: {name}; no build performed.')
    target=cache/folder
    if not target.exists():
        # Only the hash-verified upstream releases above are extracted.
        if name.endswith('.zip'):
            with zipfile.ZipFile(archive) as z:
                for item in z.namelist():
                    if not (cache/item).resolve().is_relative_to(cache.resolve()): raise ValueError('Unsafe ZIP path')
                z.extractall(cache)
        else:
            with tarfile.open(archive) as t:
                for item in t.getmembers():
                    if not (cache/item.name).resolve().is_relative_to(cache.resolve()): raise ValueError('Unsafe tar path')
                t.extractall(cache)
    return target

def build(name,src,options):
    output=root/f'build/bambu-{name}-{suffix}'
    subprocess.run([str(cmake),'-S',str(src),'-B',str(output),'-G','Xcode',
        f'-DCMAKE_TOOLCHAIN_FILE={root}/Slicing/iOS.cmake',f'-DCMAKE_OSX_SYSROOT={args.sdk}',
        f'-DCMAKE_INSTALL_PREFIX={prefix}',*options],check=True)
    subprocess.run([str(cmake),'--build',str(output),'--config','Release','--target','install','--parallel','4'],check=True)

boost=source('boost-1.84.0.tar.gz','https://github.com/boostorg/boost/releases/download/boost-1.84.0/boost-1.84.0.tar.gz',
    '4d27e9efed0f6f152dc28db6430b9d3dfb40c0345da7342eaa5a987dde57bd95','boost-1.84.0')
build('boost',boost,['-DBOOST_INCLUDE_LIBRARIES=system;filesystem;thread;log;locale;regex;chrono;atomic;date_time;iostreams',
    '-DBOOST_CONTEXT_ARCHITECTURE=arm64','-DBOOST_CONTEXT_ABI=aapcs','-DBOOST_LOCALE_ENABLE_ICU=OFF','-DBUILD_TESTING=OFF'])
tbb=source('oneTBB-2021.5.0.zip','https://github.com/oneapi-src/oneTBB/archive/refs/tags/v2021.5.0.zip',
    '83ea786c964a384dd72534f9854b419716f412f9d43c0be88d41874763e7bb47','oneTBB-2021.5.0')
build('tbb',tbb,['-DBUILD_SHARED_LIBS=OFF','-DTBB_STRICT=OFF','-DTBB_TEST=OFF','-DTBB_EXAMPLES=OFF'])
print(f'Boost and TBB built for {args.sdk}. Bambu libslic3r and Swift integration remain unfinished.')
