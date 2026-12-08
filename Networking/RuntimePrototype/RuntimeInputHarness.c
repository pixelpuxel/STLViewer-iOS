/* Credentials only on inherited stdin. No observer, auth file, or token argv. */
#include "../Core/ViewerBambuRuntime.h"
#include <unistd.h>
#include <stdio.h>
int main(int argc,char**argv){
 if(argc<3)return 2;
 int input=dup(STDIN_FILENO),output=dup(STDOUT_FILENO);
 int result=sv_bambu_runtime_run(argv[1],argv[2],argv+2,input,output,0);
 close(input);close(output);printf("APP_RUNTIME_RETURNED=%d REASON=%u OPCODE=%u IP=%llx\n",result,sv_bambu_runtime_failure_reason(),sv_bambu_runtime_failure_opcode(),sv_bambu_runtime_failure_ip());return result;
}
