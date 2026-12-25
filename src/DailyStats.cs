using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace LiveWPM
{
    internal struct DailyStatEntry
    {
        public string DateKey;   // yyyy-MM-dd
        public long Words;
        public long Chars;
    }

    /// <summary>
    /// Privacy-first daily typing counter (words & characters per calendar day, last 7 days).
    /// - Zero keylogging: stores ONLY anonymous integer totals per date (never any typed text).
    /// - O(1) in-memory increments with zero disk I/O during active typing (flushed on idle/exit).
    /// </summary>
    internal sealed class DailyStats
    {
        private const int MaxStoredDays = 14;
        private readonly object _sync = new object();
        private readonly Dictionary<string, DailyStatEntry> _days = new Dictionary<string, DailyStatEntry>(StringComparer.Ordinal);
        private string _cachedTodayKey;
        private int _cachedDayOfYear = -1;
        private int _cachedYear = -1;
        private bool _dirty = false;

        private static string StatsPath
        {
            get
            {
                string dir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                    "WPMPill");
                return Path.Combine(dir, "daily-stats.ini");
            }
        }

        public static DailyStats Load()
        {
            var stats = new DailyStats();
            try
            {
                string path = StatsPath;
                if (!File.Exists(path)) return stats;
                foreach (string raw in File.ReadAllLines(path))
                {
                    string line = raw.Trim();
                    if (line.Length == 0 || line.StartsWith("#")) continue;
                    string[] parts = line.Split(',');
                    if (parts.Length < 3) continue;
                    string key = parts[0].Trim();
                    long w, c;
                    if (key.Length == 10 &&
                        long.TryParse(parts[1].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out w) &&
                        long.TryParse(parts[2].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out c))
                    {
                        stats._days[key] = new DailyStatEntry { DateKey = key, Words = Math.Max(0, w), Chars = Math.Max(0, c) };
                    }
                }
                stats.PruneOldLocked();
            }
            catch { }
            return stats;
        }

        private string GetTodayKeyLocked()
        {
            DateTime now = DateTime.Now;
            if (now.DayOfYear != _cachedDayOfYear || now.Year != _cachedYear || _cachedTodayKey == null)
            {
                _cachedDayOfYear = now.DayOfYear;
                _cachedYear = now.Year;
                _cachedTodayKey = now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            }
            return _cachedTodayKey;
        }

        public void RecordChar(int count = 1)
        {
            if (count <= 0) return;
            lock (_sync)
            {
                string key = GetTodayKeyLocked();
                DailyStatEntry e;
                if (!_days.TryGetValue(key, out e)) e = new DailyStatEntry { DateKey = key };
                e.Chars += count;
                _days[key] = e;
                _dirty = true;
            }
        }

        public void RecordWord(int count = 1)
        {
            if (count <= 0) return;
            lock (_sync)
            {
                string key = GetTodayKeyLocked();
                DailyStatEntry e;
                if (!_days.TryGetValue(key, out e)) e = new DailyStatEntry { DateKey = key };
                e.Words += count;
                _days[key] = e;
                _dirty = true;
            }
        }

        public DailyStatEntry GetToday()
        {
            lock (_sync)
            {
                string key = GetTodayKeyLocked();
                DailyStatEntry e;
                return _days.TryGetValue(key, out e) ? e : new DailyStatEntry { DateKey = key };
            }
        }

        public DailyStatEntry GetYesterday()
        {
            string key = DateTime.Now.AddDays(-1).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            lock (_sync)
            {
                DailyStatEntry e;
                return _days.TryGetValue(key, out e) ? e : new DailyStatEntry { DateKey = key };
            }
        }

        public List<DailyStatEntry> GetRecentDays(int maxDays)
        {
            var list = new List<DailyStatEntry>();
            DateTime today = DateTime.Now.Date;
            lock (_sync)
            {
                for (int i = 0; i < maxDays; i++)
                {
                    string key = today.AddDays(-i).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                    DailyStatEntry e;
                    if (_days.TryGetValue(key, out e))
                        list.Add(e);
                    else if (i == 0)
                        list.Add(new DailyStatEntry { DateKey = key, Words = 0, Chars = 0 });
                }
            }
            return list;
        }

        public void ResetToday()
        {
            lock (_sync)
            {
                string key = GetTodayKeyLocked();
                _days[key] = new DailyStatEntry { DateKey = key, Words = 0, Chars = 0 };
                _dirty = true;
            }
            SaveIfDirty();
        }

        public void SaveIfDirty()
        {
            List<DailyStatEntry> snapshot;
            lock (_sync)
            {
                if (!_dirty) return;
                PruneOldLocked();
                snapshot = new List<DailyStatEntry>(_days.Values);
                _dirty = false;
            }

            try
            {
                snapshot.Sort((a, b) => string.CompareOrdinal(b.DateKey, a.DateKey));
                string path = StatsPath;
                string dir = Path.GetDirectoryName(path);
                if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                    Directory.CreateDirectory(dir);

                var sb = new StringBuilder();
                sb.AppendLine("# WPMPill daily anonymous counts: YYYY-MM-DD,words,chars");
                foreach (var e in snapshot)
                {
                    sb.Append(e.DateKey).Append(',').Append(e.Words).Append(',').Append(e.Chars).AppendLine();
                }
                File.WriteAllText(path, sb.ToString(), Encoding.UTF8);
            }
            catch { }
        }

        private void PruneOldLocked()
        {
            if (_days.Count <= MaxStoredDays) return;
            var keys = new List<string>(_days.Keys);
            keys.Sort(StringComparer.Ordinal);
            int removeCount = keys.Count - MaxStoredDays;
            for (int i = 0; i < removeCount; i++)
                _days.Remove(keys[i]);
        }

        public static string FormatFriendlyDate(string dateKey)
        {
            DateTime today = DateTime.Now.Date;
            if (dateKey == today.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture))
                return "Today · " + today.ToString("MMM d", CultureInfo.InvariantCulture);
            DateTime yest = today.AddDays(-1);
            if (dateKey == yest.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture))
                return "Yesterday · " + yest.ToString("MMM d", CultureInfo.InvariantCulture);
            DateTime parsed;
            if (DateTime.TryParseExact(dateKey, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out parsed))
                return parsed.ToString("ddd · MMM d", CultureInfo.InvariantCulture);
            return dateKey;
        }
    }
}
