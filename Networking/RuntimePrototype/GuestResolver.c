/* GNU libc NSS adapter. No credentials, logging, fixed DNS servers or relay. */
#define _GNU_SOURCE
#include <nss.h>
#include <netdb.h>
#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
#include <sys/syscall.h>
#define SV_HOST_RESOLVE 0xf01
__attribute__((visibility("default")))
enum nss_status _nss_stlviewer_gethostbyname4_r(const char*name,struct gaih_addrtuple**pat,char*buffer,size_t buflen,int*errnop,int*h_errnop,int32_t*ttlp){
 unsigned char records[16*24];long count=syscall(SV_HOST_RESOLVE,name,records,sizeof(records));
 if(count<=0){*errnop=count<0?EAGAIN:ENOENT;*h_errnop=count<0?TRY_AGAIN:HOST_NOT_FOUND;return count<0?NSS_STATUS_TRYAGAIN:NSS_STATUS_NOTFOUND;}
 if(count>16){*errnop=EINVAL;*h_errnop=NO_RECOVERY;return NSS_STATUS_UNAVAIL;}
 size_t skip=(-(uintptr_t)buffer)&(_Alignof(struct gaih_addrtuple)-1),len=strlen(name)+1;
 size_t need=skip+count*sizeof(struct gaih_addrtuple)+len;
 if(need>buflen){*errnop=ERANGE;*h_errnop=NETDB_INTERNAL;return NSS_STATUS_TRYAGAIN;}
 struct gaih_addrtuple*items=(void*)(buffer+skip);char*stored=(char*)(items+count);memcpy(stored,name,len);
 for(long i=0;i<count;i++){
  memset(&items[i],0,sizeof(items[i]));items[i].next=i+1<count?&items[i+1]:NULL;items[i].name=stored;
  items[i].family=records[i*24]==4?AF_INET:AF_INET6;
  memcpy(&items[i].scopeid,records+i*24+4,4);memcpy(items[i].addr,records+i*24+8,items[i].family==AF_INET?4:16);
 }
 *pat=items;if(ttlp)*ttlp=0;*errnop=0;*h_errnop=NETDB_SUCCESS;return NSS_STATUS_SUCCESS;
}
__attribute__((visibility("default")))
enum nss_status _nss_stlviewer_gethostbyname3_r(const char*name,int af,struct hostent*result,char*buffer,size_t buflen,int*errnop,int*h_errnop,int32_t*ttlp,char**canonp){
 if(af!=AF_INET&&af!=AF_INET6){*errnop=EAFNOSUPPORT;*h_errnop=NO_RECOVERY;return NSS_STATUS_UNAVAIL;}
 unsigned char records[16*24];long total=syscall(SV_HOST_RESOLVE,name,records,sizeof(records));
 if(total<=0){*errnop=total<0?EAGAIN:ENOENT;*h_errnop=total<0?TRY_AGAIN:HOST_NOT_FOUND;return total<0?NSS_STATUS_TRYAGAIN:NSS_STATUS_NOTFOUND;}
 if(total>16){*errnop=EINVAL;*h_errnop=NO_RECOVERY;return NSS_STATUS_UNAVAIL;}
 int count=0,width=af==AF_INET?4:16;for(long i=0;i<total;i++)if(records[i*24]==(af==AF_INET?4:6))count++;
 if(!count){*errnop=ENOENT;*h_errnop=NO_DATA;return NSS_STATUS_NOTFOUND;}
 size_t skip=(-(uintptr_t)buffer)&(_Alignof(char*)-1),len=strlen(name)+1;
 size_t need=skip+(count+2)*sizeof(char*)+count*width+len;
 if(need>buflen){*errnop=ERANGE;*h_errnop=NETDB_INTERNAL;return NSS_STATUS_TRYAGAIN;}
 char**aliases=(void*)(buffer+skip);aliases[0]=NULL;char**list=aliases+1;char*data=(char*)(list+count+1);int n=0;
 for(long i=0;i<total;i++)if(records[i*24]==(af==AF_INET?4:6)){list[n]=data+n*width;memcpy(list[n],records+i*24+8,width);n++;}
 list[count]=NULL;char*stored=data+count*width;memcpy(stored,name,len);
 result->h_name=stored;result->h_aliases=aliases;result->h_addrtype=af;result->h_length=width;result->h_addr_list=list;
 if(canonp)*canonp=stored;if(ttlp)*ttlp=0;*errnop=0;*h_errnop=NETDB_SUCCESS;return NSS_STATUS_SUCCESS;
}
__attribute__((visibility("default")))
enum nss_status _nss_stlviewer_gethostbyname2_r(const char*n,int af,struct hostent*r,char*b,size_t l,int*e,int*h){return _nss_stlviewer_gethostbyname3_r(n,af,r,b,l,e,h,NULL,NULL);}
__attribute__((visibility("default")))
enum nss_status _nss_stlviewer_gethostbyname_r(const char*n,struct hostent*r,char*b,size_t l,int*e,int*h){return _nss_stlviewer_gethostbyname3_r(n,AF_INET,r,b,l,e,h,NULL,NULL);}
