#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

#include <android/binder_ibinder.h>
#include <android/binder_manager.h>
#include <android/binder_process.h>
#include <android/log.h>

#include <aidl/android/hardware/security/keymint/BnKeyMintDevice.h>
#include <aidl/android/hardware/security/keymint/ErrorCode.h>
#include <aidl/android/hardware/security/keymint/IKeyMintDevice.h>
#include <aidl/android/hardware/security/keymint/IKeyMintOperation.h>
#include <aidl/android/hardware/security/keymint/KeyParameterValue.h>
#include <aidl/android/hardware/security/keymint/KeyPurpose.h>
#include <aidl/android/hardware/security/keymint/SecurityLevel.h>
#include <aidl/android/hardware/security/keymint/Tag.h>
#include <aidl/android/hardware/security/sharedsecret/ISharedSecret.h>
#include <aidl/android/security/authorization/BnKeystoreAuthorization.h>
#include <aidl/android/security/maintenance/BnKeystoreMaintenance.h>
#include <aidl/android/system/keystore2/BnKeystoreOperation.h>
#include <aidl/android/system/keystore2/BnKeystoreSecurityLevel.h>
#include <aidl/android/system/keystore2/BnKeystoreService.h>
#include <aidl/android/system/keystore2/Domain.h>
#include <aidl/android/system/keystore2/ResponseCode.h>

namespace km = ::aidl::android::hardware::security::keymint;
namespace ss = ::aidl::android::hardware::security::sharedsecret;
namespace ks2 = ::aidl::android::system::keystore2;
namespace maint = ::aidl::android::security::maintenance;
namespace auth = ::aidl::android::security::authorization;

using ::ndk::ScopedAStatus;
using ::ndk::SpAIBinder;

#define LOG_TAG "keystore2"
#define KSLOGI(fmt, ...) do { \
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, fmt, ##__VA_ARGS__); \
    std::fprintf(stderr, "keystore2: " fmt "\n", ##__VA_ARGS__); \
    std::fflush(stderr); \
} while (0)
#define KSLOGW(fmt, ...) do { \
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, fmt, ##__VA_ARGS__); \
    std::fprintf(stderr, "keystore2: WARN: " fmt "\n", ##__VA_ARGS__); \
    std::fflush(stderr); \
} while (0)
#define KSLOGE(fmt, ...) do { \
    __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, fmt, ##__VA_ARGS__); \
    std::fprintf(stderr, "keystore2: ERROR: " fmt "\n", ##__VA_ARGS__); \
    std::fflush(stderr); \
} while (0)

static constexpr const char kKeyMintDefault[] =
        "android.hardware.security.keymint.IKeyMintDevice/default";
static constexpr const char kKeyMintStrongbox[] =
        "android.hardware.security.keymint.IKeyMintDevice/strongbox";
static constexpr const char kSharedSecretDefault[] =
        "android.hardware.security.sharedsecret.ISharedSecret/default";
static constexpr const char kSharedSecretGatekeeper[] =
        "android.hardware.security.sharedsecret.ISharedSecret/gatekeeper";

static constexpr const char kKs2Service[] =
        "android.system.keystore2.IKeystoreService/default";
static constexpr const char kMaintService[] = "android.security.maintenance";
static constexpr const char kAuthService[] = "android.security.authorization";

static ScopedAStatus forwardStatus(const ScopedAStatus& st, const char* op) {
    if (st.isOk()) return ScopedAStatus::ok();
    if (st.getExceptionCode() == EX_SERVICE_SPECIFIC) {
        int32_t code = st.getServiceSpecificError();
        KSLOGW("%s returned service-specific error %d", op, code);
        return ScopedAStatus::fromServiceSpecificError(code);
    }
    KSLOGE("%s failed: exc=%d status=%d msg=%s", op, st.getExceptionCode(),
           st.getStatus(), st.getMessage() ? st.getMessage() : "");
    return ScopedAStatus::fromServiceSpecificError(
            static_cast<int32_t>(ks2::ResponseCode::SYSTEM_ERROR));
}

