/* Account-free embedding experiment. Not production transport.
 * Execution loop adapted from jart/blink (ISC); see Blink-LICENSE.txt.
 * This experiment must not be linked into the app before host isolation checks.
 */
#include <stdio.h>
#include <pthread.h>
#include <sys/resource.h>
#include <signal.h>
#include "blink/builtin.h"
#include "blink/bus.h"
#include "blink/flag.h"
#include "blink/loader.h"
#include "blink/machine.h"
#include "blink/map.h"
#include "blink/overlays.h"
#include "blink/syscall.h"
#include "blink/thread.h"
#include "blink/util.h"
static pthread_once_t once=PTHREAD_ONCE_INIT;
static struct sigaction previous_wake;
static void wake_guest(int sig,siginfo_t*info,void*context){
 if(g_machine)return;
 if(previous_wake.sa_handler==SIG_IGN)return;
 if(previous_wake.sa_handler==SIG_DFL){sigaction(sig,&previous_wake,NULL);raise(sig);return;}
 if(previous_wake.sa_flags&SA_SIGINFO)previous_wake.sa_sigaction(sig,info,context);
 else previous_wake.sa_handler(sig);
}
static void init_runtime(void){FLAG_nolinear=true;InitMap();InitBus();GetStartDir();
 struct sigaction wake={0};wake.sa_sigaction=wake_guest;wake.sa_flags=SA_SIGINFO;sigemptyset(&wake.sa_mask);sigaction(SIGSYS,&wake,&previous_wake);
}
void TerminateSignal(struct Machine*m,int sig,int code){
 (void)code;m->system->exited=true;m->system->exitcode=128+sig;
 KillOtherThreads(m->system);HaltMachine(m,kMachineExitTrap);
}
static int run_guest(const char*root,char*program,char**args){
 pthread_once(&once,init_runtime);
 if(SetOverlays(root,false))return 201;
 struct Machine*m=NewMachine(NewSystem(XED_MACHINE_MODE_LONG),0);
 if(!m)return 202;
 g_machine=m;m->system->trapexit=true;m->system->blinksigs=~(u64)0;
 char*env[]={"PATH=/usr/bin:/bin","LANG=C",NULL};
 LoadProgram(m,program,program,args,env,NULL);
 for(int fd=0;fd<3;fd++)AddStdFd(&m->system->fds,fd);
 for(;;){
  int interrupt=sigsetjmp(m->onhalt,1);
  if(!interrupt){m->canhalt=true;Actor(m);}
  m->sysdepth=0;m->sigdepth=0;m->canhalt=false;m->nofault=false;m->insyscall=false;
  CollectPageLocks(m);CollectGarbage(m,0);
  if(interrupt==kMachineExitTrap){int status=m->system->exitcode;FreeMachine(m);g_machine=NULL;return status;}
  if(interrupt==kMachineFatalSystemSignal)return 203;
 }
}
int main(int argc,char**argv){
 if(argc!=4)return 2;
 char*hello[]={argv[2],NULL};
 for(int i=0;i<2;i++){int rc=run_guest(argv[1],argv[2],hello);printf("HOST_RETURNED_%d=%d\n",i,rc);fflush(stdout);if(rc)return rc;}
 char*agent[]={argv[3],"/probe/libbambu_networking.so","/probe/config",NULL};
 int rc=run_guest(argv[1],argv[3],agent);printf("HOST_RETURNED_AFTER_AGENT=%d\n",rc);fflush(stdout);return rc;
}
