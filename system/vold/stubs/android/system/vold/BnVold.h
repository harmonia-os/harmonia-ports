#pragma once
#include <android/system/vold/IVold.h>
namespace android::system::vold {
class BnVold : public IVold {
  public:
    virtual ::android::binder::Status registerCheckpointListener(
            const ::android::sp<IVoldCheckpointListener>&, CheckpointingState*) {
        return ::android::binder::Status::ok();
    }
};
}
