#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <string>
#include <unordered_map>
#include <fstream>
#include "zygisk.hpp"

using zygisk::Api;
using zygisk::AppSpecializeArgs;

static constexpr const char* ABSTRACT_NAME = "zgameprops_ipc";
static constexpr const char* SOCK_PATH = "/data/adb/zgameprops_daemon.sock";
static constexpr const char* CONF_TARGETS = "/data/adb/zgameprops-daemon/conf/targets";
static constexpr const char* PROFILES_DIR = "/data/adb/zgameprops-daemon/conf/profiles";

static std::string trim(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

static std::string lookup_profile(const std::string& pkg) {
    std::ifstream in(CONF_TARGETS);
    if (in.is_open()) {
        std::string line;
        while (std::getline(in, line)) {
            line = trim(line);
            if (line.empty() || line[0] == '#') continue;
            size_t colon = line.find(':');
            std::string entry = (colon != std::string::npos) ? trim(line.substr(0, colon)) : line;
            if (entry == pkg) {
                if (colon != std::string::npos) {
                    std::string prof = trim(line.substr(colon + 1));
                    return prof.empty() ? "default" : prof;
                }
                return "default";
            }
        }
        return "";
    }

    if (pkg == "com.activision.callofduty.shooter" || pkg == "com.garena.game.codm") return "S24U";
    if (pkg == "com.tencent.ig" || pkg == "com.pubg.imobile" || pkg == "com.pubg.krmobile") return "S24U";
    return "";
}

static std::unordered_map<std::string, std::string> load_profile_kv(const std::string& profile) {
    std::unordered_map<std::string, std::string> kv;
    std::ifstream in(std::string(PROFILES_DIR) + "/" + profile + ".prop");
    std::string line;
    while (std::getline(in, line)) {
        line = trim(line);
        if (line.empty() || line[0] == '#') continue;
        size_t eq = line.find('=');
        if (eq == std::string::npos) continue;
        std::string k = trim(line.substr(0, eq));
        std::string v = trim(line.substr(eq + 1));
        if (!k.empty()) kv[k] = v;
    }
    return kv;
}

static bool connect_daemon(int fd) {
    struct sockaddr_un abs_addr{};
    abs_addr.sun_family = AF_UNIX;
    abs_addr.sun_path[0] = '\0';
    size_t len = strlen(ABSTRACT_NAME);
    memcpy(abs_addr.sun_path + 1, ABSTRACT_NAME, len);
    socklen_t abs_len = static_cast<socklen_t>(offsetof(struct sockaddr_un, sun_path) + 1 + len);
    if (connect(fd, reinterpret_cast<struct sockaddr*>(&abs_addr), abs_len) == 0) return true;

    struct sockaddr_un fs_addr{};
    fs_addr.sun_family = AF_UNIX;
    strncpy(fs_addr.sun_path, SOCK_PATH, sizeof(fs_addr.sun_path) - 1);
    return connect(fd, reinterpret_cast<struct sockaddr*>(&fs_addr), sizeof(fs_addr)) == 0;
}

static void sync_mount_with_daemon(pid_t pid, const std::string& pkg) {
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return;

    struct timeval tv{0, 80000};
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

    if (connect_daemon(fd)) {
        uint32_t pid_le = static_cast<uint32_t>(pid);
        send(fd, &pid_le, sizeof(pid_le), MSG_NOSIGNAL);
        send(fd, pkg.c_str(), pkg.size() + 1, MSG_NOSIGNAL);
        uint8_t ack = 0;
        recv(fd, &ack, 1, 0);
    }
    close(fd);
}

static void set_static_str(JNIEnv* env, jclass cls, const char* field, const std::string& val) {
    if (val.empty()) return;
    jfieldID fid = env->GetStaticFieldID(cls, field, "Ljava/lang/String;");
    if (!fid || env->ExceptionCheck()) {
        env->ExceptionClear();
        return;
    }
    jstring jval = env->NewStringUTF(val.c_str());
    if (jval) {
        env->SetStaticObjectField(cls, fid, jval);
        env->DeleteLocalRef(jval);
    }
}

static void apply_java_build_props(JNIEnv* env, const std::string& profile) {
    auto kv = load_profile_kv(profile);
    if (kv.empty()) return;

    // Allow per-profile opt-out via JAVA_BUILD=0 for strict zero-JNI mode
    auto jb = kv.find("JAVA_BUILD");
    if (jb != kv.end() && jb->second == "0") return;

    jclass build_cls = env->FindClass("android/os/Build");
    if (!build_cls || env->ExceptionCheck()) {
        env->ExceptionClear();
        return;
    }

    set_static_str(env, build_cls, "BRAND", kv["ro.product.brand"]);
    set_static_str(env, build_cls, "DEVICE", kv["ro.product.device"]);
    set_static_str(env, build_cls, "MANUFACTURER", kv["ro.product.manufacturer"]);
    set_static_str(env, build_cls, "MODEL", kv["ro.product.model"]);
    set_static_str(env, build_cls, "PRODUCT", kv["ro.product.name"]);
    set_static_str(env, build_cls, "FINGERPRINT", kv["ro.build.fingerprint"]);
    set_static_str(env, build_cls, "HARDWARE", kv["ro.hardware"]);
    set_static_str(env, build_cls, "BOARD", kv["ro.board.platform"]);
    env->DeleteLocalRef(build_cls);

    jclass ver_cls = env->FindClass("android/os/Build$VERSION");
    if (ver_cls && !env->ExceptionCheck()) {
        set_static_str(env, ver_cls, "RELEASE", kv["ro.build.version.release"]);
        set_static_str(env, ver_cls, "SECURITY_PATCH", kv["ro.build.version.security_patch"]);
        env->DeleteLocalRef(ver_cls);
    } else {
        env->ExceptionClear();
    }
}

class ZGamePropsModule : public zygisk::ModuleBase {
public:
    void onLoad(Api* api, JNIEnv* env) override {
        this->api = api;
        this->env = env;
    }

    void postAppSpecialize(const AppSpecializeArgs* args) override {
        if (!args || !args->nice_name) {
            api->setOption(zygisk::Option::DLCLOSE_MODULE_LIBRARY);
            return;
        }

        const char* raw_name = env->GetStringUTFChars(args->nice_name, nullptr);
        if (!raw_name) {
            api->setOption(zygisk::Option::DLCLOSE_MODULE_LIBRARY);
            return;
        }

        std::string proc_name(raw_name);
        env->ReleaseStringUTFChars(args->nice_name, raw_name);

        size_t colon = proc_name.find(':');
        std::string pkg = (colon != std::string::npos) ? proc_name.substr(0, colon) : proc_name;

        std::string profile = lookup_profile(pkg);
        if (!profile.empty()) {
            sync_mount_with_daemon(getpid(), pkg);
            apply_java_build_props(env, profile);
        }

        api->setOption(zygisk::Option::DLCLOSE_MODULE_LIBRARY);
    }

private:
    Api* api = nullptr;
    JNIEnv* env = nullptr;
};

REGISTER_ZYGISK_MODULE(ZGamePropsModule)
