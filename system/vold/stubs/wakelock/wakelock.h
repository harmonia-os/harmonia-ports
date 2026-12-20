#pragma once
#include <optional>
#include <string>
namespace android::wakelock {
class WakeLock {
  public:
    static std::optional<WakeLock> tryGet(const std::string&) { return WakeLock{}; }
};
}
