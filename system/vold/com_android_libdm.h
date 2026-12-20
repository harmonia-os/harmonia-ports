#pragma once

#ifndef COM_ANDROID_LIBDM_DM_VERITY_VERIFY_IN_TASKLET
#define COM_ANDROID_LIBDM_DM_VERITY_VERIFY_IN_TASKLET false
#endif

#ifdef __cplusplus
namespace com::android::libdm {
constexpr inline bool dm_verity_verify_in_tasklet() { return COM_ANDROID_LIBDM_DM_VERITY_VERIFY_IN_TASKLET; }
}
extern "C" {
#endif
static inline bool com_android_libdm_dm_verity_verify_in_tasklet(void) { return COM_ANDROID_LIBDM_DM_VERITY_VERIFY_IN_TASKLET; }
#ifdef __cplusplus
}
#endif
