#pragma once

#ifndef COM_ANDROID_UEVENTD_FLAGS_ENABLE_THREADPOOL_COLDBOOT
#define COM_ANDROID_UEVENTD_FLAGS_ENABLE_THREADPOOL_COLDBOOT true
#endif

#ifdef __cplusplus
namespace com::android::ueventd::flags {
constexpr inline bool enable_threadpool_coldboot() { return COM_ANDROID_UEVENTD_FLAGS_ENABLE_THREADPOOL_COLDBOOT; }
}
extern "C" {
#endif
static inline bool com_android_ueventd_flags_enable_threadpool_coldboot(void) { return COM_ANDROID_UEVENTD_FLAGS_ENABLE_THREADPOOL_COLDBOOT; }
#ifdef __cplusplus
}
#endif
