"""Add the private, bounded host DNS ABI to the isolated interpreter only."""
from pathlib import Path
import sys
p=Path(sys.argv[1])/'blink/syscall.c';s=p.read_text();before='void OpSyscall(P)'
helper='''static int SysSTLViewerResolve(struct Machine*m,i64 nameaddr,i64 outputaddr,u32 capacity) {
  extern int SVRuntimeResolveHost(const char*,unsigned char*,unsigned);
  char*name=LoadStr(m,nameaddr);unsigned char records[16*24];
  if(!name)return -1;
  if(capacity<sizeof(records))return einval();
  int count=SVRuntimeResolveHost(name,records,sizeof(records));
  if(count<0)return eagain();
  if(count && CopyToUserWrite(m,outputaddr,records,count*24)<0)return -1;
  return count;
}

'''
assert s.count(before)==1;s=s.replace(before,helper+before)
before='    default:\n    DefaultCase:\n';head,body=s.split('void OpSyscall(P)',1)
assert body.count(before)==1
body=body.replace(before,'''    case 0xf01: ax=SysSTLViewerResolve(m,di,si,dx);break;
'''+before)
p.write_text(head+'void OpSyscall(P)'+body)
