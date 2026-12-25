using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

namespace LiveWPM
{
    /// <summary>
    /// Tracks live typing speed (WPM) using a global low-level keyboard hook.
    /// Algorithmic optimizations:
    /// - O(1) direct-indexed array double[256] for key-repeat suppression (zero hashing)
    /// - O(1) power-of-2 circular ring buffers (bitmask indexing, zero heap allocation, L1 cache-resident)
    /// - O(1) head/tail lookup in Characters, Words, and Sentence modes (no linear scans at 120Hz)
    /// </summary>
    internal sealed class WpmTracker : IDisposable
    {
        private const int WH_KEYBOARD_LL = 13;
        private const int WM_KEYDOWN = 0x0100;
        private const int WM_SYSKEYDOWN = 0x0104;
        private const int WM_KEYUP = 0x0101;
        private const int WM_SYSKEYUP = 0x0105;
        private const uint LLKHF_INJECTED = 0x00000010;

        private const int VK_BACK = 0x08;
        private const int VK_RETURN = 0x0D;
        private const int VK_SHIFT = 0x10;
        private const int VK_CONTROL = 0x11;
        private const int VK_MENU = 0x12; // Alt
        private const int VK_SPACE = 0x20;
        private const int VK_LWIN = 0x5B;
        private const int VK_RWIN = 0x5C;
        private const int VK_1 = 0x31;
        private const int VK_OEM_1 = 0xBA;      // ; :
        private const int VK_OEM_COMMA = 0xBC;  // , <
        private const int VK_OEM_PERIOD = 0xBE; // . >
        private const int VK_OEM_2 = 0xBF;      // / ?

        private const double RepeatStaleSeconds = 1.05;
        private const double LingerFreezeSeconds = 0.45;
        private const double BurstBreakSeconds = 2.0;
        private const double MaxSentenceAgeSeconds = 90.0;

        // Power-of-2 ring capacities for O(1) bitmask wraparound (holds up to 512 chars / 128 words in window)
        private const int CharRingCap = 512;
        private const int CharRingMask = CharRingCap - 1;
        private const int WordRingCap = 128;
        private const int WordRingMask = WordRingCap - 1;

        internal enum KeyKind
        {
            WordChar = 0,
            WordDelimiter = 1,
            SentenceEnd = 2
        }

        private struct WordSpan
        {
            public double StartTime;
            public double EndTime;
        }

