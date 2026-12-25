using System;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Text;
using Microsoft.Win32;

namespace LiveWPM
{
    internal enum PillPosition
    {
        Right = 0,
        AboveRight = 1,
        BelowRight = 2,
        Left = 3,
        Above = 4,
        Below = 5
    }

    internal enum SpeedColorTarget
    {
        Text = 0,
        Background = 1
    }

    internal enum MeasureMode
    {
        Characters = 0,
        Words = 1,
        Sentence = 2
    }

    internal sealed class AppSettings
    {
        private const string StartupRegPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string StartupValueName = "WPMPill";
        private const string LegacyStartupValueName = "LiveWPM";
        private const int CurrentSettingsVersion = 5;

        // Runtime-only state & change counter
        public bool Paused = false;
        public int VisualVersion = 1;

        // --- Appearance & Colors (Amber theme default) ---
        public Color BackgroundColor = Color.FromArgb(34, 27, 18);   // #221B12
        public Color TextColor = Color.FromArgb(244, 196, 114);      // #F4C472
        public Color BorderColor = Color.FromArgb(226, 164, 77);     // #E2A44D
        public int BorderAlpha = 88;          // 0..255
        public bool ShowBorder = true;
        public float BorderWidth = 1.0f;      // 0.5..3.0 px
        public int OpacityPercent = 95;       // 25..100
        public bool ShowShadow = true;

        // --- Glassmorphism (Live Frosted Backdrop Blur) ---
        public bool GlassEnabled = false;
        public int GlassBlurRadius = 10;      // 2..24 px Gaussian blur radius
        public int GlassTintPercent = 36;     // 5..85 % background tint over blurred backdrop
        public int GlassVibrancyPercent = 125;// 100..180 % backdrop saturation bloom
        public int GlassHighlightPercent = 55;// 0..100 % top-rim specular refraction highlight

        // --- Dynamic Speed Colors (ON by default with default speed thresholds & colors) ---
        public bool UseSpeedColors = true;
        public SpeedColorTarget SpeedColorTarget = SpeedColorTarget.Text;
        public int SlowWpmThreshold = 40;     // 10..200
        public int FastWpmThreshold = 120;    // 20..300
        public Color SlowColor = Color.FromArgb(226, 164, 77);       // #E2A44D
        public Color NormalColor = Color.FromArgb(242, 242, 245);    // #F2F2F5
        public Color FastColor = Color.FromArgb(76, 195, 138);       // #4CC38A

        // --- Shape & Typography (DM Sans default + pill geometry) ---
        public int CornerRadius = 24;         // 0..24 px (clamped dynamically to height/2)
        public int PillHeight = 16;           // 14..44 px minimum height
        public int HorizontalPadding = 12;    // 4..24 px
        public int VerticalPadding = 8;       // 1..20 px
        public int MinWidth = 26;             // 20..72 px
        public string FontFamily = "DM Sans";
        public float FontSize = 12.0f;        // 9..26 px
        public bool FontBold = true;

        // --- WPM & Timing (Word Limits & Bubble Duration) ---
        public MeasureMode MeasureBy = MeasureMode.Characters;
        public int CharsPerWord = 5;              // 3..8 chars/word (Characters & Sentence modes)
        public int MinCharsToShow = 3;            // 2..50 chars before pill appears (Characters & Sentence)
        public int MinWordsToShow = 2;            // 1..15 completed words before pill appears (Words mode)
        public double WindowSeconds = 5.0;        // 2.0..15.0 s rolling average window
        public int MinWpmToShow = 1;              // 0..150 WPM minimum to display
        public int MaxWpmCap = 300;               // 80..500 WPM upper cap
        public double BubbleDurationSeconds = 1.8;// 0.5..10.0 s stay visible after typing stops
        public double FadeOutSeconds = 0.35;      // 0.1..1.5 s fade-out duration
        public bool HoldWpmWhileLingering = true; // Freeze displayed WPM after pause while bubble lingers
        public bool HideInPasswordFields = true;

        // --- High-Speed Shake Animation (OFF by default) ---
        public bool ShakeEnabled = false;         // Shake when WPM exceeds threshold
        public int ShakeWpmThreshold = 100;       // 60..200 WPM trigger (> threshold)
        public int ShakeIntensityPercent = 100;   // 25..200 % shake amplitude

