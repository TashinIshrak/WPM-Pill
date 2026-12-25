#pragma once

#include <cstdint>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace wpmpill {

enum class StatsRange : int {
    Daily = 0,
    Weekly = 1,
    Monthly = 2
};

struct DailyStatEntry {
    std::string dateKey;  // YYYY-MM-DD
    int64_t words = 0;
    int64_t chars = 0;
};

struct StatsBarPoint {
    std::string label;
    std::string detailLabel;
    int64_t words = 0;
    int64_t chars = 0;
    bool isCurrent = false;
};

/**
 * Privacy-first daily typing counter (words & characters per calendar day up to 365 days,
 * plus today's 24-hour breakdown for the Daily graph).
 * - Zero keylogging: stores ONLY anonymous integer totals per date/hour (never any typed text).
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
    std::vector<DailyStatEntry> recordsForRange(StatsRange range) const;
    void rangeTotals(StatsRange range, int64_t& totalWords, int64_t& totalChars, int& activeDays) const;
    std::vector<StatsBarPoint> series(StatsRange range) const;
    void resetToday();
    void saveIfDirty();

    static std::string formatCount(int64_t value);
    static std::string formatCompact(int64_t value);
    static std::string formatHourShort(int hour);
    static std::string formatHourDetail(int hour);
    static std::string formatFriendlyDate(const std::string& dateKey);

private:
    static constexpr size_t kMaxStoredDays = 365;

    static std::string statsFilePath();
    std::string todayKeyLocked(int& outHour) const;
    void ensureHourlyLocked(const std::string& todayKey) const;
    void pruneOldLocked();

    mutable std::mutex mutex_;
    std::map<std::string, DailyStatEntry> days_;
    mutable int64_t hourlyWords_[24]{};
    mutable int64_t hourlyChars_[24]{};
    mutable std::string hourlyDateKey_;
    mutable std::string cachedTodayKey_;
    mutable int cachedDayOfYear_ = -1;
    mutable int cachedYear_ = -1;
    bool dirty_ = false;
};

}  // namespace wpmpill
