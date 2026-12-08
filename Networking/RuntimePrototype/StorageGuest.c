#define _GNU_SOURCE
#include <sys/vfs.h>
#include <fcntl.h>
#include <errno.h>
#include <stdio.h>
#include <unistd.h>
int main(void){
 struct statfs root,file;
 if(statfs("/",&root)||root.f_bsize<=0)return 61;
 errno=0;if(statfs("/System",&file)!=-1||errno!=ENOENT)return 62;
 errno=0;if(fstatfs(100,&file)!=-1||errno!=EBADF)return 63;
 int fd=open("/lib64/ld-linux-x86-64.so.2",O_RDONLY);if(fd<0)return 64;
 if(fstatfs(fd,&file)||file.f_bsize!=root.f_bsize)return 65;
 close(fd);puts("GUEST_STATFS_VFS_ISOLATED");return 0;
}