        // --- Position & Behavior ---
        public PillPosition Position = PillPosition.Right;
        public int OffsetX = 18;                  // -20..48 px
        public int OffsetY = 0;                   // -32..32 px
        public int FollowSmoothness = 100;        // 0 (instant) .. 100 (silky glide, default 100)
        public bool FallbackToMouse = true;
        public bool StartMinimized = false;
        public bool AutoUpdateEnabled = true;

        public event Action Changed;

        public void NotifyChanged()
        {
            VisualVersion++;
            Action h = Changed;
            if (h != null) h();
        }

        public void ResetToDefaults()
        {
            var d = new AppSettings();
            BackgroundColor = d.BackgroundColor;
            TextColor = d.TextColor;
            BorderColor = d.BorderColor;
            BorderAlpha = d.BorderAlpha;
            ShowBorder = d.ShowBorder;
            BorderWidth = d.BorderWidth;
            OpacityPercent = d.OpacityPercent;
            ShowShadow = d.ShowShadow;

            GlassEnabled = d.GlassEnabled;
            GlassBlurRadius = d.GlassBlurRadius;
            GlassTintPercent = d.GlassTintPercent;
            GlassVibrancyPercent = d.GlassVibrancyPercent;
            GlassHighlightPercent = d.GlassHighlightPercent;

            UseSpeedColors = d.UseSpeedColors;
            SpeedColorTarget = d.SpeedColorTarget;
            SlowWpmThreshold = d.SlowWpmThreshold;
            FastWpmThreshold = d.FastWpmThreshold;
            SlowColor = d.SlowColor;
            NormalColor = d.NormalColor;
            FastColor = d.FastColor;

            CornerRadius = d.CornerRadius;
            PillHeight = d.PillHeight;
            HorizontalPadding = d.HorizontalPadding;
            VerticalPadding = d.VerticalPadding;
            MinWidth = d.MinWidth;
            FontFamily = d.FontFamily;
            FontSize = d.FontSize;
            FontBold = d.FontBold;

            MeasureBy = d.MeasureBy;
            CharsPerWord = d.CharsPerWord;
            MinCharsToShow = d.MinCharsToShow;
            MinWordsToShow = d.MinWordsToShow;
            WindowSeconds = d.WindowSeconds;
            MinWpmToShow = d.MinWpmToShow;
            MaxWpmCap = d.MaxWpmCap;
            BubbleDurationSeconds = d.BubbleDurationSeconds;
            FadeOutSeconds = d.FadeOutSeconds;
            HoldWpmWhileLingering = d.HoldWpmWhileLingering;
            HideInPasswordFields = d.HideInPasswordFields;
            ShakeEnabled = d.ShakeEnabled;
            ShakeWpmThreshold = d.ShakeWpmThreshold;
            ShakeIntensityPercent = d.ShakeIntensityPercent;

            Position = d.Position;
            OffsetX = d.OffsetX;
            OffsetY = d.OffsetY;
            FollowSmoothness = d.FollowSmoothness;
            FallbackToMouse = d.FallbackToMouse;
            StartMinimized = d.StartMinimized;
            AutoUpdateEnabled = d.AutoUpdateEnabled;

            NotifyChanged();
            Save();
        }

