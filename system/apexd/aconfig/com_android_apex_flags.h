#pragma once

#ifndef COM_ANDROID_APEX_FLAGS_MOUNT_BEFORE_DATA
#define COM_ANDROID_APEX_FLAGS_MOUNT_BEFORE_DATA true
#endif
#ifndef COM_ANDROID_APEX_FLAGS_EROFS_FILE_BACKED_MOUNT
#define COM_ANDROID_APEX_FLAGS_EROFS_FILE_BACKED_MOUNT true
#endif
#ifndef COM_ANDROID_APEX_FLAGS_MICRODROID_NO_LOOP_DEVICE
#define COM_ANDROID_APEX_FLAGS_MICRODROID_NO_LOOP_DEVICE true
#endif

#ifdef __cplusplus
namespace com::android::apex::flags {
constexpr inline bool mount_before_data() { return COM_ANDROID_APEX_FLAGS_MOUNT_BEFORE_DATA; }
constexpr inline bool erofs_file_backed_mount() { return COM_ANDROID_APEX_FLAGS_EROFS_FILE_BACKED_MOUNT; }
constexpr inline bool microdroid_no_loop_device() { return COM_ANDROID_APEX_FLAGS_MICRODROID_NO_LOOP_DEVICE; }
}
extern "C" {
#endif
static inline bool com_android_apex_flags_mount_before_data(void) { return COM_ANDROID_APEX_FLAGS_MOUNT_BEFORE_DATA; }
static inline bool com_android_apex_flags_erofs_file_backed_mount(void) { return COM_ANDROID_APEX_FLAGS_EROFS_FILE_BACKED_MOUNT; }
static inline bool com_android_apex_flags_microdroid_no_loop_device(void) { return COM_ANDROID_APEX_FLAGS_MICRODROID_NO_LOOP_DEVICE; }
#ifdef __cplusplus
}
#endif
