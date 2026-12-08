"""Keep loader errors and all descriptor cleanup inside the embedded guest."""
from pathlib import Path
import sys
root=Path(sys.argv[1])
p=root/'blink/loader.c';s=p.read_text();assert 'exit(EXIT_FAILURE_EXEC_FAILED);' in s
s='extern __attribute__((noreturn)) void SVRuntimeLoaderFailure(void);\n'+s.replace('exit(EXIT_FAILURE_EXEC_FAILED);','SVRuntimeLoaderFailure();');p.write_text(s)
p=root/'blink/vfs.c';s=p.read_text();s+='''
// Called only after all guest machines except the owning thread have stopped.
void SVRuntimeCloseVirtualDescriptors(void) {
  for (;;) {
    LOCK(&g_vfs.lock);
    struct Dll* e=dll_first(g_vfs.fds);
    int fd=e ? VFS_FD_CONTAINER(e)->fd : -1;
    UNLOCK(&g_vfs.lock);
    if(fd<0)break;
    struct VfsInfo* info=NULL;
    if(VfsFreeFd(fd,&info)==0)VfsFreeInfo(info);
  }
}
''';p.write_text(s)
p=root/'blink/memorymalloc.c';s=p.read_text();assert 'if (t < 10)' in s;s=s.replace('if (t < 10)','if (t < 320)');p.write_text(s)
