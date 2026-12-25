#include "daily_stats.hpp"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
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

struct tm localTimeForOffsetDays(int dayOffset) {
    std::time_t now = std::time(nullptr);
    struct tm lt{};
    localtime_r(&now, &lt);
    lt.tm_mday += dayOffset;
    lt.tm_isdst = -1;
    std::mktime(&lt);
    return lt;
}

std::string dateKeyForOffsetDays(int dayOffset) {
    struct tm lt = localTimeForOffsetDays(dayOffset);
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

void DailyStats::ensureHourlyLocked(const std::string& todayKey) const {
    if (hourlyDateKey_ != todayKey) {
        std::memset(hourlyWords_, 0, sizeof(hourlyWords_));
        std::memset(hourlyChars_, 0, sizeof(hourlyChars_));
        hourlyDateKey_ = todayKey;
    }
}

std::string DailyStats::todayKeyLocked(int& outHour) const {
    std::time_t now = std::time(nullptr);
    struct tm lt{};
    localtime_r(&now, &lt);
    outHour = std::clamp(lt.tm_hour, 0, 23);
    if (lt.tm_yday != cachedDayOfYear_ || lt.tm_year != cachedYear_ || cachedTodayKey_.empty()) {
        cachedDayOfYear_ = lt.tm_yday;
        cachedYear_ = lt.tm_year;
        char buf[16];
        std::snprintf(buf, sizeof(buf), "%04d-%02d-%02d", lt.tm_year + 1900, lt.tm_mon + 1, lt.tm_mday);
        cachedTodayKey_ = buf;
    }
    ensureHourlyLocked(cachedTodayKey_);
    return cachedTodayKey_;
}

void DailyStats::load() {
    std::lock_guard<std::mutex> lock(mutex_);
    days_.clear();
    std::memset(hourlyWords_, 0, sizeof(hourlyWords_));
    std::memset(hourlyChars_, 0, sizeof(hourlyChars_));
    dirty_ = false;

    std::string todayKey = dateKeyForOffsetDays(0);
    hourlyDateKey_ = todayKey;

    std::ifstream in(statsFilePath());
    if (!in.is_open()) return;

    std::string raw;
    while (std::getline(in, raw)) {
        std::string line = trimStr(raw);
        if (line.empty() || line[0] == '#') continue;

        // Hourly breakdown line: H,YYYY-MM-DD,hour,words,chars
        if (line.size() > 2 && line[0] == 'H' && line[1] == ',') {
            std::vector<std::string> parts;
            std::stringstream ss(line);
            std::string tok;
            while (std::getline(ss, tok, ',')) parts.push_back(trimStr(tok));
            if (parts.size() >= 5 && parts[1] == todayKey) {
                try {
                    int hr = std::stoi(parts[2]);
                    int64_t hw = std::stoll(parts[3]);
                    int64_t hc = std::stoll(parts[4]);
                    if (hr >= 0 && hr < 24) {
                        hourlyWords_[hr] = std::max<int64_t>(0, hw);
                        hourlyChars_[hr] = std::max<int64_t>(0, hc);
                    }
                } catch (...) {}
            }
            continue;
        }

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
        } catch (...) {}
    }
    pruneOldLocked();
}

void DailyStats::recordChar(int64_t count) {
    if (count <= 0) return;
    std::lock_guard<std::mutex> lock(mutex_);
    int hr = 0;
    std::string key = todayKeyLocked(hr);
    auto& entry = days_[key];
    if (entry.dateKey.empty()) entry.dateKey = key;
    entry.chars += count;
    hourlyChars_[hr] += count;
    dirty_ = true;
}

void DailyStats::recordWord(int64_t count) {
    if (count <= 0) return;
    std::lock_guard<std::mutex> lock(mutex_);
    int hr = 0;
    std::string key = todayKeyLocked(hr);
    auto& entry = days_[key];
    if (entry.dateKey.empty()) entry.dateKey = key;
    entry.words += count;
    hourlyWords_[hr] += count;
    dirty_ = true;
}

