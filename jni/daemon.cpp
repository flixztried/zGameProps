#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include <signal.h>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cerrno>
#include <ctime>
#include <string>
#include <unordered_map>
#include <vector>
#include <fstream>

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
        log_msg("WARN: cannot open %s, using fallback defaults", CONF_TARGETS);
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

static bool pid_alive(pid_t pid) {
    char path[64];
    snprintf(path, sizeof(path), "/proc/%d", pid);
    struct stat st{};
    return stat(path, &st) == 0;
}

static void mount_overlay_for_pid(pid_t pid, const std::string& pkg, const std::string& profile) {
    std::string overlay_dir = std::string(OVERLAY_BASE) + "/" + profile;
    if (!dir_exists(overlay_dir)) {
        overlay_dir = std::string(OVERLAY_BASE) + "/default";
        if (!dir_exists(overlay_dir)) {
            log_msg("ERROR: overlay missing for profile '%s' and 'default' (pkg=%s pid=%d)",
                    profile.c_str(), pkg.c_str(), pid);
            return;
        }
    }

    char pid_str[32];
    snprintf(pid_str, sizeof(pid_str), "%d", pid);

    pid_t child = fork();
    if (child < 0) {
        log_msg("ERROR: fork failed for pid=%d: %s", pid, strerror(errno));
        return;
    }
    if (child == 0) {
        execlp("nsenter", "nsenter", "-t", pid_str, "-m", "--",
               "mount", "--bind", overlay_dir.c_str(), "/dev/__properties__", nullptr);
        _exit(127);
    }

    int status = 0;
    if (waitpid(child, &status, 0) > 0) {
        if (WIFEXITED(status) && WEXITSTATUS(status) == 0) {
            log_msg("OK: bound %s -> /dev/__properties__ for %s (pid=%d, profile=%s)",
                    overlay_dir.c_str(), pkg.c_str(), pid, profile.c_str());
        } else {
            log_msg("ERROR: nsenter/mount exited %d for %s (pid=%d)",
                    WIFEXITED(status) ? WEXITSTATUS(status) : -1, pkg.c_str(), pid);
        }
    }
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

    unlink(SOCK_PATH);
    int srv = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (srv < 0) {
        log_msg("FATAL: socket() failed: %s", strerror(errno));
        return 1;
    }

    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    strncpy(addr.sun_path, SOCK_PATH, sizeof(addr.sun_path) - 1);

    if (bind(srv, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) < 0) {
        log_msg("FATAL: bind(%s) failed: %s", SOCK_PATH, strerror(errno));
        close(srv);
        return 1;
    }
    chmod(SOCK_PATH, 0666);

    if (listen(srv, 16) < 0) {
        log_msg("FATAL: listen() failed: %s", strerror(errno));
        close(srv);
        return 1;
    }

    log_msg("daemon started (pid=%d), listening on %s", getpid(), SOCK_PATH);

    std::vector<pid_t> active_pids;

    while (g_running) {
        fd_set rfds;
        FD_ZERO(&rfds);
        FD_SET(srv, &rfds);
        struct timeval tv{5, 0};

        int ret = select(srv + 1, &rfds, nullptr, nullptr, &tv);
        if (ret < 0) {
            if (errno == EINTR) continue;
            log_msg("ERROR: select() failed: %s", strerror(errno));
            break;
        }

        for (auto it = active_pids.begin(); it != active_pids.end();) {
            if (!pid_alive(*it)) {
                log_msg("INFO: target pid=%d exited", *it);
                it = active_pids.erase(it);
            } else {
                ++it;
            }
        }

        if (ret == 0 || !FD_ISSET(srv, &rfds)) continue;

        int cli = accept4(srv, nullptr, nullptr, SOCK_CLOEXEC);
        if (cli < 0) continue;

        struct timeval rcv_tv{1, 0};
        setsockopt(cli, SOL_SOCKET, SO_RCVTIMEO, &rcv_tv, sizeof(rcv_tv));

        uint32_t pid_le = 0;
        if (recv(cli, &pid_le, sizeof(pid_le), MSG_WAITALL) != sizeof(pid_le)) {
            close(cli);
            continue;
        }

        char pkg_buf[256] = {0};
        size_t pos = 0;
        while (pos < sizeof(pkg_buf) - 1) {
            char c = 0;
            ssize_t r = recv(cli, &c, 1, 0);
            if (r <= 0 || c == '\0') break;
            pkg_buf[pos++] = c;
        }
        pkg_buf[pos] = '\0';
        close(cli);

        pid_t target_pid = static_cast<pid_t>(pid_le);
        std::string pkg(pkg_buf);
        if (target_pid <= 1 || pkg.empty()) continue;

        auto targets = load_targets();
        auto it = targets.find(pkg);
        if (it == targets.end()) {
            log_msg("IGNORE: pkg=%s (pid=%d) not in targets", pkg.c_str(), target_pid);
            continue;
        }

        mount_overlay_for_pid(target_pid, pkg, it->second);
        active_pids.push_back(target_pid);
    }

    close(srv);
    unlink(SOCK_PATH);
    log_msg("daemon exiting cleanly");
    return 0;
}
