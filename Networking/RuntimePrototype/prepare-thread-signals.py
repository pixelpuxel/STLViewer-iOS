"""Permit Linux thread-directed signals only within the interpreter's guest."""
from pathlib import Path
import sys
root=Path(sys.argv[1]);p=root/'blink/syscall.c';s=p.read_text()
# The syscall dispatcher was restricted earlier. Restore only virtual tkill paths.
for marker,arity,number,function,trace in [('tkill',2,200,'SysTkill','STRACE_TKILL'),('tgkill',3,234,'SysTgkill','STRACE_3')]:
 before='    /* Embedded host denies '+marker+'. */'
 after=f'    SYSCALL({arity}, 0x{number:03X}, "{marker}", {function}, {trace});'
 assert s.count(before)==1,marker;s=s.replace(before,after)
before='''  // trigger signal immediately if possible
  if (tid == m->tid) {
    if (sig == SIGSTOP_LINUX || sig == SIGKILL_LINUX) {
      return raise(XlatSignal(sig));
    } else if'''
after='''  // Never send a guest stop/kill to the embedding application's signal domain.
  if(sig==SIGSTOP_LINUX)return eopnotsupp();
  // trigger signal immediately if possible
  if (tid == m->tid) {
    if(!sig)return 0;
    if (sig == SIGKILL_LINUX) {
      TerminateSignal(m,sig,0);return 0;
    } else if'''
assert s.count(before)==1;s=s.replace(before,after);p.write_text(s)
