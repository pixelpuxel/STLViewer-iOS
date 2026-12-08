/* No credentials. Compare guest resolver availability, without emitting IPs. */
#define _GNU_SOURCE
#include <netdb.h>
#include <stdio.h>
#include <sys/socket.h>
#include <unistd.h>
#include <sys/syscall.h>
#include <dlfcn.h>
#include <errno.h>
int main(void){
 unsigned char records[384];long countNative=syscall(0xf01,"api.bambulab.com",records,sizeof(records));printf("HOST_RESOLVER_COUNT=%ld ERRNO=%d\n",countNative,errno);
 void*adapter=dlopen("/usr/lib/x86_64-linux-gnu/libnss_stlviewer.so.2",RTLD_NOW);printf("NSS_ADAPTER_LOADED=%d\n",adapter!=NULL);
 struct addrinfo hints={0},*result=0;hints.ai_socktype=SOCK_STREAM;hints.ai_family=AF_UNSPEC;
 int rc=getaddrinfo("api.bambulab.com","443",&hints,&result),count=0;
 if(!rc){for(struct addrinfo*p=result;p;p=p->ai_next)count++;freeaddrinfo(result);}
 printf("GUEST_DNS_RESULT=%d ADDRESSES=%d\n",rc,count);return rc ? 1:0;
}
