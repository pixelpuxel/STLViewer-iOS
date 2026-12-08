#!/usr/bin/env python3
"""Link the pinned interpreter and app C boundary into a local static library."""
from pathlib import Path
import argparse,subprocess,os
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--built-source',type=Path,required=True);p.add_argument('--sdk',choices=['iphoneos','iphonesimulator'],required=True);a=p.parse_args();os.umask(0o077)
root=Path(__file__).resolve().parents[2];source=a.built_source.resolve();config=(source/'config.h').read_text()
assert '#define DISABLE_JIT' in config and '#define DISABLE_VFS' not in config.splitlines()
output=root/'build/local-network-runtime'/a.sdk;output.mkdir(parents=True,exist_ok=True)
sdk=subprocess.check_output(['xcrun','--sdk',a.sdk,'--show-sdk-path'],text=True).strip();target='arm64-apple-ios17.0'+('-simulator' if a.sdk=='iphonesimulator' else '')
objects=[]
for name in ['ViewerBambuRuntime','HostResolver']:
 obj=output/(name+'.o');subprocess.run(['xcrun','clang','-target',target,'-isysroot',sdk,'-O2','-DNDEBUG','-pthread','-iquote',str(source),'-c',str(root/'Networking/Core'/(name+'.c')),'-o',str(obj)],check=True);objects.append(str(obj))
library=output/'libSTLViewerNetworking.a';subprocess.run(['xcrun','libtool','-static','-o',str(library),str(source/'o/stlviewer/blink/blink.a'),str(root/('build/epoll-shim-'+('sim' if a.sdk=='iphonesimulator' else 'device'))/'src/libepoll-shim.a')]+objects,check=True)
print('LOCAL_RUNTIME_LIBRARY='+str(library))
