#pragma once
#ifdef __cplusplus
extern "C" {
#endif
// Synchronous on a dedicated internal pthread; caller must use a background task.
// Arguments contain paths only. Credentials travel through input, never argv.
// Native input/output remain owned by the caller; VFS owns private duplicates.
int sv_bambu_runtime_run(const char *root,const char *program,char *const *arguments,int input,int output,int chinaRegion);
unsigned sv_bambu_runtime_failure_reason(void);
unsigned sv_bambu_runtime_failure_opcode(void);
unsigned long long sv_bambu_runtime_failure_ip(void);
#ifdef __cplusplus
}
#endif
