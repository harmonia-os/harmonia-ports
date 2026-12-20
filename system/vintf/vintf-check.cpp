#include <iostream>
#include <string>
#include <vintf/CheckFlags.h>
#include <vintf/VintfObject.h>

int main() {
    auto vintf = android::vintf::VintfObject::GetInstance();
    auto fw = vintf->getFrameworkHalManifest();
    auto dev = vintf->getDeviceHalManifest();
    auto fcm = vintf->getFrameworkCompatibilityMatrix();
    auto dcm = vintf->getDeviceCompatibilityMatrix();

    std::cout << "fw_manifest=" << (fw ? "ok" : "null")
              << " dev_manifest=" << (dev ? "ok" : "null")
              << " fcm=" << (fcm ? "ok" : "null")
              << " dcm=" << (dcm ? "ok" : "null") << std::endl;

    std::string err;
    int32_t rc = vintf->checkCompatibility(&err, android::vintf::CheckFlags::DISABLE_RUNTIME_INFO);
    if (rc != 0) {
        std::cerr << "checkCompatibility rc=" << rc << ": " << err << std::endl;
        return 1;
    }
    std::cout << "checkCompatibility=ok" << std::endl;
    return 0;
}
