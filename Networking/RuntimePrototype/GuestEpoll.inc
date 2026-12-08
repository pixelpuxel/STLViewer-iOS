/* Linux epoll ABI -> epoll-shim/kqueue. All fds are acquired from guest VFS. */
#define EPOLL_SHIM_DISABLE_WRAPPER_MACROS
#include <sys/epoll.h>
#include "blink/hostfs.h"
extern int VfsGetFd(int,struct VfsInfo**);
extern int epoll_shim_close(int);
static int SVNativeGuestFd(int fd,struct VfsInfo**info){
 if(VfsGetFd(fd,info))return -1;
 if(!(*info)->device||(*info)->device->ops->Close!=HostfsClose){VfsFreeInfo(*info);*info=NULL;return eopnotsupp();}
 return ((struct HostfsInfo*)(*info)->data)->filefd;
}
static int SysSVEpollCreate1(struct Machine*m,int flags){
 if(flags&~0x80000)return einval();
 int native=epoll_create1(flags ? EPOLL_CLOEXEC:0);if(native<0)return -1;
 struct VfsInfo*info=NULL;
 if(HostfsWrapFd(native,false,&info)){epoll_shim_close(native);return -1;}
 int fd=VfsAddFd(info);
 if(fd<0){VfsFreeInfo(info);return -1;}
 int limit=GetFileDescriptorLimit(m->system);
 if(fd>=limit){VfsClose(fd);return emfile();}
 LOCK(&m->system->fds.lock);AddFd(&m->system->fds,fd,flags ? O_CLOEXEC:0);UNLOCK(&m->system->fds.lock);
 return fd;
}
static int SysSVEpollCreate(struct Machine*m,int size){return size>0 ? SysSVEpollCreate1(m,0):einval();}
static int SysSVEpollCtl(struct Machine*m,int epfd,int op,int fd,i64 eventaddr){
 if(op<1||op>3)return einval();
 unsigned char bytes[12];struct epoll_event event={0};
 if(op!=2){if(CopyFromUserRead(m,bytes,eventaddr,12))return -1;event.events=Read32(bytes);event.data.u64=Read64(bytes+4);}
 struct VfsInfo*epinfo=NULL,*fdinfo=NULL;
 int native=SVNativeGuestFd(epfd,&epinfo);if(native<0)return -1;
 int target=SVNativeGuestFd(fd,&fdinfo);
 int result=target<0 ? -1:epoll_ctl(native,op,target,op==2 ? NULL:&event);
 int saved=errno;if(fdinfo)VfsFreeInfo(fdinfo);VfsFreeInfo(epinfo);errno=saved;return result;
}
static int SVEpollWait(struct Machine*m,int epfd,i64 output,int maximum,struct timespec deadline,i64 maskaddr,u64 masksize){
 if(maximum<=0||maximum>4096)return einval();
 if(!IsValidMemory(m,output,(u64)maximum*12,PROT_WRITE))return efault();
 u64 savedMask=m->sigmask;bool masked=false;
 if(maskaddr){unsigned char mask[8];if(masksize!=8)return einval();if(CopyFromUserRead(m,mask,maskaddr,8))return -1;m->sigmask=Read64(mask);masked=true;}
 struct VfsInfo*info=NULL;int native=SVNativeGuestFd(epfd,&info);if(native<0){m->sigmask=savedMask;return -1;}
 struct epoll_event*events=calloc(maximum,sizeof(*events));
 if(!events){VfsFreeInfo(info);m->sigmask=savedMask;return enomem();}
 int result=-1;
 for(;;){
  if(CheckInterrupt(m,false)){errno=EINTR;break;}
  struct timespec remaining=SubtractTime(deadline,GetTime());
  int timeout=remaining.tv_sec<0 ? 0:remaining.tv_sec>0 ? 50:(int)MIN(50,(remaining.tv_nsec+999999)/1000000);
  result=epoll_wait(native,events,maximum,timeout);
  if(result!=0||CompareTime(GetTime(),deadline)>=0)break;
 }
 int saved=errno;
 if(result>0){for(int index=0;index<result;index++){unsigned char bytes[12];Write32(bytes,events[index].events);Write64(bytes+4,events[index].data.u64);if(CopyToUserWrite(m,output+index*12,bytes,12)){result=-1;saved=errno;break;}}}
 free(events);VfsFreeInfo(info);if(masked)m->sigmask=savedMask;errno=saved;return result;
}
static int SysSVEpollWait(struct Machine*m,int fd,i64 out,int max,int timeout){return SVEpollWait(m,fd,out,max,timeout<0 ? GetMaxTime():AddTime(GetTime(),FromMilliseconds(timeout)),0,0);}
static int SysSVEpollPwait(struct Machine*m,int fd,i64 out,int max,int timeout,i64 mask,u64 masksize){return SVEpollWait(m,fd,out,max,timeout<0 ? GetMaxTime():AddTime(GetTime(),FromMilliseconds(timeout)),mask,masksize);}
static int SysSVEpollPwait2(struct Machine*m,int fd,i64 out,int max,i64 timeout,i64 mask,u64 masksize){
 struct timespec deadline=GetMaxTime(),duration;
 if(timeout){if(LoadTimespecR(m,timeout,&duration))return -1;if(duration.tv_sec<0||duration.tv_nsec<0||duration.tv_nsec>=1000000000)return einval();deadline=AddTime(GetTime(),duration);}
 return SVEpollWait(m,fd,out,max,deadline,mask,masksize);
}
