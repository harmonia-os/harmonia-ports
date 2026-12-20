// Harmonia unified hardware HAL client daemon:
// Power, Health, Sensors, Vibrator AIDL clients + Linux /dev/input touch/key enumeration.

#include <android-base/logging.h>
#include <android/binder_ibinder.h>
#include <android/binder_manager.h>
#include <android/binder_parcel.h>
#include <android/binder_process.h>
#include <dirent.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <atomic>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <string>
#include <vector>

namespace {

constexpr const char* kSocketPath = "/run/harmonia-hal.sock";
constexpr const char* kPowerInst = "android.hardware.power.IPower/default";
constexpr const char* kHealthInst = "android.hardware.health.IHealth/default";
constexpr const char* kSensorsInst = "android.hardware.sensors.ISensors/default";
constexpr const char* kVibratorInst = "android.hardware.vibrator.IVibrator/default";
constexpr const char* kLightInst = "android.hardware.light.ILights/default";
constexpr const char* kThermalInst = "android.hardware.thermal.IThermal/default";

constexpr transaction_code_t kTxGetInterfaceVersion = FIRST_CALL_TRANSACTION + 16777214;

// Frozen IHealth transaction codes:
// 3 = getChargeCounterUah, 4 = getCurrentNowMicroamps, 6 = getCapacity, 8 = getChargeStatus
constexpr transaction_code_t kTxHealthGetCapacity = FIRST_CALL_TRANSACTION + 5;
constexpr transaction_code_t kTxHealthGetChargeStatus = FIRST_CALL_TRANSACTION + 7;

// Frozen IVibrator transaction codes:
// 1 = getCapabilities, 2 = off, 3 = on(long timeoutMs, IVibratorCallback)
constexpr transaction_code_t kTxVibGetCapabilities = FIRST_CALL_TRANSACTION + 0;
constexpr transaction_code_t kTxVibOff = FIRST_CALL_TRANSACTION + 1;
constexpr transaction_code_t kTxVibOn = FIRST_CALL_TRANSACTION + 2;

// Frozen IPower transaction codes: 1 = setMode(Mode, bool), 2 = isModeSupported(Mode)
constexpr transaction_code_t kTxPowerSetMode = FIRST_CALL_TRANSACTION + 0;

std::atomic<bool> g_stop{false};
void OnSignal(int) { g_stop.store(true); }

int32_t QueryVersion(AIBinder* b) {
    if (!b) return -1;
    AParcel* in = nullptr;
    AParcel* out = nullptr;
    if (AIBinder_prepareTransaction(b, &in) != STATUS_OK) return -1;
    int32_t ver = -1;
    if (AIBinder_transact(b, kTxGetInterfaceVersion, &in, &out, 0) == STATUS_OK && out) {
        int32_t ex = -1;
        if (AParcel_readInt32(out, &ex) == STATUS_OK && ex == 0) {
            AParcel_readInt32(out, &ver);
        }
        AParcel_delete(out);
    }
    return ver;
}

bool QueryInt32(AIBinder* b, transaction_code_t code, int32_t* val) {
    if (!b) return false;
    AParcel* in = nullptr;
    AParcel* out = nullptr;
    if (AIBinder_prepareTransaction(b, &in) != STATUS_OK) return false;
    bool ok = false;
    if (AIBinder_transact(b, code, &in, &out, 0) == STATUS_OK && out) {
        int32_t ex = -1;
        if (AParcel_readInt32(out, &ex) == STATUS_OK && ex == 0) {
            ok = (AParcel_readInt32(out, val) == STATUS_OK);
        }
        AParcel_delete(out);
    }
    return ok;
}

struct InputDev {
    std::string node;
    std::string name;
};

std::vector<InputDev> ScanInputDevices() {
    std::vector<InputDev> out;
    DIR* dir = opendir("/dev/input");
    if (!dir) return out;
    while (auto* ent = readdir(dir)) {
        if (std::strncmp(ent->d_name, "event", 5) != 0) continue;
        std::string path = std::string("/dev/input/") + ent->d_name;
        int fd = open(path.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        char name[128] = "unknown";
        (void)ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name);
        close(fd);
        out.push_back({path, name});
    }
    closedir(dir);
    return out;
}

class HalBridge {
  public:
    ~HalBridge() {
        auto rel = [](AIBinder*& b) {
            if (b) { AIBinder_decStrong(b); b = nullptr; }
        };
        rel(power_);
        rel(health_);
        rel(sensors_);
        rel(vibrator_);
        rel(light_);
        rel(thermal_);
    }

    void Refresh() {
        auto check = [](AIBinder*& b, const char* inst) {
            if (!b) b = AServiceManager_checkService(inst);
        };
        check(power_, kPowerInst);
        check(health_, kHealthInst);
        check(sensors_, kSensorsInst);
        check(vibrator_, kVibratorInst);
        check(light_, kLightInst);
        check(thermal_, kThermalInst);
    }

