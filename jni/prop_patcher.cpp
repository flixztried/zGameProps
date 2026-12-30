#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unordered_map>
#include <vector>
#include <fstream>
#include <algorithm>

static constexpr uint32_t PROP_AREA_MAGIC = 0x50494e41;   // "ANIP"
static constexpr uint32_t PROP_AREA_VERSION = 0xfc6ed0ab;
static constexpr size_t PROP_AREA_HEADER_SIZE = 128;
static constexpr uint32_t kLongFlag = 1u << 16;

struct PropAreaHeader {
    uint32_t bytes_used;
    uint32_t serial;
    uint32_t magic;
    uint32_t version;
    uint32_t reserved[28];
};

struct PropBtNode {
    uint32_t namelen;
    uint32_t prop;
    uint32_t left;
    uint32_t right;
    uint32_t children;
    char name[0];
};

struct PropInfo {
    uint32_t serial;
    char value[92];
    char name[0];
};

static inline uint32_t align4(uint32_t v) {
    return (v + 3u) & ~3u;
}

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

struct ExtractedProp {
    std::string name;
    std::string value;
    uint32_t prop_offset;
};

static void walk_trie(uint8_t* data, size_t data_cap, uint32_t node_off,
                      std::vector<ExtractedProp>& out) {
    if (node_off == 0 || node_off + sizeof(PropBtNode) > data_cap) return;
    auto* node = reinterpret_cast<PropBtNode*>(data + node_off);

    if (node->left != 0) walk_trie(data, data_cap, node->left, out);
    if (node->children != 0) walk_trie(data, data_cap, node->children, out);
    if (node->right != 0) walk_trie(data, data_cap, node->right, out);

    if (node->prop != 0 && node->prop + sizeof(PropInfo) <= data_cap) {
        auto* pi = reinterpret_cast<PropInfo*>(data + node->prop);
        const char* name_ptr = pi->name;
        size_t max_name = data_cap - (node->prop + sizeof(PropInfo));
        size_t nlen = strnlen(name_ptr, max_name);
        if (nlen < max_name) {
            std::string name(name_ptr, nlen);
            std::string val;
            if ((pi->serial & kLongFlag) == 0) {
                size_t vlen = (pi->serial >> 24) & 0xff;
                if (vlen > 91) vlen = strnlen(pi->value, 91);
                val.assign(pi->value, vlen);
            } else {
                uint32_t long_off = *reinterpret_cast<uint32_t*>(pi->value + 88);
                if (node->prop + long_off < data_cap) {
                    const char* lptr = reinterpret_cast<const char*>(data + node->prop + long_off);
                    val.assign(lptr, strnlen(lptr, data_cap - (node->prop + long_off)));
                }
            }
            out.push_back({name, val, node->prop});
        }
    }
}