        public void ApplyPreset(string name)
        {
            switch (name)
            {
                case "Graphite":
                case "Dark":
                    GlassEnabled = false;
                    BackgroundColor = Color.FromArgb(20, 20, 22);
                    TextColor = Color.FromArgb(242, 242, 245);
                    BorderColor = Color.FromArgb(255, 255, 255);
                    BorderAlpha = 38;
                    ShowBorder = true;
                    OpacityPercent = 94;
                    ShowShadow = true;
                    break;
                case "Paper":
                case "Light":
                    GlassEnabled = false;
                    BackgroundColor = Color.FromArgb(248, 246, 241);
                    TextColor = Color.FromArgb(26, 24, 21);
                    BorderColor = Color.FromArgb(30, 26, 22);
                    BorderAlpha = 42;
                    ShowBorder = true;
                    OpacityPercent = 96;
                    ShowShadow = true;
                    break;
                case "Smoke":
                case "Smoke Glass":
                    GlassEnabled = true;
                    GlassBlurRadius = 12;
                    GlassTintPercent = 42;
                    GlassVibrancyPercent = 125;
                    GlassHighlightPercent = 60;
                    BackgroundColor = Color.FromArgb(18, 19, 22);
                    TextColor = Color.FromArgb(248, 248, 250);
                    BorderColor = Color.FromArgb(255, 255, 255);
                    BorderAlpha = 68;
                    ShowBorder = true;
                    OpacityPercent = 98;
                    ShowShadow = true;
                    break;
                case "Ice":
                case "Ice Glass":
                    GlassEnabled = true;
                    GlassBlurRadius = 14;
                    GlassTintPercent = 34;
                    GlassVibrancyPercent = 135;
                    GlassHighlightPercent = 82;
                    BackgroundColor = Color.FromArgb(245, 247, 252);
                    TextColor = Color.FromArgb(20, 22, 26);
                    BorderColor = Color.FromArgb(255, 255, 255);
                    BorderAlpha = 135;
                    ShowBorder = true;
                    OpacityPercent = 98;
                    ShowShadow = true;
                    break;
                case "Clear lens":
                    GlassEnabled = true;
                    GlassBlurRadius = 8;
                    GlassTintPercent = 18;
                    GlassVibrancyPercent = 145;
                    GlassHighlightPercent = 92;
                    BackgroundColor = Color.FromArgb(26, 28, 32);
                    TextColor = Color.FromArgb(250, 250, 252);
                    BorderColor = Color.FromArgb(255, 255, 255);
                    BorderAlpha = 96;
                    ShowBorder = true;
                    OpacityPercent = 98;
                    ShowShadow = true;
                    break;
                case "Warm frost":
                    GlassEnabled = true;
                    GlassBlurRadius = 14;
                    GlassTintPercent = 38;
                    GlassVibrancyPercent = 130;
                    GlassHighlightPercent = 68;
                    BackgroundColor = Color.FromArgb(46, 36, 24);
                    TextColor = Color.FromArgb(252, 232, 196);
                    BorderColor = Color.FromArgb(246, 212, 156);
                    BorderAlpha = 92;
                    ShowBorder = true;
                    OpacityPercent = 98;
                    ShowShadow = true;
                    break;
                case "Amber":
                    GlassEnabled = false;
                    BackgroundColor = Color.FromArgb(34, 27, 18);
                    TextColor = Color.FromArgb(244, 196, 114);
                    BorderColor = Color.FromArgb(226, 164, 77);
                    BorderAlpha = 88;
                    ShowBorder = true;
                    OpacityPercent = 95;
                    ShowShadow = true;
                    break;
                case "Forest":
                    GlassEnabled = false;
                    BackgroundColor = Color.FromArgb(18, 32, 26);
                    TextColor = Color.FromArgb(148, 232, 184);
                    BorderColor = Color.FromArgb(76, 195, 138);
                    BorderAlpha = 84;
                    ShowBorder = true;
                    OpacityPercent = 95;
                    ShowShadow = true;
                    break;
            }
            NotifyChanged();
            Save();
        }

        private static string SettingsPath
        {
            get
            {
                string dir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                    "WPMPill");
                return Path.Combine(dir, "settings.ini");
            }
        }

