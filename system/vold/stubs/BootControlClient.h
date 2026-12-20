#pragma once
#include <memory>
#include <optional>
#include <string>
namespace android::hal {
struct BootControlClient {
    static std::unique_ptr<BootControlClient> WaitForService() { return nullptr; }
    int32_t GetCurrentSlot() { return 0; }
    std::string GetSuffix(int32_t) { return ""; }
    std::optional<bool> IsSlotMarkedSuccessful(int32_t) { return true; }
    struct CommandResult { bool success = false; std::string errMsg; };
    CommandResult MarkBootSuccessful() { return {false, "unsupported"}; }
    std::optional<bool> GetActiveBootSlot() { return std::nullopt; }
};
}
