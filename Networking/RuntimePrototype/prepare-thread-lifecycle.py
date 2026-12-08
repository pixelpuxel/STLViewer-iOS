"""Make exit_group terminate guest threads, never the embedding application."""
from pathlib import Path
import sys
root=Path(sys.argv[1]);p=root/'blink/syscall.c';s=p.read_text();before='''_Noreturn void SysExitGroup(struct Machine *m, int rc) {
''';after=before+'''  extern void SVRuntimeGuestExitGroup(int,int);
  SVRuntimeGuestExitGroup(rc,m->tid==m->system->pid);
''';assert s.count(before)==1;s=s.replace(before,after)
before='''    if (m->system->trapexit && !m->system->exited) {
      m->system->exited = true;
      m->system->exitcode = rc;
      HaltMachine(m, kMachineExitTrap);
    }''';after='''    if (m->system->trapexit) {
      if(!m->system->exited){m->system->exited=true;m->system->exitcode=rc;}
      HaltMachine(m,kMachineExitTrap);
    }''';assert s.count(before)==1;s=s.replace(before,after)
before='''  THR_LOGF("pid=%d tid=%d OnSpawn", m->system->pid, m->tid);''';after='''  extern void SVRuntimeThreadEnter(void);
  extern void SVRuntimeThreadLeave(void*);
  g_machine=m;
  SVRuntimeThreadEnter();
  pthread_cleanup_push(SVRuntimeThreadLeave,NULL);
'''+before;assert s.count(before)==1;s=s.replace(before,after)
before='''  Blink(m);
}

#ifdef HAVE_THREADS''';after='''  Blink(m);
  pthread_cleanup_pop(1);
  return NULL;
}

#ifdef HAVE_THREADS''';assert s.count(before)==1;s=s.replace(before,after);p.write_text(s)
p=root/'blink/machine.c';s=p.read_text();begin=s.index('void Blink(struct Machine *m)');head=s[:begin];body=s[begin:];needle='''    if (rc == kMachineFatalSystemSignal) {''';assert body.count(needle)==1;body=body.replace(needle,'''    if(rc==kMachineExitTrap){FreeMachine(m);g_machine=NULL;pthread_exit(NULL);}
'''+needle,1);p.write_text(head+body)
