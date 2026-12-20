// Harmonia network HAL client daemon:
// Wifi (IWifi/ISupplicant/IHostapd), Bluetooth (IBluetoothHci), Radio/RIL (IRadioModem/Network/Data/Sim)
// plus Linux netdev enumeration (/sys/class/net/*).

#include <android-base/logging.h>
#include <android-base/properties.h>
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
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace {

constexpr const char* kSocketPath = "/run/harmonia-net.sock";
constexpr const char* kWifiInst = "android.hardware.wifi.IWifi/default";
constexpr const char* kSupplicantInst = "android.hardware.wifi.supplicant.ISupplicant/default";
constexpr const char* kHostapdInst = "android.hardware.wifi.hostapd.IHostapd/default";
constexpr const char* kBtHciInst = "android.hardware.bluetooth.IBluetoothHci/default";
constexpr const char* kRadioModemInst = "android.hardware.radio.modem.IRadioModem/slot1";
constexpr const char* kRadioNetInst = "android.hardware.radio.network.IRadioNetwork/slot1";
constexpr const char* kRadioDataInst = "android.hardware.radio.data.IRadioData/slot1";
constexpr const char* kRadioSimInst = "android.hardware.radio.sim.IRadioSim/slot1";

constexpr transaction_code_t kTxGetInterfaceVersion = FIRST_CALL_TRANSACTION + 16777214;
// Frozen IWifi transaction codes: 3 = isStarted, 4 = start, 5 = stop
constexpr transaction_code_t kTxWifiIsStarted = FIRST_CALL_TRANSACTION + 2;
constexpr transaction_code_t kTxWifiStart = FIRST_CALL_TRANSACTION + 3;
constexpr transaction_code_t kTxWifiStop = FIRST_CALL_TRANSACTION + 4;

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

std::vector<std::string> ListNetIfaces() {
    std::vector<std::string> out;
    DIR* dir = opendir("/sys/class/net");
    if (!dir) return out;
    while (auto* ent = readdir(dir)) {
        if (ent->d_name[0] == '.') continue;
        std::string name(ent->d_name);
        std::ifstream ifs("/sys/class/net/" + name + "/operstate");
        std::string state = "unknown";
        if (ifs) ifs >> state;
        out.push_back(name + "(" + state + ")");
    }
    closedir(dir);
    return out;
}

class NetBridge {
  public:
    ~NetBridge() {
        auto rel = [](AIBinder*& b) {
            if (b) { AIBinder_decStrong(b); b = nullptr; }
        };
        rel(wifi_);
        rel(supplicant_);
        rel(hostapd_);
        rel(bt_hci_);
        rel(radio_modem_);
        rel(radio_net_);
        rel(radio_data_);
        rel(radio_sim_);
    }

    void Refresh() {
        auto check = [](AIBinder*& b, const char* inst) {
            if (!b) b = AServiceManager_checkService(inst);
        };
        check(wifi_, kWifiInst);
        check(supplicant_, kSupplicantInst);
        check(hostapd_, kHostapdInst);
        check(bt_hci_, kBtHciInst);
        check(radio_modem_, kRadioModemInst);
        check(radio_net_, kRadioNetInst);
        check(radio_data_, kRadioDataInst);
        check(radio_sim_, kRadioSimInst);
    }

    std::string HandleCommand(const std::string& cmd) {
        Refresh();
        std::istringstream iss(cmd);
        std::string op;
        iss >> op;

        if (op == "ping") return "OK pong\n";
        if (op == "status") {
            std::ostringstream oss;
            oss << "wifi_hal=" << (wifi_ ? 1 : 0) << " (v" << QueryVersion(wifi_) << ")\n";
            oss << "supplicant=" << (supplicant_ ? 1 : 0) << " (v" << QueryVersion(supplicant_) << ")\n";
            oss << "hostapd=" << (hostapd_ ? 1 : 0) << " (v" << QueryVersion(hostapd_) << ")\n";
            oss << "bt_hci=" << (bt_hci_ ? 1 : 0) << " (v" << QueryVersion(bt_hci_) << ")\n";
            oss << "radio_modem=" << (radio_modem_ ? 1 : 0) << " (v" << QueryVersion(radio_modem_) << ")\n";
            oss << "radio_network=" << (radio_net_ ? 1 : 0) << " (v" << QueryVersion(radio_net_) << ")\n";
            oss << "radio_data=" << (radio_data_ ? 1 : 0) << " (v" << QueryVersion(radio_data_) << ")\n";
            oss << "radio_sim=" << (radio_sim_ ? 1 : 0) << " (v" << QueryVersion(radio_sim_) << ")\n";
            auto ifaces = ListNetIfaces();
            oss << "ifaces=";
            for (size_t i = 0; i < ifaces.size(); ++i) {
                if (i) oss << ",";
                oss << ifaces[i];
            }
            oss << "\n";
            return oss.str();
        }
        if (op == "wifi") {
            std::string sub;
            iss >> sub;
            if (sub == "start") {
                if (wifi_) {
                    AParcel* in = nullptr;
                    AParcel* out = nullptr;
                    if (AIBinder_prepareTransaction(wifi_, &in) == STATUS_OK) {
                        AIBinder_transact(wifi_, kTxWifiStart, &in, &out, 0);
                        if (out) AParcel_delete(out);
                    }
                }
                android::base::SetProperty("ctl.start", "wpa_supplicant");
                return "OK wifi start\n";
            }
            if (sub == "stop") {
                android::base::SetProperty("ctl.stop", "wpa_supplicant");
                if (wifi_) {
                    AParcel* in = nullptr;
                    AParcel* out = nullptr;
                    if (AIBinder_prepareTransaction(wifi_, &in) == STATUS_OK) {
                        AIBinder_transact(wifi_, kTxWifiStop, &in, &out, 0);
                        if (out) AParcel_delete(out);
                    }
                }
                return "OK wifi stop\n";
            }
            if (sub == "ap-start") {
                android::base::SetProperty("ctl.start", "hostapd");
                return "OK hostapd start\n";
            }
            if (sub == "ap-stop") {
                android::base::SetProperty("ctl.stop", "hostapd");
                return "OK hostapd stop\n";
            }
            return "ERR usage: wifi start|stop|ap-start|ap-stop\n";
        }
        return "ERR unknown command\n";
    }

  private:
    AIBinder* wifi_ = nullptr;
    AIBinder* supplicant_ = nullptr;
    AIBinder* hostapd_ = nullptr;
    AIBinder* bt_hci_ = nullptr;
    AIBinder* radio_modem_ = nullptr;
    AIBinder* radio_net_ = nullptr;
    AIBinder* radio_data_ = nullptr;
    AIBinder* radio_sim_ = nullptr;
};

}  // namespace

int main(int argc, char** argv) {
    android::base::InitLogging(argv, android::base::KernelLogger);
    std::signal(SIGTERM, OnSignal);
    std::signal(SIGINT, OnSignal);
    std::signal(SIGPIPE, SIG_IGN);

    ABinderProcess_setThreadPoolMaxThreadCount(2);
    ABinderProcess_startThreadPool();

    NetBridge bridge;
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

    LOG(INFO) << "harmonia-netd: listening on " << kSocketPath;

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
