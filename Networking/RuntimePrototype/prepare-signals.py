"""Match Linux x86 general-protection signals; do not change guest binaries."""
from pathlib import Path
import sys
root=Path(sys.argv[1]);p=root/'blink/throw.c';s=p.read_text().replace('#include \"blink/machine.h\"','#include \"blink/machine.h\"\n#include \"blink/modrm.h\"')
before='''    case kMachineHalt:
    case kMachineDecodeError:''';after='''    case kMachineHalt:
      RestoreIp(m);
      m->faultaddr = 0;
      DeliverSignalToUser(m, SIGSEGV_LINUX, SI_KERNEL_LINUX);
      break;
    case kMachineDecodeError:''';assert s.count(before)==1;s=s.replace(before,after)
before='''      m->faultaddr = m->ip;
      DeliverSignalToUser(m, SIGILL_LINUX, ILL_PRVOPC_LINUX);''';after='''      m->faultaddr = 0;
      DeliverSignalToUser(m, SIGSEGV_LINUX, SI_KERNEL_LINUX);''';assert s.count(before)==1;s=s.replace(before,after)
before='''void OpHlt(P) {
  if (Cpl(m) == 0''';after='''void OpHlt(P) {
  if (Lock(rde)) { OpUdImpl(m); return; }
  if (Cpl(m) == 0''';assert s.count(before)==1;s=s.replace(before,after);p.write_text(s)
p=root/'blink/signal.c';s=p.read_text();before='  Write64(sf.uc.sigmask, m->sigmask);';after='''  // Linux ucontext records the architectural trap, not Blink's enum.
  switch(m->trapno) {
    case kMachineDivideError: Write64(sf.uc.trapno,0);break;
    case kMachineDecodeError:
    case kMachineUndefinedInstruction: Write64(sf.uc.trapno,6);break;
    case kMachineHalt:
    case kMachineProtectionFault: Write64(sf.uc.trapno,13);Write64(sf.uc.err,0);break;
    case kMachineSegmentationFault: Write64(sf.uc.trapno,14);break;
    case kMachineFpuException: Write64(sf.uc.trapno,16);break;
    case kMachineSimdException: Write64(sf.uc.trapno,19);break;
  }
  Write64(sf.uc.sigmask, m->sigmask);''';assert s.count(before)==1;s=s.replace(before,after);p.write_text(s)
