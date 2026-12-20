#pragma once
#include <android-base/unique_fd.h>
#include <cerrno>
#include <memory>
#include <string_view>
#include <unistd.h>
#include <vector>
#ifndef INCFS_DEFAULT_READ_TIMEOUT_MS
#define INCFS_DEFAULT_READ_TIMEOUT_MS 10000
#endif
#ifndef INCFS_DEFAULT_PAGE_READ_BUFFER_PAGES
#define INCFS_DEFAULT_PAGE_READ_BUFFER_PAGES 4
#endif
enum IncFsMountFlags { INCFS_MOUNT_CREATE_ONLY = 1, INCFS_MOUNT_TRUNCATE = 2 };
enum IncFsFd { CMD = 0, PENDING_READS = 1, LOGS = 2, BLOCKS_WRITTEN = 3, INCFS_FD_COUNT = 4 };
namespace android::incfs {
enum Features { none = 0, core = 1, v2 = 2 };
inline Features features() { return Features::none; }
inline bool enabled() { return false; }
inline bool isIncFsPath(std::string_view) { return false; }
struct Control {
    std::vector<android::base::unique_fd> releaseFds() {
        std::vector<android::base::unique_fd> fds(INCFS_FD_COUNT);
        return fds;
    }
    explicit operator bool() const { return false; }
};
struct MountOptions {
    IncFsMountFlags flags = INCFS_MOUNT_CREATE_ONLY;
    int defaultReadTimeoutMs = 0;
    int readLogBufferPages = 0;
    int readLogWakeupCount = 0;
    const char* sysfsName = nullptr;
};
using UniqueControl = Control;
inline UniqueControl mount(std::string_view, std::string_view, MountOptions) { return {}; }
inline int unmount(std::string_view) { return -ENOTSUP; }
inline UniqueControl createControl(int, int, int, int) { return {}; }
inline int setOptions(const UniqueControl&, MountOptions) { return -ENOTSUP; }
inline int bindMount(std::string_view, std::string_view) { return -ENOTSUP; }
}
