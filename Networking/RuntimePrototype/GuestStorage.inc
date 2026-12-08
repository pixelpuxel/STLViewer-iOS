/* Resolve statfs paths/descriptors inside VFS, never in the app fd namespace. */
static int SysSVFstatfs(struct Machine*m,int fd,i64 output){
 struct VfsInfo*info=NULL;int native=SVNativeGuestFd(fd,&info);if(native<0)return -1;
 int result=SysFstatfs(m,native,output),saved=errno;
 VfsFreeInfo(info);errno=saved;return result;
}
static int SysSVStatfs(struct Machine*m,i64 path,i64 output){
 char*name=LoadStr(m,path);if(!name)return -1;
 int fd=VfsOpen(AT_FDCWD,name,O_RDONLY|O_NONBLOCK|O_CLOEXEC,0);if(fd<0)return -1;
 int result=SysSVFstatfs(m,fd,output),saved=errno;
 VfsClose(fd);errno=saved;return result;
}
