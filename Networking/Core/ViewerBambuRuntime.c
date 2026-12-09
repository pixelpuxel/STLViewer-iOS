/* Isolated embedded interpreter boundary.
 * Execution loop adapted from jart/blink (ISC); see Blink-LICENSE.txt.
 * The private guest root and input/output descriptors are supplied by the app.
 */
#include <stdio.h>
#include <limits.h>
#include <time.h>
#include <pthread.h>
#include <sys/resource.h>
#include <signal.h>
#include <stdatomic.h>
#include <unistd.h>
#include <fcntl.h>
#include <string.h>
#include "blink/vfs.h"
#include "blink/fds.h"
#include "ViewerBambuRuntime.h"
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
static char*fixed_root;
static atomic_bool quarantined;
static atomic_uint failure_reason;
static atomic_uint failure_opcode;
static atomic_ullong failure_ip;
unsigned sv_bambu_runtime_failure_opcode(void){return atomic_load(&failure_opcode);}
unsigned long long sv_bambu_runtime_failure_ip(void){return atomic_load(&failure_ip);}
unsigned sv_bambu_runtime_failure_reason(void){return atomic_load(&failure_reason);}
static atomic_uint unknown_calls[4096];
static atomic_uint all_calls[4096];
void SVRuntimeSyscall(unsigned number){if(number<4096)atomic_fetch_add(&all_calls[number],1);}
unsigned sv_bambu_runtime_syscalls(unsigned number){return number<4096 ? atomic_load(&all_calls[number]):0;}
void SVRuntimeUnknownCall(unsigned number){if(number<4096)atomic_fetch_add(&unknown_calls[number],1);}
unsigned sv_bambu_runtime_unknown_calls(unsigned number){return number<4096 ? atomic_load(&unknown_calls[number]):0;}

static _Thread_local bool runtime_thread;
static pthread_mutex_t threads_lock=PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t threads_changed=PTHREAD_COND_INITIALIZER;
static unsigned guest_threads;
static atomic_int group_exitcode;
void SVRuntimeGuestExitGroup(int code,int root){(void)root;int unset=INT_MIN;atomic_compare_exchange_strong(&group_exitcode,&unset,code);}
void SVRuntimeThreadEnter(void){runtime_thread=true;pthread_mutex_lock(&threads_lock);guest_threads++;pthread_mutex_unlock(&threads_lock);}
void SVRuntimeThreadLeave(void*unused){(void)unused;pthread_mutex_lock(&threads_lock);if(guest_threads)guest_threads--;pthread_cond_broadcast(&threads_changed);pthread_mutex_unlock(&threads_lock);}
void SVRuntimeQuarantine(void){unsigned unset=0;atomic_compare_exchange_strong(&failure_reason,&unset,300);atomic_store(&quarantined,true);}
static struct sigaction previous_wake;
static void wake_guest(int sig,siginfo_t*info,void*context){
 if(g_machine || runtime_thread)return;
 if(previous_wake.sa_handler==SIG_IGN)return;
 if(previous_wake.sa_handler==SIG_DFL){sigaction(sig,&previous_wake,NULL);raise(sig);return;}
 if(previous_wake.sa_flags&SA_SIGINFO)previous_wake.sa_sigaction(sig,info,context);
 else previous_wake.sa_handler(sig);
}
static void init_runtime(void){FLAG_nolinear=true;InitMap();InitBus();GetStartDir();
 struct sigaction wake={0};wake.sa_sigaction=wake_guest;wake.sa_flags=SA_SIGINFO;sigemptyset(&wake.sa_mask);sigaction(SIGSYS,&wake,&previous_wake);
}
void TerminateSignal(struct Machine*m,int sig,int code){
 (void)code;unsigned unset=0;
 if(atomic_compare_exchange_strong(&failure_reason,&unset,100+sig)){atomic_store(&failure_ip,m->ip);if(m->xedd)atomic_store(&failure_opcode,(m->xedd->op.rde>>40)&0xfff);}
 SVRuntimeGuestExitGroup(128+sig,m->tid==m->system->pid);m->system->exited=true;m->system->exitcode=128+sig;
 KillOtherThreads(m->system);HaltMachine(m,kMachineExitTrap);
}
__attribute__((noreturn)) void SVRuntimeLoaderFailure(void) {
 atomic_store(&failure_reason,400);
 if(g_machine && runtime_thread){g_machine->system->exited=true;g_machine->system->exitcode=127;HaltMachine(g_machine,kMachineExitTrap);}
 SVRuntimeQuarantine();pthread_exit(NULL);
}
static int run_guest(const char*root,char*program,char**args,int input,int output,int china){
 pthread_once(&once,init_runtime);
 if(atomic_load(&quarantined))return 204;
 if(!vfs_ready){if(VfsInit(root))return 201;fixed_root=strdup(root);vfs_ready=true;}
 if(!fixed_root||strcmp(fixed_root,root))return 207;
 if(VfsChdir("/"))return 205;
 // Guest ELF files are read by the interpreter, never executed by Darwin.
 // iOS may deny host X_OK even for a readable 0700 file in the app container.
 // Keep the VFS/readability checks; the loader validates the ELF and file mode.
 if(VfsAccess(AT_FDCWD,program,R_OK,0) || VfsAccess(AT_FDCWD,"/lib64/ld-linux-x86-64.so.2",R_OK,0))return 208;
 // The virtual stdio descriptors refer only to caller-owned channel copies.
 for(int guest=0;guest<3;guest++){
   struct VfsInfo*old=NULL;struct VfsInfo*wrapped=NULL;
   if(VfsFreeFd(guest,&old)==0)VfsFreeInfo(old);
   int channel=guest==0 ? input:guest==1 ? output:open("/dev/null",O_RDWR|O_CLOEXEC);
   if(channel<0 || HostfsWrapFd(channel,guest<2,&wrapped))return 206;
   if(VfsSetFd(guest,wrapped)<0){VfsFreeInfo(wrapped);return 206;}
 }
 struct Machine*m=NewMachine(NewSystem(XED_MACHINE_MODE_LONG),0);
 if(!m)return 202;
 g_machine=m;m->system->trapexit=true;m->system->blinksigs=~(u64)0;
 char*env[]={"PATH=/usr/bin:/bin","LANG=C",china ? "BBL_REGION=CN":"BBL_REGION=US","SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt","CURL_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt",NULL};
 for(int fd=0;fd<3;fd++)AddStdFd(&m->system->fds,fd);
 volatile bool loaded=false;
 for(;;){
  int interrupt=sigsetjmp(m->onhalt,1);
  if(!interrupt){m->canhalt=true;if(!loaded){LoadProgram(m,program,program,args,env,NULL);loaded=true;}Actor(m);}
  m->sysdepth=0;m->sigdepth=0;m->canhalt=false;m->nofault=false;m->insyscall=false;
  CollectPageLocks(m);CollectGarbage(m,0);
  if(interrupt==kMachineExitTrap){int status=m->system->exitcode;
    FreeMachine(m);g_machine=NULL;return status;}
  if(interrupt==kMachineFatalSystemSignal){atomic_store(&failure_reason,200);return 203;}
 }
}

