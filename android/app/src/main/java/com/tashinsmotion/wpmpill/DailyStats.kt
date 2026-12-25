package com.tashinsmotion.wpmpill

import android.content.Context
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.max

enum class StatsRange(val id: Int) {
    DAILY(0),
    WEEKLY(1),
    MONTHLY(2);

    companion object {
        fun fromId(id: Int): StatsRange = values().firstOrNull { it.id == id } ?: MONTHLY
    }
}

data class DailyStatEntry(
    val dateKey: String, // yyyy-MM-dd
    val words: Long,
    val chars: Long
)

data class StatsBarPoint(
    val label: String,
    val detailLabel: String,
    val words: Long,
    val chars: Long,
    val isCurrent: Boolean
)

/**
 * Privacy-first daily typing counter (words & characters per calendar day up to 365 days,
 * plus today's 24-hour breakdown for the Daily graph).
 * - Zero keylogging: stores ONLY anonymous integer totals per date/hour (never any typed text).
 * - O(1) in-memory increments with zero disk I/O during active typing (flushed on idle/exit).
 */
object DailyStatsStore {
    private const val PREFS_NAME = "wpmpill_daily_stats"
    private const val KEY_DAYS_CSV = "days_csv"
    private const val MAX_STORED_DAYS = 365

    private val lock = Any()
    private val fmtLock = Any()
    private var loaded = false
    private val days = LinkedHashMap<String, DailyStatEntry>()
    private val hourlyWords = LongArray(24)
    private val hourlyChars = LongArray(24)
    private var hourlyDateKey: String? = null
    private var cachedTodayKey: String? = null
    private var cachedDayOfYear = -1
    private var cachedYear = -1
    private var dirty = false

    private val keyFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
    private val monthDayFmt = SimpleDateFormat("MMM d", Locale.US)
    private val weekdayFmt = SimpleDateFormat("EEE", Locale.US)
    private val weekdayMonthDayFmt = SimpleDateFormat("EEE · MMM d", Locale.US)

