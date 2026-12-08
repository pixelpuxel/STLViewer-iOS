"""Apply the embedded-host policy to an isolated, pinned Blink source copy."""
from pathlib import Path
import re,sys
work=Path(sys.argv[1])
def change(name,before,after):
 p=work/name;s=p.read_text()
 if s.count(before)!=1:raise SystemExit('Unexpected isolation patch context: '+name)
 p.write_text(s.replace(before,after))
p=work/'blink/vfs.c';s=p.read_text()
start=s.index('  // Mount the host\'s root.');end=s.index('  // devfs, procfs',start)
s=s[:start]+'''  // The host filesystem is never exposed to the embedded guest.
  unassert(!VfsFreeInfo(g_actualrootinfo));
  unassert(!VfsAcquireInfo(g_rootinfo, &g_actualrootinfo));

'''+s[end:]
start=s.index('  // Initialize the current working directory');end=s.index('  VFS_LOGF("Initialized VFS");',start)
s=s[:start]+'''  // Guest cwd and descriptors are independent of the app process.
  unassert(!VfsChdir("/"));
  free(bprefix);
  for (int guest = 0; guest < 3; ++guest) {
    fd = open("/dev/null", O_RDWR | O_CLOEXEC);
    if (fd == -1) return -1;
    unassert(!HostfsWrapFd(fd, false, &info));
    unassert(VfsAddFd(info) == guest);
  }

'''+s[end:]
s=s.replace('''  } else {
    unassert(!VfsMount("/", "/", "hostfs", 0, NULL));
  }
''','''  } else {
    return einval(); // No fallback to the application's real root.
  }
''')
p.write_text(s)
# The explicit syscall set excludes host-wide UID, scheduling, timer,
# executable, namespace and descriptor-range operations. VFS handles fd/cwd.
allowed=set('''read write open close stat fstat lstat poll lseek mmap mprotect munmap brk rt_sigaction rt_sigprocmask ioctl pread pwrite readv writev access pipe pipe2 select pselect6 sched_yield mremap msync madvise dup dup2 dup3 nanosleep getpid gettid sendfile socket connect accept accept4 sendto recvfrom sendmsg recvmsg sendmmsg recvmmsg shutdown bind listen getsockname getpeername socketpair setsockopt getsockopt clone uname fcntl flock fsync fdatasync truncate ftruncate getdents getcwd chdir fchdir rename mkdir rmdir creat link unlink readlink chmod fchmod gettimeofday getrlimit getrusage sysinfo times getuid getgid geteuid getegid getppid getpgrp getgroups getresuid getresgid arch_prctl futex set_tid_address clock_gettime clock_getres clock_nanosleep utime utimes futimesat utimensat openat mkdirat fstatat unlinkat renameat linkat readlinkat faccessat faccessat2 fchmodat prlimit getrandom sched_get_affinity getpriority sched_get_param sched_get_scheduler sched_get_priority_max sched_get_priority_min get_robust_list set_robust_list preadv pwritev preadv2 pwritev2 renameat2 epoll_create epoll_create1 epoll_ctl epoll_wait epoll_pwait epoll_pwait2 mincore statfs fstatfs fadvise sigaltstack restart_syscall'''.split())
p=work/'blink/syscall.c';s=p.read_text();begin=s.index('void OpSyscall(P)')
head=s[:begin];body=s[begin:];removed=[]
def restrict(match):
 name=match.group(1)
 if name in allowed:return match.group(0)
 removed.append(name);return '    /* Embedded host denies '+name+'. */'
body=re.sub(r'    SYSCALL\(\d+,\s*0x[0-9a-fA-F]+,\s*"([^"]+)"[^;]*;',restrict,body)
# Reject masked syscall aliases before the original fast path/dispatcher.
body=body.replace('  unassert(!m->nofault);','''  unassert(!m->nofault);
  if (Get64(m->ax) > 0xfff) { Put64(m->ax, -38); return; }
''',1)
body=body.replace('    DefaultCase:\n', '    DefaultCase:\n      { extern void SVRuntimeUnknownCall(unsigned); SVRuntimeUnknownCall((unsigned)ax); }\n')
s=head+body
# Any unknown thread ID must not turn into a signal to an app/host process.
s=s.replace('  return kill(pid, sig ? XlatSignal(sig) : 0);','  return esrch();')
# Only VFS/guest resource limits may be changed; no host setrlimit fallback.
start=s.index('static int SysSetrlimit(');end=s.index('static int SysPrlimit(',start)
block=s[start:end];old='  return setrlimit(sysresource, &rlim);';assert old in block
s=s[:start]+block.replace(old,'  return eperm();')+s[end:]
# F_SETOWN/async notifications would otherwise affect the app's signal domain.
start=s.index('static int SysFcntl(');pos=s.index('  int rc, fl;',start)
s=s[:pos]+'''  if (cmd == 8 || cmd == 10 || cmd == 15 || (cmd == 4 && (arg & 0x2000))) return eperm();
'''+s[pos:]
p.write_text(s)
# A stubborn guest thread quarantines the runtime; it never SIGKILLs the app.
p=work/'blink/memorymalloc.c';s=p.read_text();start=s.index('          LOGF("kill9\'d thread after 10 tries");');end=s.index('          goto StartOver;',start)+len('          goto StartOver;')
s=s[:start]+'''          extern void SVRuntimeQuarantine(void);
          SVRuntimeQuarantine();
          UNLOCK(&s->machines_lock);
          pthread_exit(NULL);
'''+s[end:];p.write_text(s)
(work/'embedded-policy.txt').write_text('denied syscalls: '+', '.join(sorted(set(removed)))+'\n')