        private delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        private struct KBDLLHOOKSTRUCT
        {
            public uint vkCode;
            public uint scanCode;
            public uint flags;
            public uint time;
            public IntPtr dwExtraInfo;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UnhookWindowsHookEx(IntPtr hhk);

        [DllImport("user32.dll")]
        private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern IntPtr GetModuleHandle(string lpModuleName);

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        private readonly AppSettings _settings;
        private readonly LowLevelKeyboardProc _hookProc;
        private IntPtr _hookId = IntPtr.Zero;
        private readonly Stopwatch _clock = Stopwatch.StartNew();

        private readonly object _sync = new object();

        // O(1) direct-indexed key state table (vkCode 0..255; <=0 means released)
        private readonly double[] _keyDownAt = new double[256];

        // O(1) circular ring buffer for Characters mode
        private readonly double[] _charRing = new double[CharRingCap];
        private int _charHead = 0;
        private int _charCount = 0;
        private int _burstTotalChars = 0;

        // O(1) circular ring buffer for Words mode
        private readonly WordSpan[] _wordRing = new WordSpan[WordRingCap];
        private int _wordHead = 0;
        private int _wordCount = 0;
        private bool _inWord = false;
        private double _currentWordStart = 0.0;
        private int _burstTotalWords = 0;

        // O(1) accumulators for Sentence mode
        private double _sentenceStartTime = 0.0;
        private double _sentenceLastCharTime = 0.0;
        private int _sentenceCharCount = 0;
        private bool _sentenceCompleted = false;

        // Shared smoothing & activity state
        private double _lastKeyTime = -100.0;
        private double _lastActivityTime = -100.0;
        private double _smoothedWpm = 0.0;
        private bool _hasShownInBurst = false;
        private bool _paused = false;
        private bool _isActivelyTyping = false;

        public event Action TypingActivity;
        public Func<bool> CanRecordTyping;
        public DailyStats Stats;
        public bool IsActivelyTyping { get { return _isActivelyTyping; } }

        public bool Paused
        {
            get { return _paused; }
            set
            {
                lock (_sync)
                {
                    _paused = value;
                    if (value) ResetInternal();
                }
            }
        }

        public WpmTracker(AppSettings settings)
        {
            _settings = settings;
            _hookProc = HookCallback;
        }

        public void Start()
        {
            if (_hookId != IntPtr.Zero) return;
            using (Process curProcess = Process.GetCurrentProcess())
            using (ProcessModule curModule = curProcess.MainModule)
            {
                IntPtr hMod = curModule != null ? GetModuleHandle(curModule.ModuleName) : IntPtr.Zero;
                _hookId = SetWindowsHookEx(WH_KEYBOARD_LL, _hookProc, hMod, 0);
            }
        }

        public void Reset()
        {
            lock (_sync)
            {
                ResetInternal();
            }
        }

        private void FlushPendingWordLocked()
        {
            if (_inWord)
            {
                _inWord = false;
                DailyStats st = Stats;
                if (st != null) st.RecordWord(1);
            }
        }

        private void ResetInternal()
        {
            FlushPendingWordLocked();
            Array.Clear(_keyDownAt, 0, _keyDownAt.Length);
            _charHead = 0;
            _charCount = 0;
            _wordHead = 0;
            _wordCount = 0;
            _burstTotalChars = 0;
            _burstTotalWords = 0;
            _inWord = false;
            _currentWordStart = 0.0;
            _sentenceCharCount = 0;
            _sentenceStartTime = 0.0;
            _sentenceLastCharTime = 0.0;
            _sentenceCompleted = false;
            _smoothedWpm = 0.0;
            _hasShownInBurst = false;
            _isActivelyTyping = false;
            _lastKeyTime = -100.0;
            _lastActivityTime = -100.0;
        }

        private void PushChar(double ts)
        {
            if (_charCount == CharRingCap)
            {
                // Ring full: overwrite oldest in O(1)
                _charRing[_charHead] = ts;
                _charHead = (_charHead + 1) & CharRingMask;
            }
            else
            {
                _charRing[(_charHead + _charCount) & CharRingMask] = ts;
                _charCount++;
            }
        }

        private void PushWord(double start, double end)
        {
            var ws = new WordSpan { StartTime = start, EndTime = end };
            if (_wordCount == WordRingCap)
            {
                _wordRing[_wordHead] = ws;
                _wordHead = (_wordHead + 1) & WordRingMask;
            }
            else
            {
                _wordRing[(_wordHead + _wordCount) & WordRingMask] = ws;
                _wordCount++;
            }
        }

        internal void RecordTypingKeyAt(double now)
        {
            RecordKeyEventAt(now, KeyKind.WordChar);
        }

        internal void RecordKeyEventAt(double now, KeyKind kind)
        {
            double bubbleDur = _settings.BubbleDurationSeconds;
            double sessionReset = Math.Max(bubbleDur + 0.6, BurstBreakSeconds);

            lock (_sync)
            {
                double gap = now - _lastActivityTime;
                if (gap > sessionReset)
                {
                    FlushPendingWordLocked();
                    _charHead = 0; _charCount = 0;
                    _wordHead = 0; _wordCount = 0;
                    _burstTotalChars = 0;
                    _burstTotalWords = 0;
                    _sentenceCharCount = 0;
                    _sentenceCompleted = false;
                    _hasShownInBurst = false;
                    _smoothedWpm = 0.0;
                }
                else if (gap > BurstBreakSeconds)
                {
                    FlushPendingWordLocked();
                    _charHead = 0; _charCount = 0;
                    _wordHead = 0; _wordCount = 0;
                    _burstTotalChars = 0;
                    _burstTotalWords = 0;
                    if (_sentenceCompleted)
                    {
                        _sentenceCharCount = 0;
                        _sentenceCompleted = false;
                    }
                }

                // 1. Characters ring push — O(1)
                if (kind != KeyKind.SentenceEnd || _sentenceCharCount > 0)
                {
                    PushChar(now);
                    _burstTotalChars++;
                    DailyStats st = Stats;
                    if (st != null) st.RecordChar(1);
                }

                // 2. Words ring push — O(1)
                if (kind == KeyKind.WordChar)
                {
                    if (!_inWord)
                    {
                        _inWord = true;
                        _currentWordStart = now;
                    }
                }
                else if (_inWord)
                {
                    PushWord(_currentWordStart, now);
                    _burstTotalWords++;
                    _inWord = false;
                    DailyStats st = Stats;
                    if (st != null) st.RecordWord(1);
                }

                // 3. Sentence accumulator — O(1)
                if (kind == KeyKind.SentenceEnd)
                {
                    if (_sentenceCharCount > 0 && !_sentenceCompleted)
                    {
                        _sentenceCharCount++;
                        _sentenceLastCharTime = now;
                        _sentenceCompleted = true;
                    }
                }
                else
                {
                    if (_sentenceCompleted || _sentenceCharCount == 0 || (now - _sentenceStartTime) > MaxSentenceAgeSeconds)
                    {
                        if (kind == KeyKind.WordChar)
                        {
                            _sentenceStartTime = now;
                            _sentenceLastCharTime = now;
                            _sentenceCharCount = 1;
                            _sentenceCompleted = false;
                        }
                    }
                    else
                    {
                        _sentenceCharCount++;
                        _sentenceLastCharTime = now;
                    }
                }

                _lastKeyTime = now;
                _lastActivityTime = now;
            }
        }

        internal void RecordBackspaceAt(double now)
        {
            lock (_sync)
            {
                if (_hasShownInBurst && (now - _lastActivityTime) < _settings.BubbleDurationSeconds)
                {
                    _lastActivityTime = now;
                }
            }
        }

        public void Sample(double dtSeconds, out bool shouldShow, out int displayWpm)
        {
            SampleAt(_clock.Elapsed.TotalSeconds, dtSeconds, out shouldShow, out displayWpm);
        }

        internal void SampleAt(double now, double dtSeconds, out bool shouldShow, out int displayWpm)
        {
            MeasureMode mode = _settings.MeasureBy;
            double windowSec = _settings.WindowSeconds;
            double bubbleDur = _settings.BubbleDurationSeconds;
            double sessionReset = Math.Max(bubbleDur + 0.6, BurstBreakSeconds);
            int charsPerWord = Math.Max(1, _settings.CharsPerWord);
            int minChars = Math.Max(2, _settings.MinCharsToShow);
            int minWords = Math.Max(1, _settings.MinWordsToShow);
            int minWpm = Math.Max(0, _settings.MinWpmToShow);
            int maxWpm = Math.Max(50, _settings.MaxWpmCap);
            bool holdOnLinger = _settings.HoldWpmWhileLingering;

            lock (_sync)
            {
                if (_paused)
                {
                    _isActivelyTyping = false;
                    shouldShow = false;
                    displayWpm = 0;
                    return;
                }

                double idle = now - _lastActivityTime;
                if (idle > sessionReset)
                {
                    FlushPendingWordLocked();
                    _charHead = 0; _charCount = 0;
                    _wordHead = 0; _wordCount = 0;
                    _burstTotalChars = 0;
                    _burstTotalWords = 0;
                    _sentenceCharCount = 0;
                    _sentenceCompleted = false;
                    _smoothedWpm = 0.0;
                    _hasShownInBurst = false;
                    _isActivelyTyping = false;
                    shouldShow = false;
                    displayWpm = 0;
                    return;
                }

                _isActivelyTyping = idle < LingerFreezeSeconds;
                bool isLingering = holdOnLinger && _hasShownInBurst && idle >= LingerFreezeSeconds;

                if (!isLingering)
                {
                    bool hasRaw = false;
                    double rawWpm = 0.0;

                    if (mode == MeasureMode.Characters)
                    {
                        // Amortized O(1) sliding window eviction from ring head
                        double cutoff = now - windowSec;
                        while (_charCount > 0 && _charRing[_charHead] < cutoff)
                        {
                            _charHead = (_charHead + 1) & CharRingMask;
                            _charCount--;
                        }

                        if (_charCount >= 2 && (_burstTotalChars >= minChars || _hasShownInBurst))
                        {
                            double oldest = _charRing[_charHead];
                            double span = Math.Max(0.0, _lastKeyTime - oldest);
                            double age = Math.Max(0.0, now - oldest);
                            double denom = holdOnLinger ? Math.Max(span, 0.45) : Math.Max(Math.Max(span, age), 0.45);
                            rawWpm = ((_charCount - 1) * (60.0 / charsPerWord)) / denom;
                            hasRaw = true;
                        }
                    }
                    else if (mode == MeasureMode.Words)
                    {
                        // Amortized O(1) eviction + strict O(1) head & tail lookup (no O(W) scan!)
                        double cutoff = now - windowSec;
                        while (_wordCount > 0 && _wordRing[_wordHead].EndTime < cutoff)
                        {
                            _wordHead = (_wordHead + 1) & WordRingMask;
                            _wordCount--;
                        }

                        if (_wordCount >= 1 && (_burstTotalWords >= minWords || _hasShownInBurst))
                        {
                            double oldestStart = _wordRing[_wordHead].StartTime;
                            double latestEnd = _wordRing[(_wordHead + _wordCount - 1) & WordRingMask].EndTime;
                            double span = Math.Max(0.0, latestEnd - oldestStart);
                            double age = Math.Max(0.0, now - oldestStart);
                            double denom = holdOnLinger ? Math.Max(span, 0.45) : Math.Max(Math.Max(span, age), 0.45);
                            rawWpm = (_wordCount * 60.0) / denom;
                            hasRaw = true;
                        }
                    }
                    else // MeasureMode.Sentence — strict O(1)
                    {
                        if (_sentenceCharCount >= 2 && (_sentenceCharCount >= minChars || _sentenceCompleted || _hasShownInBurst))
                        {
                            double span = Math.Max(0.0, _sentenceLastCharTime - _sentenceStartTime);
                            double age = Math.Max(0.0, now - _sentenceStartTime);
                            double denom = (holdOnLinger || _sentenceCompleted)
                                ? Math.Max(span, 0.45)
                                : Math.Max(Math.Max(span, age), 0.45);
                            rawWpm = ((_sentenceCharCount - 1) * (60.0 / charsPerWord)) / denom;
                            hasRaw = true;
                        }
                    }

                    if (hasRaw)
                    {
                        if (rawWpm > maxWpm) rawWpm = maxWpm;
                        if (rawWpm < 0.0) rawWpm = 0.0;

                        if (!_hasShownInBurst)
                        {
                            _smoothedWpm = rawWpm;
                            _hasShownInBurst = true;
                        }
                        else
                        {
                            double alpha = 1.0 - Math.Exp(-Math.Max(0.001, dtSeconds) / 0.18);
                            if (alpha > 1.0) alpha = 1.0;
                            _smoothedWpm += (rawWpm - _smoothedWpm) * alpha;
                        }
                    }
                }

                displayWpm = (int)Math.Round(_smoothedWpm);
                if (displayWpm > maxWpm) displayWpm = maxWpm;
                if (displayWpm < 0) displayWpm = 0;

                shouldShow = _hasShownInBurst
                    && idle < bubbleDur
                    && displayWpm >= Math.Max(1, minWpm);
            }
        }

        private IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam)
        {
            if (nCode >= 0)
            {
                int msg = wParam.ToInt32();
                if (msg == WM_KEYUP || msg == WM_SYSKEYUP)
                {
                    uint vk = (uint)Marshal.ReadInt32(lParam); // First field of KBDLLHOOKSTRUCT — zero struct boxing!
                    if (vk < 256)
                    {
                        lock (_sync) { _keyDownAt[vk] = 0.0; }
                    }
                }
                else if (!_paused && (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN))
                {
                    uint vk = (uint)Marshal.ReadInt32(lParam);
                    uint flags = (uint)Marshal.ReadInt32(lParam, 8); // Offset 8 = KBDLLHOOKSTRUCT.flags

                    if ((flags & LLKHF_INJECTED) == 0 && !IsShortcutModifierHeld())
                    {
                        double now = _clock.Elapsed.TotalSeconds + 1.0; // Strictly > 0 so 0.0 unambiguously means key-up
                        bool isFirstPress = true;
                        if (vk < 256)
                        {
                            lock (_sync)
                            {
                                double prev = _keyDownAt[vk];
                                isFirstPress = (prev <= 0.0) || ((now - prev) > RepeatStaleSeconds);
                                _keyDownAt[vk] = now;
                            }
                        }

                        if (isFirstPress)
                        {
                            Func<bool> gate = CanRecordTyping;
                            if (gate != null && !gate())
                                return CallNextHookEx(_hookId, nCode, wParam, lParam);

                            KeyKind kind;
                            if (TryClassifyTypingKey(vk, out kind))
                            {
                                RecordKeyEventAt(now - 1.0, kind);
                                Action handler = TypingActivity;
                                if (handler != null) handler();
                            }
                            else if (vk == VK_BACK)
                            {
                                RecordBackspaceAt(now - 1.0);
                                bool wasActive;
                                lock (_sync)
                                    wasActive = _hasShownInBurst && ((now - 1.0) - _lastActivityTime) < _settings.BubbleDurationSeconds;
                                if (wasActive)
                                {
                                    Action handler = TypingActivity;
                                    if (handler != null) handler();
                                }
                            }
                        }
                    }
                }
            }
            return CallNextHookEx(_hookId, nCode, wParam, lParam);
        }

