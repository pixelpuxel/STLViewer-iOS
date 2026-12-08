/* Standard Linux thread signals. No SDK, account or network. */
#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <stdlib.h>
#include <stdio.h>
static volatile sig_atomic_t delivered;
static void receive(int sig){if(sig==SIGUSR1)delivered++;}
int main(int argc,char**argv){
 if(argc==2){abort();return 20;}
 struct sigaction action={0};action.sa_handler=receive;sigemptyset(&action.sa_mask);
 if(sigaction(SIGUSR1,&action,0))return 21;
 long tid=syscall(SYS_gettid),pid=getpid();
 if(syscall(SYS_tgkill,pid,tid,0))return 22;
 if(syscall(SYS_tgkill,pid,tid,SIGUSR1)||delivered!=1)return 23;
 errno=0;if(syscall(SYS_tgkill,pid+1,tid,SIGUSR1)!=-1||errno!=EPERM)return 24;
 errno=0;if(syscall(SYS_tkill,12345,SIGUSR1)!=-1||errno!=ESRCH)return 25;
 errno=0;if(syscall(SYS_tgkill,pid,tid,SIGSTOP)!=-1||errno!=EOPNOTSUPP)return 26;
 puts("GUEST_THREAD_SIGNALS_ISOLATED");return 0;
}