    private fun ensureLoadedLocked(context: Context) {
        if (loaded) return
        loaded = true
        val todayKey = dateKeyOffset(0)
        hourlyDateKey = todayKey
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_DAYS_CSV, "") ?: ""
        if (raw.isEmpty()) return
        for (line in raw.lineSequence()) {
            val trimmed = line.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("#")) continue
            val parts = trimmed.split(',')
            if (parts.size >= 5 && parts[0].trim() == "H") {
                val hDate = parts[1].trim()
                val hr = parts[2].trim().toIntOrNull()
                val hw = parts[3].trim().toLongOrNull()
                val hc = parts[4].trim().toLongOrNull()
                if (hDate == todayKey && hr != null && hr in 0..23 && hw != null && hc != null) {
                    hourlyWords[hr] = max(0L, hw)
                    hourlyChars[hr] = max(0L, hc)
                }
                continue
            }
            if (parts.size < 3) continue
            val key = parts[0].trim()
            val w = parts[1].trim().toLongOrNull()
            val c = parts[2].trim().toLongOrNull()
            if (key.length == 10 && w != null && c != null) {
                days[key] = DailyStatEntry(key, max(0L, w), max(0L, c))
            }
        }
        pruneOldLocked()
    }

    private fun todayKeyAndHourLocked(): Pair<String, Int> {
        val cal = Calendar.getInstance()
        val doy = cal.get(Calendar.DAY_OF_YEAR)
        val yr = cal.get(Calendar.YEAR)
        val hr = cal.get(Calendar.HOUR_OF_DAY).coerceIn(0, 23)
        if (doy != cachedDayOfYear || yr != cachedYear || cachedTodayKey == null) {
            cachedDayOfYear = doy
            cachedYear = yr
            cachedTodayKey = synchronized(fmtLock) { keyFmt.format(cal.time) }
        }
        val key = cachedTodayKey!!
        if (hourlyDateKey != key) {
            hourlyWords.fill(0L)
            hourlyChars.fill(0L)
            hourlyDateKey = key
        }
        return key to hr
    }

    private fun dateKeyOffset(dayOffset: Int): String {
        val cal = Calendar.getInstance()
        cal.add(Calendar.DAY_OF_YEAR, dayOffset)
        return synchronized(fmtLock) { keyFmt.format(cal.time) }
    }

    fun recordChar(context: Context, count: Int = 1) {
        if (count <= 0) return
        synchronized(lock) {
            ensureLoadedLocked(context)
            val (key, hr) = todayKeyAndHourLocked()
            val cur = days[key] ?: DailyStatEntry(key, 0L, 0L)
            days[key] = cur.copy(chars = cur.chars + count)
            hourlyChars[hr] += count
            dirty = true
        }
    }

    fun recordWord(context: Context, count: Int = 1) {
        if (count <= 0) return
        synchronized(lock) {
            ensureLoadedLocked(context)
            val (key, hr) = todayKeyAndHourLocked()
            val cur = days[key] ?: DailyStatEntry(key, 0L, 0L)
            days[key] = cur.copy(words = cur.words + count)
            hourlyWords[hr] += count
            dirty = true
        }
    }

    fun today(context: Context): DailyStatEntry {
        synchronized(lock) {
            ensureLoadedLocked(context)
            val (key, _) = todayKeyAndHourLocked()
            return days[key] ?: DailyStatEntry(key, 0L, 0L)
        }
    }

    fun yesterday(context: Context): DailyStatEntry {
        val key = dateKeyOffset(-1)
        synchronized(lock) {
            ensureLoadedLocked(context)
            return days[key] ?: DailyStatEntry(key, 0L, 0L)
        }
    }

    fun recentDays(context: Context, maxDays: Int = 7): List<DailyStatEntry> {
        val out = ArrayList<DailyStatEntry>(maxDays)
        synchronized(lock) {
            ensureLoadedLocked(context)
            for (i in 0 until maxDays) {
                val key = dateKeyOffset(-i)
                val existing = days[key]
                if (existing != null) {
                    out.add(existing)
                } else if (i == 0) {
                    out.add(DailyStatEntry(key, 0L, 0L))
                }
            }
        }
        return out
    }

    fun recordsForRange(context: Context, range: StatsRange): List<DailyStatEntry> {
        return recentDays(context, if (range == StatsRange.WEEKLY) 7 else 30)
    }

    fun rangeTotals(context: Context, range: StatsRange): Triple<Long, Long, Int> {
        val span = when (range) {
            StatsRange.DAILY -> 1
            StatsRange.WEEKLY -> 7
            StatsRange.MONTHLY -> 30
        }
        var totW = 0L
        var totC = 0L
        var active = 0
        synchronized(lock) {
            ensureLoadedLocked(context)
            for (i in 0 until span) {
                val key = dateKeyOffset(-i)
                val e = days[key]
                if (e != null) {
                    totW += e.words
                    totC += e.chars
                    if (e.words > 0L || e.chars > 0L) active++
                }
            }
        }
        return Triple(totW, totC, active)
    }

    fun series(context: Context, range: StatsRange): List<StatsBarPoint> {
        val pts = ArrayList<StatsBarPoint>()
        synchronized(lock) {
            ensureLoadedLocked(context)
            val (todayKey, hrNow) = todayKeyAndHourLocked()

            if (range == StatsRange.DAILY) {
                var sumH = 0L
                for (h in 0 until 24) sumH += hourlyChars[h]
                val te = days[todayKey]
                val hasLegacy = sumH == 0L && te != null && (te.chars > 0L || te.words > 0L)

                for (h in 0 until 24) {
                    val w = if (hasLegacy && h == hrNow && te != null) te.words else hourlyWords[h]
                    val c = if (hasLegacy && h == hrNow && te != null) te.chars else hourlyChars[h]
                    pts.add(
                        StatsBarPoint(
                            label = formatHourShort(h),
                            detailLabel = "Today · ${formatHourDetail(h)}",
                            words = w,
                            chars = c,
                            isCurrent = h == hrNow
                        )
                    )
                }
                return pts
            }

            val count = if (range == StatsRange.WEEKLY) 7 else 30
            for (i in count - 1 downTo 0) {
                val cal = Calendar.getInstance()
                cal.add(Calendar.DAY_OF_YEAR, -i)
                val dTime = cal.time
                val key = synchronized(fmtLock) { keyFmt.format(dTime) }
                val e = days[key] ?: DailyStatEntry(key, 0L, 0L)
                val shortLbl = when {
                    i == 0 -> "Today"
                    range == StatsRange.WEEKLY -> synchronized(fmtLock) { weekdayFmt.format(dTime) }
                    else -> synchronized(fmtLock) { monthDayFmt.format(dTime) }
                }
                pts.add(
                    StatsBarPoint(
                        label = shortLbl,
                        detailLabel = formatFriendlyDate(key),
                        words = e.words,
                        chars = e.chars,
                        isCurrent = i == 0
                    )
                )
            }
        }
        return pts
    }

    fun resetToday(context: Context) {
        synchronized(lock) {
            ensureLoadedLocked(context)
            val (key, _) = todayKeyAndHourLocked()
            days[key] = DailyStatEntry(key, 0L, 0L)
            hourlyWords.fill(0L)
            hourlyChars.fill(0L)
            dirty = true
        }
        flush(context)
    }

    fun flush(context: Context) {
        val serialized: String = synchronized(lock) {
            if (!dirty) return
            pruneOldLocked()
            dirty = false
            val sorted = days.values.sortedByDescending { it.dateKey }
            val hKey = hourlyDateKey
            buildString {
                for (e in sorted) {
                    append(e.dateKey).append(',').append(e.words).append(',').append(e.chars).append('\n')
                }
                if (!hKey.isNullOrEmpty()) {
                    for (h in 0 until 24) {
                        if (hourlyWords[h] > 0L || hourlyChars[h] > 0L) {
                            append("H,").append(hKey).append(',').append(h)
                                .append(',').append(hourlyWords[h]).append(',').append(hourlyChars[h]).append('\n')
                        }
                    }
                }
            }
        }
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_DAYS_CSV, serialized).apply()
    }

    private fun pruneOldLocked() {
        if (days.size <= MAX_STORED_DAYS) return
        val sortedKeys = days.keys.sorted()
        val removeCount = sortedKeys.size - MAX_STORED_DAYS
        for (i in 0 until removeCount) {
            days.remove(sortedKeys[i])
        }
    }

    fun formatCount(value: Long): String {
        val safe = max(0L, value)
        return NumberFormat.getIntegerInstance(Locale.US).format(safe)
    }

    fun formatCompact(value: Long): String {
        val safe = max(0L, value)
        return when {
            safe >= 1_000_000L -> String.format(Locale.US, "%.1fM", safe / 1_000_000.0)
            safe >= 10_000L -> String.format(Locale.US, "%.0fk", safe / 1_000.0)
            safe >= 1_000L -> String.format(Locale.US, "%.1fk", safe / 1_000.0)
            else -> safe.toString()
        }
    }

    fun formatHourShort(h: Int): String = when {
        h == 0 -> "12a"
        h < 12 -> "${h}a"
        h == 12 -> "12p"
        else -> "${h - 12}p"
    }

    fun formatHourDetail(h: Int): String = when {
        h == 0 -> "12:00 AM"
        h < 12 -> "$h:00 AM"
        h == 12 -> "12:00 PM"
        else -> "${h - 12}:00 PM"
    }

    fun formatFriendlyDate(dateKey: String): String {
        val todayKey = dateKeyOffset(0)
        val yestKey = dateKeyOffset(-1)
        synchronized(fmtLock) {
            val parsed: Date? = try {
                keyFmt.parse(dateKey)
            } catch (_: Throwable) {
                null
            }
            if (parsed == null) return dateKey
            return when (dateKey) {
                todayKey -> "Today · ${monthDayFmt.format(parsed)}"
                yestKey -> "Yesterday · ${monthDayFmt.format(parsed)}"
                else -> weekdayMonthDayFmt.format(parsed)
            }
        }
    }
}