        private static bool IsShortcutModifierHeld()
        {
            if ((GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0) return true;
            if ((GetAsyncKeyState(VK_MENU) & 0x8000) != 0) return true;
            if ((GetAsyncKeyState(VK_LWIN) & 0x8000) != 0) return true;
            if ((GetAsyncKeyState(VK_RWIN) & 0x8000) != 0) return true;
            return false;
        }

        private static bool IsShiftHeld()
        {
            return (GetAsyncKeyState(VK_SHIFT) & 0x8000) != 0;
        }

        private static bool TryClassifyTypingKey(uint vk, out KeyKind kind)
        {
            kind = KeyKind.WordChar;

            if (vk == VK_RETURN) { kind = KeyKind.SentenceEnd; return true; }
            if (vk == VK_OEM_PERIOD && !IsShiftHeld()) { kind = KeyKind.SentenceEnd; return true; }
            if ((vk == VK_1 || vk == VK_OEM_2) && IsShiftHeld()) { kind = KeyKind.SentenceEnd; return true; }

            if (vk == VK_SPACE || vk == VK_OEM_COMMA || vk == VK_OEM_1)
            {
                kind = KeyKind.WordDelimiter;
                return true;
            }

            if (vk >= 0x30 && vk <= 0x39) return true;
            if (vk >= 0x41 && vk <= 0x5A) return true;
            if (vk >= 0x60 && vk <= 0x6F) return true;
            if (vk >= 0xBA && vk <= 0xC0) return true;
            if (vk >= 0xDB && vk <= 0xDF) return true;
            if (vk == 0xE2) return true;

            return false;
        }

        public void Dispose()
        {
            if (_hookId != IntPtr.Zero)
            {
                UnhookWindowsHookEx(_hookId);
                _hookId = IntPtr.Zero;
            }
        }
    }
}
