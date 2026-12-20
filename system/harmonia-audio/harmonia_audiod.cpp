// Harmonia Audio HAL AIDL client & Unix-socket audio bridge daemon.
// Connects to android.hardware.audio.core.IModule/default (frozen V1-V5 ABI)
// and/or ALSA /dev/snd/pcmC* devices, serving control queries on /run/harmonia-audio.sock.

#include <android-base/logging.h>
#include <android/binder_ibinder.h>
#include <android/binder_manager.h>
#include <android/binder_parcel.h>
#include <android/binder_process.h>
#include <dirent.h>
#include <poll.h>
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

constexpr const char* kSocketPath = "/run/harmonia-audio.sock";
constexpr const char* kModuleInst = "android.hardware.audio.core.IModule/default";
constexpr const char* kConfigInst = "android.hardware.audio.core.IConfig/default";

// Frozen AIDL transaction codes on android.hardware.audio.core.IModule
constexpr transaction_code_t kTxGetMasterMute = FIRST_CALL_TRANSACTION + 19;
constexpr transaction_code_t kTxSetMasterMute = FIRST_CALL_TRANSACTION + 20;
constexpr transaction_code_t kTxGetMasterVolume = FIRST_CALL_TRANSACTION + 21;
constexpr transaction_code_t kTxSetMasterVolume = FIRST_CALL_TRANSACTION + 22;
constexpr transaction_code_t kTxGetMicMute = FIRST_CALL_TRANSACTION + 23;
constexpr transaction_code_t kTxSetMicMute = FIRST_CALL_TRANSACTION + 24;
constexpr transaction_code_t kTxGetInterfaceVersion = FIRST_CALL_TRANSACTION + 16777214;

std::atomic<bool> g_stop{false};

void OnSignal(int) {
    g_stop.store(true);
}

std::vector<std::string> ListAlsaPcms() {
    std::vector<std::string> res;
    DIR* dir = opendir("/dev/snd");
    if (!dir) return res;
    while (auto* ent = readdir(dir)) {
        if (std::strncmp(ent->d_name, "pcmC", 4) == 0) {
            res.emplace_back(ent->d_name);
        }
    }
    closedir(dir);
    return res;
}

class AudioBridge {
  public:
    ~AudioBridge() {
        if (module_) AIBinder_decStrong(module_);
        if (config_) AIBinder_decStrong(config_);
    }

    void Connect() {
        if (!module_) {
            module_ = AServiceManager_checkService(kModuleInst);
            if (module_) {
                hal_version_ = QueryVersion(module_);
                LOG(INFO) << "harmonia-audiod: connected to " << kModuleInst
                          << " (version=" << hal_version_ << ")";
            }
        }
        if (!config_) {
            config_ = AServiceManager_checkService(kConfigInst);
        }
    }

    int32_t QueryVersion(AIBinder* b) {
        AParcel* in = nullptr;
        AParcel* out = nullptr;
        if (AIBinder_prepareTransaction(b, &in) != STATUS_OK) return -1;
        binder_status_t st = AIBinder_transact(b, kTxGetInterfaceVersion, &in, &out, 0);
        int32_t ver = -1;
        if (st == STATUS_OK && out) {
            int32_t ex = 0;
            if (AParcel_readInt32(out, &ex) == STATUS_OK && ex == 0) {
                AParcel_readInt32(out, &ver);
            }
            AParcel_delete(out);
        }
        return ver;
    }

    bool GetMasterMute(bool* val) {
        if (!module_) return false;
        AParcel* in = nullptr;
        AParcel* out = nullptr;
        if (AIBinder_prepareTransaction(module_, &in) != STATUS_OK) return false;
        if (AIBinder_transact(module_, kTxGetMasterMute, &in, &out, 0) != STATUS_OK || !out) {
            return false;
        }
        int32_t ex = -1;
        bool ok = false;
        if (AParcel_readInt32(out, &ex) == STATUS_OK && ex == 0) {
            ok = (AParcel_readBool(out, val) == STATUS_OK);
        }
        AParcel_delete(out);
        return ok;
    }

    bool SetMasterMute(bool val) {
        if (!module_) return false;
        AParcel* in = nullptr;
        AParcel* out = nullptr;
        if (AIBinder_prepareTransaction(module_, &in) != STATUS_OK) return false;
        AParcel_writeBool(in, val);
        if (AIBinder_transact(module_, kTxSetMasterMute, &in, &out, 0) != STATUS_OK || !out) {
            return false;
        }
        int32_t ex = -1;
        AParcel_readInt32(out, &ex);
        AParcel_delete(out);
        return ex == 0;
    }