static pthread_mutex_t runtime_lock=PTHREAD_MUTEX_INITIALIZER;
struct Invocation {const char*root;char*program;char**args;int input,output,china,result;};
static void* execute(void*opaque){
 struct Invocation*i=opaque;runtime_thread=true;
 pthread_cleanup_push(SVRuntimeThreadLeave,NULL);
 i->result=run_guest(i->root,i->program,i->args,i->input,i->output,i->china);
 pthread_cleanup_pop(1);
 return NULL;
}
int sv_bambu_runtime_run(const char*root,const char*program,char*const*arguments,int input,int output,int chinaRegion){
 if(!root||!program||!arguments||input<3||output<3||input==output||(chinaRegion!=0&&chinaRegion!=1))return -200;
 if(pthread_mutex_trylock(&runtime_lock))return -201;
 if(atomic_load(&quarantined)){pthread_mutex_unlock(&runtime_lock);return -202;}
 atomic_store(&group_exitcode,INT_MIN);
 pthread_mutex_lock(&threads_lock);guest_threads=1;pthread_mutex_unlock(&threads_lock);
 atomic_store(&failure_reason,0);atomic_store(&failure_opcode,0);atomic_store(&failure_ip,0);
 struct Invocation invocation={root,(char*)program,(char**)arguments,input,output,chinaRegion,-203};
 pthread_t worker;
 int error=pthread_create(&worker,NULL,execute,&invocation);
 if(!error)error=pthread_join(worker,NULL);
 if(error){pthread_mutex_lock(&threads_lock);if(guest_threads==1)guest_threads=0;pthread_mutex_unlock(&threads_lock);}
 struct timespec deadline;clock_gettime(CLOCK_REALTIME,&deadline);deadline.tv_sec+=15;
 pthread_mutex_lock(&threads_lock);
 while(guest_threads){if(pthread_cond_timedwait(&threads_changed,&threads_lock,&deadline)!=0)break;}
 bool stopped=guest_threads==0;pthread_mutex_unlock(&threads_lock);
 int result=error ? -204:invocation.result;
 if(stopped && result==-203 && atomic_load(&group_exitcode)!=INT_MIN)result=atomic_load(&group_exitcode);
 if(stopped){extern void SVRuntimeCloseVirtualDescriptors(void);SVRuntimeCloseVirtualDescriptors();}
 else {SVRuntimeQuarantine();result=-205;}

 if(result==-203 || result==201 || result==203)atomic_store(&quarantined,true);
 pthread_mutex_unlock(&runtime_lock);return result;
}
