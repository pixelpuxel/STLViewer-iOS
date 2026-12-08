/* No account/network. Verify the wait operations used by modern glibc. */
#define _GNU_SOURCE
#include <linux/futex.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <pthread.h>
#include <stdatomic.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
static _Atomic int value;
static void* pulse(void*unused){(void)unused;struct timespec t={0,30000000};nanosleep(&t,0);atomic_store(&value,1);syscall(SYS_futex,&value,FUTEX_WAKE_PRIVATE,1,0,0,0);return 0;}
static int timeout_test(clockid_t clock,int flags){
 struct timespec deadline,start,end;clock_gettime(clock,&deadline);deadline.tv_nsec+=20000000;
 if(deadline.tv_nsec>=1000000000){deadline.tv_nsec-=1000000000;deadline.tv_sec++;}
 clock_gettime(CLOCK_MONOTONIC,&start);errno=0;
 long rc=syscall(SYS_futex,&value,FUTEX_WAIT_BITSET_PRIVATE|flags,0,&deadline,0,FUTEX_BITSET_MATCH_ANY);
 if(rc!=-1||errno!=ETIMEDOUT)return 1;
 clock_gettime(CLOCK_MONOTONIC,&end);double elapsed=end.tv_sec-start.tv_sec+(end.tv_nsec-start.tv_nsec)/1e9;
 return elapsed<.01||elapsed>3;
}
int main(void){
 if(timeout_test(CLOCK_MONOTONIC,0))return 31;
 if(timeout_test(CLOCK_REALTIME,FUTEX_CLOCK_REALTIME))return 32;
 pthread_t worker;if(pthread_create(&worker,0,pulse,0))return 33;
 struct timespec deadline;clock_gettime(CLOCK_MONOTONIC,&deadline);deadline.tv_sec+=3;
 long rc=syscall(SYS_futex,&value,FUTEX_WAIT_BITSET_PRIVATE,0,&deadline,0,FUTEX_BITSET_MATCH_ANY);
 if(rc && errno!=EAGAIN)return 34;
 if(pthread_join(worker,0)||atomic_load(&value)!=1)return 35;
 errno=0;if(syscall(SYS_futex,&value,FUTEX_WAIT_BITSET_PRIVATE,0,&deadline,0,FUTEX_BITSET_MATCH_ANY)!=-1||errno!=EAGAIN)return 36;
 pthread_mutex_t mutex=PTHREAD_MUTEX_INITIALIZER;pthread_cond_t condition=PTHREAD_COND_INITIALIZER;
 pthread_mutex_lock(&mutex);clock_gettime(CLOCK_REALTIME,&deadline);deadline.tv_nsec+=20000000;
 if(deadline.tv_nsec>=1000000000){deadline.tv_nsec-=1000000000;deadline.tv_sec++;}
 if(pthread_cond_timedwait(&condition,&mutex,&deadline)!=ETIMEDOUT)return 37;
 pthread_mutex_unlock(&mutex);puts("GUEST_FUTEX_OK");return 0;
}