    bool GetMasterVolume(float* val) {
        if (!module_) return false;
        AParcel* in = nullptr;
        AParcel* out = nullptr;
        if (AIBinder_prepareTransaction(module_, &in) != STATUS_OK) return false;
        if (AIBinder_transact(module_, kTxGetMasterVolume, &in, &out, 0) != STATUS_OK || !out) {
            return false;
        }
        int32_t ex = -1;
        bool ok = false;
        if (AParcel_readInt32(out, &ex) == STATUS_OK && ex == 0) {
            ok = (AParcel_readFloat(out, val) == STATUS_OK);
        }
        AParcel_delete(out);
        return ok;
    }

    bool SetMasterVolume(float val) {
        if (!module_) return false;
        AParcel* in = nullptr;
        AParcel* out = nullptr;
        if (AIBinder_prepareTransaction(module_, &in) != STATUS_OK) return false;
        AParcel_writeFloat(in, val);
        if (AIBinder_transact(module_, kTxSetMasterVolume, &in, &out, 0) != STATUS_OK || !out) {
            return false;
        }
        int32_t ex = -1;
        AParcel_readInt32(out, &ex);
        AParcel_delete(out);
        return ex == 0;
    }

    std::string HandleCommand(const std::string& cmd) {
        Connect();
        std::istringstream iss(cmd);
        std::string op;
        iss >> op;
        if (op == "ping") return "OK pong\n";
        if (op == "status") {
            auto pcms = ListAlsaPcms();
            std::ostringstream oss;
            oss << "backend=" << (module_ ? "aidl-audio-core" : (pcms.empty() ? "none" : "alsa-direct")) << "\n";
            oss << "aidl_module=" << (module_ ? 1 : 0) << "\n";
            oss << "aidl_config=" << (config_ ? 1 : 0) << "\n";
            oss << "aidl_version=" << hal_version_ << "\n";
            bool mute = false;
            float vol = -1.0f;
            if (GetMasterMute(&mute)) oss << "master_mute=" << (mute ? 1 : 0) << "\n";
            if (GetMasterVolume(&vol)) oss << "master_volume=" << vol << "\n";
            oss << "alsa_pcm_count=" << pcms.size() << "\n";
            for (const auto& p : pcms) oss << "alsa_pcm=" << p << "\n";
            return oss.str();
        }
        if (op == "mute") {
            int m = 0;
            if (iss >> m) {
                return SetMasterMute(m != 0) ? "OK\n" : "ERR setMasterMute failed\n";
            }
            bool cur = false;
            return GetMasterMute(&cur) ? (cur ? "1\n" : "0\n") : "ERR unavailable\n";
        }
        if (op == "volume") {
            float v = 0.0f;
            if (iss >> v) {
                return SetMasterVolume(v) ? "OK\n" : "ERR setMasterVolume failed\n";
            }
            float cur = 0.0f;
            if (GetMasterVolume(&cur)) {
                std::ostringstream oss;
                oss << cur << "\n";
                return oss.str();
            }
            return "ERR unavailable\n";
        }
        return "ERR unknown command\n";
    }

  private:
    AIBinder* module_ = nullptr;
    AIBinder* config_ = nullptr;
    int32_t hal_version_ = -1;
};

}  // namespace

int main(int argc, char** argv) {
    android::base::InitLogging(argv, android::base::KernelLogger);
    std::signal(SIGTERM, OnSignal);
    std::signal(SIGINT, OnSignal);
    std::signal(SIGPIPE, SIG_IGN);

    ABinderProcess_setThreadPoolMaxThreadCount(2);
    ABinderProcess_startThreadPool();

    AudioBridge bridge;
    bridge.Connect();

    unlink(kSocketPath);
    int srv = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (srv < 0) {
        PLOG(ERROR) << "harmonia-audiod: socket failed";
        return 1;
    }
    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", kSocketPath);
    if (bind(srv, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) != 0) {
        PLOG(ERROR) << "harmonia-audiod: bind(" << kSocketPath << ") failed";
        close(srv);
        return 1;
    }
    chmod(kSocketPath, 0666);
    if (listen(srv, 8) != 0) {
        PLOG(ERROR) << "harmonia-audiod: listen failed";
        close(srv);
        return 1;
    }

    LOG(INFO) << "harmonia-audiod: listening on " << kSocketPath;

    while (!g_stop.load()) {
        struct pollfd pfd{srv, POLLIN, 0};
        int r = poll(&pfd, 1, 1000);
        if (r <= 0) continue;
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
