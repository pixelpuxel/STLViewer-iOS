"""Support glibc's full-mask FUTEX_WAIT_BITSET with absolute deadlines.

Selective bitset wakeups are deliberately not advertised. The native SDK uses
MATCH_ANY waits/wakes; unrelated selective operations return ENOSYS.
"""
from pathlib import Path
import sys
p=Path(sys.argv[1])/'blink/syscall.c';s=p.read_text()
before='    deadline = AddTime(now, timeout);'
after='''    if (timeout.tv_sec < 0) return einval();
    if ((op & ~FUTEX_CLOCK_REALTIME_LINUX) == FUTEX_WAIT_BITSET_LINUX) {
      if (op & FUTEX_CLOCK_REALTIME_LINUX) {
        deadline = timeout;
      } else {
        struct timespec monotonic = GetMonotonic();
        if (CompareTime(timeout, monotonic) <= 0) {
          deadline = now;
        } else {
          struct timespec remaining;
          remaining.tv_sec = timeout.tv_sec - monotonic.tv_sec;
          remaining.tv_nsec = timeout.tv_nsec - monotonic.tv_nsec;
          if (remaining.tv_nsec < 0) { --remaining.tv_sec; remaining.tv_nsec += 1000000000; }
          deadline = AddTime(now, remaining);
        }
      }
    } else {
      deadline = AddTime(now, timeout);
    }'''
assert s.count(before)==1;s=s.replace(before,after)
before='''      // will be supported soon
      // avoid logging when cosmo feature checks this
      if (!m->system->iscosmo)
        goto DefaultCase;
      return einval();'''
after='''      if (!val3) return einval();
      if (val3 != 0xffffffffu) return enosys();
      return SysFutexWait(m, uaddr, op, val, timeout_addr);
    case 10: // FUTEX_WAKE_BITSET
      if (!val3) return einval();
      if (val3 != 0xffffffffu) return enosys();
      return SysFutexWake(m, uaddr, val);'''
assert s.count(before)==1;s=s.replace(before,after);p.write_text(s)
