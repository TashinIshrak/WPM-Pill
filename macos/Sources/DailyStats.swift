import Foundation

enum StatsRange: Int {
    case daily = 0
    case weekly = 1
    case monthly = 2
}

struct DailyStatEntry: Codable {
    var dateKey: String   // yyyy-MM-dd
    var words: Int64
    var chars: Int64
}

struct StatsBarPoint {
    let label: String
    let detailLabel: String
    let words: Int64
    let chars: Int64
    let isCurrent: Bool
}

/// Privacy-first daily typing counter (words & characters per calendar day up to 365 days,
/// plus today's 24-hour breakdown for the Daily graph).
/// - Zero keylogging: stores ONLY anonymous integer totals per date/hour (never any typed text).
/// - O(1) in-memory increments with zero disk I/O during active typing (flushed on idle/exit).
final class DailyStats {
    private struct PersistedStats: Codable {
        var days: [DailyStatEntry]
        var hourlyDate: String?
        var hourlyWords: [Int64]?
        var hourlyChars: [Int64]?
    }

    private static let maxStoredDays = 365
    private let lock = NSLock()
    private var days: [String: DailyStatEntry] = [:]
    private var hourlyWords = [Int64](repeating: 0, count: 24)
    private var hourlyChars = [Int64](repeating: 0, count: 24)
    private var hourlyDateKey: String?
    private var cachedTodayKey: String?
    private var cachedDayOfYear: Int = -1
    private var cachedYear: Int = -1
    private var dirty: Bool = false

    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d"
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE"
        return f
    }()

    private static let weekdayMonthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE · MMM d"
        return f
    }()

    static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        return f
    }()

    private static var statsURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("WPMPill", isDirectory: true)
            .appendingPathComponent("daily-stats.json")
    }

    static func load() -> DailyStats {
        let stats = DailyStats()
        let url = statsURL
        guard let data = try? Data(contentsOf: url) else { return stats }
        let todayKey = keyFormatter.string(from: Date())
        stats.hourlyDateKey = todayKey

        if let persisted = try? JSONDecoder().decode(PersistedStats.self, from: data) {
            for e in persisted.days where e.dateKey.count == 10 {
                stats.days[e.dateKey] = DailyStatEntry(
                    dateKey: e.dateKey,
                    words: max(0, e.words),
                    chars: max(0, e.chars)
                )
            }
            if persisted.hourlyDate == todayKey,
               let hw = persisted.hourlyWords, hw.count == 24,
               let hc = persisted.hourlyChars, hc.count == 24 {
                for h in 0..<24 {
                    stats.hourlyWords[h] = max(0, hw[h])
                    stats.hourlyChars[h] = max(0, hc[h])
                }
            }
            stats.pruneOldLocked()
        } else if let legacyList = try? JSONDecoder().decode([DailyStatEntry].self, from: data) {
            // Backwards-compatible migration from v1.8.0 array format
            for e in legacyList where e.dateKey.count == 10 {
                stats.days[e.dateKey] = DailyStatEntry(
                    dateKey: e.dateKey,
                    words: max(0, e.words),
                    chars: max(0, e.chars)
                )
            }
            stats.pruneOldLocked()
        }
        return stats
    }

    private func todayKeyLocked() -> (key: String, hour: Int) {
        let now = Date()
        let cal = Calendar.current
        let doy = cal.ordinality(of: .day, in: .year, for: now) ?? -1
        let yr = cal.component(.year, from: now)
        let hr = max(0, min(23, cal.component(.hour, from: now)))
        if doy != cachedDayOfYear || yr != cachedYear || cachedTodayKey == nil {
            cachedDayOfYear = doy
            cachedYear = yr
            cachedTodayKey = Self.keyFormatter.string(from: now)
        }
        let key = cachedTodayKey!
        if hourlyDateKey != key {
            for i in 0..<24 {
                hourlyWords[i] = 0
                hourlyChars[i] = 0
            }
            hourlyDateKey = key
        }
        return (key, hr)
    }

    func recordChar(_ count: Int64 = 1) {
        guard count > 0 else { return }
        lock.lock()
        let (key, hr) = todayKeyLocked()
        var entry = days[key] ?? DailyStatEntry(dateKey: key, words: 0, chars: 0)
        entry.chars += count
        days[key] = entry
        hourlyChars[hr] += count
        dirty = true
        lock.unlock()
    }

    func recordWord(_ count: Int64 = 1) {
        guard count > 0 else { return }
        lock.lock()
        let (key, hr) = todayKeyLocked()
        var entry = days[key] ?? DailyStatEntry(dateKey: key, words: 0, chars: 0)
        entry.words += count
        days[key] = entry
        hourlyWords[hr] += count
        dirty = true
        lock.unlock()
    }

    func today() -> DailyStatEntry {
        lock.lock()
        defer { lock.unlock() }
        let (key, _) = todayKeyLocked()
        return days[key] ?? DailyStatEntry(dateKey: key, words: 0, chars: 0)
    }

    func yesterday() -> DailyStatEntry {
        let cal = Calendar.current
        let yestDate = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        let key = Self.keyFormatter.string(from: yestDate)
        lock.lock()
        defer { lock.unlock() }
        return days[key] ?? DailyStatEntry(dateKey: key, words: 0, chars: 0)
    }

    func recentDays(_ maxDays: Int) -> [DailyStatEntry] {
        var result: [DailyStatEntry] = []
        let cal = Calendar.current
        let now = Date()
        lock.lock()
        for i in 0..<maxDays {
            guard let d = cal.date(byAdding: .day, value: -i, to: now) else { continue }
            let key = Self.keyFormatter.string(from: d)
            if let existing = days[key] {
                result.append(existing)
            } else if i == 0 {
                result.append(DailyStatEntry(dateKey: key, words: 0, chars: 0))
            }
        }
        lock.unlock()
        return result
    }

    func recordsForRange(_ range: StatsRange) -> [DailyStatEntry] {
        return recentDays(range == .weekly ? 7 : 30)
    }

    func rangeTotals(_ range: StatsRange) -> (words: Int64, chars: Int64, activeDays: Int) {
        let cal = Calendar.current
        let now = Date()
        let span = range == .daily ? 1 : (range == .weekly ? 7 : 30)
        var totW: Int64 = 0
        var totC: Int64 = 0
        var active = 0
        lock.lock()
        for i in 0..<span {
            guard let d = cal.date(byAdding: .day, value: -i, to: now) else { continue }
            let key = Self.keyFormatter.string(from: d)
            if let e = days[key] {
                totW += e.words
                totC += e.chars
                if e.words > 0 || e.chars > 0 { active += 1 }
            }
        }
        lock.unlock()
        return (totW, totC, active)
    }

    func series(for range: StatsRange) -> [StatsBarPoint] {
        var pts: [StatsBarPoint] = []
        let cal = Calendar.current
        let now = Date()

        lock.lock()
        let (todayKey, hrNow) = todayKeyLocked()

        if range == .daily {
            let sumH = hourlyChars.reduce(0, +)
            let todayEntry = days[todayKey]
            let hasLegacy = (sumH == 0) && ((todayEntry?.chars ?? 0) > 0 || (todayEntry?.words ?? 0) > 0)

            for h in 0..<24 {
                var w = hourlyWords[h]
                var c = hourlyChars[h]
                if hasLegacy && h == hrNow, let te = todayEntry {
                    w = te.words
                    c = te.chars
                }
                pts.append(StatsBarPoint(
                    label: Self.formatHourShort(h),
                    detailLabel: "Today · \(Self.formatHourDetail(h))",
                    words: w,
                    chars: c,
                    isCurrent: h == hrNow
                ))
            }
            lock.unlock()
            return pts
        }

        let count = (range == .weekly) ? 7 : 30
        for i in stride(from: count - 1, through: 0, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -i, to: now) else { continue }
            let key = Self.keyFormatter.string(from: d)
            let e = days[key] ?? DailyStatEntry(dateKey: key, words: 0, chars: 0)
            let lbl: String
            if i == 0 {
                lbl = "Today"
            } else if range == .weekly {
                lbl = Self.weekdayFormatter.string(from: d)
            } else {
                lbl = Self.monthDayFormatter.string(from: d)
            }
            pts.append(StatsBarPoint(
                label: lbl,
                detailLabel: Self.formatFriendlyDate(key),
                words: e.words,
                chars: e.chars,
                isCurrent: i == 0
            ))
        }
        lock.unlock()
        return pts
    }

    func resetToday() {
        lock.lock()
        let (key, _) = todayKeyLocked()
        days[key] = DailyStatEntry(dateKey: key, words: 0, chars: 0)
        for i in 0..<24 {
            hourlyWords[i] = 0
            hourlyChars[i] = 0
        }
        dirty = true
        lock.unlock()
        saveIfDirty()
    }

    func saveIfDirty() {
        lock.lock()
        guard dirty else {
            lock.unlock()
            return
        }
        pruneOldLocked()
        let payload = PersistedStats(
            days: days.values.sorted { $0.dateKey > $1.dateKey },
            hourlyDate: hourlyDateKey,
            hourlyWords: hourlyWords,
            hourlyChars: hourlyChars
        )
        dirty = false
        lock.unlock()

        do {
            let url = Self.statsURL
            let dir = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(payload)
            try data.write(to: url, options: .atomic)
        } catch {
            // Non-fatal persistence failure
        }
    }

    private func pruneOldLocked() {
        guard days.count > Self.maxStoredDays else { return }
        let sortedKeys = days.keys.sorted()
        let removeCount = sortedKeys.count - Self.maxStoredDays
        for i in 0..<removeCount {
            days.removeValue(forKey: sortedKeys[i])
        }
    }

    static func formatCount(_ value: Int64) -> String {
        numberFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func formatCompact(_ value: Int64) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000.0) }
        if value >= 10_000 { return String(format: "%.0fk", Double(value) / 1_000.0) }
        if value >= 1_000 { return String(format: "%.1fk", Double(value) / 1_000.0) }
        return "\(value)"
    }

    static func formatHourShort(_ h: Int) -> String {
        if h == 0 { return "12a" }
        if h < 12 { return "\(h)a" }
        if h == 12 { return "12p" }
        return "\(h - 12)p"
    }

    static func formatHourDetail(_ h: Int) -> String {
        if h == 0 { return "12:00 AM" }
        if h < 12 { return "\(h):00 AM" }
        if h == 12 { return "12:00 PM" }
        return "\(h - 12):00 PM"
    }

    static func formatFriendlyDate(_ dateKey: String) -> String {
        let cal = Calendar.current
        let now = Date()
        if dateKey == keyFormatter.string(from: now) {
            return "Today · \(monthDayFormatter.string(from: now))"
        }
        if let yest = cal.date(byAdding: .day, value: -1, to: now),
           dateKey == keyFormatter.string(from: yest) {
            return "Yesterday · \(monthDayFormatter.string(from: yest))"
        }
        if let parsed = keyFormatter.date(from: dateKey) {
            return weekdayMonthDayFormatter.string(from: parsed)
        }
        return dateKey
    }
}
