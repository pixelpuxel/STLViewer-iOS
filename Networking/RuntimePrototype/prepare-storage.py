"""Keep statfs filesystem and descriptor lookups inside the guest root."""
from pathlib import Path
import sys
root=Path(sys.argv[1]);here=Path(__file__).resolve().parent
(root/'blink/stlviewer_storage.inc').write_bytes((here/'GuestStorage.inc').read_bytes())
p=root/'blink/syscall.c';s=p.read_text();line='#include "blink/stlviewer_epoll.inc"';assert s.count(line)==1;s=s.replace(line,line+'\n#include "blink/stlviewer_storage.inc"')
s=s.replace('"statfs", SysStatfs,','"statfs", SysSVStatfs,').replace('"fstatfs", SysFstatfs,','"fstatfs", SysSVFstatfs,');p.write_text(s)
