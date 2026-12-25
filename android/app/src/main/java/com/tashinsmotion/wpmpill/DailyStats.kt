package com.tashinsmotion.wpmpill

import android.content.Context
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.max

data class DailyStatEntry(
    val dateKey: String, // yyyy-MM-dd
    val words: Long,
    val chars: Long
)

/**
 * Privacy-first daily typing counter (words & characters per calendar day, last 7 days).
 * - Zero keylogging: stores ONLY anonymous integer totals per date (never any typed text).
 * - O(1) in-memory increments with zero disk I/O during active typing (flushed on idle/exit).
 */
object DailyStatsStore {
    private const val PREFS_NAME = "wpmpill_daily_stats"
    private const val KEY_DAYS_CSV = "days_csv"
    private const val MAX_STORED_DAYS = 14

    private val lock = Any()
    private val fmtLock = Any()
    private var loaded = false
    private val days = LinkedHashMap<String, DailyStatEntry>()
    private var cachedTodayKey: String? = null
    private var cachedDayOfYear = -1
    private var cachedYear = -1
    private var dirty = false

    private val keyFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
    private val monthDayFmt = SimpleDateFormat("MMM d", Locale.US)
    private val weekdayMonthDayFmt = SimpleDateFormat("EEE · MMM d", Locale.US)

    private fun ensureLoadedLocked(context: Context) {
        if (loaded) return
        loaded = true
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_DAYS_CSV, "") ?: ""
        if (raw.isEmpty()) return
        for (line in raw.lineSequence()) {
            val trimmed = line.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("#")) continue
            val parts = trimmed.split(',')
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

    private fun todayKeyLocked(): String {
        val cal = Calendar.getInstance()
        val doy = cal.get(Calendar.DAY_OF_YEAR)
        val yr = cal.get(Calendar.YEAR)
        if (doy != cachedDayOfYear || yr != cachedYear || cachedTodayKey == null) {
            cachedDayOfYear = doy
            cachedYear = yr
            cachedTodayKey = synchronized(fmtLock) { keyFmt.format(cal.time) }
        }
        return cachedTodayKey!!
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
            val key = todayKeyLocked()
            val cur = days[key] ?: DailyStatEntry(key, 0L, 0L)
            days[key] = cur.copy(chars = cur.chars + count)
            dirty = true
        }
    }

    fun recordWord(context: Context, count: Int = 1) {
        if (count <= 0) return
        synchronized(lock) {
            ensureLoadedLocked(context)
            val key = todayKeyLocked()
            val cur = days[key] ?: DailyStatEntry(key, 0L, 0L)
            days[key] = cur.copy(words = cur.words + count)
            dirty = true
        }
    }

    fun today(context: Context): DailyStatEntry {
        synchronized(lock) {
            ensureLoadedLocked(context)
            val key = todayKeyLocked()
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

    fun resetToday(context: Context) {
        synchronized(lock) {
            ensureLoadedLocked(context)
            val key = todayKeyLocked()
            days[key] = DailyStatEntry(key, 0L, 0L)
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
            buildString {
                for (e in sorted) {
                    append(e.dateKey).append(',').append(e.words).append(',').append(e.chars).append('\n')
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
