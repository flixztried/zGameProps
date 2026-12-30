#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <sys/mount.h>
#include <sys/select.h>
#include <sched.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <cstdarg>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cerrno>
#include <ctime>
#include <string>
#include <unordered_map>
#include <fstream>
#include <algorithm>

static constexpr const char* ABSTRACT_NAME = "zgameprops_ipc";
static constexpr const char* SOCK_PATH = "/data/adb/zgameprops_daemon.sock";
static constexpr const char* BASE_DIR = "/data/adb/zgameprops-daemon";
static constexpr const char* CONF_TARGETS = "/data/adb/zgameprops-daemon/conf/targets";
static constexpr const char* OVERLAY_BASE = "/data/adb/zgameprops-daemon/overlay_by_profile";
static constexpr const char* LOG_PATH = "/data/adb/zgameprops-daemon/logs/daemon.log";

static volatile sig_atomic_t g_running = 1;

static void log_msg(const char* fmt, ...) {
    FILE* f = fopen(LOG_PATH, "a");
    if (!f) return;
    time_t now = time(nullptr);
    struct tm tm_buf{};
    localtime_r(&now, &tm_buf);
    char ts[32];
    strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tm_buf);
    fprintf(f, "[%s] ", ts);

    va_list ap;
    va_start(ap, fmt);
    vfprintf(f, fmt, ap);
    va_end(ap);
    fprintf(f, "\n");
    fclose(f);
}

static void sigchld_handler(int) {
    int saved_errno = errno;
    while (waitpid(-1, nullptr, WNOHANG) > 0) {}
    errno = saved_errno;
}

static void sigterm_handler(int) {
    g_running = 0;
}

