/* Account-free Linux guest checks for the embedding boundary. */
#include <unistd.h>
#include <fcntl.h>
#include <sys/time.h>
#include <sys/stat.h>
#include <errno.h>
#include <sys/syscall.h>
#include <string.h>
int main(void){
 char cwd[512];
 if(!getcwd(cwd,sizeof(cwd))||strcmp(cwd,"/"))return 20;
 if(chdir("/tmp"))return 21;
 int fd=open("guest-boundary-test",O_CREAT|O_RDWR,0600);if(fd<0)return 22;
 if(write(fd,"guest",5)!=5)return 23;close(fd);
 struct itimerval timer={{0,0},{0,1000}};
 errno=0;if(setitimer(ITIMER_REAL,&timer,0)!=-1||errno!=ENOSYS)return 24;
 char *args[]={"/bin/forbidden",0};errno=0;
 if(execve(args[0],args,0)!=-1||errno!=ENOSYS)return 25;
 errno=0;if(syscall(SYS_umask,0)!=-1||errno!=ENOSYS)return 26;
 // A descriptor chosen by the guest is in its VFS namespace.
 if(dup2(1,100)<0)return 27;close(100);
 if(open("/SystemRoot/etc/passwd",O_RDONLY)>=0)return 28;
 if(open("/../../etc/passwd",O_RDONLY)>=0)return 29;
 return write(1,"GUEST_BOUNDARY_OK\n",18)==18?0:30;
}