        public static AppSettings Load()
        {
            var s = new AppSettings();
            try
            {
                string path = SettingsPath;
                if (!File.Exists(path)) return s;

                string[] lines = File.ReadAllLines(path);
                int fileVersion = 1;
                foreach (string rawLine in lines)
                {
                    string trimmed = rawLine.Trim();
                    if (trimmed.StartsWith("SettingsVersion="))
                    {
                        int parsedVer;
                        if (int.TryParse(trimmed.Substring("SettingsVersion=".Length).Trim(), out parsedVer))
                            fileVersion = parsedVer;
                        break;
                    }
                }
                // Upgrade legacy pre-v2 config cleanly to new Amber + DM Sans + 24/22/11/26 defaults once
                if (fileVersion < CurrentSettingsVersion)
                {
                    s.Save();
                    return s;
                }

                foreach (string rawLine in lines)
                {
                    string line = rawLine.Trim();
                    if (line.Length == 0 || line.StartsWith("#")) continue;
                    int eq = line.IndexOf('=');
                    if (eq <= 0) continue;

                    string k = line.Substring(0, eq).Trim();
                    string v = line.Substring(eq + 1).Trim();

                    int iv;
                    double dv;
                    float fv;
                    bool bv;
                    Color cv;

                    switch (k)
                    {
                        case "BackgroundColor": if (TryParseHexColor(v, out cv)) s.BackgroundColor = cv; break;
                        case "TextColor": if (TryParseHexColor(v, out cv)) s.TextColor = cv; break;
                        case "BorderColor": if (TryParseHexColor(v, out cv)) s.BorderColor = cv; break;
                        case "BorderAlpha": if (int.TryParse(v, out iv)) s.BorderAlpha = Clamp(iv, 0, 255); break;
                        case "ShowBorder": if (bool.TryParse(v, out bv)) s.ShowBorder = bv; break;
                        case "BorderWidth": if (float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out fv)) s.BorderWidth = Clamp(fv, 0.5f, 3.0f); break;
                        case "OpacityPercent": if (int.TryParse(v, out iv)) s.OpacityPercent = Clamp(iv, 25, 100); break;
                        case "ShowShadow": if (bool.TryParse(v, out bv)) s.ShowShadow = bv; break;

                        case "GlassEnabled": if (bool.TryParse(v, out bv)) s.GlassEnabled = bv; break;
                        case "GlassBlurRadius": if (int.TryParse(v, out iv)) s.GlassBlurRadius = Clamp(iv, 2, 24); break;
                        case "GlassTintPercent": if (int.TryParse(v, out iv)) s.GlassTintPercent = Clamp(iv, 5, 85); break;
                        case "GlassVibrancyPercent": if (int.TryParse(v, out iv)) s.GlassVibrancyPercent = Clamp(iv, 100, 180); break;
                        case "GlassHighlightPercent": if (int.TryParse(v, out iv)) s.GlassHighlightPercent = Clamp(iv, 0, 100); break;

                        case "UseSpeedColors": if (bool.TryParse(v, out bv)) s.UseSpeedColors = bv; break;
                        case "SpeedColorTarget": if (int.TryParse(v, out iv) && Enum.IsDefined(typeof(SpeedColorTarget), iv)) s.SpeedColorTarget = (SpeedColorTarget)iv; break;
                        case "SlowWpmThreshold": if (int.TryParse(v, out iv)) s.SlowWpmThreshold = Clamp(iv, 10, 200); break;
                        case "FastWpmThreshold": if (int.TryParse(v, out iv)) s.FastWpmThreshold = Clamp(iv, 20, 300); break;
                        case "SlowColor": if (TryParseHexColor(v, out cv)) s.SlowColor = cv; break;
                        case "NormalColor": if (TryParseHexColor(v, out cv)) s.NormalColor = cv; break;
                        case "FastColor": if (TryParseHexColor(v, out cv)) s.FastColor = cv; break;

                        case "CornerRadius": if (int.TryParse(v, out iv)) s.CornerRadius = Clamp(iv, 0, 24); break;
                        case "PillHeight": if (int.TryParse(v, out iv)) s.PillHeight = Clamp(iv, 14, 44); break;
                        case "HorizontalPadding": if (int.TryParse(v, out iv)) s.HorizontalPadding = Clamp(iv, 4, 24); break;
                        case "VerticalPadding": if (int.TryParse(v, out iv)) s.VerticalPadding = Clamp(iv, 1, 20); break;
                        case "MinWidth": if (int.TryParse(v, out iv)) s.MinWidth = Clamp(iv, 20, 72); break;
                        case "FontFamily": if (!string.IsNullOrEmpty(v)) s.FontFamily = v; break;
                        case "FontSize": if (float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out fv)) s.FontSize = Clamp(fv, 9.0f, 26.0f); break;
                        case "FontBold": if (bool.TryParse(v, out bv)) s.FontBold = bv; break;

                        case "MeasureBy": if (int.TryParse(v, out iv) && Enum.IsDefined(typeof(MeasureMode), iv)) s.MeasureBy = (MeasureMode)iv; break;
                        case "CharsPerWord": if (int.TryParse(v, out iv)) s.CharsPerWord = Clamp(iv, 3, 8); break;
                        case "MinCharsToShow": if (int.TryParse(v, out iv)) s.MinCharsToShow = Clamp(iv, 2, 50); break;
                        case "MinWordsToShow": if (int.TryParse(v, out iv)) s.MinWordsToShow = Clamp(iv, 1, 15); break;
                        case "WindowSeconds": if (double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out dv)) s.WindowSeconds = Clamp(dv, 2.0, 15.0); break;
                        case "MinWpmToShow": if (int.TryParse(v, out iv)) s.MinWpmToShow = Clamp(iv, 0, 150); break;
                        case "MaxWpmCap": if (int.TryParse(v, out iv)) s.MaxWpmCap = Clamp(iv, 80, 500); break;
                        case "BubbleDurationSeconds": if (double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out dv)) s.BubbleDurationSeconds = Clamp(dv, 0.5, 10.0); break;
                        case "FadeOutSeconds": if (double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out dv)) s.FadeOutSeconds = Clamp(dv, 0.1, 1.5); break;
                        case "HoldWpmWhileLingering": if (bool.TryParse(v, out bv)) s.HoldWpmWhileLingering = bv; break;
                        case "HideInPasswordFields": if (bool.TryParse(v, out bv)) s.HideInPasswordFields = bv; break;
                        case "ShakeEnabled": if (bool.TryParse(v, out bv)) s.ShakeEnabled = bv; break;
                        case "ShakeWpmThreshold": if (int.TryParse(v, out iv)) s.ShakeWpmThreshold = Clamp(iv, 60, 200); break;
                        case "ShakeIntensityPercent": if (int.TryParse(v, out iv)) s.ShakeIntensityPercent = Clamp(iv, 25, 200); break;

                        case "Position": if (int.TryParse(v, out iv) && Enum.IsDefined(typeof(PillPosition), iv)) s.Position = (PillPosition)iv; break;
                        case "OffsetX": if (int.TryParse(v, out iv)) s.OffsetX = Clamp(iv, -20, 48); break;
                        case "OffsetY": if (int.TryParse(v, out iv)) s.OffsetY = Clamp(iv, -32, 32); break;
                        case "FollowSmoothness": if (int.TryParse(v, out iv)) s.FollowSmoothness = Clamp(iv, 0, 100); break;
                        case "FallbackToMouse": if (bool.TryParse(v, out bv)) s.FallbackToMouse = bv; break;
                        case "StartMinimized": if (bool.TryParse(v, out bv)) s.StartMinimized = bv; break;
                        case "AutoUpdateEnabled": if (bool.TryParse(v, out bv)) s.AutoUpdateEnabled = bv; break;
                    }
                }

                if (s.FastWpmThreshold < s.SlowWpmThreshold + 5)
                    s.FastWpmThreshold = Math.Min(300, s.SlowWpmThreshold + 5);
            }
            catch
            {
                // Fall back to defaults on corrupted file.
            }
            return s;
        }

        public void Save()
        {
            try
            {
                string path = SettingsPath;
                string dir = Path.GetDirectoryName(path);
                if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                    Directory.CreateDirectory(dir);

                var sb = new StringBuilder();
                sb.AppendLine("SettingsVersion=" + CurrentSettingsVersion);
                sb.AppendLine("BackgroundColor=" + ToHexColor(BackgroundColor));
                sb.AppendLine("TextColor=" + ToHexColor(TextColor));
                sb.AppendLine("BorderColor=" + ToHexColor(BorderColor));
                sb.AppendLine("BorderAlpha=" + BorderAlpha);
                sb.AppendLine("ShowBorder=" + ShowBorder);
                sb.AppendLine("BorderWidth=" + BorderWidth.ToString("0.00", CultureInfo.InvariantCulture));
                sb.AppendLine("OpacityPercent=" + OpacityPercent);
                sb.AppendLine("ShowShadow=" + ShowShadow);

                sb.AppendLine("GlassEnabled=" + GlassEnabled);
                sb.AppendLine("GlassBlurRadius=" + GlassBlurRadius);
                sb.AppendLine("GlassTintPercent=" + GlassTintPercent);
                sb.AppendLine("GlassVibrancyPercent=" + GlassVibrancyPercent);
                sb.AppendLine("GlassHighlightPercent=" + GlassHighlightPercent);

                sb.AppendLine("UseSpeedColors=" + UseSpeedColors);
                sb.AppendLine("SpeedColorTarget=" + (int)SpeedColorTarget);
                sb.AppendLine("SlowWpmThreshold=" + SlowWpmThreshold);
                sb.AppendLine("FastWpmThreshold=" + FastWpmThreshold);
                sb.AppendLine("SlowColor=" + ToHexColor(SlowColor));
                sb.AppendLine("NormalColor=" + ToHexColor(NormalColor));
                sb.AppendLine("FastColor=" + ToHexColor(FastColor));

                sb.AppendLine("CornerRadius=" + CornerRadius);
                sb.AppendLine("PillHeight=" + PillHeight);
                sb.AppendLine("HorizontalPadding=" + HorizontalPadding);
                sb.AppendLine("VerticalPadding=" + VerticalPadding);
                sb.AppendLine("MinWidth=" + MinWidth);
                sb.AppendLine("FontFamily=" + FontFamily);
                sb.AppendLine("FontSize=" + FontSize.ToString("0.0", CultureInfo.InvariantCulture));
                sb.AppendLine("FontBold=" + FontBold);

                sb.AppendLine("MeasureBy=" + (int)MeasureBy);
                sb.AppendLine("CharsPerWord=" + CharsPerWord);
                sb.AppendLine("MinCharsToShow=" + MinCharsToShow);
                sb.AppendLine("MinWordsToShow=" + MinWordsToShow);
                sb.AppendLine("WindowSeconds=" + WindowSeconds.ToString("0.00", CultureInfo.InvariantCulture));
                sb.AppendLine("MinWpmToShow=" + MinWpmToShow);
                sb.AppendLine("MaxWpmCap=" + MaxWpmCap);
                sb.AppendLine("BubbleDurationSeconds=" + BubbleDurationSeconds.ToString("0.00", CultureInfo.InvariantCulture));
                sb.AppendLine("FadeOutSeconds=" + FadeOutSeconds.ToString("0.00", CultureInfo.InvariantCulture));
                sb.AppendLine("HoldWpmWhileLingering=" + HoldWpmWhileLingering);
                sb.AppendLine("HideInPasswordFields=" + HideInPasswordFields);
                sb.AppendLine("ShakeEnabled=" + ShakeEnabled);
                sb.AppendLine("ShakeWpmThreshold=" + ShakeWpmThreshold);
                sb.AppendLine("ShakeIntensityPercent=" + ShakeIntensityPercent);

                sb.AppendLine("Position=" + (int)Position);
                sb.AppendLine("OffsetX=" + OffsetX);
                sb.AppendLine("OffsetY=" + OffsetY);
                sb.AppendLine("FollowSmoothness=" + FollowSmoothness);
                sb.AppendLine("FallbackToMouse=" + FallbackToMouse);
                sb.AppendLine("StartMinimized=" + StartMinimized);
                sb.AppendLine("AutoUpdateEnabled=" + AutoUpdateEnabled);

                File.WriteAllText(path, sb.ToString(), Encoding.UTF8);
            }
            catch { }
        }

        public static string ToHexColor(Color c)
        {
            return string.Format("#{0:X2}{1:X2}{2:X2}", c.R, c.G, c.B);
        }

        public static bool TryParseHexColor(string hex, out Color color)
        {
            color = Color.Black;
            if (string.IsNullOrEmpty(hex)) return false;
            string s = hex.Trim();
            if (s.StartsWith("#")) s = s.Substring(1);
            if (s.Length != 6) return false;
            int rgb;
            if (!int.TryParse(s, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out rgb))
                return false;
            color = Color.FromArgb(255, (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
            return true;
        }

        public static bool IsStartWithWindowsEnabled()
        {
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(StartupRegPath, false))
                {
                    if (key == null) return false;
                    object val = key.GetValue(StartupValueName);
                    return val != null && !string.IsNullOrEmpty(val.ToString());
                }
            }
            catch { return false; }
        }

        public static void SetStartWithWindows(bool enable, string exePath)
        {
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(StartupRegPath, true))
                {
                    if (key == null) return;
                    // Remove legacy LiveWPM startup entry cleanly if present
                    key.DeleteValue(LegacyStartupValueName, false);
                    if (enable)
                        key.SetValue(StartupValueName, "\"" + exePath + "\" --minimized");
                    else
                        key.DeleteValue(StartupValueName, false);
                }
            }
            catch { }
        }

        private static int Clamp(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }
        private static float Clamp(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
        private static double Clamp(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }
    }
}
