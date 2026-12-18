#pragma once

#ifndef COM_ANDROID_CORE_LIBPROCESSGROUP_FLAGS_RECLAIM_MEMCG_BEFORE_REMOVAL
#define COM_ANDROID_CORE_LIBPROCESSGROUP_FLAGS_RECLAIM_MEMCG_BEFORE_REMOVAL false
#endif

#ifdef __cplusplus
namespace com::android::core::libprocessgroup::flags {
constexpr inline bool reclaim_memcg_before_removal() { return COM_ANDROID_CORE_LIBPROCESSGROUP_FLAGS_RECLAIM_MEMCG_BEFORE_REMOVAL; }
}
extern "C" {
#endif
static inline bool com_android_core_libprocessgroup_flags_reclaim_memcg_before_removal(void) { return COM_ANDROID_CORE_LIBPROCESSGROUP_FLAGS_RECLAIM_MEMCG_BEFORE_REMOVAL; }
#ifdef __cplusplus
}
#endif
