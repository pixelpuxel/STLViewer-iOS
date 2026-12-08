"""Add the VFS-only Linux epoll adapter; never treat guest fds as host fds."""
from pathlib import Path
import sys
root=Path(sys.argv[1]);here=Path(__file__).resolve().parent
(root/'blink/stlviewer_epoll.inc').write_bytes((here/'GuestEpoll.inc').read_bytes())
p=root/'blink/syscall.c';s=p.read_text();needle='void OpSyscall(P)';assert s.count(needle)==1;s=s.replace(needle,'#include "blink/stlviewer_epoll.inc"\n\n'+needle)
start=s.index('#ifdef HAVE_EPOLL_PWAIT1\n    SYSCALL');end=s.index('#endif /* HAVE_EPOLL_PWAIT1 */',start)+len('#endif /* HAVE_EPOLL_PWAIT1 */')
block=s[start:end].replace('#ifdef HAVE_EPOLL_PWAIT1\n','').replace('#endif /* HAVE_EPOLL_PWAIT1 */','').replace('SysEpoll','SysSVEpoll');s=s[:start]+block+s[end:];p.write_text(s)
p=root/'blink/hostfs.c';s=p.read_text();marker='int HostfsFreeInfo(';pos=s.index(marker)
s=s[:pos]+'extern int epoll_shim_close(int);\n'+s[pos:]
for marker in ['int HostfsFreeInfo(','int HostfsClose(']:
 start=s.index(marker);end=s.index('\n}',start)+2;block=s[start:end];assert 'close(' in block;s=s[:start]+block.replace('close(','epoll_shim_close(')+s[end:]
p.write_text(s)
p=root/'blink/vfs.c';s=p.read_text();before='''      UNLOCK(&g_vfs.lock);
      unassert(!VfsAcquireInfo(VFS_FD_CONTAINER(e)->data, output));''';after='''      unassert(!VfsAcquireInfo(VFS_FD_CONTAINER(e)->data, output));
      UNLOCK(&g_vfs.lock);''';assert s.count(before)==1;s=s.replace(before,after);p.write_text(s)
