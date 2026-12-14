// Game strings by key, from romfs/data/text_<LOCALE>.txt (exported from the user's own game by
// tools/godot/strings.gd). Missing keys fall back to the key itself.
#pragma once
#include <cstdio>
#include <string>
#include <unordered_map>

namespace br::game {

class Text {
public:
    bool load(const char* path) {
        FILE* f = std::fopen(path, "rb");
        if (!f) return false;
        char buf[1024];
        while (std::fgets(buf, sizeof buf, f)) {
            std::string line(buf);
            while (!line.empty() && (line.back() == '\n' || line.back() == '\r')) line.pop_back();
            size_t bar = line.find('|');
            if (bar == std::string::npos) continue;
            std::string v = line.substr(bar + 1);
            for (size_t p; (p = v.find("\\n")) != std::string::npos;) v.replace(p, 2, "\n");
            map_[line.substr(0, bar)] = v;
        }
        std::fclose(f);
        return true;
    }
    const std::string& operator()(const std::string& key) const {
        auto it = map_.find(key);
        if (it != map_.end()) return it->second;
        static std::string tmp;
        tmp = key;
        return tmp;
    }

private:
    std::unordered_map<std::string, std::string> map_;
};

} // namespace br::game
