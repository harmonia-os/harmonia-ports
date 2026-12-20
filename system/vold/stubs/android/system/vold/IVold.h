#pragma once
#include <binder/IBinder.h>
#include <binder/Status.h>
#include <utils/RefBase.h>
namespace android::system::vold {
enum class CheckpointingState : int32_t {
    POSSIBLE_CHECKPOINTING = 0,
    CHECKPOINTING_COMPLETE = 1,
};
class IVoldCheckpointListener : public RefBase {
  public:
    virtual ::android::binder::Status onCheckpointingComplete() {
        return ::android::binder::Status::ok();
    }
    virtual ::android::sp<::android::IBinder> asBinder() { return nullptr; }
};
class IVold : public RefBase {};
}
