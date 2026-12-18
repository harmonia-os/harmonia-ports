#pragma once

#ifndef COM_ANDROID_INIT_FLAGS_IGNORE_BIONIC_SIGNAL_PROFILER_BEFORE_EXEC
#define COM_ANDROID_INIT_FLAGS_IGNORE_BIONIC_SIGNAL_PROFILER_BEFORE_EXEC true
#endif
#ifndef COM_ANDROID_INIT_FLAGS_ENABLE_INIT_EVENT_TIMESTAMP
#define COM_ANDROID_INIT_FLAGS_ENABLE_INIT_EVENT_TIMESTAMP true
#endif

#ifdef __cplusplus
namespace com::android::init::flags {
constexpr inline bool ignore_bionic_signal_profiler_before_exec() { return COM_ANDROID_INIT_FLAGS_IGNORE_BIONIC_SIGNAL_PROFILER_BEFORE_EXEC; }
constexpr inline bool enable_init_event_timestamp() { return COM_ANDROID_INIT_FLAGS_ENABLE_INIT_EVENT_TIMESTAMP; }
}
extern "C" {
#endif
static inline bool com_android_init_flags_ignore_bionic_signal_profiler_before_exec(void) { return COM_ANDROID_INIT_FLAGS_IGNORE_BIONIC_SIGNAL_PROFILER_BEFORE_EXEC; }
static inline bool com_android_init_flags_enable_init_event_timestamp(void) { return COM_ANDROID_INIT_FLAGS_ENABLE_INIT_EVENT_TIMESTAMP; }
#ifdef __cplusplus
}
#endif
