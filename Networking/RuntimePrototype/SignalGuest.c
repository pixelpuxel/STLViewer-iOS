/* Standard Linux signal/ucontext checks. No SDK, key or network involved. */
#define _GNU_SOURCE
#include <signal.h>
#include <ucontext.h>
#include <unistd.h>
#include <stdio.h>
static volatile sig_atomic_t hlt_ok,ud_ok;
static void fault(int sig,siginfo_t*info,void*opaque){
 ucontext_t*ctx=opaque;
 if(sig==SIGSEGV){
  if(info->si_code!=SI_KERNEL||info->si_addr!=0||ctx->uc_mcontext.gregs[REG_TRAPNO]!=13||ctx->uc_mcontext.gregs[REG_ERR]!=0)_exit(41);
  hlt_ok++;ctx->uc_mcontext.gregs[REG_RIP]++;ctx->uc_mcontext.gregs[REG_RAX]=0x1234;
 }else if(sig==SIGILL){
  if(ctx->uc_mcontext.gregs[REG_TRAPNO]!=6)_exit(42);
  ud_ok++;ctx->uc_mcontext.gregs[REG_RIP]+=2;
 }else _exit(43);
}
int main(void){
 struct sigaction action={0};action.sa_sigaction=fault;action.sa_flags=SA_SIGINFO;sigemptyset(&action.sa_mask);
 if(sigaction(SIGSEGV,&action,0)||sigaction(SIGILL,&action,0))return 44;
 unsigned long result;__asm__ volatile("hlt":"=a"(result):"a"(0):"memory");
 if(result!=0x1234||hlt_ok!=1)return 45;
 __asm__ volatile("ud2":::"memory");if(ud_ok!=1)return 46;
 puts("GUEST_SIGNAL_CONTEXT_OK");return 0;
}
