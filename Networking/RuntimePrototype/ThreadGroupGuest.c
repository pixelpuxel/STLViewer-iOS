/* An exit_group from a secondary guest thread must return to the host. */
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>
static void* finish(void*unused){(void)unused;usleep(30000);_Exit(37);}
int main(void){pthread_t worker;if(pthread_create(&worker,0,finish,0))return 47;for(;;)usleep(10000);}
