#pragma once
#include <cstddef>
#include <unistd.h>
namespace android::meminfo {
inline size_t kernel_page_size() {
    long p = sysconf(_SC_PAGESIZE);
    return p > 0 ? static_cast<size_t>(p) : 4096;
}
inline size_t GetKernelPageSize() { return kernel_page_size(); }
}
