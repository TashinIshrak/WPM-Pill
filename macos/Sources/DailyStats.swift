import Foundation

struct DailyStatEntry: Codable {
    var dateKey: String   // yyyy-MM-dd
    var words: Int64
    var chars: Int64
}

/// Privacy-first daily typing counter (words & characters per calendar day, last 7 days).
/// - Zero keylogging: stores ONLY anonymous integer totals per date (never any typed text).
/// - O(1) in-memory increments with zero disk I/O during active typing (flushed on idle/exit).
final class DailyStats {
    private static let maxStoredDays = 14
    private let lock = NSLock()
    private var days: [String: DailyStatEntry] = [:]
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
        if let list = try? JSONDecoder().decode([DailyStatEntry].self, from: data) {
            for e in list where e.dateKey.count == 10 {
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

    private func todayKeyLocked() -> String {
        let now = Date()
        let cal = Calendar.current
        let doy = cal.ordinality(of: .day, in: .year, for: now) ?? -1
        let yr = cal.component(.year, from: now)
        if doy != cachedDayOfYear || yr != cachedYear || cachedTodayKey == nil {
            cachedDayOfYear = doy
            cachedYear = yr
            cachedTodayKey = Self.keyFormatter.string(from: now)
        }
        return cachedTodayKey!
    }

    func recordChar(_ count: Int64 = 1) {
        guard count > 0 else { return }
        lock.lock()
        let key = todayKeyLocked()
        var entry = days[key] ?? DailyStatEntry(dateKey: key, words: 0, chars: 0)
        entry.chars += count
        days[key] = entry
        dirty = true
        lock.unlock()
    }

    func recordWord(_ count: Int64 = 1) {
        guard count > 0 else { return }
        lock.lock()
        let key = todayKeyLocked()
        var entry = days[key] ?? DailyStatEntry(dateKey: key, words: 0, chars: 0)
        entry.words += count
        days[key] = entry
        dirty = true
        lock.unlock()
    }

    func today() -> DailyStatEntry {
        lock.lock()
        defer { lock.unlock() }
        let key = todayKeyLocked()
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

    func resetToday() {
        lock.lock()
        let key = todayKeyLocked()
        days[key] = DailyStatEntry(dateKey: key, words: 0, chars: 0)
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
        let snapshot = days.values.sorted { $0.dateKey > $1.dateKey }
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
            let data = try encoder.encode(snapshot)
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
