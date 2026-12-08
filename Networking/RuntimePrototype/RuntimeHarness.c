#include "../Core/ViewerBambuRuntime.h"
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <pthread.h>
extern unsigned sv_bambu_runtime_unknown_calls(unsigned);
extern unsigned sv_bambu_runtime_syscalls(unsigned);
static void* monitor(void*x){(void)x;for(int n=0;n<40;n++){sleep(15);fprintf(stderr,"DIAGNOSTIC_INTERVAL %d\n",n);for(unsigned i=0;i<4096;i++){unsigned count=sv_bambu_runtime_unknown_calls(i);if(count)fprintf(stderr,"UNSUPPORTED_SYSCALL %u COUNT %u\n",i,count);count=sv_bambu_runtime_syscalls(i);if(count)fprintf(stderr,"SYSCALL %u COUNT %u\n",i,count);}}return NULL;}
int main(int argc,char**argv){
 if(argc<4)return 2;
 pthread_t observer;pthread_create(&observer,NULL,monitor,NULL);
 int input=open(argv[2],O_RDONLY),output=dup(1);
 int result=sv_bambu_runtime_run(argv[1],argv[3],argv+3,input,output,0);
 close(input);close(output);printf("APP_RUNTIME_RETURNED=%d\n",result);return result;
}
