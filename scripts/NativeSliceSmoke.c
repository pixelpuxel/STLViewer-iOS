#include "ViewerSliceBridge.h"
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

static char *field(void) {
    uint32_t length;
    if(fread(&length,sizeof(length),1,stdin)!=1 || length>256*1024)return NULL;
    char *value=(char*)calloc((size_t)length+1,1);
    if(!value)return NULL;
    if(fread(value,1,length,stdin)!=length){free(value);return NULL;}
    return value;
}
static void response(uint32_t code,const char *text) {
    uint32_t length=(uint32_t)strlen(text);
    fwrite(&code,sizeof(code),1,stdout);fwrite(&length,sizeof(length),1,stdout);fwrite(text,1,length,stdout);fflush(stdout);
}
static int worker(void) {
    // Reuse the same iOS process, just as repeated slicing does in the app.
    // Framing is private to this local test harness, not a network protocol.
    for(;;) {
        char *values[8]={0};
        for(int i=0;i<8;++i) {
            values[i]=field();
            if(!values[i]) {for(int j=0;j<8;++j)free(values[j]);return i==0 && feof(stdin) ? 0:65;}
        }
        // The app inspects first, then creates a separate slicing operation.
        SVSliceJob *inspection=sv_slice_create();if(!inspection)return 70;
        int inspected=sv_slice_inspect(inspection,values[0],values[4]);
        if(inspected) {
            response((uint32_t)inspected,sv_slice_error(inspection));sv_slice_destroy(inspection);
            for(int i=0;i<8;++i)free(values[i]);continue;
        }
        sv_slice_destroy(inspection);
        SVSliceJob *job=sv_slice_create();if(!job)return 70;
        if(atoi(values[7]))sv_slice_cancel(job);
        uint32_t code=(uint32_t)sv_slice_run(job,values[0],values[1],atoi(values[2]),values[3],values[4],values[5],values[6]);
        const char *text=code==0?sv_slice_result(job):sv_slice_error(job);
        response(code,text);
        sv_slice_destroy(job);for(int i=0;i<8;++i)free(values[i]);
    }
}

/* Executes the shipped iOS Simulator engine without launchd/UI services. */
int main(int argc,char **argv) {
    if(argc==2 && strcmp(argv[1],"--worker")==0)return worker();
    if(argc<7 || argc>9)return 64;
    SVSliceJob *job=sv_slice_create();
    if(!job)return 70;
    if(argc==9)sv_slice_cancel(job);
    int result=sv_slice_run(job,argv[1],argv[2],atoi(argv[3]),argv[4],argv[5],argv[6],argc>=8 ? argv[7]:"{}");
    if(result==0)puts(sv_slice_result(job));
    else fprintf(stderr,"Native slicing failed: %s\n",sv_slice_error(job));
    sv_slice_destroy(job);
    return result;
}
