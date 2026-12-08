/* Real Linux epoll calls exercised through native VFS adapter. No network. */
#define _GNU_SOURCE
#include <sys/epoll.h>
#include <sys/socket.h>
#include <fcntl.h>
#include <errno.h>
#include <stdio.h>
#include <unistd.h>
int main(void){
 int pair[2];if(socketpair(AF_UNIX,SOCK_STREAM,0,pair))return 31;
 int ep=epoll_create1(EPOLL_CLOEXEC);if(ep<0)return 32;
 if(!(fcntl(ep,F_GETFD)&FD_CLOEXEC))return 33;
 struct epoll_event event={.events=EPOLLIN,.data.u64=0xfedcba9876543210ULL},out[4];
 if(epoll_ctl(ep,EPOLL_CTL_ADD,pair[0],&event))return 34;
 errno=0;if(epoll_ctl(ep,EPOLL_CTL_ADD,pair[0],&event)!=-1||errno!=EEXIST)return 35;
 if(epoll_wait(ep,out,4,0)!=0)return 36;
 if(write(pair[1],"abc",3)!=3)return 37;
 if(epoll_wait(ep,out,4,100)!=1||!(out[0].events&EPOLLIN)||out[0].data.u64!=event.data.u64)return 38;
 if(epoll_wait(ep,out,4,0)!=1)return 39;
 event.events=EPOLLIN|EPOLLET|EPOLLONESHOT;
 if(epoll_ctl(ep,EPOLL_CTL_MOD,pair[0],&event))return 40;
 if(epoll_wait(ep,out,4,100)!=1)return 41;
 if(epoll_wait(ep,out,4,0)!=0)return 42;
 char bytes[3];if(read(pair[0],bytes,3)!=3)return 43;
 if(epoll_ctl(ep,EPOLL_CTL_MOD,pair[0],&event))return 44;
 if(write(pair[1],"a",1)!=1||epoll_wait(ep,out,4,100)!=1)return 45;
 if(epoll_ctl(ep,EPOLL_CTL_DEL,pair[0],0)||epoll_wait(ep,out,4,0)!=0)return 46;
 errno=0;if(epoll_ctl(ep,EPOLL_CTL_ADD,12345,&event)!=-1||errno!=EBADF)return 47;
 close(pair[0]);close(pair[1]);close(ep);
 for(int i=0;i<32;i++){ep=epoll_create1(0);if(ep<0||close(ep))return 48;}
 puts("GUEST_EPOLL_VFS_LEVEL_EDGE_ONESHOT_OK");return 0;
}