static std::shared_ptr<km::IKeyMintDevice> connectKeyMint(const char* name, bool wait) {
    AIBinder* raw = wait ? AServiceManager_waitForService(name)
                         : AServiceManager_checkService(name);
    if (!raw) return nullptr;
    return km::IKeyMintDevice::fromBinder(SpAIBinder(raw));
}

static std::once_flag g_ss_once;
static std::mutex g_ss_mutex;
static bool g_ss_done = false;

static void negotiateSharedSecret() {
    std::lock_guard<std::mutex> lk(g_ss_mutex);
    if (g_ss_done) return;

    std::vector<const char*> candidates = {kSharedSecretDefault, kSharedSecretGatekeeper};
    std::vector<std::pair<std::string, std::shared_ptr<ss::ISharedSecret>>> services;

    // Wait briefly for the default KeyMint ISharedSecret instance.
    for (int attempt = 0; attempt < 15 && services.empty(); ++attempt) {
        for (const char* name : candidates) {
            AIBinder* raw = AServiceManager_checkService(name);
            if (!raw) continue;
            auto svc = ss::ISharedSecret::fromBinder(SpAIBinder(raw));
            if (svc) {
                bool dup = false;
                for (auto& existing : services) {
                    if (existing.first == name) dup = true;
                }
                if (!dup) services.emplace_back(name, svc);
            }
        }
        if (services.empty()) {
            std::this_thread::sleep_for(std::chrono::milliseconds(200));
        }
    }

    if (services.empty()) {
        KSLOGW("no ISharedSecret instances found; continuing");
        return;
    }

    std::vector<ss::SharedSecretParameters> params;
    for (auto& [name, svc] : services) {
        ss::SharedSecretParameters p;
        auto st = svc->getSharedSecretParameters(&p);
        if (!st.isOk()) {
            KSLOGW("getSharedSecretParameters(%s) failed: %s",
                   name.c_str(), st.getDescription().c_str());
            return;
        }
        params.push_back(std::move(p));
    }

    // Sort lexicographically by (seed, nonce) as required by ISharedSecret.
    std::sort(params.begin(), params.end(),
              [](const ss::SharedSecretParameters& a, const ss::SharedSecretParameters& b) {
                  if (a.seed != b.seed) return a.seed < b.seed;
                  return a.nonce < b.nonce;
              });

    std::optional<std::vector<uint8_t>> first_check;
    for (auto& [name, svc] : services) {
        std::vector<uint8_t> check;
        auto st = svc->computeSharedSecret(params, &check);
        if (!st.isOk()) {
            KSLOGW("computeSharedSecret(%s) failed: %s",
                   name.c_str(), st.getDescription().c_str());
            return;
        }
        if (!first_check) {
            first_check = std::move(check);
        } else if (*first_check != check) {
            KSLOGE("shared secret mismatch for %s", name.c_str());
            return;
        }
    }

    g_ss_done = true;
    KSLOGI("shared secret negotiated across %zu HAL instance(s)", services.size());
}

static std::vector<ks2::Authorization> toAuthorizations(
        const std::vector<km::KeyCharacteristics>& chars) {
    std::vector<ks2::Authorization> out;
    for (const auto& kc : chars) {
        for (const auto& kp : kc.authorizations) {
            ks2::Authorization a;
            a.securityLevel = kc.securityLevel;
            a.keyParameter = kp;
            out.push_back(std::move(a));
        }
    }
    return out;
}

class KeystoreOperation final : public ks2::BnKeystoreOperation {
public:
    explicit KeystoreOperation(std::shared_ptr<km::IKeyMintOperation> op)
            : op_(std::move(op)) {}

