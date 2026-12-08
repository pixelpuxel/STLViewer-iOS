/* Account-free embedding experiment. Not production transport.
 * Execution loop adapted from jart/blink (ISC); see Blink-LICENSE.txt.
 * This experiment must not be linked into the app before host isolation checks.
 */
#include <stdio.h>
#include <pthread.h>
#include <sys/resource.h>
#include <signal.h>
#include <stdatomic.h>
#include <unistd.h>
#include <fcntl.h>
#include <string.h>
#include "blink/vfs.h"
#include "blink/hostfs.h"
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
static bool vfs_ready;
static atomic_bool quarantined;
void SVRuntimeQuarantine(void){atomic_store(&quarantined,true);}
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
 if(atomic_load(&quarantined))return 204;
 if(!vfs_ready){if(VfsInit(root))return 201;vfs_ready=true;}
 if(VfsChdir("/"))return 205;
 // A private duplicate, not the host descriptor itself, belongs to the guest.
 struct VfsInfo*old=NULL;struct VfsInfo*wrapped=NULL;
 if(VfsFreeFd(1,&old)==0)VfsFreeInfo(old);
 if(HostfsWrapFd(STDOUT_FILENO,true,&wrapped)||VfsSetFd(1,wrapped)<0)return 206;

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
 char before[4096],after[4096];getcwd(before,sizeof(before));
 int sentinel=open("/dev/null",O_RDWR);if(sentinel<0||dup2(sentinel,100)<0)return 210;close(sentinel);
 char*hello[]={argv[2],NULL};
 for(int i=0;i<2;i++){int rc=run_guest(argv[1],argv[2],hello);printf("HOST_RETURNED_%d=%d\n",i,rc);fflush(stdout);if(rc)return rc;}
 if(!getcwd(after,sizeof(after))||strcmp(before,after)||fcntl(100,F_GETFD)<0)return 211;
 close(100);
 if(!strcmp(argv[3],"/skip")){puts("HOST_BOUNDARY_UNCHANGED");return 0;}
 char*agent[]={argv[3],"/probe/libbambu_networking.so","/probe/config",NULL};
 int rc=run_guest(argv[1],argv[3],agent);printf("HOST_RETURNED_AFTER_AGENT=%d\n",rc);fflush(stdout);return rc;
}

void SVRuntimeUnknownCall(unsigned number){(void)number;}

__attribute__((noreturn)) void SVRuntimeLoaderFailure(void){SVRuntimeQuarantine();pthread_exit(NULL);}

void SVRuntimeGuestExitGroup(int code,int root){(void)code;(void)root;}
void SVRuntimeThreadEnter(void){}
void SVRuntimeThreadLeave(void*unused){(void)unused;}
