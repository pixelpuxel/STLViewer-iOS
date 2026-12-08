/* Account-free repeated invocation boundary/descriptor regression. */
#include "../Core/ViewerBambuRuntime.h"
#include <unistd.h>
#include <stdio.h>
#include <fcntl.h>
#include <string.h>
static int handles(void){int count=0;for(int fd=0;fd<4096;fd++)if(fcntl(fd,F_GETFD)>=0)count++;return count;}
int main(int argc,char**argv){
 if(argc!=2)return 2;
 char before[4096],after[4096];if(!getcwd(before,sizeof(before)))return 3;
 int sentinel=open("/dev/null",O_RDWR),baseline=-1;
 if(sentinel<0)return 4;
 int extra=fcntl(100,F_GETFD)<0 ? dup2(sentinel,100):-1;
 for(int round=0;round<4;round++){
  const char*programs[]={"/probe/epoll-guest","/probe/thread-signal-guest","/probe/thread-group-guest","/probe/futex-guest","/probe/signal-guest","/probe/storage-guest"};
  for(int n=0;n<6;n++){
   int input=open("/dev/null",O_RDONLY),output=dup(1);
   char*args[]={(char*)programs[n],NULL};
   int code=sv_bambu_runtime_run(argv[1],programs[n],args,input,output,0);
   close(input);close(output);
   int expected=n==2 ? 37:0;
   if(code!=expected){printf("BOUNDARY_FAILED round=%d case=%d return=%d\n",round,n,code);return 5;}
   if(fcntl(sentinel,F_GETFD)<0||!getcwd(after,sizeof(after))||strcmp(before,after))return 6;
  }
  if(round==0)baseline=handles();else if(handles()!=baseline){printf("HOST_FD_COUNT_CHANGED baseline=%d current=%d\n",baseline,handles());return 7;}
 }
 if(extra==100)close(100);close(sentinel);puts("REPEATED_GUEST_BOUNDARY_AND_FD_COUNTS_OK");return 0;
}
