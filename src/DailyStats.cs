using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace LiveWPM
{
    internal enum StatsRange
    {
        Daily = 0,
        Weekly = 1,
        Monthly = 2
    }

    internal struct DailyStatEntry
    {
        public string DateKey;   // yyyy-MM-dd
        public long Words;
        public long Chars;
    }

    internal struct StatsBarPoint
    {
        public string Label;
        public string DetailLabel;
        public long Words;
        public long Chars;
        public bool IsCurrent;
    }

    /// <summary>
    /// Privacy-first daily typing counter (words & characters per calendar day up to 365 days,
    /// plus today's 24-hour breakdown for the Daily graph).
    /// - Zero keylogging: stores ONLY anonymous integer totals per date/hour (never any typed text).
    /// - O(1) in-memory increments with zero disk I/O during active typing (flushed on idle/exit).
    /// </summary>
    internal sealed class DailyStats
    {
        private const int MaxStoredDays = 365;
        private readonly object _sync = new object();
        private readonly Dictionary<string, DailyStatEntry> _days = new Dictionary<string, DailyStatEntry>(StringComparer.Ordinal);
        private readonly long[] _hourlyWords = new long[24];
        private readonly long[] _hourlyChars = new long[24];
        private string _hourlyDateKey;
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
                string todayKey = DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                stats._hourlyDateKey = todayKey;

                foreach (string raw in File.ReadAllLines(path))
                {
                    string line = raw.Trim();
                    if (line.Length == 0 || line.StartsWith("#")) continue;
                    string[] parts = line.Split(',');

                    // Today's hourly breakdown: H,YYYY-MM-DD,hour,words,chars
                    if (parts.Length >= 5 && parts[0].Trim() == "H")
                    {
                        string hDate = parts[1].Trim();
                        int hr;
                        long hw, hc;
                        if (hDate == todayKey &&
                            int.TryParse(parts[2].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out hr) &&
                            hr >= 0 && hr < 24 &&
                            long.TryParse(parts[3].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out hw) &&
                            long.TryParse(parts[4].Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out hc))
                        {
                            stats._hourlyWords[hr] = Math.Max(0, hw);
                            stats._hourlyChars[hr] = Math.Max(0, hc);
                        }
                        continue;
                    }

                    // Daily totals: YYYY-MM-DD,words,chars (backwards-compatible with v1.8.0)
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

        private string GetTodayKeyLocked(out int hourNow)
        {
            DateTime now = DateTime.Now;
            hourNow = now.Hour;
            if (now.DayOfYear != _cachedDayOfYear || now.Year != _cachedYear || _cachedTodayKey == null)
            {
                _cachedDayOfYear = now.DayOfYear;
                _cachedYear = now.Year;
                _cachedTodayKey = now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            }
            if (_hourlyDateKey != _cachedTodayKey)
            {
                Array.Clear(_hourlyWords, 0, 24);
                Array.Clear(_hourlyChars, 0, 24);
                _hourlyDateKey = _cachedTodayKey;
            }
            return _cachedTodayKey;
        }

        public void RecordChar(int count = 1)
        {
            if (count <= 0) return;
            lock (_sync)
            {
                int hr;
                string key = GetTodayKeyLocked(out hr);
                DailyStatEntry e;
                if (!_days.TryGetValue(key, out e)) e = new DailyStatEntry { DateKey = key };
                e.Chars += count;
                _days[key] = e;
                _hourlyChars[hr] += count;
                _dirty = true;
            }
        }

        public void RecordWord(int count = 1)
        {
            if (count <= 0) return;
            lock (_sync)
            {
                int hr;
                string key = GetTodayKeyLocked(out hr);
                DailyStatEntry e;
                if (!_days.TryGetValue(key, out e)) e = new DailyStatEntry { DateKey = key };
                e.Words += count;
                _days[key] = e;
                _hourlyWords[hr] += count;
                _dirty = true;
            }
        }

        public DailyStatEntry GetToday()
        {
            lock (_sync)
            {
                int hr;
                string key = GetTodayKeyLocked(out hr);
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

        public List<DailyStatEntry> GetRecordsForRange(StatsRange range)
        {
            int windowDays = range == StatsRange.Weekly ? 7 : 30;
            return GetRecentDays(windowDays);
        }

        public void GetRangeTotals(StatsRange range, out long totalWords, out long totalChars, out int activeDays)
        {
            totalWords = 0;
            totalChars = 0;
            activeDays = 0;
            DateTime today = DateTime.Now.Date;
            int span = range == StatsRange.Daily ? 1 : (range == StatsRange.Weekly ? 7 : 30);

            lock (_sync)
            {
                for (int i = 0; i < span; i++)
                {
                    string key = today.AddDays(-i).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                    DailyStatEntry e;
                    if (_days.TryGetValue(key, out e))
                    {
                        totalWords += e.Words;
                        totalChars += e.Chars;
                        if (e.Words > 0 || e.Chars > 0) activeDays++;
                    }
                }
            }
        }

        public List<StatsBarPoint> GetSeries(StatsRange range)
        {
            var pts = new List<StatsBarPoint>();
            DateTime now = DateTime.Now;
            DateTime today = now.Date;

            lock (_sync)
            {
                int hrNow;
                string todayKey = GetTodayKeyLocked(out hrNow);

                if (range == StatsRange.Daily)
                {
                    // Check if legacy v1.8.0 counts exist for today with empty hourly buckets
                    long sumHChars = 0;
                    for (int h = 0; h < 24; h++) sumHChars += _hourlyChars[h];
                    DailyStatEntry todayEntry = new DailyStatEntry();
                    bool hasLegacyToday = (sumHChars == 0) && _days.TryGetValue(todayKey, out todayEntry) && (todayEntry.Chars > 0 || todayEntry.Words > 0);

                    for (int h = 0; h < 24; h++)
                    {
                        long w = _hourlyWords[h];
                        long c = _hourlyChars[h];
                        if (hasLegacyToday && h == hrNow)
                        {
                            w = todayEntry.Words;
                            c = todayEntry.Chars;
                        }
                        pts.Add(new StatsBarPoint
                        {
                            Label = FormatHourShort(h),
                            DetailLabel = "Today · " + FormatHourDetail(h),
                            Words = w,
                            Chars = c,
                            IsCurrent = (h == hrNow)
                        });
                    }
                    return pts;
                }

                int daysCount = (range == StatsRange.Weekly) ? 7 : 30;
                for (int i = daysCount - 1; i >= 0; i--)
                {
                    DateTime d = today.AddDays(-i);
                    string key = d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                    DailyStatEntry e;
                    if (!_days.TryGetValue(key, out e)) e = new DailyStatEntry { DateKey = key };

                    string shortLbl = (i == 0)
                        ? "Today"
                        : (range == StatsRange.Weekly
                            ? d.ToString("ddd", CultureInfo.InvariantCulture)
                            : d.ToString("MMM d", CultureInfo.InvariantCulture));

                    pts.Add(new StatsBarPoint
                    {
                        Label = shortLbl,
                        DetailLabel = FormatFriendlyDate(key),
                        Words = e.Words,
                        Chars = e.Chars,
                        IsCurrent = (i == 0)
                    });
                }
            }
            return pts;
        }

        public void ResetToday()
        {
            lock (_sync)
            {
                int hr;
                string key = GetTodayKeyLocked(out hr);
                _days[key] = new DailyStatEntry { DateKey = key, Words = 0, Chars = 0 };
                Array.Clear(_hourlyWords, 0, 24);
                Array.Clear(_hourlyChars, 0, 24);
                _dirty = true;
            }
            SaveIfDirty();
        }

        public void SaveIfDirty()
        {
            List<DailyStatEntry> snapshot;
            string hourlyKey;
            long[] hWords = new long[24];
            long[] hChars = new long[24];
            lock (_sync)
            {
                if (!_dirty) return;
                PruneOldLocked();
                snapshot = new List<DailyStatEntry>(_days.Values);
                hourlyKey = _hourlyDateKey;
                Array.Copy(_hourlyWords, hWords, 24);
                Array.Copy(_hourlyChars, hChars, 24);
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
                sb.AppendLine("# WPMPill daily anonymous counts: YYYY-MM-DD,words,chars (+ H,YYYY-MM-DD,hour,words,chars)");
                foreach (var e in snapshot)
                {
                    sb.Append(e.DateKey).Append(',').Append(e.Words).Append(',').Append(e.Chars).AppendLine();
                }
                if (!string.IsNullOrEmpty(hourlyKey))
                {
                    for (int h = 0; h < 24; h++)
                    {
                        if (hWords[h] > 0 || hChars[h] > 0)
                        {
                            sb.Append("H,").Append(hourlyKey).Append(',').Append(h)
                              .Append(',').Append(hWords[h]).Append(',').Append(hChars[h]).AppendLine();
                        }
                    }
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

        public static string FormatHourShort(int h)
        {
            if (h == 0) return "12a";
            if (h < 12) return h + "a";
            if (h == 12) return "12p";
            return (h - 12) + "p";
        }

        public static string FormatHourDetail(int h)
        {
            if (h == 0) return "12:00 AM";
            if (h < 12) return h + ":00 AM";
            if (h == 12) return "12:00 PM";
            return (h - 12) + ":00 PM";
        }

        public static string FormatCompact(long value)
        {
            if (value >= 1000000) return (value / 1000000.0).ToString("0.0", CultureInfo.InvariantCulture) + "M";
            if (value >= 10000) return (value / 1000.0).ToString("0", CultureInfo.InvariantCulture) + "k";
            if (value >= 1000) return (value / 1000.0).ToString("0.0", CultureInfo.InvariantCulture) + "k";
            return value.ToString(CultureInfo.InvariantCulture);
        }
    }
}
