/* Resolve through the iOS host's configured resolver, without storing DNS IPs.
 * Fixed wire format consumed only by the bundled guest NSS adapter. */
#include <netdb.h>
#include <arpa/inet.h>
#include <stdint.h>
#include <string.h>
int SVRuntimeResolveHost(const char*name,unsigned char*out,unsigned capacity){
 size_t length=strnlen(name,254);if(!length||length>253||capacity<24)return -1;
 for(size_t i=0;i<length;i++){unsigned char c=name[i];if(!((c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||c=='.'||c=='-'))return -1;}
 struct addrinfo hints={0},*addresses=NULL;hints.ai_family=AF_UNSPEC;hints.ai_socktype=SOCK_STREAM;
 int rc=getaddrinfo(name,NULL,&hints,&addresses);if(rc)return rc==EAI_AGAIN ? -1:0;
 unsigned count=0;
 for(struct addrinfo*p=addresses;p&&count<16&&((count+1)*24)<=capacity;p=p->ai_next){
  unsigned char record[24]={0};
  if(p->ai_family==AF_INET){record[0]=4;memcpy(record+8,&((struct sockaddr_in*)p->ai_addr)->sin_addr,4);}
  else if(p->ai_family==AF_INET6){record[0]=6;uint32_t scope=((struct sockaddr_in6*)p->ai_addr)->sin6_scope_id;memcpy(record+4,&scope,4);memcpy(record+8,&((struct sockaddr_in6*)p->ai_addr)->sin6_addr,16);}
  else continue;
  int duplicate=0;for(unsigned i=0;i<count;i++)if(!memcmp(out+i*24,record,24)){duplicate=1;break;}
  if(!duplicate){memcpy(out+count*24,record,24);count++;}
 }
 freeaddrinfo(addresses);return (int)count;
}
