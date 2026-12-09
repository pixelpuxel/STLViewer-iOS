/* Regression: readable interpreter data on a host that denies native execution.
 * This executable is QA-only; it never authenticates or sends a printer job.
 */
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
static unsigned denied_exec;
int faccessat(int fd,const char*path,int mode,int flags) {
 if(mode&X_OK){denied_exec++;errno=EACCES;return -1;}
 int(*host)(int,const char*,int,int)=dlsym(RTLD_NEXT,"faccessat");
 if(!host){errno=ENOSYS;return -1;}
 return host(fd,path,mode,flags);
}
#define main boundary_main
#include "RuntimeBoundaryHarness.c"
#undef main
int main(int argc,char**argv) {
 if(argc!=2 && !(argc==3 && !strcmp(argv[2],"--sdk-load")))return 2;
 if(faccessat(AT_FDCWD,argv[1],X_OK,0)!=-1 || errno!=EACCES)return 3;
 if(argc==3){
  char*args[]={"/runtime/cloud-bridge","/runtime/libbambu_networking.so","/qa-config","/runtime/cert","--check",NULL};
  int input=open("/dev/null",O_RDONLY),output=dup(1);
  int code=sv_bambu_runtime_run(argv[1],args[0],args,input,output,0);
  close(input);close(output);
  // EOF at the authentication gate must exit with 6, without an account/start.
  printf("NOEXEC_SDK_AUTH_EOF_RETURN=%d HOST_NOEXEC_DENIALS=%u\n",code,denied_exec);
  return code==6 ? 0:4;
 }
 int result=boundary_main(argc,argv);
 printf("HOST_NOEXEC_DENIALS=%u BOUNDARY_RESULT=%d\n",denied_exec,result);
 return result;
}