DailyStatEntry DailyStats::today() const {
    std::lock_guard<std::mutex> lock(mutex_);
    int hr = 0;
    std::string key = todayKeyLocked(hr);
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

std::vector<DailyStatEntry> DailyStats::recordsForRange(StatsRange range) const {
    return recentDays(range == StatsRange::Weekly ? 7 : 30);
}

void DailyStats::rangeTotals(StatsRange range, int64_t& totalWords, int64_t& totalChars, int& activeDays) const {
    totalWords = 0;
    totalChars = 0;
    activeDays = 0;
    const int span = (range == StatsRange::Daily) ? 1 : ((range == StatsRange::Weekly) ? 7 : 30);
    std::lock_guard<std::mutex> lock(mutex_);
    for (int i = 0; i < span; ++i) {
        std::string key = dateKeyForOffsetDays(-i);
        auto it = days_.find(key);
        if (it != days_.end()) {
            totalWords += it->second.words;
            totalChars += it->second.chars;
            if (it->second.words > 0 || it->second.chars > 0) activeDays++;
        }
    }
}

std::vector<StatsBarPoint> DailyStats::series(StatsRange range) const {
    static const char* kMonths[12] = {
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    };
    static const char* kDays[7] = {
        "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"
    };

    std::vector<StatsBarPoint> pts;
    std::lock_guard<std::mutex> lock(mutex_);
    int hrNow = 0;
    std::string todayKey = todayKeyLocked(hrNow);

    if (range == StatsRange::Daily) {
        int64_t sumH = 0;
        for (int h = 0; h < 24; ++h) sumH += hourlyChars_[h];
        auto todayIt = days_.find(todayKey);
        const bool hasLegacy = (sumH == 0) && (todayIt != days_.end()) && (todayIt->second.chars > 0 || todayIt->second.words > 0);

        pts.reserve(24);
        for (int h = 0; h < 24; ++h) {
            int64_t w = hourlyWords_[h];
            int64_t c = hourlyChars_[h];
            if (hasLegacy && h == hrNow) {
                w = todayIt->second.words;
                c = todayIt->second.chars;
            }
            pts.push_back(StatsBarPoint{
                formatHourShort(h),
                "Today · " + formatHourDetail(h),
                w,
                c,
                h == hrNow
            });
        }
        return pts;
    }

    const int count = (range == StatsRange::Weekly) ? 7 : 30;
    pts.reserve(static_cast<size_t>(count));
    for (int i = count - 1; i >= 0; --i) {
        struct tm lt = localTimeForOffsetDays(-i);
        char keyBuf[16];
        std::snprintf(keyBuf, sizeof(keyBuf), "%04d-%02d-%02d", lt.tm_year + 1900, lt.tm_mon + 1, lt.tm_mday);
        std::string key(keyBuf);

        int64_t w = 0, c = 0;
        auto it = days_.find(key);
        if (it != days_.end()) {
            w = it->second.words;
            c = it->second.chars;
        }

        std::string shortLbl;
        if (i == 0) {
            shortLbl = "Today";
        } else if (range == StatsRange::Weekly) {
            shortLbl = (lt.tm_wday >= 0 && lt.tm_wday < 7) ? kDays[lt.tm_wday] : "";
        } else {
            char md[24];
            std::snprintf(md, sizeof(md), "%s %d", kMonths[std::clamp(lt.tm_mon, 0, 11)], lt.tm_mday);
            shortLbl = md;
        }

        pts.push_back(StatsBarPoint{
            shortLbl,
            formatFriendlyDate(key),
            w,
            c,
            i == 0
        });
    }
    return pts;
}

void DailyStats::resetToday() {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        int hr = 0;
        std::string key = todayKeyLocked(hr);
        days_[key] = DailyStatEntry{key, 0, 0};
        std::memset(hourlyWords_, 0, sizeof(hourlyWords_));
        std::memset(hourlyChars_, 0, sizeof(hourlyChars_));
        dirty_ = true;
    }
    saveIfDirty();
}

void DailyStats::saveIfDirty() {
    std::vector<DailyStatEntry> snapshot;
    std::string hKey;
    int64_t hWords[24]{};
    int64_t hChars[24]{};
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (!dirty_) return;
        pruneOldLocked();
        snapshot.reserve(days_.size());
        for (const auto& kv : days_) {
            snapshot.push_back(kv.second);
        }
        hKey = hourlyDateKey_;
        std::memcpy(hWords, hourlyWords_, sizeof(hWords));
        std::memcpy(hChars, hourlyChars_, sizeof(hChars));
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
        out << "# WPMPill daily anonymous counts: YYYY-MM-DD,words,chars (+ H,YYYY-MM-DD,hour,words,chars)\n";
        for (const auto& e : snapshot) {
            out << e.dateKey << ',' << e.words << ',' << e.chars << '\n';
        }
        if (!hKey.empty()) {
            for (int h = 0; h < 24; ++h) {
                if (hWords[h] > 0 || hChars[h] > 0) {
                    out << "H," << hKey << ',' << h << ',' << hWords[h] << ',' << hChars[h] << '\n';
                }
            }
        }
    } catch (...) {}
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

std::string DailyStats::formatCompact(int64_t value) {
    char buf[32];
    if (value >= 1000000) {
        std::snprintf(buf, sizeof(buf), "%.1fM", value / 1000000.0);
        return buf;
    }
    if (value >= 10000) {
        std::snprintf(buf, sizeof(buf), "%.0fk", value / 1000.0);
        return buf;
    }
    if (value >= 1000) {
        std::snprintf(buf, sizeof(buf), "%.1fk", value / 1000.0);
        return buf;
    }
    return std::to_string(std::max<int64_t>(0, value));
}

std::string DailyStats::formatHourShort(int h) {
    if (h == 0) return "12a";
    if (h < 12) return std::to_string(h) + "a";
    if (h == 12) return "12p";
    return std::to_string(h - 12) + "p";
}

std::string DailyStats::formatHourDetail(int h) {
    if (h == 0) return "12:00 AM";
    if (h < 12) return std::to_string(h) + ":00 AM";
    if (h == 12) return "12:00 PM";
    return std::to_string(h - 12) + ":00 PM";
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
