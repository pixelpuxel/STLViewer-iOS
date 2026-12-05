#pragma once
#ifdef __cplusplus
extern "C" {
#endif
typedef struct SVSliceJob SVSliceJob;
SVSliceJob *sv_slice_create(void);
void sv_slice_destroy(SVSliceJob *);
void sv_slice_cancel(SVSliceJob *);
float sv_slice_progress(const SVSliceJob *);
int sv_slice_phase(const SVSliceJob *);
const char *sv_slice_result(const SVSliceJob *);
const char *sv_slice_error(const SVSliceJob *);
int sv_slice_inspect(SVSliceJob *, const char *source, const char *temporary_directory);
int sv_slice_run(SVSliceJob *, const char *source, const char *profile, int plate_index, const char *output, const char *temporary_directory, const char *bed_type, const char *overrides_json);
int sv_slice_configuration(SVSliceJob *, const char *source, const char *profile, int plate_index, const char *temporary_directory);
const char *sv_slice_engine_version(void);
#ifdef __cplusplus
}
#endif
