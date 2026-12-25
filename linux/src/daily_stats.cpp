#include "daily_stats.hpp"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace fs = std::filesystem;

namespace wpmpill {

namespace {

std::string trimStr(const std::string& s) {
    size_t start = 0;
    while (start < s.size() && (s[start] == ' ' || s[start] == '\t' || s[start] == '\r' || s[start] == '\n')) {
        ++start;
    }
    size_t end = s.size();
    while (end > start && (s[end - 1] == ' ' || s[end - 1] == '\t' || s[end - 1] == '\r' || s[end - 1] == '\n')) {
        --end;
    }
    return s.substr(start, end - start);
}

std::string dateKeyForOffsetDays(int dayOffset) {
    std::time_t now = std::time(nullptr);
    struct tm lt{};
    localtime_r(&now, &lt);
    lt.tm_mday += dayOffset;
    lt.tm_isdst = -1;
    std::mktime(&lt);
    char buf[16];
    std::snprintf(buf, sizeof(buf), "%04d-%02d-%02d", lt.tm_year + 1900, lt.tm_mon + 1, lt.tm_mday);
    return std::string(buf);
}

}  // namespace

std::string DailyStats::statsFilePath() {
    const char* xdg = std::getenv("XDG_CONFIG_HOME");
    std::string base;
    if (xdg && xdg[0] != '\0') {
        base = xdg;
    } else {
        const char* home = std::getenv("HOME");
        base = (home && home[0] != '\0') ? (std::string(home) + "/.config") : "/tmp";
    }
    return base + "/wpmpill/daily-stats.ini";
}

std::string DailyStats::todayKeyLocked() const {
    std::time_t now = std::time(nullptr);
    struct tm lt{};
    localtime_r(&now, &lt);
    if (lt.tm_yday != cachedDayOfYear_ || lt.tm_year != cachedYear_ || cachedTodayKey_.empty()) {
        cachedDayOfYear_ = lt.tm_yday;
        cachedYear_ = lt.tm_year;
        char buf[16];
        std::snprintf(buf, sizeof(buf), "%04d-%02d-%02d", lt.tm_year + 1900, lt.tm_mon + 1, lt.tm_mday);
        cachedTodayKey_ = buf;
    }
    return cachedTodayKey_;
}

void DailyStats::load() {
    std::lock_guard<std::mutex> lock(mutex_);
    days_.clear();
    dirty_ = false;

    std::ifstream in(statsFilePath());
    if (!in.is_open()) return;

    std::string raw;
    while (std::getline(in, raw)) {
        std::string line = trimStr(raw);
        if (line.empty() || line[0] == '#') continue;
        size_t c1 = line.find(',');
        if (c1 == std::string::npos) continue;
        size_t c2 = line.find(',', c1 + 1);
        if (c2 == std::string::npos) continue;

        std::string key = trimStr(line.substr(0, c1));
        if (key.size() != 10) continue;
        try {
            int64_t w = std::stoll(trimStr(line.substr(c1 + 1, c2 - c1 - 1)));
            int64_t c = std::stoll(trimStr(line.substr(c2 + 1)));
            days_[key] = DailyStatEntry{key, std::max<int64_t>(0, w), std::max<int64_t>(0, c)};
        } catch (...) {
            // Skip malformed row
        }
    }
    pruneOldLocked();
}

void DailyStats::recordChar(int64_t count) {
    if (count <= 0) return;
    std::lock_guard<std::mutex> lock(mutex_);
    std::string key = todayKeyLocked();
    auto& entry = days_[key];
    if (entry.dateKey.empty()) entry.dateKey = key;
    entry.chars += count;
    dirty_ = true;
}

void DailyStats::recordWord(int64_t count) {
    if (count <= 0) return;
    std::lock_guard<std::mutex> lock(mutex_);
    std::string key = todayKeyLocked();
    auto& entry = days_[key];
    if (entry.dateKey.empty()) entry.dateKey = key;
    entry.words += count;
    dirty_ = true;
}

DailyStatEntry DailyStats::today() const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::string key = todayKeyLocked();
    auto it = days_.find(key);
    if (it != days_.end()) return it->second;
    return DailyStatEntry{key, 0, 0};
}