    ScopedAStatus updateAad(const std::vector<uint8_t>& aadInput) override {
        std::lock_guard<std::mutex> lk(mu_);
        if (!op_) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::INVALID_OPERATION_HANDLE));
        }
        auto st = op_->updateAad(aadInput, std::nullopt, std::nullopt);
        if (!st.isOk()) {
            op_.reset();
            return forwardStatus(st, "IKeyMintOperation::updateAad");
        }
        return ScopedAStatus::ok();
    }

    ScopedAStatus update(const std::vector<uint8_t>& input,
                         std::optional<std::vector<uint8_t>>* _aidl_return) override {
        std::lock_guard<std::mutex> lk(mu_);
        if (!op_) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::INVALID_OPERATION_HANDLE));
        }
        std::vector<uint8_t> out;
        auto st = op_->update(input, std::nullopt, std::nullopt, &out);
        if (!st.isOk()) {
            op_.reset();
            return forwardStatus(st, "IKeyMintOperation::update");
        }
        *_aidl_return = std::move(out);
        return ScopedAStatus::ok();
    }

    ScopedAStatus finish(const std::optional<std::vector<uint8_t>>& input,
                         const std::optional<std::vector<uint8_t>>& signature,
                         std::optional<std::vector<uint8_t>>* _aidl_return) override {
        std::lock_guard<std::mutex> lk(mu_);
        if (!op_) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::INVALID_OPERATION_HANDLE));
        }
        std::vector<uint8_t> out;
        auto st = op_->finish(input, signature, std::nullopt, std::nullopt, std::nullopt, &out);
        op_.reset();
        if (!st.isOk()) {
            return forwardStatus(st, "IKeyMintOperation::finish");
        }
        *_aidl_return = std::move(out);
        return ScopedAStatus::ok();
    }

    ScopedAStatus abort() override {
        std::lock_guard<std::mutex> lk(mu_);
        if (!op_) {
            return ScopedAStatus::ok();
        }
        auto st = op_->abort();
        op_.reset();
        return forwardStatus(st, "IKeyMintOperation::abort");
    }

private:
    std::mutex mu_;
    std::shared_ptr<km::IKeyMintOperation> op_;
};

class KeystoreSecurityLevel final : public ks2::BnKeystoreSecurityLevel {
public:
    KeystoreSecurityLevel(km::SecurityLevel level, const char* km_instance)
            : level_(level), km_instance_(km_instance) {}

    std::shared_ptr<km::IKeyMintDevice> getDevice(bool wait = true) {
        negotiateSharedSecret();
        std::lock_guard<std::mutex> lk(mu_);
        if (dev_) {
            AIBinder* b = dev_->asBinder().get();
            if (b && AIBinder_isAlive(b)) return dev_;
            dev_.reset();
        }
        dev_ = connectKeyMint(km_instance_, wait);
        if (dev_) {
            KSLOGI("connected to %s", km_instance_);
        } else {
            KSLOGE("unable to connect to %s", km_instance_);
        }
        return dev_;
    }

    ScopedAStatus createOperation(
            const ks2::KeyDescriptor& key,
            const std::vector<km::KeyParameter>& operationParameters,
            bool /*forced*/,
            ks2::CreateOperationResponse* _aidl_return) override {
        if (key.domain != ks2::Domain::BLOB || !key.blob.has_value()) {
            KSLOGW("createOperation: unsupported domain=%d", static_cast<int>(key.domain));
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(ks2::ResponseCode::KEY_NOT_FOUND));
        }

