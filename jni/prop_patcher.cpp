#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unordered_map>
#include <vector>
#include <fstream>
#include <algorithm>

static constexpr uint32_t PROP_AREA_MAGIC = 0x504f5250; // "PROP"
static constexpr size_t PROP_AREA_HEADER_SIZE = 128;
static constexpr uint32_t kLongFlag = 1u << 16;

struct PropAreaHeader {
    uint32_t bytes_used;
    uint32_t serial;
    uint32_t magic;
    uint32_t version;
    uint32_t reserved[28];
};

struct PropInfo {
    uint32_t serial;
    char value[92];
    char name[0];
};

static std::string trim(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

static std::unordered_map<std::string, std::string> load_profile(const char* path) {
    std::unordered_map<std::string, std::string> kv;
    std::ifstream in(path);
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

static bool is_valid_prop_info(const PropInfo* pi, size_t max_name_len) {
    if ((pi->serial & kLongFlag) == 0) {
        uint32_t vlen = (pi->serial >> 24) & 0xffu;
        if (vlen > 91) return false;
        if (pi->value[vlen] != '\0') return false;
    }

    size_t nlen = strnlen(pi->name, std::min<size_t>(max_name_len, 128));
    if (nlen < 3 || nlen >= 128 || pi->name[nlen] != '\0') return false;

    bool has_dot = false;
    for (size_t i = 0; i < nlen; ++i) {
        unsigned char c = static_cast<unsigned char>(pi->name[i]);
        if (c == '.') has_dot = true;
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-')) {
            return false;
        }
    }
    return has_dot;
}

int main(int argc, char** argv) {
    if (argc < 3) return 1;

    const char* prop_file = argv[1];
    auto overrides = load_profile(argv[2]);
    if (overrides.empty()) return 0;

    FILE* f = fopen(prop_file, "rb");
    if (!f) return 0;
    fseek(f, 0, SEEK_END);
    long fsz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (fsz < static_cast<long>(PROP_AREA_HEADER_SIZE + sizeof(PropInfo))) {
        fclose(f);
        return 0;
    }

    std::vector<uint8_t> buf(static_cast<size_t>(fsz));
    if (fread(buf.data(), 1, buf.size(), f) != buf.size()) {
        fclose(f);
        return 1;
    }
    fclose(f);

    auto* hdr = reinterpret_cast<PropAreaHeader*>(buf.data());
    if (hdr->magic != PROP_AREA_MAGIC) return 0;

    size_t limit = std::min<size_t>(buf.size(), PROP_AREA_HEADER_SIZE + hdr->bytes_used);
    bool modified = false;

    for (size_t off = PROP_AREA_HEADER_SIZE; off + sizeof(PropInfo) + 4 <= limit; off += 4) {
        auto* pi = reinterpret_cast<PropInfo*>(buf.data() + off);
        size_t max_name = limit - (off + sizeof(PropInfo));
        if (!is_valid_prop_info(pi, max_name)) continue;

        std::string key(pi->name);
        auto it = overrides.find(key);
        if (it == overrides.end()) continue;

        const std::string& new_val = it->second;
        if ((pi->serial & kLongFlag) == 0 && new_val.size() <= 91) {
            memset(pi->value, 0, sizeof(pi->value));
            memcpy(pi->value, new_val.c_str(), new_val.size());
            uint32_t seq = (pi->serial & 0x00ffffffu) + 2u;
            pi->serial = (static_cast<uint32_t>(new_val.size()) << 24) | (seq & 0x00ffffffu);
            modified = true;
            printf("PATCHED %s: %s=%s\n", prop_file, key.c_str(), new_val.c_str());
        } else {
            fprintf(stderr, "SKIP [long/oversize] %s: %s (len=%zu)\n",
                    prop_file, key.c_str(), new_val.size());
        }
    }

    if (!modified) return 0;

    FILE* out = fopen(prop_file, "wb");
    if (!out) return 1;
    fwrite(buf.data(), 1, buf.size(), out);
    fclose(out);
    return 0;
}
