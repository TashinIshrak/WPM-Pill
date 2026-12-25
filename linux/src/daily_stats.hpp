#pragma once

#include <cstdint>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace wpmpill {

struct DailyStatEntry {
    std::string dateKey;  // YYYY-MM-DD
    int64_t words = 0;
    int64_t chars = 0;
};

/**
 * Privacy-first daily typing counter (words & characters per calendar day, last 7 days).
 * - Zero keylogging: stores ONLY anonymous integer totals per date (never any typed text).
 * - O(1) in-memory increments with zero disk I/O during active typing (flushed on idle/exit).
 */
class DailyStats {
public:
    DailyStats() = default;

    void load();
    void recordChar(int64_t count = 1);
    void recordWord(int64_t count = 1);
    DailyStatEntry today() const;
    DailyStatEntry yesterday() const;
    std::vector<DailyStatEntry> recentDays(int maxDays) const;
    void resetToday();
    void saveIfDirty();

    static std::string formatCount(int64_t value);
    static std::string formatFriendlyDate(const std::string& dateKey);

private:
    static constexpr size_t kMaxStoredDays = 14;

    static std::string statsFilePath();
    std::string todayKeyLocked() const;
    void pruneOldLocked();

    mutable std::mutex mutex_;
    std::map<std::string, DailyStatEntry> days_;
    mutable std::string cachedTodayKey_;
    mutable int cachedDayOfYear_ = -1;
    mutable int cachedYear_ = -1;
    bool dirty_ = false;
};

}  // namespace wpmpill