        auto dev = getDevice();
        if (!dev) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::HARDWARE_TYPE_UNAVAILABLE));
        }

        // Extract KeyPurpose from operationParameters and pass the rest to KeyMint.
        std::optional<km::KeyPurpose> purpose;
        std::vector<km::KeyParameter> km_params;
        km_params.reserve(operationParameters.size());
        for (const auto& p : operationParameters) {
            if (p.tag == km::Tag::PURPOSE &&
                p.value.getTag() == km::KeyParameterValue::keyPurpose) {
                purpose = p.value.get<km::KeyParameterValue::keyPurpose>();
            } else {
                km_params.push_back(p);
            }
        }
        if (!purpose.has_value()) {
            KSLOGE("createOperation: missing Tag::PURPOSE");
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::UNSUPPORTED_PURPOSE));
        }

        km::BeginResult begin_res;
        std::optional<std::vector<uint8_t>> upgraded_blob;
        const std::vector<uint8_t>* blob = &key.blob.value();

        auto st = dev->begin(*purpose, *blob, km_params, std::nullopt, &begin_res);
        if (!st.isOk() && st.getExceptionCode() == EX_SERVICE_SPECIFIC &&
            st.getServiceSpecificError() ==
                    static_cast<int32_t>(km::ErrorCode::KEY_REQUIRES_UPGRADE)) {
            KSLOGI("key requires upgrade, calling upgradeKey()");
            std::vector<uint8_t> new_blob;
            auto ust = dev->upgradeKey(*blob, {}, &new_blob);
            if (!ust.isOk()) {
                return forwardStatus(ust, "IKeyMintDevice::upgradeKey");
            }
            upgraded_blob = std::move(new_blob);
            st = dev->begin(*purpose, *upgraded_blob, km_params, std::nullopt, &begin_res);
        }
        if (!st.isOk()) {
            return forwardStatus(st, "IKeyMintDevice::begin");
        }

        ks2::CreateOperationResponse resp;
        resp.iOperation = ::ndk::SharedRefBase::make<KeystoreOperation>(begin_res.operation);
        if (begin_res.challenge != 0) {
            ks2::OperationChallenge ch;
            ch.challenge = begin_res.challenge;
            resp.operationChallenge = ch;
        }
        if (!begin_res.params.empty()) {
            ks2::KeyParameters kp;
            kp.keyParameter = std::move(begin_res.params);
            resp.parameters = std::move(kp);
        }
        resp.upgradedBlob = std::move(upgraded_blob);
        *_aidl_return = std::move(resp);
        return ScopedAStatus::ok();
    }

    ScopedAStatus generateKey(
            const ks2::KeyDescriptor& key,
            const std::optional<ks2::KeyDescriptor>& /*attestationKey*/,
            const std::vector<km::KeyParameter>& params,
            int32_t /*flags*/,
            const std::vector<uint8_t>& entropy,
            ks2::KeyMetadata* _aidl_return) override {
        auto dev = getDevice();
        if (!dev) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::HARDWARE_TYPE_UNAVAILABLE));
        }

        if (!entropy.empty()) {
            dev->addRngEntropy(entropy);
        }

        km::KeyCreationResult res;
        auto st = dev->generateKey(params, std::nullopt, &res);
        if (!st.isOk()) {
            return forwardStatus(st, "IKeyMintDevice::generateKey");
        }

        ks2::KeyMetadata meta;
        meta.key = key;
        meta.key.blob = std::move(res.keyBlob);
        meta.keySecurityLevel = level_;
        meta.authorizations = toAuthorizations(res.keyCharacteristics);
        if (!res.certificateChain.empty()) {
            meta.certificate = res.certificateChain[0].encodedCertificate;
        }
        *_aidl_return = std::move(meta);
        return ScopedAStatus::ok();
    }

    ScopedAStatus importKey(
            const ks2::KeyDescriptor& /*key*/,
            const std::optional<ks2::KeyDescriptor>& /*attestationKey*/,
            const std::vector<km::KeyParameter>& /*params*/,
            int32_t /*flags*/,
            const std::vector<uint8_t>& /*keyData*/,
            ks2::KeyMetadata* /*_aidl_return*/) override {
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(ks2::ResponseCode::SYSTEM_ERROR));
    }

    ScopedAStatus importWrappedKey(
            const ks2::KeyDescriptor& /*key*/,
            const ks2::KeyDescriptor& /*wrappingKey*/,
            const std::optional<std::vector<uint8_t>>& /*maskingKey*/,
            const std::vector<km::KeyParameter>& /*params*/,
            const std::vector<ks2::AuthenticatorSpec>& /*authenticators*/,
            ks2::KeyMetadata* /*_aidl_return*/) override {
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(ks2::ResponseCode::SYSTEM_ERROR));
    }

    ScopedAStatus convertStorageKeyToEphemeral(
            const ks2::KeyDescriptor& storageKey,
            ks2::EphemeralStorageKeyResponse* _aidl_return) override {
        if (!storageKey.blob.has_value()) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(ks2::ResponseCode::INVALID_ARGUMENT));
        }
        auto dev = getDevice();
        if (!dev) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::HARDWARE_TYPE_UNAVAILABLE));
        }

        std::vector<uint8_t> ephemeral;
        std::optional<std::vector<uint8_t>> upgraded_blob;
        auto st = dev->convertStorageKeyToEphemeral(*storageKey.blob, &ephemeral);
        if (!st.isOk() && st.getExceptionCode() == EX_SERVICE_SPECIFIC &&
            st.getServiceSpecificError() ==
                    static_cast<int32_t>(km::ErrorCode::KEY_REQUIRES_UPGRADE)) {
            std::vector<uint8_t> new_blob;
            auto ust = dev->upgradeKey(*storageKey.blob, {}, &new_blob);
            if (!ust.isOk()) {
                return forwardStatus(ust, "IKeyMintDevice::upgradeKey(storage)");
            }
            upgraded_blob = std::move(new_blob);
            st = dev->convertStorageKeyToEphemeral(*upgraded_blob, &ephemeral);
        }
        if (!st.isOk()) {
            return forwardStatus(st, "IKeyMintDevice::convertStorageKeyToEphemeral");
        }

        ks2::EphemeralStorageKeyResponse resp;
        resp.ephemeralKey = std::move(ephemeral);
        resp.upgradedBlob = std::move(upgraded_blob);
        *_aidl_return = std::move(resp);
        return ScopedAStatus::ok();
    }

    ScopedAStatus deleteKey(const ks2::KeyDescriptor& key) override {
        if (key.domain != ks2::Domain::BLOB || !key.blob.has_value()) {
            return ScopedAStatus::ok();
        }
        auto dev = getDevice();
        if (!dev) {
            return ScopedAStatus::fromServiceSpecificError(
                    static_cast<int32_t>(km::ErrorCode::HARDWARE_TYPE_UNAVAILABLE));
        }
        auto st = dev->deleteKey(*key.blob);
        return forwardStatus(st, "IKeyMintDevice::deleteKey");
    }