DailyStatEntry DailyStats::yesterday() const {
    std::string key = dateKeyForOffsetDays(-1);
    std::lock_guard<std::mutex> lock(mutex_);
    auto it = days_.find(key);
    if (it != days_.end()) return it->second;
    return DailyStatEntry{key, 0, 0};
}

std::vector<DailyStatEntry> DailyStats::recentDays(int maxDays) const {
    std::vector<DailyStatEntry> out;
    out.reserve(static_cast<size_t>(std::max(0, maxDays)));
    std::lock_guard<std::mutex> lock(mutex_);
    for (int i = 0; i < maxDays; ++i) {
        std::string key = dateKeyForOffsetDays(-i);
        auto it = days_.find(key);
        if (it != days_.end()) {
            out.push_back(it->second);
        } else if (i == 0) {
            out.push_back(DailyStatEntry{key, 0, 0});
        }
    }
    return out;
}

void DailyStats::resetToday() {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        std::string key = todayKeyLocked();
        days_[key] = DailyStatEntry{key, 0, 0};
        dirty_ = true;
    }
    saveIfDirty();
}

void DailyStats::saveIfDirty() {
    std::vector<DailyStatEntry> snapshot;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (!dirty_) return;
        pruneOldLocked();
        snapshot.reserve(days_.size());
        for (const auto& kv : days_) {
            snapshot.push_back(kv.second);
        }
        dirty_ = false;
    }

    std::sort(snapshot.begin(), snapshot.end(), [](const DailyStatEntry& a, const DailyStatEntry& b) {
        return a.dateKey > b.dateKey;
    });

    try {
        fs::path path(statsFilePath());
        if (path.has_parent_path()) {
            std::error_code ec;
            fs::create_directories(path.parent_path(), ec);
        }
        std::ofstream out(path, std::ios::trunc);
        if (!out.is_open()) return;
        out << "# WPMPill daily anonymous counts: YYYY-MM-DD,words,chars\n";
        for (const auto& e : snapshot) {
            out << e.dateKey << ',' << e.words << ',' << e.chars << '\n';
        }
    } catch (...) {
        // Non-fatal persistence failure
    }
}

void DailyStats::pruneOldLocked() {
    while (days_.size() > kMaxStoredDays) {
        days_.erase(days_.begin());
    }
}

std::string DailyStats::formatCount(int64_t value) {
    if (value < 0) value = 0;
    std::string raw = std::to_string(value);
    std::string out;
    out.reserve(raw.size() + raw.size() / 3);
    int rem = static_cast<int>(raw.size() % 3);
    for (size_t i = 0; i < raw.size(); ++i) {
        if (i > 0 && static_cast<int>(i % 3) == rem) {
            out.push_back(',');
        }
        out.push_back(raw[i]);
    }
    return out;
}

std::string DailyStats::formatFriendlyDate(const std::string& dateKey) {
    static const char* kMonths[12] = {
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    };
    static const char* kDays[7] = {
        "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"
    };

    int y = 0, m = 0, d = 0;
    if (std::sscanf(dateKey.c_str(), "%d-%d-%d", &y, &m, &d) != 3 || m < 1 || m > 12 || d < 1 || d > 31) {
        return dateKey;
    }

    char mdBuf[32];
    std::snprintf(mdBuf, sizeof(mdBuf), "%s %d", kMonths[m - 1], d);

    if (dateKey == dateKeyForOffsetDays(0)) {
        return std::string("Today · ") + mdBuf;
    }
    if (dateKey == dateKeyForOffsetDays(-1)) {
        return std::string("Yesterday · ") + mdBuf;
    }

    struct tm lt{};
    lt.tm_year = y - 1900;
    lt.tm_mon = m - 1;
    lt.tm_mday = d;
    lt.tm_hour = 12;
    lt.tm_isdst = -1;
    std::mktime(&lt);
    const char* wd = (lt.tm_wday >= 0 && lt.tm_wday < 7) ? kDays[lt.tm_wday] : "";
    return std::string(wd) + " · " + mdBuf;
}

}  // namespace wpmpill
