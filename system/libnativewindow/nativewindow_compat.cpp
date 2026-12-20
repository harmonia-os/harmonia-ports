// Lightweight LLNDK libnativewindow implementation for vendor HALs.
// Provides real ANativeWindow vtable dispatch and AHardwareBuffer stubs/wrappers
// without pulling in libui/libgui.

#include <android/data_space.h>
#include <android/hardware_buffer.h>
#include <android/native_window.h>
#include <cutils/native_handle.h>
#include <errno.h>
#include <stdint.h>
#include <system/window.h>
#include <vndk/hardware_buffer.h>
#include <vndk/window.h>

extern "C" {

// --- ANativeWindow vtable dispatch ---

void ANativeWindow_acquire(ANativeWindow* window) {
    if (window && window->common.incRef) window->common.incRef(&window->common);
}

void ANativeWindow_release(ANativeWindow* window) {
    if (window && window->common.decRef) window->common.decRef(&window->common);
}

int32_t ANativeWindow_getWidth(ANativeWindow* window) {
    int value = 0;
    if (!window || !window->query) return -EINVAL;
    int res = window->query(window, NATIVE_WINDOW_WIDTH, &value);
    return res < 0 ? res : value;
}

int32_t ANativeWindow_getHeight(ANativeWindow* window) {
    int value = 0;
    if (!window || !window->query) return -EINVAL;
    int res = window->query(window, NATIVE_WINDOW_HEIGHT, &value);
    return res < 0 ? res : value;
}

int32_t ANativeWindow_getFormat(ANativeWindow* window) {
    int value = 0;
    if (!window || !window->query) return -EINVAL;
    int res = window->query(window, NATIVE_WINDOW_FORMAT, &value);
    return res < 0 ? res : value;
}

int32_t ANativeWindow_setBuffersGeometry(ANativeWindow* window, int32_t width, int32_t height, int32_t format) {
    if (!window || !window->perform) return -EINVAL;
    int err = window->perform(window, NATIVE_WINDOW_SET_BUFFERS_FORMAT, format);
    if (!err) err = window->perform(window, NATIVE_WINDOW_SET_BUFFERS_USER_DIMENSIONS, width, height);
    return err;
}

int ANativeWindow_setBuffersDimensions(ANativeWindow* window, uint32_t width, uint32_t height) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_BUFFERS_DIMENSIONS, width, height);
}

int32_t ANativeWindow_setBuffersFormat(ANativeWindow* window, int32_t format) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_BUFFERS_FORMAT, format);
}

int32_t ANativeWindow_setUsage(ANativeWindow* window, uint64_t usage) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_USAGE64, usage);
}

int32_t ANativeWindow_setBufferCount(ANativeWindow* window, size_t bufferCount) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_BUFFER_COUNT, bufferCount);
}

int32_t ANativeWindow_setBuffersTimestamp(ANativeWindow* window, int64_t timestamp) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_BUFFERS_TIMESTAMP, timestamp);
}

int32_t ANativeWindow_setBuffersDataSpace(ANativeWindow* window, int32_t dataSpace) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_BUFFERS_DATASPACE, dataSpace);
}

int32_t ANativeWindow_getBuffersDataSpace(ANativeWindow* window) {
    int value = 0;
    if (!window || !window->query) return -EINVAL;
    int res = window->query(window, NATIVE_WINDOW_DATASPACE, &value);
    return res < 0 ? res : value;
}

int32_t ANativeWindow_getBuffersDefaultDataSpace(ANativeWindow* window) {
    int value = 0;
    if (!window || !window->query) return -EINVAL;
    int res = window->query(window, NATIVE_WINDOW_DEFAULT_DATASPACE, &value);
    return res < 0 ? res : value;
}

int32_t ANativeWindow_setBuffersTransform(ANativeWindow* window, int32_t transform) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_BUFFERS_TRANSFORM, transform);
}

int32_t ANativeWindow_setSharedBufferMode(ANativeWindow* window, bool sharedBufferMode) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_SHARED_BUFFER_MODE, sharedBufferMode);
}

int32_t ANativeWindow_setAutoRefresh(ANativeWindow* window, bool autoRefresh) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_AUTO_REFRESH, autoRefresh);
}

int32_t ANativeWindow_setAutoPrerotation(ANativeWindow* window, bool autoPrerotation) {
    if (!window || !window->perform) return -EINVAL;
    return window->perform(window, NATIVE_WINDOW_SET_AUTO_PREROTATION, autoPrerotation);
}

int ANativeWindow_setSwapInterval(ANativeWindow* window, int interval) {
    if (!window || !window->setSwapInterval) return -EINVAL;
    return window->setSwapInterval(window, interval);
}

int ANativeWindow_query(const ANativeWindow* window, ANativeWindowQuery what, int* value) {
    if (!window || !window->query) return -EINVAL;
    return window->query(window, static_cast<int>(what), value);
}