private:
    km::SecurityLevel level_;
    const char* km_instance_;
    std::mutex mu_;
    std::shared_ptr<km::IKeyMintDevice> dev_;
};

class KeystoreService final : public ks2::BnKeystoreService {
public:
    KeystoreService(std::shared_ptr<KeystoreSecurityLevel> tee)
            : tee_(std::move(tee)) {}

    ScopedAStatus getSecurityLevel(
            km::SecurityLevel securityLevel,
            std::shared_ptr<ks2::IKeystoreSecurityLevel>* _aidl_return) override {
        if (securityLevel == km::SecurityLevel::TRUSTED_ENVIRONMENT ||
            securityLevel == km::SecurityLevel::SOFTWARE) {
            *_aidl_return = tee_;
            return ScopedAStatus::ok();
        }
        if (securityLevel == km::SecurityLevel::STRONGBOX &&
            AServiceManager_checkService(kKeyMintStrongbox) != nullptr) {
            auto sb = ::ndk::SharedRefBase::make<KeystoreSecurityLevel>(
                    km::SecurityLevel::STRONGBOX, kKeyMintStrongbox);
            *_aidl_return = sb;
            return ScopedAStatus::ok();
        }
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(km::ErrorCode::HARDWARE_TYPE_UNAVAILABLE));
    }

    ScopedAStatus getKeyEntry(const ks2::KeyDescriptor& /*key*/,
                              ks2::KeyEntryResponse* /*_aidl_return*/) override {
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(ks2::ResponseCode::KEY_NOT_FOUND));
    }

    ScopedAStatus updateSubcomponent(
            const ks2::KeyDescriptor& /*key*/,
            const std::optional<std::vector<uint8_t>>& /*publicCert*/,
            const std::optional<std::vector<uint8_t>>& /*certificateChain*/) override {
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(ks2::ResponseCode::KEY_NOT_FOUND));
    }

    ScopedAStatus listEntries(ks2::Domain /*domain*/, int64_t /*nspace*/,
                              std::vector<ks2::KeyDescriptor>* _aidl_return) override {
        _aidl_return->clear();
        return ScopedAStatus::ok();
    }

    ScopedAStatus deleteKey(const ks2::KeyDescriptor& key) override {
        if (key.domain == ks2::Domain::BLOB) {
            return tee_->deleteKey(key);
        }
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(ks2::ResponseCode::KEY_NOT_FOUND));
    }

    ScopedAStatus grant(const ks2::KeyDescriptor& /*key*/, int32_t /*granteeUid*/,
                        int32_t /*accessVector*/,
                        ks2::KeyDescriptor* /*_aidl_return*/) override {
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(ks2::ResponseCode::KEY_NOT_FOUND));
    }

    ScopedAStatus ungrant(const ks2::KeyDescriptor& /*key*/,
                          int32_t /*granteeUid*/) override {
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(ks2::ResponseCode::KEY_NOT_FOUND));
    }

    ScopedAStatus getNumberOfEntries(ks2::Domain /*domain*/, int64_t /*nspace*/,
                                     int32_t* _aidl_return) override {
        *_aidl_return = 0;
        return ScopedAStatus::ok();
    }

    ScopedAStatus listEntriesBatched(
            ks2::Domain /*domain*/, int64_t /*nspace*/,
            const std::optional<std::string>& /*startingPastAlias*/,
            std::vector<ks2::KeyDescriptor>* _aidl_return) override {
        _aidl_return->clear();
        return ScopedAStatus::ok();
    }

    ScopedAStatus getSupplementaryAttestationInfo(
            km::Tag /*tag*/, std::vector<uint8_t>* /*_aidl_return*/) override {
        return ScopedAStatus::fromServiceSpecificError(
                static_cast<int32_t>(km::ErrorCode::UNIMPLEMENTED));
    }

