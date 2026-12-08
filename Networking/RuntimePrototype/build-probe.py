#!/usr/bin/env python3
"""Build only the account-free local SDK experiment; never changes the app."""
from pathlib import Path, PurePosixPath
import argparse, io, os, re, shlex, subprocess, tarfile, tempfile

REVISION='49d7b85cd76b880c3a249c09f2c29977be5bc58c'
root=Path(__file__).resolve().parents[2]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--blink-source',type=Path,required=True)
p.add_argument('--make',type=Path,required=True,help='GNU Make >=4 executable')
p.add_argument('--sdk',choices=['iphonesimulator','iphoneos'],required=True)
p.add_argument('--jobs',type=int,default=4)
p.add_argument('--isolated-vfs',action='store_true')
a=p.parse_args()
if not 1<=a.jobs<=16: p.error('jobs must be between 1 and 16')
os.umask(0o077)
def run(args,**kw): return subprocess.run([str(x) for x in args],check=True,**kw)
source=a.blink_source.resolve();make=a.make.resolve()
revision=run(['git','-C',source,'rev-parse',REVISION+'^{commit}'],capture_output=True,text=True).stdout.strip()
if revision!=REVISION: raise SystemExit('Unexpected Blink revision')
version=run([make,'--version'],capture_output=True,text=True).stdout.splitlines()[0]
if not re.search(r'GNU Make (?:[4-9]|[1-9][0-9])\.',version): raise SystemExit('GNU Make >=4 required')
base=root/'build/local-network-runtime';base.mkdir(parents=True,exist_ok=True)
work=Path(tempfile.mkdtemp(prefix=a.sdk+'-',dir=base))
archive=run(['git','-C',source,'archive',REVISION],capture_output=True).stdout
with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
 for member in tar.getmembers():
  path=PurePosixPath(member.name)
  if path.is_absolute() or '..' in path.parts or member.islnk(): raise SystemExit('Unsafe source archive member')
  if member.issym():
   dest=os.path.normpath(str(path.parent/PurePosixPath(member.linkname)))
   if member.linkname.startswith('/') or dest=='..' or dest.startswith('../'): raise SystemExit('Unsafe source archive link')
 tar.extractall(work)
with (work/'configure.log').open('w') as log:
 run(['./configure']+(['--enable-vfs'] if a.isolated_vfs else [])+['--disable-jit','--disable-fork','--disable-metal','--disable-disassembler','--disable-strace','--disable-backtrace'],cwd=work,stdout=log,stderr=subprocess.STDOUT)
config=work/'config.h';s=config.read_text()
for macro in ['HAVE_SYS_GETENTROPY','HAVE_GETENTROPY','HAVE_GETRANDOM','HAVE_SYS_GETRANDOM','HAVE_CLOCK_SETTIME']+(['HAVE_FDATASYNC'] if a.isolated_vfs else []):
 s=re.sub(r'^#define '+macro+r'\s*$', '// #define '+macro,s,flags=re.M)
assert '#define DISABLE_JIT' in s and not re.search(r'^#define HAVE_FORK$',s,re.M)
config.write_text(s)
def replace(path,before,after):
 file=work/path;text=file.read_text()
 if text.count(before)!=1: raise SystemExit('Unexpected upstream context: '+path)
 file.write_text(text.replace(before,after))
replace('blink/random.c','#include <stdbool.h>','#include <stdbool.h>\n#include <stdlib.h>')
replace('blink/random.c','#ifdef HAVE_SYS_GETRANDOM\n  // we need to favor','#if defined(__APPLE__)\n  arc4random_buf(p, n);\n  return n;\n#elif defined(HAVE_SYS_GETRANDOM)\n  // we need to favor')
# brk has one host-page assignment inside its own function; avoid changing mmap.
file=work/'blink/syscall.c';s=file.read_text();begin=s.index('static i64 SysBrk(');end=s.index('static int SysMunmap',begin)
block=s[begin:end];assert block.count('pagesize = FLAG_pagesize;')==1
s=s[:begin]+block.replace('pagesize = FLAG_pagesize;','pagesize = HasLinearMapping() ? FLAG_pagesize : 4096;')+s[end:];file.write_text(s)
replace('blink/loader.c','pagesize = FLAG_pagesize;\n  pagesize = MAX(4096, pagesize);','pagesize = HasLinearMapping() ? FLAG_pagesize : 4096;\n  pagesize = MAX(4096, pagesize);')
run(['python3',root/'Networking/RuntimePrototype/prepare-futex.py',work])
if a.isolated_vfs:
 run(['python3',root/'Networking/RuntimePrototype/prepare-isolation.py',work])
 run(['python3',root/'Networking/RuntimePrototype/prepare-resolver.py',work])
 run(['python3',root/'Networking/RuntimePrototype/prepare-embedding-boundary.py',work])
 run(['python3',root/'Networking/RuntimePrototype/prepare-signals.py',work])
 run(['python3',root/'Networking/RuntimePrototype/prepare-thread-lifecycle.py',work])
 run(['python3',root/'Networking/RuntimePrototype/prepare-thread-signals.py',work])
 run(['python3',root/'Networking/RuntimePrototype/build-event-poll.py','--sdk',a.sdk])
 run(['python3',root/'Networking/RuntimePrototype/prepare-event-poll.py',work])
 run(['python3',root/'Networking/RuntimePrototype/prepare-storage.py',work])
sdk=run(['xcrun','--sdk',a.sdk,'--show-sdk-path'],capture_output=True,text=True).stdout.strip()
target='arm64-apple-ios17.0'+('-simulator' if a.sdk=='iphonesimulator' else '')
flags='-target '+target+' -isysroot '+shlex.quote(sdk)+' -O2 -DNDEBUG -pthread -fno-common -fpie -fno-strict-aliasing'
epoll=root/('build/epoll-shim-'+('sim' if a.sdk=='iphonesimulator' else 'device'))
if a.isolated_vfs:flags+=' -I'+shlex.quote(str(epoll/'install-include'))
with (work/'build.log').open('w') as log:
 run([make,'-j'+str(a.jobs),'MODE=stlviewer','CC=clang','CFLAGS='+flags,'o/stlviewer/blink/blink.a'],cwd=work,stdout=log,stderr=subprocess.STDOUT)
 run(['xcrun','clang','-target',target,'-isysroot',sdk,'-O2','-DNDEBUG','-pthread','-iquote',work,root/('Networking/RuntimePrototype/IsolatedProbe.c' if a.isolated_vfs else 'Networking/RuntimePrototype/EmbeddedProbe.c'),root/'Networking/Core/HostResolver.c',work/'o/stlviewer/blink/blink.a',*([epoll/'src/libepoll-shim.a'] if a.isolated_vfs else []),'-lz','-lm','-o',work/'EmbeddedProbe'],cwd=work,stdout=log,stderr=subprocess.STDOUT)
print('ACCOUNT_FREE_PROBE_BUILT '+str(work/'EmbeddedProbe'))
