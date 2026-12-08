#!/usr/bin/env python3
"""Build pinned MIT epoll-shim as a static iOS helper, without interposition."""
from pathlib import Path
import argparse,subprocess,os
REVISION='18159584bb3d17e601b9315a7398ace018251bdc'
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--sdk',choices=['iphonesimulator','iphoneos'],required=True);a=p.parse_args();os.umask(0o077)
root=Path(__file__).resolve().parents[2];source=root/'build/epoll-shim-source';cmake=root/'build/slicer-tools/bin/cmake'
if not source.exists():
 subprocess.run(['git','clone','https://github.com/jiixyj/epoll-shim.git',str(source)],check=True)
 subprocess.run(['git','-C',str(source),'checkout','--detach',REVISION],check=True)
revision=subprocess.check_output(['git','-C',str(source),'rev-parse','HEAD'],text=True).strip()
if revision!=REVISION:raise SystemExit('Unexpected epoll-shim revision')
if subprocess.check_output(['git','-C',str(source),'status','--porcelain'],text=True).strip():raise SystemExit('epoll-shim source must be unmodified')
output=root/('build/epoll-shim-'+('sim' if a.sdk=='iphonesimulator' else 'device'));output.mkdir(parents=True,exist_ok=True)
with (output/'configure.log').open('w') as log:
 subprocess.run([cmake,'-S',source,'-B',output,'-DCMAKE_SYSTEM_NAME=iOS','-DCMAKE_OSX_SYSROOT='+a.sdk,'-DCMAKE_OSX_ARCHITECTURES=arm64','-DCMAKE_OSX_DEPLOYMENT_TARGET=17.0','-DBUILD_SHARED_LIBS=OFF','-DBUILD_TESTING=OFF','-DALLOWS_ONESHOT_TIMERS_WITH_TIMEOUT_ZERO=TRUE'],check=True,stdout=log,stderr=subprocess.STDOUT)
with (output/'build.log').open('w') as log:
 subprocess.run([cmake,'--build',output,'--target','epoll-shim','-j4'],check=True,stdout=log,stderr=subprocess.STDOUT)
print('STATIC_EVENT_POLL_LIBRARY='+str(output/'src/libepoll-shim.a'))
