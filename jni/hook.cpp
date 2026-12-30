#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <cstdint>
#include <cstring>
#include <string>
#include <fstream>
#include "zygisk.hpp"

using zygisk::Api;
using zygisk::AppSpecializeArgs;

static constexpr const char* SOCK_PATH = "/data/adb/zgameprops_daemon.sock";
static constexpr const char* CONF_TARGETS = "/data/adb/zgameprops-daemon/conf/targets";

static bool is_target_package(const std::string& pkg) {
    std::ifstream in(CONF_TARGETS);
    if (in.is_open()) {
        std::string line;
        while (std::getline(in, line)) {
            size_t start = line.find_first_not_of(" \t\r\n");
            if (start == std::string::npos || line[start] == '#') continue;
            size_t end = line.find_last_not_of(" \t\r\n");
            std::string entry = line.substr(start, end - start + 1);
            size_t colon = entry.find(':');
            if (colon != std::string::npos) entry = entry.substr(0, colon);
            if (entry == pkg) return true;
        }
        return false;
    }

    return pkg == "com.activision.callofduty.shooter" ||
           pkg == "com.garena.game.codm" ||
           pkg == "com.tencent.ig" ||
           pkg == "com.pubg.imobile" ||
           pkg == "com.pubg.krmobile";
}

static void notify_daemon(pid_t pid, const std::string& pkg) {
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return;

    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, SOCK_PATH, sizeof(addr.sun_path) - 1);

    if (connect(fd, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) == 0) {
        uint32_t pid_le = static_cast<uint32_t>(pid);
        send(fd, &pid_le, sizeof(pid_le), MSG_NOSIGNAL);
        send(fd, pkg.c_str(), pkg.size() + 1, MSG_NOSIGNAL);
    }
    close(fd);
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

        if (is_target_package(pkg)) {
            notify_daemon(getpid(), pkg);
        }

        api->setOption(zygisk::Option::DLCLOSE_MODULE_LIBRARY);
    }

private:
    Api* api = nullptr;
    JNIEnv* env = nullptr;
};

REGISTER_ZYGISK_MODULE(ZGamePropsModule)