    std::string HandleCommand(const std::string& cmd) {
        Refresh();
        std::istringstream iss(cmd);
        std::string op;
        iss >> op;

        if (op == "ping") return "OK pong\n";
        if (op == "status") {
            std::ostringstream oss;
            oss << "power=" << (power_ ? 1 : 0) << " (v" << QueryVersion(power_) << ")\n";
            oss << "health=" << (health_ ? 1 : 0) << " (v" << QueryVersion(health_) << ")\n";
            oss << "sensors=" << (sensors_ ? 1 : 0) << " (v" << QueryVersion(sensors_) << ")\n";
            oss << "vibrator=" << (vibrator_ ? 1 : 0) << " (v" << QueryVersion(vibrator_) << ")\n";
            oss << "light=" << (light_ ? 1 : 0) << " (v" << QueryVersion(light_) << ")\n";
            oss << "thermal=" << (thermal_ ? 1 : 0) << " (v" << QueryVersion(thermal_) << ")\n";
            int32_t cap = -1, chg = -1;
            if (QueryInt32(health_, kTxHealthGetCapacity, &cap)) oss << "battery_capacity=" << cap << "\n";
            if (QueryInt32(health_, kTxHealthGetChargeStatus, &chg)) oss << "charge_status=" << chg << "\n";
            auto devs = ScanInputDevices();
            oss << "input_count=" << devs.size() << "\n";
            return oss.str();
        }
        if (op == "input") {
            std::ostringstream oss;
            for (const auto& d : ScanInputDevices()) {
                oss << d.node << " " << d.name << "\n";
            }
            return oss.str();
        }
        if (op == "health") {
            std::ostringstream oss;
            oss << "available=" << (health_ ? 1 : 0) << "\n";
            int32_t cap = -1, chg = -1;
            if (QueryInt32(health_, kTxHealthGetCapacity, &cap)) oss << "capacity=" << cap << "\n";
            if (QueryInt32(health_, kTxHealthGetChargeStatus, &chg)) oss << "charge_status=" << chg << "\n";
            return oss.str();
        }
        if (op == "vibrate") {
            int64_t ms = 50;
            iss >> ms;
            if (!vibrator_) return "ERR vibrator unavailable\n";
            AParcel* in = nullptr;
            AParcel* out = nullptr;
            if (AIBinder_prepareTransaction(vibrator_, &in) != STATUS_OK) return "ERR prepare\n";
            AParcel_writeInt64(in, ms);
            AParcel_writeStrongBinder(in, nullptr);
            binder_status_t st = AIBinder_transact(vibrator_, kTxVibOn, &in, &out, 0);
            if (out) AParcel_delete(out);
            return st == STATUS_OK ? "OK\n" : "ERR transact\n";
        }
        if (op == "power-mode") {
            int32_t mode = 0;
            int enabled = 1;
            iss >> mode >> enabled;
            if (!power_) return "ERR power unavailable\n";
            AParcel* in = nullptr;
            AParcel* out = nullptr;
            if (AIBinder_prepareTransaction(power_, &in) != STATUS_OK) return "ERR prepare\n";
            AParcel_writeInt32(in, mode);
            AParcel_writeBool(in, enabled != 0);
            binder_status_t st = AIBinder_transact(power_, kTxPowerSetMode, &in, &out, FLAG_ONEWAY);
            if (out) AParcel_delete(out);
            return st == STATUS_OK ? "OK\n" : "ERR transact\n";
        }
        return "ERR unknown command\n";
    }

  private:
    AIBinder* power_ = nullptr;
    AIBinder* health_ = nullptr;
    AIBinder* sensors_ = nullptr;
    AIBinder* vibrator_ = nullptr;
    AIBinder* light_ = nullptr;
    AIBinder* thermal_ = nullptr;
};

}  // namespace

int main(int argc, char** argv) {
    android::base::InitLogging(argv, android::base::KernelLogger);
    std::signal(SIGTERM, OnSignal);
    std::signal(SIGINT, OnSignal);
    std::signal(SIGPIPE, SIG_IGN);

    ABinderProcess_setThreadPoolMaxThreadCount(2);
    ABinderProcess_startThreadPool();

    HalBridge bridge;
    bridge.Refresh();

    unlink(kSocketPath);
    int srv = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (srv < 0) return 1;
    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", kSocketPath);
    if (bind(srv, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) != 0) {
        close(srv);
        return 1;
    }
    chmod(kSocketPath, 0666);
    if (listen(srv, 8) != 0) {
        close(srv);
        return 1;
    }

    LOG(INFO) << "harmonia-hald: listening on " << kSocketPath;

    while (!g_stop.load()) {
        struct pollfd pfd{srv, POLLIN, 0};
        if (poll(&pfd, 1, 1000) <= 0) continue;
        int cfd = accept4(srv, nullptr, nullptr, SOCK_CLOEXEC);
        if (cfd < 0) continue;
        char buf[512];
        ssize_t n = read(cfd, buf, sizeof(buf) - 1);
        if (n > 0) {
            buf[n] = '\0';
            std::string resp = bridge.HandleCommand(std::string(buf));
            (void)write(cfd, resp.data(), resp.size());
        }
        close(cfd);
    }

    close(srv);
    unlink(kSocketPath);
    return 0;
}