static bool rebuild_prop_area(const std::string& out_path, size_t file_size,
                              const std::vector<ExtractedProp>& entries) {
    std::vector<uint8_t> buf(file_size, 0);
    auto* hdr = reinterpret_cast<PropAreaHeader*>(buf.data());
    hdr->magic = PROP_AREA_MAGIC;
    hdr->version = PROP_AREA_VERSION;
    hdr->serial = 0;

    uint8_t* data = buf.data() + PROP_AREA_HEADER_SIZE;
    size_t data_cap = file_size - PROP_AREA_HEADER_SIZE;
    uint32_t cursor = align4(sizeof(PropBtNode));

    auto alloc_bytes = [&](size_t sz) -> uint32_t {
        uint32_t off = cursor;
        uint32_t next = align4(cursor + static_cast<uint32_t>(sz));
        if (next > data_cap) return 0;
        cursor = next;
        return off;
    };

    auto insert_prop = [&](const std::string& name, const std::string& val) -> bool {
        uint32_t curr_off = 0;
        size_t pos = 0;
        while (pos < name.size()) {
            size_t dot = name.find('.', pos);
            std::string seg = (dot == std::string::npos) ? name.substr(pos) : name.substr(pos, dot - pos);
            pos = (dot == std::string::npos) ? name.size() : dot + 1;

            auto* curr = reinterpret_cast<PropBtNode*>(data + curr_off);
            uint32_t* link = &curr->children;
            uint32_t child_off = *link;

            while (child_off != 0) {
                auto* cand = reinterpret_cast<PropBtNode*>(data + child_off);
                std::string cand_name(cand->name, cand->namelen);
                if (cand_name == seg) break;
                if (seg < cand_name) {
                    link = &cand->left;
                    child_off = *link;
                } else {
                    link = &cand->right;
                    child_off = *link;
                }
            }

            if (child_off == 0) {
                child_off = alloc_bytes(sizeof(PropBtNode) + seg.size() + 1);
                if (child_off == 0) return false;
                auto* created = reinterpret_cast<PropBtNode*>(data + child_off);
                created->namelen = static_cast<uint32_t>(seg.size());
                memcpy(created->name, seg.c_str(), seg.size() + 1);
                *link = child_off;
            }
            curr_off = child_off;
        }

        auto* leaf = reinterpret_cast<PropBtNode*>(data + curr_off);
        uint32_t pi_off = alloc_bytes(sizeof(PropInfo) + name.size() + 1);
        if (pi_off == 0) return false;
        auto* pi = reinterpret_cast<PropInfo*>(data + pi_off);
        memset(pi->value, 0, sizeof(pi->value));
        size_t copy_len = std::min<size_t>(val.size(), 91);
        memcpy(pi->value, val.c_str(), copy_len);
        pi->serial = static_cast<uint32_t>(copy_len << 24);
        memcpy(pi->name, name.c_str(), name.size() + 1);
        leaf->prop = pi_off;
        return true;
    };

    for (const auto& e : entries) {
        if (!insert_prop(e.name, e.value)) return false;
    }

    hdr->bytes_used = cursor;

    FILE* out = fopen(out_path.c_str(), "wb");
    if (!out) return false;
    fwrite(buf.data(), 1, buf.size(), out);
    fclose(out);
    return true;
}

int main(int argc, char** argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <prop_file> <profile.prop>\n", argv[0]);
        return 1;
    }

    const char* prop_file = argv[1];
    auto overrides = load_profile(argv[2]);
    if (overrides.empty()) return 0;

    FILE* f = fopen(prop_file, "rb");
    if (!f) return 0;
    fseek(f, 0, SEEK_END);
    long fsz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (fsz < static_cast<long>(PROP_AREA_HEADER_SIZE + sizeof(PropBtNode))) {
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
    if (hdr->magic != PROP_AREA_MAGIC) {
        return 0;
    }

    uint8_t* data = buf.data() + PROP_AREA_HEADER_SIZE;
    size_t data_cap = buf.size() - PROP_AREA_HEADER_SIZE;

    std::vector<ExtractedProp> entries;
    walk_trie(data, data_cap, 0, entries);

    bool modified = false;
    bool need_rebuild = false;

    for (auto& e : entries) {
        auto it = overrides.find(e.name);
        if (it == overrides.end()) continue;

        const std::string& new_val = it->second;
        auto* pi = reinterpret_cast<PropInfo*>(data + e.prop_offset);

        if ((pi->serial & kLongFlag) == 0 && new_val.size() <= 91) {
            memset(pi->value, 0, sizeof(pi->value));
            memcpy(pi->value, new_val.c_str(), new_val.size());
            uint32_t seq = (pi->serial & 0x00ffffffu) + 2u;
            pi->serial = (static_cast<uint32_t>(new_val.size()) << 24) | (seq & 0x00ffffffu);
            e.value = new_val;
            modified = true;
            printf("PATCHED [in-place] %s: %s=%s\n", prop_file, e.name.c_str(), new_val.c_str());
        } else {
            fprintf(stderr, "WARN: %s value length (%zu) requires trie rebuild in %s\n",
                    e.name.c_str(), new_val.size(), prop_file);
            e.value = new_val;
            need_rebuild = true;
            modified = true;
        }
    }

    if (!modified) return 0;

    if (need_rebuild) {
        if (rebuild_prop_area(prop_file, buf.size(), entries)) {
            printf("PATCHED [rebuilt] %s\n", prop_file);
            return 0;
        }
        fprintf(stderr, "WARN: rebuild failed for %s, falling back to in-place buffer\n", prop_file);
    }

    FILE* out = fopen(prop_file, "wb");
    if (!out) return 1;
    fwrite(buf.data(), 1, buf.size(), out);
    fclose(out);
    return 0;
}
