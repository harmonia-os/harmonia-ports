#pragma once
#include <android-base/file.h>
#include <string>
namespace android::gsi {
static constexpr const char kGsiBootedProp[] = "ro.gsid.image_running";
inline bool IsGsiRunning() { return false; }
inline std::string GetDsuMetadataKeyDir(const std::string& slot) {
    return "/metadata/gsi/dsu/" + slot + "/metadata_encryption_dir";
}
}
