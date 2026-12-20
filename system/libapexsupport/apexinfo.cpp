// Minimal C++ implementation of AApexInfo (reads /apex/<name>/apex_manifest.pb)
// matching AOSP system/apex/libs/libapexsupport/src/lib.rs without Rust/protobuf deps.

#include "android/apexsupport.h"

#include <cstdint>
#include <cstring>
#include <fstream>
#include <limits.h>
#include <string>
#include <unistd.h>
#include <vector>

struct AApexInfo {
    std::string name;
    int64_t version = 0;
};

static bool read_varint(const uint8_t* data, size_t len, size_t& pos, uint64_t& out) {
    out = 0;
    int shift = 0;
    while (pos < len && shift < 64) {
        uint8_t b = data[pos++];
        out |= static_cast<uint64_t>(b & 0x7f) << shift;
        if ((b & 0x80) == 0) return true;
        shift += 7;
    }
    return false;
}

static bool parse_apex_manifest_pb(const std::string& path, AApexInfo& info) {
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs) return false;
    std::vector<uint8_t> buf((std::istreambuf_iterator<char>(ifs)),
                              std::istreambuf_iterator<char>());
    size_t pos = 0;
    while (pos < buf.size()) {
        uint64_t tag = 0;
        if (!read_varint(buf.data(), buf.size(), pos, tag)) break;
        uint32_t field = static_cast<uint32_t>(tag >> 3);
        uint32_t wire = static_cast<uint32_t>(tag & 7);
        if (wire == 0) {
            uint64_t v = 0;
            if (!read_varint(buf.data(), buf.size(), pos, v)) break;
            if (field == 2) info.version = static_cast<int64_t>(v);
        } else if (wire == 2) {
            uint64_t slen = 0;
            if (!read_varint(buf.data(), buf.size(), pos, slen)) break;
            if (pos + slen > buf.size()) break;
            if (field == 1) {
                info.name.assign(reinterpret_cast<const char*>(buf.data() + pos), slen);
            }
            pos += slen;
        } else if (wire == 1) {
            pos += 8;
        } else if (wire == 5) {
            pos += 4;
        } else {
            break;
        }
    }
    return !info.name.empty();
}

static AApexInfoError load_apex_info(const std::string& apex_dir, AApexInfo** out) {
    auto* info = new AApexInfo();
    if (!parse_apex_manifest_pb(apex_dir + "/apex_manifest.pb", *info)) {
        delete info;
        return AAPEXINFO_INVALID_APEX;
    }
    *out = info;
    return AAPEXINFO_OK;
}

extern "C" {

AApexInfoError AApexInfo_create(AApexInfo** out) {
    if (!out) return AAPEXINFO_INVALID_APEX;
    char exe[PATH_MAX];
    ssize_t n = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
    if (n <= 0) return AAPEXINFO_ERROR_EXECUTABLE_PATH;
    exe[n] = '\0';
    std::string path(exe);
    const std::string prefix = "/apex/";
    if (path.rfind(prefix, 0) != 0) return AAPEXINFO_NO_APEX;
    size_t slash = path.find('/', prefix.size());
    if (slash == std::string::npos) return AAPEXINFO_NO_APEX;
    std::string apex_dir = path.substr(0, slash);
    return load_apex_info(apex_dir, out);
}

AApexInfoError AApexInfo_createWithName(const char* name, AApexInfo** out) {
    if (!name || !*name || !out) return AAPEXINFO_INVALID_APEX_NAME;
    std::string s(name);
    if (s.find('/') != std::string::npos || s == "." || s == "..") {
        return AAPEXINFO_INVALID_APEX_NAME;
    }
    return load_apex_info("/apex/" + s, out);
}

void AApexInfo_destroy(AApexInfo* info) {
    delete info;
}

const char* AApexInfo_getName(const AApexInfo* info) {
    return info ? info->name.c_str() : "";
}

int64_t AApexInfo_getVersion(const AApexInfo* info) {
    return info ? info->version : 0;
}

}  // extern "C"