private:
    std::shared_ptr<KeystoreSecurityLevel> tee_;
};

class KeystoreMaintenance final : public maint::BnKeystoreMaintenance {
public:
    explicit KeystoreMaintenance(std::shared_ptr<KeystoreSecurityLevel> tee)
            : tee_(std::move(tee)) {}

    ScopedAStatus onUserAdded(int32_t /*userId*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus initUserSuperKeys(int32_t /*userId*/,
                                    const std::vector<uint8_t>& /*password*/,
                                    bool /*allowExisting*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus onUserRemoved(int32_t /*userId*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus onUserLskfRemoved(int32_t /*userId*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus clearNamespace(ks2::Domain /*domain*/, int64_t /*nspace*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus earlyBootEnded() override {
        KSLOGI("earlyBootEnded()");
        auto dev = tee_->getDevice(false);
        if (!dev) return ScopedAStatus::ok();
        auto st = dev->earlyBootEnded();
        return forwardStatus(st, "IKeyMintDevice::earlyBootEnded");
    }
    ScopedAStatus migrateKeyNamespace(
            const ks2::KeyDescriptor& /*source*/,
            const ks2::KeyDescriptor& /*destination*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus deleteAllKeys() override {
        KSLOGI("deleteAllKeys()");
        auto dev = tee_->getDevice(false);
        if (!dev) return ScopedAStatus::ok();
        auto st = dev->deleteAllKeys();
        return forwardStatus(st, "IKeyMintDevice::deleteAllKeys");
    }
    ScopedAStatus getAppUidsAffectedBySid(int32_t /*userId*/, int64_t /*sid*/,
                                          std::vector<int64_t>* _aidl_return) override {
        _aidl_return->clear();
        return ScopedAStatus::ok();
    }

private:
    std::shared_ptr<KeystoreSecurityLevel> tee_;
};