static std::string trim(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

static std::unordered_map<std::string, std::string> load_targets() {
    std::unordered_map<std::string, std::string> map;
    std::ifstream in(CONF_TARGETS);
    if (!in.is_open()) {
        map["com.activision.callofduty.shooter"] = "OP15";
        map["com.garena.game.codm"] = "OP15";
        map["com.tencent.ig"] = "S24U";
        map["com.pubg.imobile"] = "S24U";
        map["com.pubg.krmobile"] = "S24U";
        return map;
    }
    std::string line;
    while (std::getline(in, line)) {
        line = trim(line);
        if (line.empty() || line[0] == '#') continue;
        size_t colon = line.find(':');
        if (colon != std::string::npos) {
            std::string pkg = trim(line.substr(0, colon));
            std::string prof = trim(line.substr(colon + 1));
            if (!pkg.empty()) map[pkg] = prof.empty() ? "default" : prof;
        } else {
            map[line] = "default";
        }
    }
    return map;
}

static bool dir_exists(const std::string& p) {
    struct stat st{};
    return stat(p.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
}

static bool mount_overlay_for_pid(pid_t pid, const std::string& pkg, const std::string& profile) {
    std::string overlay_dir = std::string(OVERLAY_BASE) + "/" + profile;
    if (!dir_exists(overlay_dir)) {
        overlay_dir = std::string(OVERLAY_BASE) + "/default";
        if (!dir_exists(overlay_dir)) {
            log_msg("ERROR: overlay missing for profile '%s' (pkg=%s pid=%d)", profile.c_str(), pkg.c_str(), pid);
            return false;
        }
    }

    char ns_path[64];
    snprintf(ns_path, sizeof(ns_path), "/proc/%d/ns/mnt", pid);
    int mnt_fd = open(ns_path, O_RDONLY | O_CLOEXEC);
    if (mnt_fd < 0) {
        log_msg("ERROR: open(%s) failed: %s", ns_path, strerror(errno));
        return false;
    }

    pid_t child = fork();
    if (child < 0) {
        close(mnt_fd);
        log_msg("ERROR: fork failed for pid=%d: %s", pid, strerror(errno));
        return false;
    }

    if (child == 0) {
        if (setns(mnt_fd, CLONE_NEWNS) != 0) { log_msg("ERROR: setns failed: %s", strerror(errno)); _exit(10); }
        close(mnt_fd);

        mount(nullptr, "/", nullptr, MS_SLAVE | MS_REC, nullptr);
        mount(nullptr, "/dev", nullptr, MS_SLAVE | MS_REC, nullptr);

        if (mount(overlay_dir.c_str(), "/dev/__properties__", nullptr, MS_BIND | MS_REC, nullptr) != 0) {
            { log_msg("ERROR: mount bind failed: %s", strerror(errno)); { log_msg("ERROR: mount bind failed: %s", strerror(errno)); _exit(11); } }
        }
        mount(nullptr, "/dev/__properties__", nullptr, MS_BIND | MS_REMOUNT | MS_RDONLY | MS_REC, nullptr);
        _exit(0);
    }

    close(mnt_fd);
    int status = 0;
    if (waitpid(child, &status, 0) > 0 && WIFEXITED(status) && WEXITSTATUS(status) == 0) {
        log_msg("OK: bound %s -> /dev/__properties__ for %s (pid=%d, profile=%s)",
                overlay_dir.c_str(), pkg.c_str(), pid, profile.c_str());
        return true;
    }

    log_msg("ERROR: mount worker exited %d for %s (pid=%d)",
            WIFEXITED(status) ? WEXITSTATUS(status) : -1, pkg.c_str(), pid);
    return false;
}

static int open_abstract_socket() {
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    addr.sun_path[0] = '\0';
    size_t len = strlen(ABSTRACT_NAME);
    memcpy(addr.sun_path + 1, ABSTRACT_NAME, len);
    socklen_t addrlen = static_cast<socklen_t>(offsetof(struct sockaddr_un, sun_path) + 1 + len);
    if (bind(fd, reinterpret_cast<struct sockaddr*>(&addr), addrlen) < 0) {
        close(fd);
        return -1;
    }
    listen(fd, 16);
    return fd;
}

static int open_fs_socket() {
    unlink(SOCK_PATH);
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, SOCK_PATH, sizeof(addr.sun_path) - 1);
    if (bind(fd, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) < 0) {
        close(fd);
        return -1;
    }
    chmod(SOCK_PATH, 0666);
    listen(fd, 16);
    return fd;
}

static void process_client(int srv) {
    int cli = accept4(srv, nullptr, nullptr, SOCK_CLOEXEC);
    if (cli < 0) return;

    struct timeval rcv_tv{0, 50000};
    setsockopt(cli, SOL_SOCKET, SO_RCVTIMEO, &rcv_tv, sizeof(rcv_tv));

    uint32_t pid_le = 0;
    if (recv(cli, &pid_le, sizeof(pid_le), MSG_WAITALL) == sizeof(pid_le)) {
        char pkg_buf[256] = {0};
        size_t pos = 0;
        while (pos < sizeof(pkg_buf) - 1) {
            char c = 0;
            if (recv(cli, &c, 1, 0) <= 0 || c == '\0') break;
            pkg_buf[pos++] = c;
        }
        pkg_buf[pos] = '\0';

        pid_t target_pid = static_cast<pid_t>(pid_le);
        std::string pkg(pkg_buf);
        if (target_pid > 1 && !pkg.empty()) {
            auto targets = load_targets();
            auto it = targets.find(pkg);
            if (it != targets.end()) {
                mount_overlay_for_pid(target_pid, pkg, it->second);
            }
        }
    }

    uint8_t ack = 1;
    send(cli, &ack, 1, MSG_NOSIGNAL);
    close(cli);
}

int main() {
    mkdir(BASE_DIR, 0755);
    mkdir("/data/adb/zgameprops-daemon/logs", 0755);

    struct sigaction sa_chld{};
    sa_chld.sa_handler = sigchld_handler;
    sigemptyset(&sa_chld.sa_mask);
    sa_chld.sa_flags = SA_RESTART | SA_NOCLDSTOP;
    sigaction(SIGCHLD, &sa_chld, nullptr);

    struct sigaction sa_term{};
    sa_term.sa_handler = sigterm_handler;
    sigemptyset(&sa_term.sa_mask);
    sigaction(SIGTERM, &sa_term, nullptr);
    sigaction(SIGINT, &sa_term, nullptr);

    int abs_srv = open_abstract_socket();
    int fs_srv = open_fs_socket();
    if (abs_srv < 0 && fs_srv < 0) {
        log_msg("FATAL: failed to bind sockets: %s", strerror(errno));
        return 1;
    }

    log_msg("daemon started (pid=%d, abstract=%d, fs=%d)", getpid(), abs_srv >= 0, fs_srv >= 0);

    while (g_running) {
        fd_set rfds;
        FD_ZERO(&rfds);
        int max_fd = -1;
        if (abs_srv >= 0) {
            FD_SET(abs_srv, &rfds);
            max_fd = std::max(max_fd, abs_srv);
        }
        if (fs_srv >= 0) {
            FD_SET(fs_srv, &rfds);
            max_fd = std::max(max_fd, fs_srv);
        }

        int ret = select(max_fd + 1, &rfds, nullptr, nullptr, nullptr);
        if (ret < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (abs_srv >= 0 && FD_ISSET(abs_srv, &rfds)) process_client(abs_srv);
        if (fs_srv >= 0 && FD_ISSET(fs_srv, &rfds)) process_client(fs_srv);
    }

    if (abs_srv >= 0) close(abs_srv);
    if (fs_srv >= 0) {
        close(fs_srv);
        unlink(SOCK_PATH);
    }
    log_msg("daemon exiting cleanly");
    return 0;
}