int ANativeWindow_queryf(const ANativeWindow* window, ANativeWindowQuery what, float* value) {
    if (!window || !window->query || !value) return -EINVAL;
    int iv = 0;
    int r = window->query(window, static_cast<int>(what), &iv);
    if (r == 0) *value = static_cast<float>(iv);
    return r;
}

int ANativeWindow_dequeueBuffer(ANativeWindow* window, ANativeWindowBuffer** buffer, int* fenceFd) {
    if (!window || !window->dequeueBuffer) return -EINVAL;
    return window->dequeueBuffer(window, buffer, fenceFd);
}

int ANativeWindow_queueBuffer(ANativeWindow* window, ANativeWindowBuffer* buffer, int fenceFd) {
    if (!window || !window->queueBuffer) return -EINVAL;
    return window->queueBuffer(window, buffer, fenceFd);
}

int ANativeWindow_cancelBuffer(ANativeWindow* window, ANativeWindowBuffer* buffer, int fenceFd) {
    if (!window || !window->cancelBuffer) return -EINVAL;
    return window->cancelBuffer(window, buffer, fenceFd);
}

int ANativeWindow_OemStorageSet(ANativeWindow* window, uint32_t slot, intptr_t value) {
    if (!window || slot >= 4) return -EINVAL;
    window->oem[slot] = value;
    return 0;
}

int ANativeWindow_OemStorageGet(ANativeWindow* window, uint32_t slot, intptr_t* value) {
    if (!window || !value || slot >= 4) return -EINVAL;
    *value = window->oem[slot];
    return 0;
}

int32_t ANativeWindow_lock(ANativeWindow*, ANativeWindow_Buffer*, ARect*) { return -ENOSYS; }
int32_t ANativeWindow_unlockAndPost(ANativeWindow*) { return -ENOSYS; }
int32_t ANativeWindow_setFrameRate(ANativeWindow*, float, int8_t) { return 0; }
int32_t ANativeWindow_setFrameRateWithChangeStrategy(ANativeWindow*, float, int8_t, int8_t) { return 0; }
int32_t ANativeWindow_changeFrameRate(ANativeWindow*, float, int8_t, int8_t) { return 0; }
void ANativeWindow_tryAllocateBuffers(ANativeWindow*) {}

// --- AHardwareBuffer compatibility stubs ---

int AHardwareBuffer_allocate(const AHardwareBuffer_Desc*, AHardwareBuffer**) { return -ENOSYS; }
enum AHardwareBufferStatus AHardwareBuffer_allocateWithOptions(
        const AHardwareBuffer_Desc*, const AHardwareBufferLongOptions*, size_t, AHardwareBuffer**) {
    return AHARDWAREBUFFER_STATUS_UNSUPPORTED;
}
void AHardwareBuffer_acquire(AHardwareBuffer*) {}
void AHardwareBuffer_release(AHardwareBuffer*) {}
void AHardwareBuffer_describe(const AHardwareBuffer*, AHardwareBuffer_Desc* outDesc) {
    if (outDesc) *outDesc = {};
}
int AHardwareBuffer_lock(AHardwareBuffer*, uint64_t, int32_t, const ARect*, void**) { return -ENOSYS; }
int AHardwareBuffer_lockAndGetInfo(AHardwareBuffer*, uint64_t, int32_t, const ARect*, void**, int32_t*, int32_t*) { return -ENOSYS; }
int AHardwareBuffer_lockPlanes(AHardwareBuffer*, uint64_t, int32_t, const ARect*, AHardwareBuffer_Planes*) { return -ENOSYS; }
int AHardwareBuffer_unlock(AHardwareBuffer*, int32_t*) { return -ENOSYS; }
int AHardwareBuffer_sendHandleToUnixSocket(const AHardwareBuffer*, int) { return -ENOSYS; }
int AHardwareBuffer_recvHandleFromUnixSocket(int, AHardwareBuffer**) { return -ENOSYS; }
int AHardwareBuffer_isSupported(const AHardwareBuffer_Desc*) { return 0; }
int AHardwareBuffer_getId(const AHardwareBuffer*, uint64_t* outId) {
    if (outId) *outId = 0;
    return -ENOSYS;
}
const native_handle_t* AHardwareBuffer_getNativeHandle(const AHardwareBuffer*) { return nullptr; }
int AHardwareBuffer_createFromHandle(const AHardwareBuffer_Desc*, const native_handle_t*, int32_t, AHardwareBuffer**) { return -ENOSYS; }
ADataSpace AHardwareBuffer_getDataSpace(const AHardwareBuffer*) { return ADATASPACE_UNKNOWN; }
enum AHardwareBufferStatus AHardwareBuffer_setDataSpace(AHardwareBuffer*, enum ADataSpace) {
    return AHARDWAREBUFFER_STATUS_UNSUPPORTED;
}
AHardwareBuffer* ANativeWindowBuffer_getHardwareBuffer(ANativeWindowBuffer*) { return nullptr; }

}  // extern "C"