class KeystoreAuthorization final : public auth::BnKeystoreAuthorization {
public:
    ScopedAStatus addAuthToken(const km::HardwareAuthToken& authToken) override {
        std::lock_guard<std::mutex> lk(mu_);
        last_token_ = authToken;
        return ScopedAStatus::ok();
    }
    ScopedAStatus onDeviceUnlocked(
            int32_t /*userId*/,
            const std::optional<std::vector<uint8_t>>& /*password*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus onDeviceLocked(int32_t /*userId*/,
                                 const std::vector<int64_t>& /*unlockingSids*/,
                                 bool /*weakUnlockEnabled*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus onUserStorageLocked(int32_t /*userId*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus onWeakUnlockMethodsExpired(int32_t /*userId*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus onNonLskfUnlockMethodsExpired(int32_t /*userId*/) override {
        return ScopedAStatus::ok();
    }
    ScopedAStatus getAuthTokensForCredStore(
            int64_t /*challenge*/, int64_t /*secureUserId*/,
            int64_t /*authTokenMaxAgeMillis*/,
            auth::AuthorizationTokens* _aidl_return) override {
        std::lock_guard<std::mutex> lk(mu_);
        if (last_token_) {
            _aidl_return->authToken = *last_token_;
        }
        return ScopedAStatus::ok();
    }
    ScopedAStatus getLastAuthTime(
            int64_t /*secureUserId*/,
            const std::vector<km::HardwareAuthenticatorType>& /*authTypes*/,
            int64_t* _aidl_return) override {
        *_aidl_return = 0;
        return ScopedAStatus::ok();
    }

private:
    std::mutex mu_;
    std::optional<km::HardwareAuthToken> last_token_;
};

int main(int argc, char** argv) {
    const char* db_dir = (argc > 1) ? argv[1] : "/data/misc/keystore";
    KSLOGI("starting (db_dir=%s)", db_dir);

    ABinderProcess_setThreadPoolMaxThreadCount(16);
    ABinderProcess_startThreadPool();

    auto tee = ::ndk::SharedRefBase::make<KeystoreSecurityLevel>(
            km::SecurityLevel::TRUSTED_ENVIRONMENT, kKeyMintDefault);
    auto ks_svc = ::ndk::SharedRefBase::make<KeystoreService>(tee);
    auto maint_svc = ::ndk::SharedRefBase::make<KeystoreMaintenance>(tee);
    auto auth_svc = ::ndk::SharedRefBase::make<KeystoreAuthorization>();

    // Kick off shared secret negotiation asynchronously so services register immediately.
    std::thread([]() { negotiateSharedSecret(); }).detach();

    auto add = [](const char* name, AIBinder* binder) {
        binder_status_t st = AServiceManager_addService(binder, name);
        if (st != STATUS_OK) {
            KSLOGE("AServiceManager_addService(%s) failed: %d", name, st);
            return false;
        }
        KSLOGI("registered %s", name);
        return true;
    };

    if (!add(kKs2Service, ks_svc->asBinder().get()) ||
        !add(kMaintService, maint_svc->asBinder().get()) ||
        !add(kAuthService, auth_svc->asBinder().get())) {
        return 1;
    }

    KSLOGI("ready, joining thread pool");
    ABinderProcess_joinThreadPool();
    return 0;
}
