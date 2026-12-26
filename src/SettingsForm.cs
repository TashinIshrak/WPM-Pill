using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace LiveWPM
{
    internal enum StageBackdrop
    {
        Paper = 0,
        Code = 1,
        Glass = 2
    }

    /// <summary>
    /// Unslopped precision graphite Settings window (864x640, strict 4px grid, zero scrollbars).
    /// Features a single rich interactive Live Typing Stage (Paper / Code / Glass backdrops)
    /// that previews real Gaussian glassmorphism, radius, colors, and live typed WPM in real time.
    /// </summary>
    internal sealed class SettingsForm : Form
    {
        private const int DWMWA_USE_IMMERSIVE_DARK_MODE_20 = 20;
        private const int DWMWA_USE_IMMERSIVE_DARK_MODE_19 = 19;
        private const int EM_SETCUEBANNER = 0x1501;

        internal const string BrandName = "TashinsMotion";
        internal const string CreatorName = "Tashin Ishrak";
        internal const string LinktreeUrl = "https://linktr.ee/tashinsmotion";
        internal const string YouTubeUrl = "https://www.youtube.com/@tashinsmotion";
        internal const string InstagramUrl = "https://www.instagram.com/tashinsmotion";
        internal const string FacebookUrl = "https://www.facebook.com/tashinishrak/";
        internal const string WebsiteUrl = "https://tashinsmotion.framer.website/";

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, string lParam);

        private readonly AppSettings _settings;
        private readonly DailyStats _stats;
        private readonly AutoUpdater _updater;
        private readonly Action _togglePauseCallback;
        private readonly Action _exitCallback;
        private readonly Func<int> _liveWpmProvider;

        private readonly List<NavItem> _navItems = new List<NavItem>();
        private readonly Panel[] _tabPages = new Panel[6];
        private readonly List<Action> _syncActions = new List<Action>();
        private readonly ToolTip _toolTip = new ToolTip { InitialDelay = 250, ReshowDelay = 120 };

        private LiveStageControl _stage;
        private SegmentedControl _backdropSeg;
        private SegmentedControl _sampleSpeedSeg;
        private TextBox _sandboxBox;
        private FlatButton _statusBtn;
        private FlatButton _sidebarUpdateBtn;
        private Label _updateStatusLbl;
        private FlatButton _checkUpdateBtn;
        private RuledGroup _wordsCard;
        private RuledGroup _charsCard;
        private Label _todayWordsValLbl;
        private Label _todayWordsSubLbl;
        private Label _todayCharsValLbl;
        private Label _todayCharsSubLbl;
        private DailyRecordsListControl _recordsList;
        private StatsChartControl _statsChart;
        private Label _chartReadoutLbl;
        private SegmentedControl _statsRangeSeg;
        private SegmentedControl _statsMetricSeg;
        private StatsRange _statsRange = StatsRange.Monthly;
        private bool _statsChartShowChars = false;
        private long _lastRenderedStatsChars = -1;
        private long _lastRenderedStatsWords = -1;
        private int _previewSampleWpm = 84;
        private bool _syncingControls = false;
        private readonly System.Windows.Forms.Timer _previewTimer;

        public SettingsForm(
            AppSettings settings,
            DailyStats stats,
            AutoUpdater updater,
            Icon appIcon,
            Action togglePauseCallback,
            Action exitCallback,
            Func<int> liveWpmProvider)
        {
            _settings = settings;
            _stats = stats;
            _updater = updater;
            _togglePauseCallback = togglePauseCallback;
            _exitCallback = exitCallback;
            _liveWpmProvider = liveWpmProvider;

            Text = "WPM Pill — " + BrandName;
            Icon = appIcon;
            BackColor = UiPalette.Canvas;
            ForeColor = UiPalette.TextPrimary;
            Font = new Font("Segoe UI", 9.0f);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(864, 640);
            DoubleBuffered = true;

            BuildLayout();
            SyncAllControls();

            _settings.Changed += OnSettingsChanged;

            _previewTimer = new System.Windows.Forms.Timer { Interval = 50 };
            _previewTimer.Tick += delegate
            {
                if (!Visible) { _previewTimer.Stop(); return; }
                int live = _liveWpmProvider != null ? _liveWpmProvider() : 0;
                int shown = live > 0 ? live : _previewSampleWpm;
                _stage.SetLiveState(shown, live > 0);
                bool shaking = _settings.ShakeEnabled && shown > _settings.ShakeWpmThreshold;
                int targetInterval = shaking ? 16 : 80;
                if (_previewTimer.Interval != targetInterval) _previewTimer.Interval = targetInterval;
                if (shaking) _stage.Invalidate();
                RefreshDailyStatsUi(false);
            };
            VisibleChanged += delegate
            {
                if (Visible) _previewTimer.Start();
                else _previewTimer.Stop();
            };
            _previewTimer.Start();
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            try
            {
                int dark = 1;
                if (DwmSetWindowAttribute(Handle, DWMWA_USE_IMMERSIVE_DARK_MODE_20, ref dark, sizeof(int)) != 0)
                    DwmSetWindowAttribute(Handle, DWMWA_USE_IMMERSIVE_DARK_MODE_19, ref dark, sizeof(int));
            }
            catch { }
        }

        public void UpdatePauseBadge()
        {
            if (_statusBtn == null) return;
            _statusBtn.Text = _settings.Paused ? "Paused" : "Active";
            _statusBtn.RightMeta = _settings.Paused ? "Off" : "On";
            _statusBtn.SwatchColor = _settings.Paused ? UiPalette.Accent : UiPalette.Positive;
            _statusBtn.Invalidate();
        }

        public void UpdateStatusUi()
        {
            if (IsDisposed || _updater == null) return;
            if (InvokeRequired)
            {
                BeginInvoke((Action)UpdateStatusUi);
                return;
            }

            bool ready = _updater.Status == UpdateStatus.ReadyToRestart;
            bool busy = _updater.Status == UpdateStatus.Checking || _updater.Status == UpdateStatus.Downloading;

            if (_sidebarUpdateBtn != null)
            {
                _sidebarUpdateBtn.Visible = ready;
                if (ready)
                {
                    _sidebarUpdateBtn.Text = "Updated · Restart";
                    _sidebarUpdateBtn.RightMeta = _updater.LatestTag ?? "";
                    _toolTip.SetToolTip(_sidebarUpdateBtn, "This app has been updated. Click to restart.");
                }
                _sidebarUpdateBtn.Invalidate();
            }

            if (_updateStatusLbl != null)
            {
                _updateStatusLbl.Text = _updater.StatusMessage ?? ("Current version · " + AutoUpdater.CurrentVersionTag);
                _updateStatusLbl.ForeColor = ready ? UiPalette.Accent : UiPalette.TextSecondary;
            }

            if (_checkUpdateBtn != null)
            {
                _checkUpdateBtn.Enabled = !busy;
                if (ready)
                {
                    _checkUpdateBtn.Text = "Click to restart";
                    _checkUpdateBtn.ForeColor = UiPalette.Accent;
                    _checkUpdateBtn.HoverForeColor = UiPalette.AccentHover;
                    _checkUpdateBtn.SwatchColor = UiPalette.Accent;
                }
                else
                {
                    _checkUpdateBtn.Text = busy ? "Checking..." : "Check for update";
                    _checkUpdateBtn.ForeColor = UiPalette.TextPrimary;
                    _checkUpdateBtn.HoverForeColor = UiPalette.Accent;
                    _checkUpdateBtn.SwatchColor = Color.Empty;
                }
                _checkUpdateBtn.Invalidate();
            }
        }

        private void OnSettingsChanged()
        {
            if (IsDisposed) return;
            if (InvokeRequired)
            {
                BeginInvoke((Action)OnSettingsChanged);
                return;
            }
            if (!_syncingControls)
                SyncAllControls();
            else
                _stage.Invalidate();
        }

        private void SyncAllControls()
        {
            _syncingControls = true;
            try
            {
                foreach (Action sync in _syncActions) sync();
                UpdatePauseBadge();
                UpdateStatusUi();
                _stage.Invalidate();
            }
            finally
            {
                _syncingControls = false;
            }
        }

        private void BuildLayout()
        {
            // --- Sidebar (208px, #0F0F10, 4px grid) ---
            var sidebar = new Panel
            {
                Left = 0, Top = 0, Width = 208, Height = ClientSize.Height,
                BackColor = UiPalette.Sidebar
            };
            sidebar.Paint += delegate(object s, PaintEventArgs pe)
            {
                using (var p = new Pen(UiPalette.Hairline, 1f))
                    pe.Graphics.DrawLine(p, sidebar.Width - 1, 0, sidebar.Width - 1, sidebar.Height);
                using (var sep = new Pen(UiPalette.HairlineSoft, 1f))
                    pe.Graphics.DrawLine(sep, 16, 160, sidebar.Width - 16, 160);
            };
            Controls.Add(sidebar);

            // Two-tone flat wordmark ("WPM" in primary ivory + "Pill" in warm brass) + TashinsMotion link
            var wordmark = new TwoToneWordmark
            {
                Left = 20, Top = 18, Width = 168, Height = 26,
                PartOne = "WPM ",
                PartTwo = "Pill",
                ColorOne = UiPalette.TextPrimary,
                ColorTwo = UiPalette.Accent
            };
            var byLink = new Label
            {
                Text = BrandName,
                Font = new Font("Segoe UI", 8.5f),
                ForeColor = UiPalette.TextMuted,
                Left = 20, Top = 44, AutoSize = true,
                Cursor = Cursors.Hand
            };
            byLink.MouseEnter += delegate { byLink.ForeColor = UiPalette.Accent; };
            byLink.MouseLeave += delegate { byLink.ForeColor = UiPalette.TextMuted; };
            byLink.Click += delegate { OpenUrl(FacebookUrl); };
            _toolTip.SetToolTip(byLink, "facebook.com/tashinishrak");
            sidebar.Controls.Add(wordmark);
            sidebar.Controls.Add(byLink);

            _statusBtn = new FlatButton
            {
                Left = 16, Top = 74, Width = 176, Height = 32,
                Text = "Active",
                RightMeta = "On",
                LeftAlign = true,
                SwatchColor = UiPalette.Positive,
                Radius = 8
            };
            _statusBtn.Click += delegate
            {
                if (_togglePauseCallback != null) _togglePauseCallback();
                UpdatePauseBadge();
            };
            sidebar.Controls.Add(_statusBtn);

            // Top menu: Daily stats (above Configure, separated by a quiet gap + hairline rule)
            var dailyNav = new NavItem
            {
                Left = 16, Top = 120, Width = 176, Height = 32,
                Text = "Daily stats",
                IconKind = NavIconKind.Stats
            };
            dailyNav.Click += delegate { SelectTab(0); };
            sidebar.Controls.Add(dailyNav);
            _navItems.Add(dailyNav);

            var navLabel = new Label
            {
                Text = "Configure",
                Font = new Font("Segoe UI", 8.5f),
                ForeColor = UiPalette.TextMuted,
                Left = 20, Top = 170, AutoSize = true
            };
            sidebar.Controls.Add(navLabel);

            Tuple<string, NavIconKind>[] navDefs = {
                Tuple.Create("Appearance", NavIconKind.Appearance),
                Tuple.Create("Glassmorphism", NavIconKind.Glass),
                Tuple.Create("Shape and type", NavIconKind.Shape),
                Tuple.Create("WPM and timing", NavIconKind.Timing),
                Tuple.Create("Position and app", NavIconKind.Position)
            };

            for (int i = 0; i < navDefs.Length; i++)
            {
                int idx = i + 1;
                var item = new NavItem
                {
                    Left = 16, Top = 192 + i * 36, Width = 176, Height = 32,
                    Text = navDefs[i].Item1,
                    IconKind = navDefs[i].Item2
                };
                item.Click += delegate { SelectTab(idx); };
                sidebar.Controls.Add(item);
                _navItems.Add(item);
            }

            // Clickable update-ready banner in sidebar open space (visible once an update is downloaded)
            _sidebarUpdateBtn = new FlatButton
            {
                Left = 16, Top = 382, Width = 176, Height = 36,
                Text = "Updated · Restart",
                RightMeta = "",
                LeftAlign = true,
                SwatchColor = UiPalette.Accent,
                ForeColor = UiPalette.Accent,
                HoverForeColor = UiPalette.AccentHover,
                Radius = 8,
                Visible = false
            };
            _sidebarUpdateBtn.Click += delegate
            {
                if (_updater != null) _updater.ApplyUpdateAndRestart(_exitCallback);
            };
            sidebar.Controls.Add(_sidebarUpdateBtn);

            // Creator social strip above bottom utilities (TashinsMotion on left, live version tag on right)
            var socialLbl = new Label
            {
                Text = BrandName,
                Font = new Font("Segoe UI", 8.2f),
                ForeColor = UiPalette.TextMuted,
                Left = 20, Top = ClientSize.Height - 156, AutoSize = true
            };
            sidebar.Controls.Add(socialLbl);

            var versionLbl = new Label
            {
                Text = AutoUpdater.CurrentVersionTag,
                Font = new Font("Consolas", 8.0f),
                ForeColor = UiPalette.TextMuted,
                TextAlign = ContentAlignment.MiddleRight,
                Left = 112, Top = ClientSize.Height - 156, Width = 80, Height = 16
            };
            sidebar.Controls.Add(versionLbl);

            AddSocialRow(sidebar, 16, ClientSize.Height - 134, 32, 30, 4);

            // Bottom utility actions
            var resetBtn = new FlatButton
            {
                Left = 16, Top = ClientSize.Height - 88, Width = 176, Height = 32,
                Text = "Reset defaults",
                ForeColor = UiPalette.TextSecondary,
                HoverForeColor = UiPalette.TextPrimary,
                Radius = 8
            };
            resetBtn.Click += delegate
            {
                _settings.ResetToDefaults();
                SyncAllControls();
            };
            sidebar.Controls.Add(resetBtn);

            var quitBtn = new FlatButton
            {
                Left = 16, Top = ClientSize.Height - 48, Width = 176, Height = 32,
                Text = "Quit",
                ForeColor = UiPalette.TextMuted,
                HoverForeColor = UiPalette.Negative,
                Radius = 8
            };
            quitBtn.Click += delegate
            {
                if (_exitCallback != null) _exitCallback();
            };
            sidebar.Controls.Add(quitBtn);

            // --- Right Main Area (Left=232, Width=608, 24px horizontal padding) ---
            int mainLeft = 232;
            int mainW = 608;

            BuildLiveStage(mainLeft, 20, mainW, 136);

            // Section pages (Left=232, Top=172, Width=608, Height=448 — zero scrollbars!)
            int pageTop = 172;
            int pageH = 448;

            _tabPages[0] = BuildStatsTab(mainLeft, pageTop, mainW, pageH);
            _tabPages[1] = BuildAppearanceTab(mainLeft, pageTop, mainW, pageH);
            _tabPages[2] = BuildGlassTab(mainLeft, pageTop, mainW, pageH);
            _tabPages[3] = BuildShapeTab(mainLeft, pageTop, mainW, pageH);
            _tabPages[4] = BuildTimingTab(mainLeft, pageTop, mainW, pageH);
            _tabPages[5] = BuildPositionTab(mainLeft, pageTop, mainW, pageH);

            for (int i = 0; i < _tabPages.Length; i++)
                Controls.Add(_tabPages[i]);

            SelectTab(0);
        }

        private void BuildLiveStage(int left, int top, int width, int height)
        {
            var stageFrame = new Panel
            {
                Left = left, Top = top, Width = width, Height = height,
                BackColor = UiPalette.Surface
            };
            stageFrame.Paint += delegate(object s, PaintEventArgs pe)
            {
                Graphics g = pe.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                var r = new RectangleF(0.5f, 0.5f, stageFrame.Width - 2f, stageFrame.Height - 2f);
                using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(r, 12f))
                using (var bg = new SolidBrush(UiPalette.Surface))
                using (var border = new Pen(UiPalette.Hairline, 1f))
                {
                    g.FillPath(bg, path);
                    g.DrawPath(border, path);
                }
                using (var div = new Pen(UiPalette.HairlineSoft, 1f))
                    g.DrawLine(div, 1, 96, stageFrame.Width - 2, 96);
            };
            Controls.Add(stageFrame);

            // Upper 96px: Live interactive typing backdrop + floating pill preview
            _stage = new LiveStageControl(_settings)
            {
                Left = 1, Top = 1, Width = width - 2, Height = 95
            };
            stageFrame.Controls.Add(_stage);

            // Lower 40px bar: recessed typing test box + backdrop switcher + sample WPM selector
            var inputHost = new Panel
            {
                Left = 12, Top = 102, Width = 296, Height = 28,
                BackColor = UiPalette.InputBg
            };
            inputHost.Paint += delegate(object s, PaintEventArgs pe)
            {
                pe.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                var r = new RectangleF(0.5f, 0.5f, inputHost.Width - 2f, inputHost.Height - 2f);
                using (GraphicsPath p = PillOverlay.CreateRoundedRectPath(r, 7f))
                using (var bg = new SolidBrush(UiPalette.InputBg))
                using (var pen = new Pen(UiPalette.Hairline, 1f))
                {
                    pe.Graphics.FillPath(bg, p);
                    pe.Graphics.DrawPath(pen, p);
                }
            };
            _sandboxBox = new TextBox
            {
                Left = 10, Top = 6, Width = 276, Height = 16,
                BorderStyle = BorderStyle.None,
                BackColor = UiPalette.InputBg,
                ForeColor = UiPalette.TextPrimary,
                Font = new Font("Segoe UI", 8.8f)
            };
            _sandboxBox.HandleCreated += delegate
            {
                SendMessage(_sandboxBox.Handle, EM_SETCUEBANNER, new IntPtr(1), "Type to test live WPM");
            };
            _sandboxBox.TextChanged += delegate
            {
                _stage.SetTypedSnippet(_sandboxBox.Text);
            };
            _sandboxBox.KeyDown += delegate(object s, KeyEventArgs ke)
            {
                if (ke.KeyCode == Keys.Escape)
                {
                    _sandboxBox.Text = "";
                    ke.SuppressKeyPress = true;
                }
            };
            inputHost.Controls.Add(_sandboxBox);
            stageFrame.Controls.Add(inputHost);

            _backdropSeg = new SegmentedControl
            {
                Left = 320, Top = 102, Width = 160, Height = 28,
                Items = new[] { "Paper", "Code", "Glass" }
            };
            _backdropSeg.SelectedIndexChanged += delegate
            {
                _stage.Backdrop = (StageBackdrop)_backdropSeg.SelectedIndex;
            };
            stageFrame.Controls.Add(_backdropSeg);

            int[] sampleSpeeds = { 34, 84, 128 };
            _sampleSpeedSeg = new SegmentedControl
            {
                Left = 488, Top = 102, Width = 108, Height = 28,
                Items = new[] { "34", "84", "128" }
            };
            _sampleSpeedSeg.SetSelectedSilent(1);
            _sampleSpeedSeg.SelectedIndexChanged += delegate
            {
                _previewSampleWpm = sampleSpeeds[_sampleSpeedSeg.SelectedIndex];
                _stage.SetLiveState(_previewSampleWpm, false);
            };
            stageFrame.Controls.Add(_sampleSpeedSeg);
        }

        public void SelectTab(int idx)
        {
            for (int i = 0; i < _tabPages.Length; i++)
            {
                _tabPages[i].Visible = (i == idx);
                _navItems[i].Active = (i == idx);
            }
            // Automatically show the rich Glass backdrop when switching to Glassmorphism tab
            if (idx == 2 && _backdropSeg != null)
            {
                _backdropSeg.SelectedIndex = (int)StageBackdrop.Glass;
            }
            if (idx == 0)
            {
                RefreshDailyStatsUi(true);
            }
        }

        private static Panel CreatePage(int left, int top, int width, int height)
        {
            return new Panel
            {
                Left = left, Top = top, Width = width, Height = height,
                BackColor = UiPalette.Canvas,
                Visible = false
            };
        }

        // ============================================================
        // TAB 0: APPEARANCE
        // ============================================================
        private Panel BuildAppearanceTab(int left, int top, int width, int height)
        {
            Panel page = CreatePage(left, top, width, height);

            // Group 1: Presets — Solid and Glass separated into two clean rows (y=0, h=116)
            var presetsGroup = new RuledGroup
            {
                Left = 0, Top = 0, Width = width, Height = 116,
                Title = "Presets",
                DividerYs = new[] { 72 }
            };

            var solidLbl = new Label { Text = "Solid", ForeColor = UiPalette.TextMuted, Font = new Font("Segoe UI", 8.2f), Left = 16, Top = 42, Width = 44, Height = 16 };
            presetsGroup.Controls.Add(solidLbl);

            string[] solidNames = { "Amber", "Graphite", "Paper", "Forest" };
            Color[] solidDots = {
                Color.FromArgb(226, 164, 77), Color.FromArgb(24, 24, 26),
                Color.FromArgb(246, 243, 236), Color.FromArgb(76, 195, 138)
            };
            int pStart = 64;
            int pGap = 8;
            int pBtnW = (width - pStart - 16 - pGap * 3) / 4;
            for (int i = 0; i < solidNames.Length; i++)
            {
                string pname = solidNames[i];
                var btn = new FlatButton
                {
                    Left = pStart + i * (pBtnW + pGap), Top = 36, Width = pBtnW, Height = 28,
                    Text = pname,
                    SwatchColor = solidDots[i],
                    Font = new Font("Segoe UI", 8.2f),
                    Radius = 7
                };
                btn.Click += delegate
                {
                    _settings.ApplyPreset(pname);
                    SyncAllControls();
                };
                presetsGroup.Controls.Add(btn);
            }

            var glassLbl = new Label { Text = "Glass", ForeColor = UiPalette.TextMuted, Font = new Font("Segoe UI", 8.2f), Left = 16, Top = 86, Width = 44, Height = 16 };
            presetsGroup.Controls.Add(glassLbl);

            string[] glassNames = { "Smoke", "Ice", "Clear lens", "Warm frost" };
            Color[] glassDots = {
                Color.FromArgb(62, 66, 74), Color.FromArgb(224, 234, 246),
                Color.FromArgb(148, 152, 160), Color.FromArgb(226, 164, 77)
            };
            for (int i = 0; i < glassNames.Length; i++)
            {
                string gname = glassNames[i];
                var btn = new FlatButton
                {
                    Left = pStart + i * (pBtnW + pGap), Top = 80, Width = pBtnW, Height = 28,
                    Text = gname,
                    SwatchColor = glassDots[i],
                    Font = new Font("Segoe UI", 8.2f),
                    Radius = 7
                };
                btn.Click += delegate
                {
                    _settings.ApplyPreset(gname);
                    _backdropSeg.SelectedIndex = (int)StageBackdrop.Glass;
                    SyncAllControls();
                };
                presetsGroup.Controls.Add(btn);
            }
            page.Controls.Add(presetsGroup);

            // Group 2: Colors and surface (y=128, h=176 -> ends at 304)
            var surfaceGroup = new RuledGroup
            {
                Left = 0, Top = 128, Width = width, Height = 176,
                Title = "Surface",
                DividerYs = new[] { 82, 114, 144 }
            };
            int colW = (width - 32 - 24) / 3;
            AddInlineColorChip(surfaceGroup, "Background", 16, 32, colW,
                () => _settings.BackgroundColor,
                c => { _settings.BackgroundColor = c; _settings.NotifyChanged(); _settings.Save(); });
            AddInlineColorChip(surfaceGroup, "Number text", 16 + colW + 12, 32, colW,
                () => _settings.TextColor,
                c => { _settings.TextColor = c; _settings.NotifyChanged(); _settings.Save(); });
            AddInlineColorChip(surfaceGroup, "Border", 16 + (colW + 12) * 2, 32, colW,
                () => _settings.BorderColor,
                c => { _settings.BorderColor = c; _settings.NotifyChanged(); _settings.Save(); });

            AddSliderRow(surfaceGroup, "Opacity", 86, 25, 100, 1,
                () => _settings.OpacityPercent,
                v => { _settings.OpacityPercent = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + "%");

            AddSliderRow(surfaceGroup, "Border width", 118, 0.5, 3.0, 0.5,
                () => _settings.BorderWidth,
                v => { _settings.BorderWidth = (float)v; _settings.NotifyChanged(); _settings.Save(); },
                v => v.ToString("0.0") + " px");

            AddTwoToggleRow(surfaceGroup, 150,
                "Show border", () => _settings.ShowBorder, b => { _settings.ShowBorder = b; _settings.NotifyChanged(); _settings.Save(); },
                "Drop shadow", () => _settings.ShowShadow, b => { _settings.ShowShadow = b; _settings.NotifyChanged(); _settings.Save(); });
            page.Controls.Add(surfaceGroup);

            // Group 3: Speed colors (y=316, h=132 -> ends at 448)
            var speedGroup = new RuledGroup
            {
                Left = 0, Top = 316, Width = width, Height = 132,
                Title = "Speed colors",
                DividerYs = new[] { 64, 98 }
            };

            var spdLbl = new Label { Text = "Tint by speed", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 38, AutoSize = true };
            var spdToggle = new ModernToggle { Left = 128, Top = 36 };
            spdToggle.CheckedChanged += delegate { _settings.UseSpeedColors = spdToggle.Checked; _settings.NotifyChanged(); _settings.Save(); };
            _syncActions.Add(() => spdToggle.SetCheckedSilent(_settings.UseSpeedColors));

            var tgtLbl = new Label { Text = "Apply to", ForeColor = UiPalette.TextMuted, Left = 356, Top = 38, AutoSize = true };
            var tgtSeg = new SegmentedControl { Left = 420, Top = 32, Width = 172, Height = 26, Items = new[] { "Text", "Background" } };
            tgtSeg.SelectedIndexChanged += delegate
            {
                _settings.SpeedColorTarget = (SpeedColorTarget)tgtSeg.SelectedIndex;
                _settings.NotifyChanged(); _settings.Save();
            };
            _syncActions.Add(() => tgtSeg.SetSelectedSilent((int)_settings.SpeedColorTarget));
            speedGroup.Controls.Add(spdLbl);
            speedGroup.Controls.Add(spdToggle);
            speedGroup.Controls.Add(tgtLbl);
            speedGroup.Controls.Add(tgtSeg);

            AddCompactLabeledChip(speedGroup, "Slow", 16, 68, colW,
                () => _settings.SlowColor, c => { _settings.SlowColor = c; _settings.NotifyChanged(); _settings.Save(); });
            AddCompactLabeledChip(speedGroup, "Normal", 16 + colW + 12, 68, colW,
                () => _settings.NormalColor, c => { _settings.NormalColor = c; _settings.NotifyChanged(); _settings.Save(); });
            AddCompactLabeledChip(speedGroup, "Fast", 16 + (colW + 12) * 2, 68, colW,
                () => _settings.FastColor, c => { _settings.FastColor = c; _settings.NotifyChanged(); _settings.Save(); });

            AddCompactHalfSlider(speedGroup, "Slow <", 16, 102, 280, 15, 140, 5,
                () => _settings.SlowWpmThreshold,
                v =>
                {
                    _settings.SlowWpmThreshold = (int)Math.Round(v);
                    if (_settings.FastWpmThreshold < _settings.SlowWpmThreshold + 5)
                        _settings.FastWpmThreshold = _settings.SlowWpmThreshold + 5;
                    _settings.NotifyChanged(); _settings.Save();
                },
                v => ((int)Math.Round(v)) + " wpm");

            AddCompactHalfSlider(speedGroup, "Fast \u2265", 312, 102, 280, 30, 220, 5,
                () => _settings.FastWpmThreshold,
                v =>
                {
                    _settings.FastWpmThreshold = Math.Max(_settings.SlowWpmThreshold + 5, (int)Math.Round(v));
                    _settings.NotifyChanged(); _settings.Save();
                },
                v => ((int)Math.Round(v)) + " wpm");

            page.Controls.Add(speedGroup);
            return page;
        }

        // ============================================================
        // TAB 1: GLASSMORPHISM
        // ============================================================
        private Panel BuildGlassTab(int left, int top, int width, int height)
        {
            Panel page = CreatePage(left, top, width, height);

            // Group 1: Frosted Glass Engine (y=0, h=244)
            var glassGroup = new RuledGroup
            {
                Left = 0, Top = 0, Width = width, Height = 244,
                Title = "Frosted glass",
                DividerYs = new[] { 84, 124, 164, 204 }
            };

            AddToggleRow(glassGroup, "Enable glassmorphism", "Blurs live desktop pixels behind the floating pill", 38,
                () => _settings.GlassEnabled,
                b =>
                {
                    _settings.GlassEnabled = b;
                    if (b && _settings.OpacityPercent < 95) _settings.OpacityPercent = 98;
                    _settings.NotifyChanged(); _settings.Save();
                });

            AddSliderRow(glassGroup, "Blur radius", 92, 2, 24, 1,
                () => _settings.GlassBlurRadius,
                v => { _settings.GlassBlurRadius = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + " px");

            AddSliderRow(glassGroup, "Tint opacity", 132, 5, 85, 1,
                () => _settings.GlassTintPercent,
                v => { _settings.GlassTintPercent = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + "%");

            AddSliderRow(glassGroup, "Vibrancy", 172, 100, 180, 5,
                () => _settings.GlassVibrancyPercent,
                v => { _settings.GlassVibrancyPercent = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + "%");

            AddSliderRow(glassGroup, "Specular edge", 212, 0, 100, 5,
                () => _settings.GlassHighlightPercent,
                v => { _settings.GlassHighlightPercent = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + "%");

            page.Controls.Add(glassGroup);

            // Group 2: Glass Materials (y=260, h=96)
            var matGroup = new RuledGroup { Left = 0, Top = 260, Width = width, Height = 96, Title = "Glass materials" };
            var recipes = new Tuple<string, Color, Action<AppSettings>>[] {
                Tuple.Create("Smoke", Color.FromArgb(40, 42, 48), (Action<AppSettings>)(s => {
                    s.GlassEnabled = true; s.BackgroundColor = Color.FromArgb(18, 19, 22); s.TextColor = Color.FromArgb(248, 248, 250);
                    s.BorderColor = Color.White; s.BorderAlpha = 68; s.ShowBorder = true; s.OpacityPercent = 98;
                    s.GlassBlurRadius = 12; s.GlassTintPercent = 42; s.GlassVibrancyPercent = 125; s.GlassHighlightPercent = 60;
                })),
                Tuple.Create("Ice", Color.FromArgb(228, 236, 248), (Action<AppSettings>)(s => {
                    s.GlassEnabled = true; s.BackgroundColor = Color.FromArgb(245, 247, 252); s.TextColor = Color.FromArgb(20, 22, 26);
                    s.BorderColor = Color.White; s.BorderAlpha = 135; s.ShowBorder = true; s.OpacityPercent = 98;
                    s.GlassBlurRadius = 14; s.GlassTintPercent = 34; s.GlassVibrancyPercent = 135; s.GlassHighlightPercent = 82;
                })),
                Tuple.Create("Clear lens", Color.FromArgb(148, 152, 160), (Action<AppSettings>)(s => {
                    s.GlassEnabled = true; s.BackgroundColor = Color.FromArgb(26, 28, 32); s.TextColor = Color.FromArgb(250, 250, 252);
                    s.BorderColor = Color.White; s.BorderAlpha = 96; s.ShowBorder = true; s.OpacityPercent = 98;
                    s.GlassBlurRadius = 8; s.GlassTintPercent = 18; s.GlassVibrancyPercent = 145; s.GlassHighlightPercent = 92;
                })),
                Tuple.Create("Warm frost", Color.FromArgb(226, 164, 77), (Action<AppSettings>)(s => {
                    s.GlassEnabled = true; s.BackgroundColor = Color.FromArgb(46, 36, 24); s.TextColor = Color.FromArgb(252, 232, 196);
                    s.BorderColor = Color.FromArgb(246, 212, 156); s.BorderAlpha = 92; s.ShowBorder = true; s.OpacityPercent = 98;
                    s.GlassBlurRadius = 14; s.GlassTintPercent = 38; s.GlassVibrancyPercent = 130; s.GlassHighlightPercent = 68;
                }))
            };

            int gap = 10;
            int rw = (width - 32 - gap * (recipes.Length - 1)) / recipes.Length;
            for (int i = 0; i < recipes.Length; i++)
            {
                var r = recipes[i];
                var btn = new FlatButton
                {
                    Left = 16 + i * (rw + gap), Top = 40, Width = rw, Height = 36,
                    Text = r.Item1,
                    SwatchColor = r.Item2,
                    Radius = 8
                };
                btn.Click += delegate
                {
                    r.Item3(_settings);
                    _settings.NotifyChanged();
                    _settings.Save();
                    SyncAllControls();
                };
                matGroup.Controls.Add(btn);
            }
            page.Controls.Add(matGroup);

            return page;
        }

        // ============================================================
        // TAB 2: SHAPE AND TYPE
        // ============================================================
        private Panel BuildShapeTab(int left, int top, int width, int height)
        {
            Panel page = CreatePage(left, top, width, height);

            // Group 1: Geometry (y=0, h=228 — 5 full-width rows: Radius, H-Pad, V-Pad, Min W, Min H)
            var shapeGroup = new RuledGroup
            {
                Left = 0, Top = 0, Width = width, Height = 228,
                Title = "Geometry",
                DividerYs = new[] { 72, 110, 148, 186 }
            };

            Label radiusValLbl = null;
            Func<int> effectivePillH = () => Math.Max(_settings.PillHeight, (int)Math.Round(_settings.FontSize * 0.8f) + _settings.VerticalPadding * 2);

            radiusValLbl = AddSliderRow(shapeGroup, "Corner radius", 40, 0, 24, 1,
                () => _settings.CornerRadius,
                v => { _settings.CornerRadius = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => FormatRadius((int)Math.Round(v), effectivePillH()));

            AddSliderRow(shapeGroup, "Horizontal padding", 78, 4, 24, 1,
                () => _settings.HorizontalPadding,
                v => { _settings.HorizontalPadding = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + " px");

            AddSliderRow(shapeGroup, "Vertical padding", 116, 1, 20, 1,
                () => _settings.VerticalPadding,
                v =>
                {
                    _settings.VerticalPadding = (int)Math.Round(v);
                    if (radiusValLbl != null) radiusValLbl.Text = FormatRadius(_settings.CornerRadius, effectivePillH());
                    _settings.NotifyChanged(); _settings.Save();
                },
                v => ((int)Math.Round(v)) + " px");

            AddSliderRow(shapeGroup, "Minimum width", 154, 20, 72, 2,
                () => _settings.MinWidth,
                v => { _settings.MinWidth = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + " px");

            AddSliderRow(shapeGroup, "Minimum height", 192, 14, 44, 1,
                () => _settings.PillHeight,
                v =>
                {
                    _settings.PillHeight = (int)Math.Round(v);
                    if (radiusValLbl != null) radiusValLbl.Text = FormatRadius(_settings.CornerRadius, effectivePillH());
                    _settings.NotifyChanged(); _settings.Save();
                },
                v => ((int)Math.Round(v)) + " px");

            page.Controls.Add(shapeGroup);

            // Group 2: Typography — Default fonts menu + Searchable System fonts menu (y=240, h=204 -> ends at 444 <= 448)
            var typeGroup = new RuledGroup
            {
                Left = 0, Top = 240, Width = width, Height = 204,
                Title = "Typography",
                DividerYs = new[] { 76, 116, 156 }
            };

            var defFontLbl = new Label { Text = "Default fonts", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 44, AutoSize = true };
            var defFontSelect = new ModernSelect
            {
                Left = width - 256, Top = 38, Width = 240, Height = 28,
                Items = FontLibrary.DefaultFonts,
                Placeholder = "Choose default font"
            };

            var sysFontLbl = new Label { Text = "System fonts", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 86, AutoSize = true };
            var sysFontSelect = new SystemFontSelect
            {
                Left = width - 256, Top = 80, Width = 240, Height = 28,
                FontsProvider = FontLibrary.GetSystemFonts
            };

            Action syncFontSelectors = () =>
            {
                bool isDef = FontLibrary.IsDefaultFont(_settings.FontFamily);
                defFontSelect.SetSelectedSilent(isDef ? _settings.FontFamily : "");
                sysFontSelect.SetSelectedSilent(isDef ? "" : _settings.FontFamily);
            };

            defFontSelect.SelectedChanged += delegate
            {
                if (!string.IsNullOrEmpty(defFontSelect.SelectedItem))
                {
                    _settings.FontFamily = defFontSelect.SelectedItem;
                    syncFontSelectors();
                    _settings.NotifyChanged();
                    _settings.Save();
                }
            };
            sysFontSelect.FontSelected += delegate
            {
                if (!string.IsNullOrEmpty(sysFontSelect.SelectedFont))
                {
                    _settings.FontFamily = sysFontSelect.SelectedFont;
                    syncFontSelectors();
                    _settings.NotifyChanged();
                    _settings.Save();
                }
            };
            _syncActions.Add(syncFontSelectors);

            typeGroup.Controls.Add(defFontLbl);
            typeGroup.Controls.Add(defFontSelect);
            typeGroup.Controls.Add(sysFontLbl);
            typeGroup.Controls.Add(sysFontSelect);

            AddSliderRow(typeGroup, "Font size", 124, 9, 26, 0.5,
                () => _settings.FontSize,
                v => { _settings.FontSize = (float)v; _settings.NotifyChanged(); _settings.Save(); },
                v => v.ToString("0.0") + " px");

            AddToggleRow(typeGroup, "Bold digits", null, 168,
                () => _settings.FontBold,
                b => { _settings.FontBold = b; _settings.NotifyChanged(); _settings.Save(); });

            page.Controls.Add(typeGroup);
            return page;
        }

        // ============================================================
        // TAB 3: WPM AND TIMING
        // ============================================================
        private Panel BuildTimingTab(int left, int top, int width, int height)
        {
            Panel page = CreatePage(left, top, width, height);

            // Group 1: Bubble duration and high-speed shake (y=0, h=172)
            var durGroup = new RuledGroup
            {
                Left = 0, Top = 0, Width = width, Height = 172,
                Title = "Bubble and shake",
                DividerYs = new[] { 68, 102, 136 }
            };

            AddCompactHalfSlider(durGroup, "Stay", 16, 36, 280, 0.5, 10.0, 0.1,
                () => _settings.BubbleDurationSeconds,
                v => { _settings.BubbleDurationSeconds = v; _settings.NotifyChanged(); _settings.Save(); },
                v => v.ToString("0.0") + " s");

            AddCompactHalfSlider(durGroup, "Fade", 312, 36, 280, 0.1, 1.5, 0.05,
                () => _settings.FadeOutSeconds,
                v => { _settings.FadeOutSeconds = v; _settings.NotifyChanged(); _settings.Save(); },
                v => v.ToString("0.00") + " s");

            AddTwoToggleRow(durGroup, 76,
                "Hold final speed", () => _settings.HoldWpmWhileLingering, b => { _settings.HoldWpmWhileLingering = b; _settings.NotifyChanged(); _settings.Save(); },
                "Hide in passwords", () => _settings.HideInPasswordFields, b => { _settings.HideInPasswordFields = b; _settings.NotifyChanged(); _settings.Save(); });

            var shakeLbl = new Label { Text = "High-speed shake", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 110, AutoSize = true };
            var shakeToggle = new ModernToggle { Left = 252, Top = 108 };
            shakeToggle.CheckedChanged += delegate
            {
                _settings.ShakeEnabled = shakeToggle.Checked;
                _settings.NotifyChanged(); _settings.Save();
            };
            _syncActions.Add(() => shakeToggle.SetCheckedSilent(_settings.ShakeEnabled));
            durGroup.Controls.Add(shakeLbl);
            durGroup.Controls.Add(shakeToggle);

            AddCompactHalfSlider(durGroup, "Over", 312, 106, 280, 60, 200, 5,
                () => _settings.ShakeWpmThreshold,
                v => { _settings.ShakeWpmThreshold = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + " wpm");

            AddSliderRow(durGroup, "Shake intensity", 142, 25, 200, 5,
                () => _settings.ShakeIntensityPercent,
                v => { _settings.ShakeIntensityPercent = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + "%");

            page.Controls.Add(durGroup);

            // Group 2: Measurement mode (Characters / Words / Sentence) & Speed limits (y=188, h=256 -> ends at 444 <= 448)
            var wpmGroup = new RuledGroup
            {
                Left = 0, Top = 188, Width = width, Height = 256,
                Title = "Measurement and speed",
                DividerYs = new[] { 76, 118, 160, 202 }
            };

            // Row 1: Measure by [ Characters | Words | Sentence ]
            var modeLbl = new Label { Text = "Measure by", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 44, AutoSize = true };
            var modeSeg = new SegmentedControl
            {
                Left = 188, Top = 38, Width = width - 204, Height = 28,
                Items = new[] { "Characters", "Words", "Sentence" }
            };
            wpmGroup.Controls.Add(modeLbl);
            wpmGroup.Controls.Add(modeSeg);

            // Row 2: Characters per word (Characters & Sentence modes)
            var cpwLbl = new Label { Text = "Characters per word", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 87, Width = 164, Height = 18 };
            var cpwVal = new Label { ForeColor = UiPalette.TextSecondary, Font = new Font("Consolas", 8.8f), TextAlign = ContentAlignment.MiddleRight, Left = width - 116, Top = 86, Width = 100, Height = 20 };
            var cpwSlider = new ModernSlider { Left = 188, Top = 84, Width = width - 312, Height = 24, Minimum = 3, Maximum = 8, Step = 1 };
            wpmGroup.Controls.Add(cpwLbl);
            wpmGroup.Controls.Add(cpwSlider);
            wpmGroup.Controls.Add(cpwVal);

            // Row 3: Minimum to show (dynamically switches between Minimum characters & Minimum words!)
            var minLbl = new Label { Text = "Minimum characters", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 129, Width = 164, Height = 18 };
            var minVal = new Label { ForeColor = UiPalette.TextSecondary, Font = new Font("Consolas", 8.8f), TextAlign = ContentAlignment.MiddleRight, Left = width - 116, Top = 128, Width = 100, Height = 20 };
            var minSlider = new ModernSlider { Left = 188, Top = 126, Width = width - 312, Height = 24, Minimum = 2, Maximum = 50, Step = 1 };
            wpmGroup.Controls.Add(minLbl);
            wpmGroup.Controls.Add(minSlider);
            wpmGroup.Controls.Add(minVal);

            // Row 4: Average window (rolling window for Characters & Words; full sentence in Sentence mode)
            var winLbl = new Label { Text = "Average window", ForeColor = UiPalette.TextPrimary, Left = 16, Top = 171, Width = 164, Height = 18 };
            var winVal = new Label { ForeColor = UiPalette.TextSecondary, Font = new Font("Consolas", 8.8f), TextAlign = ContentAlignment.MiddleRight, Left = width - 116, Top = 170, Width = 100, Height = 20 };
            var winSlider = new ModernSlider { Left = 188, Top = 168, Width = width - 312, Height = 24, Minimum = 2.0, Maximum = 15.0, Step = 0.5 };
            wpmGroup.Controls.Add(winLbl);
            wpmGroup.Controls.Add(winSlider);
            wpmGroup.Controls.Add(winVal);

            Action refreshModeRows = () =>
            {
                MeasureMode m = _settings.MeasureBy;
                modeSeg.SetSelectedSilent((int)m);

                // Characters per word applies to Characters & Sentence modes
                bool usesCpw = (m != MeasureMode.Words);
                cpwSlider.Enabled = usesCpw;
                cpwLbl.ForeColor = usesCpw ? UiPalette.TextPrimary : UiPalette.TextMuted;
                cpwSlider.SetValueSilent(_settings.CharsPerWord);
                cpwVal.Text = usesCpw ? (_settings.CharsPerWord + " ch") : "Word count";

                // Minimum threshold adapts cleanly to Words vs Characters/Sentence
                if (m == MeasureMode.Words)
                {
                    minLbl.Text = "Minimum words";
                    minSlider.Minimum = 1;
                    minSlider.Maximum = 15;
                    minSlider.Step = 1;
                    minSlider.SetValueSilent(_settings.MinWordsToShow);
                    minVal.Text = _settings.MinWordsToShow == 1 ? "1 word" : (_settings.MinWordsToShow + " words");
                }
                else
                {
                    minLbl.Text = m == MeasureMode.Sentence ? "Min sentence chars" : "Minimum characters";
                    minSlider.Minimum = 2;
                    minSlider.Maximum = 50;
                    minSlider.Step = 1;
                    minSlider.SetValueSilent(_settings.MinCharsToShow);
                    minVal.Text = FormatMinChars(_settings.MinCharsToShow, _settings.CharsPerWord);
                }

                // Rolling window applies to Characters & Words; Sentence uses the whole sentence
                bool usesWin = (m != MeasureMode.Sentence);
                winSlider.Enabled = usesWin;
                winLbl.ForeColor = usesWin ? UiPalette.TextPrimary : UiPalette.TextMuted;
                winSlider.SetValueSilent(_settings.WindowSeconds);
                winVal.Text = usesWin ? (_settings.WindowSeconds.ToString("0.0") + " s") : "Full line";
            };

            modeSeg.SelectedIndexChanged += delegate
            {
                _settings.MeasureBy = (MeasureMode)modeSeg.SelectedIndex;
                refreshModeRows();
                _settings.NotifyChanged();
                _settings.Save();
            };

            cpwSlider.ValueChanged += delegate
            {
                _settings.CharsPerWord = (int)Math.Round(cpwSlider.Value);
                refreshModeRows();
                _settings.NotifyChanged();
                _settings.Save();
            };

            minSlider.ValueChanged += delegate
            {
                if (_settings.MeasureBy == MeasureMode.Words)
                    _settings.MinWordsToShow = (int)Math.Round(minSlider.Value);
                else
                    _settings.MinCharsToShow = (int)Math.Round(minSlider.Value);
                refreshModeRows();
                _settings.NotifyChanged();
                _settings.Save();
            };

            winSlider.ValueChanged += delegate
            {
                _settings.WindowSeconds = winSlider.Value;
                refreshModeRows();
                _settings.NotifyChanged();
                _settings.Save();
            };

            _syncActions.Add(refreshModeRows);

            // Row 5: Min WPM + Max WPM compact side-by-side sliders
            AddCompactHalfSlider(wpmGroup, "Min", 16, 214, 280, 0, 150, 1,
                () => _settings.MinWpmToShow,
                v => { _settings.MinWpmToShow = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) <= 1 ? "Any" : "\u2265 " + ((int)Math.Round(v)));

            AddCompactHalfSlider(wpmGroup, "Max", 312, 214, 280, 80, 500, 10,
                () => _settings.MaxWpmCap,
                v => { _settings.MaxWpmCap = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + " wpm");

            page.Controls.Add(wpmGroup);
            return page;
        }

        // ============================================================
        // TAB 0: DAILY STATS (Summary Cards -> Daily Records -> Activity Graph)
        // ============================================================
        private Panel BuildStatsTab(int left, int top, int width, int height)
        {
            Panel page = CreatePage(left, top, width, height);
            int halfW = (width - 12) / 2;

            // Row 1 (y=0, h=88): Summary cards (Words + Characters for selected range)
            _wordsCard = new RuledGroup { Left = 0, Top = 0, Width = halfW, Height = 88, Title = "Words · 30 days" };
            _todayWordsValLbl = new Label
            {
                Text = "0",
                Font = new Font("Consolas", 21f, FontStyle.Bold),
                ForeColor = UiPalette.Accent,
                Left = 16, Top = 30, Width = halfW - 32, Height = 32
            };
            _todayWordsSubLbl = new Label
            {
                Text = "Today",
                Font = new Font("Segoe UI", 8.2f),
                ForeColor = UiPalette.TextMuted,
                Left = 16, Top = 64, Width = halfW - 32, Height = 16
            };
            _wordsCard.Controls.Add(_todayWordsValLbl);
            _wordsCard.Controls.Add(_todayWordsSubLbl);
            page.Controls.Add(_wordsCard);

            _charsCard = new RuledGroup { Left = halfW + 12, Top = 0, Width = width - (halfW + 12), Height = 88, Title = "Characters · 30 days" };
            _todayCharsValLbl = new Label
            {
                Text = "0",
                Font = new Font("Consolas", 21f, FontStyle.Bold),
                ForeColor = UiPalette.TextPrimary,
                Left = 16, Top = 30, Width = _charsCard.Width - 32, Height = 32
            };
            _todayCharsSubLbl = new Label
            {
                Text = "0.0 chars per word",
                Font = new Font("Segoe UI", 8.2f),
                ForeColor = UiPalette.TextMuted,
                Left = 16, Top = 64, Width = _charsCard.Width - 32, Height = 16
            };
            _charsCard.Controls.Add(_todayCharsValLbl);
            _charsCard.Controls.Add(_todayCharsSubLbl);
            page.Controls.Add(_charsCard);

            // Row 2 (y=98, h=152): Scrollable Daily Records (above the graph)
            var recordsGroup = new RuledGroup
            {
                Left = 0, Top = 98, Width = width, Height = 152,
                Title = "Daily records"
            };

            var resetTodayBtn = new FlatButton
            {
                Left = width - 112, Top = 7, Width = 96, Height = 22,
                Text = "Reset today",
                ForeColor = UiPalette.TextMuted,
                HoverForeColor = UiPalette.TextPrimary,
                Radius = 6
            };
            resetTodayBtn.Click += delegate
            {
                if (_stats != null)
                {
                    _stats.ResetToday();
                    RefreshDailyStatsUi(true);
                }
            };
            recordsGroup.Controls.Add(resetTodayBtn);

            _recordsList = new DailyRecordsListControl
            {
                Left = 12, Top = 34, Width = width - 24, Height = 110
            };
            recordsGroup.Controls.Add(_recordsList);
            page.Controls.Add(recordsGroup);

            // Row 3 (y=260, h=186 -> ends at 446 <= 448): Activity Graph BELOW daily records
            var chartGroup = new RuledGroup
            {
                Left = 0, Top = 260, Width = width, Height = 186,
                Title = "Activity"
            };

            _chartReadoutLbl = new Label
            {
                Text = "Last 30 days",
                Font = new Font("Consolas", 8.0f),
                ForeColor = UiPalette.TextMuted,
                Left = 82, Top = 10, Width = 222, Height = 18,
                AutoEllipsis = true
            };
            chartGroup.Controls.Add(_chartReadoutLbl);

            _statsMetricSeg = new SegmentedControl
            {
                Left = width - 294, Top = 6, Width = 102, Height = 24,
                Items = new[] { "Words", "Chars" }
            };
            _statsMetricSeg.SetSelectedSilent(0);
            _statsMetricSeg.SelectedIndexChanged += delegate
            {
                _statsChartShowChars = (_statsMetricSeg.SelectedIndex == 1);
                RefreshDailyStatsUi(true);
            };
            chartGroup.Controls.Add(_statsMetricSeg);

            _statsRangeSeg = new SegmentedControl
            {
                Left = width - 186, Top = 6, Width = 172, Height = 24,
                Items = new[] { "Daily", "Weekly", "Monthly" }
            };
            _statsRangeSeg.SetSelectedSilent((int)_statsRange);
            _statsRangeSeg.SelectedIndexChanged += delegate
            {
                _statsRange = (StatsRange)_statsRangeSeg.SelectedIndex;
                RefreshDailyStatsUi(true);
            };
            chartGroup.Controls.Add(_statsRangeSeg);

            _statsChart = new StatsChartControl
            {
                Left = 12, Top = 36, Width = width - 24, Height = 142
            };
            _statsChart.HoverChanged += delegate(StatsBarPoint? pt)
            {
                if (_chartReadoutLbl == null) return;
                if (pt.HasValue)
                {
                    var p = pt.Value;
                    _chartReadoutLbl.ForeColor = UiPalette.Accent;
                    _chartReadoutLbl.Text = string.Format("{0} · {1:N0} w · {2:N0} ch", p.DetailLabel, p.Words, p.Chars);
                }
                else
                {
                    _chartReadoutLbl.ForeColor = UiPalette.TextMuted;
                    _chartReadoutLbl.Text = FormatDefaultChartSubtitle(_statsRange);
                }
            };
            chartGroup.Controls.Add(_statsChart);
            page.Controls.Add(chartGroup);

            _syncActions.Add(() => RefreshDailyStatsUi(true));
            return page;
        }

        private static string FormatDefaultChartSubtitle(StatsRange range)
        {
            if (range == StatsRange.Daily) return "Today by hour";
            if (range == StatsRange.Weekly) return "Last 7 days";
            return "Last 30 days";
        }

        private void RefreshDailyStatsUi(bool force)
        {
            if (_stats == null || _todayWordsValLbl == null) return;
            DailyStatEntry today = _stats.GetToday();
            if (!force && today.Chars == _lastRenderedStatsChars && today.Words == _lastRenderedStatsWords)
                return;

            _lastRenderedStatsChars = today.Chars;
            _lastRenderedStatsWords = today.Words;

            long totWords, totChars;
            int activeDays;
            _stats.GetRangeTotals(_statsRange, out totWords, out totChars, out activeDays);

            if (_statsRange == StatsRange.Daily)
            {
                _wordsCard.Title = "Words today";
                _charsCard.Title = "Characters today";
                DailyStatEntry yest = _stats.GetYesterday();
                _todayWordsSubLbl.Text = yest.Words > 0
                    ? string.Format("vs {0:N0} yesterday", yest.Words)
                    : DailyStats.FormatFriendlyDate(today.DateKey);
            }
            else if (_statsRange == StatsRange.Weekly)
            {
                _wordsCard.Title = "Words · 7 days";
                _charsCard.Title = "Characters · 7 days";
                long avgDay = activeDays > 0 ? (totWords / activeDays) : 0;
                _todayWordsSubLbl.Text = activeDays > 0
                    ? string.Format("{0:N0}/day across {1} active {2}", avgDay, activeDays, activeDays == 1 ? "day" : "days")
                    : "Last 7 calendar days";
            }
            else
            {
                _wordsCard.Title = "Words · 30 days";
                _charsCard.Title = "Characters · 30 days";
                long avgDay = activeDays > 0 ? (totWords / activeDays) : 0;
                _todayWordsSubLbl.Text = activeDays > 0
                    ? string.Format("{0:N0}/day across {1} active {2}", avgDay, activeDays, activeDays == 1 ? "day" : "days")
                    : "Last 30 calendar days";
            }
            _wordsCard.Invalidate();
            _charsCard.Invalidate();

            _todayWordsValLbl.Text = totWords.ToString("N0");
            _todayCharsValLbl.Text = totChars.ToString("N0");
            double avgCpw = totWords > 0 ? ((double)totChars / totWords) : 0.0;
            _todayCharsSubLbl.Text = totWords > 0
                ? string.Format("{0:0.0} chars per word", avgCpw)
                : "Text fields only · zero logging";

            if (_recordsList != null)
            {
                _recordsList.SetEntries(_stats.GetRecordsForRange(_statsRange));
            }
            if (_statsChart != null)
            {
                _statsChart.SetData(_stats.GetSeries(_statsRange), _statsRange, _statsChartShowChars);
            }
            if (_chartReadoutLbl != null && force)
            {
                _chartReadoutLbl.ForeColor = UiPalette.TextMuted;
                _chartReadoutLbl.Text = FormatDefaultChartSubtitle(_statsRange);
            }
        }

        // ============================================================
        // TAB 5: POSITION AND APP
        // ============================================================
        private Panel BuildPositionTab(int left, int top, int width, int height)
        {
            Panel page = CreatePage(left, top, width, height);

            // Group 1: Cursor placement (y=0, h=208)
            var posGroup = new RuledGroup
            {
                Left = 0, Top = 0, Width = width, Height = 208,
                Title = "Cursor placement",
                DividerYs = new[] { 68, 102, 136, 170 }
            };

            var anchorSeg = new SegmentedControl
            {
                Left = 16, Top = 34, Width = width - 32, Height = 26,
                Items = new[] { "Right", "Above-right", "Below-right", "Left", "Above", "Below" }
            };
            anchorSeg.SelectedIndexChanged += delegate
            {
                _settings.Position = (PillPosition)anchorSeg.SelectedIndex;
                _settings.NotifyChanged(); _settings.Save();
            };
            _syncActions.Add(() => anchorSeg.SetSelectedSilent((int)_settings.Position));
            posGroup.Controls.Add(anchorSeg);

            AddSliderRow(posGroup, "Horizontal offset", 74, -20, 48, 1,
                () => _settings.OffsetX,
                v => { _settings.OffsetX = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + " px");

            AddSliderRow(posGroup, "Vertical offset", 108, -32, 32, 1,
                () => _settings.OffsetY,
                v => { _settings.OffsetY = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) + " px");

            AddSliderRow(posGroup, "Follow smoothness", 142, 0, 100, 5,
                () => _settings.FollowSmoothness,
                v => { _settings.FollowSmoothness = (int)Math.Round(v); _settings.NotifyChanged(); _settings.Save(); },
                v => ((int)Math.Round(v)) == 0 ? "Instant" : ((int)Math.Round(v)) + "%");

            AddToggleRow(posGroup, "Follow mouse if caret hidden", null, 180,
                () => _settings.FallbackToMouse,
                b => { _settings.FallbackToMouse = b; _settings.NotifyChanged(); _settings.Save(); });

            page.Controls.Add(posGroup);

            // Group 2: Application & Updates (y=218, h=158 -> ends at 376)
            var appGroup = new RuledGroup
            {
                Left = 0, Top = 218, Width = width, Height = 158,
                Title = "Application and updates",
                DividerYs = new[] { 68, 106 }
            };

            AddTwoToggleRow(appGroup, 38,
                "Start with Windows",
                () => AppSettings.IsStartWithWindowsEnabled(),
                b => AppSettings.SetStartWithWindows(b, Application.ExecutablePath),
                "Start minimized",
                () => _settings.StartMinimized,
                b => { _settings.StartMinimized = b; _settings.Save(); });

            AddToggleRow(appGroup, "Automatic updates", null, 78,
                () => _settings.AutoUpdateEnabled,
                b =>
                {
                    _settings.AutoUpdateEnabled = b;
                    _settings.Save();
                    if (b && _updater != null) _updater.CheckInBackground(true);
                });

            _updateStatusLbl = new Label
            {
                Text = "Current version · " + AutoUpdater.CurrentVersionTag,
                Font = new Font("Segoe UI", 8.5f),
                ForeColor = UiPalette.TextSecondary,
                Left = 16, Top = 123, Width = width - 196, Height = 20,
                AutoEllipsis = true
            };
            _updateStatusLbl.Click += delegate
            {
                if (_updater != null && _updater.Status == UpdateStatus.ReadyToRestart)
                    _updater.ApplyUpdateAndRestart(_exitCallback);
            };
            appGroup.Controls.Add(_updateStatusLbl);

            _checkUpdateBtn = new FlatButton
            {
                Left = width - 172, Top = 117, Width = 156, Height = 28,
                Text = "Check for update",
                ForeColor = UiPalette.TextPrimary,
                HoverForeColor = UiPalette.Accent,
                Radius = 7
            };
            _checkUpdateBtn.Click += delegate
            {
                if (_updater == null) return;
                if (_updater.Status == UpdateStatus.ReadyToRestart)
                    _updater.ApplyUpdateAndRestart(_exitCallback);
                else
                    _updater.CheckInBackground(true);
            };
            appGroup.Controls.Add(_checkUpdateBtn);

            page.Controls.Add(appGroup);

            // Group 3: About TashinsMotion + Social links (y=386, h=58 -> ends at 444 <= 448)
            var aboutGroup = new RuledGroup
            {
                Left = 0, Top = 386, Width = width, Height = 58,
                Title = ""
            };
            var madeLbl = new Label
            {
                Text = "Made by " + BrandName,
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                ForeColor = UiPalette.TextPrimary,
                Left = 16, Top = 11, AutoSize = true
            };
            var linkSub = new Label
            {
                Text = "linktr.ee/tashinsmotion",
                Font = new Font("Consolas", 8.2f),
                ForeColor = UiPalette.TextMuted,
                Left = 16, Top = 31, AutoSize = true,
                Cursor = Cursors.Hand
            };
            linkSub.MouseEnter += delegate { linkSub.ForeColor = UiPalette.Accent; };
            linkSub.MouseLeave += delegate { linkSub.ForeColor = UiPalette.TextMuted; };
            linkSub.Click += delegate { OpenUrl(LinktreeUrl); };
            aboutGroup.Controls.Add(madeLbl);
            aboutGroup.Controls.Add(linkSub);

            var linktreeBtn = new FlatButton
            {
                Left = width - 314, Top = 14, Width = 104, Height = 30,
                Text = "Linktree \u2197",
                ForeColor = UiPalette.Accent,
                HoverForeColor = UiPalette.AccentHover,
                Radius = 7
            };
            linktreeBtn.Click += delegate { OpenUrl(LinktreeUrl); };
            aboutGroup.Controls.Add(linktreeBtn);

            AddSocialRow(aboutGroup, width - 202, 14, 34, 30, 4);

            page.Controls.Add(aboutGroup);
            return page;
        }

        private void AddSocialRow(Control parent, int startX, int y, int btnW, int btnH, int gap)
        {
            var items = new Tuple<SocialIconKind, string, string>[] {
                Tuple.Create(SocialIconKind.Linktree, LinktreeUrl, "Linktree · linktr.ee/tashinsmotion"),
                Tuple.Create(SocialIconKind.YouTube, YouTubeUrl, "YouTube · @tashinsmotion"),
                Tuple.Create(SocialIconKind.Instagram, InstagramUrl, "Instagram · @tashinsmotion"),
                Tuple.Create(SocialIconKind.Facebook, FacebookUrl, "Facebook · facebook.com/tashinishrak"),
                Tuple.Create(SocialIconKind.Website, WebsiteUrl, "Website · tashinsmotion.framer.website")
            };

            for (int i = 0; i < items.Length; i++)
            {
                var btn = new SocialIconButton
                {
                    Left = startX + i * (btnW + gap),
                    Top = y,
                    Width = btnW,
                    Height = btnH,
                    Kind = items[i].Item1,
                    Url = items[i].Item2
                };
                _toolTip.SetToolTip(btn, items[i].Item3);
                parent.Controls.Add(btn);
            }
        }

        internal static void OpenUrl(string url)
        {
            try
            {
                Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
            }
            catch { }
        }

        // ============================================================
        // ALIGNED ROW HELPERS (4px grid, quiet tabular mono values)
        // ============================================================
        private Label AddSliderRow(
            Control parent, string label, int y,
            double min, double max, double step,
            Func<double> getter, Action<double> setter, Func<double, string> formatter)
        {
            var lbl = new Label
            {
                Text = label,
                ForeColor = UiPalette.TextPrimary,
                Font = new Font("Segoe UI", 9.0f),
                Left = 16, Top = y + 3, Width = 164, Height = 18
            };
            var valLbl = new Label
            {
                ForeColor = UiPalette.TextSecondary,
                Font = new Font("Consolas", 8.8f),
                TextAlign = ContentAlignment.MiddleRight,
                Left = parent.Width - 116, Top = y + 2, Width = 100, Height = 20
            };
            var slider = new ModernSlider
            {
                Left = 188, Top = y, Width = parent.Width - 312, Height = 24,
                Minimum = min, Maximum = max, Step = step
            };
            slider.ValueChanged += delegate
            {
                setter(slider.Value);
                valLbl.Text = formatter(slider.Value);
            };
            _syncActions.Add(() =>
            {
                double v = getter();
                slider.SetValueSilent(v);
                valLbl.Text = formatter(v);
            });

            parent.Controls.Add(lbl);
            parent.Controls.Add(slider);
            parent.Controls.Add(valLbl);
            return valLbl;
        }

        private void AddCompactHalfSlider(
            Control parent, string label, int x, int y, int width,
            double min, double max, double step,
            Func<double> getter, Action<double> setter, Func<double, string> formatter)
        {
            var lbl = new Label
            {
                Text = label,
                ForeColor = UiPalette.TextSecondary,
                Font = new Font("Segoe UI", 8.5f),
                Left = x, Top = y + 3, Width = 52, Height = 18
            };
            var valLbl = new Label
            {
                ForeColor = UiPalette.TextSecondary,
                Font = new Font("Consolas", 8.5f),
                TextAlign = ContentAlignment.MiddleRight,
                Left = x + width - 56, Top = y + 2, Width = 56, Height = 20
            };
            var slider = new ModernSlider
            {
                Left = x + 56, Top = y, Width = width - 116, Height = 24,
                Minimum = min, Maximum = max, Step = step
            };
            slider.ValueChanged += delegate
            {
                setter(slider.Value);
                valLbl.Text = formatter(slider.Value);
            };
            _syncActions.Add(() =>
            {
                double v = getter();
                slider.SetValueSilent(v);
                valLbl.Text = formatter(v);
            });
            parent.Controls.Add(lbl);
            parent.Controls.Add(slider);
            parent.Controls.Add(valLbl);
        }

        private void AddToggleRow(
            Control parent, string label, string subtitle, int y,
            Func<bool> getter, Action<bool> setter)
        {
            var lbl = new Label
            {
                Text = label,
                ForeColor = UiPalette.TextPrimary,
                Font = new Font("Segoe UI", 9.0f),
                Left = 16, Top = y, AutoSize = true
            };
            if (!string.IsNullOrEmpty(subtitle))
            {
                var sub = new Label
                {
                    Text = subtitle,
                    ForeColor = UiPalette.TextMuted,
                    Font = new Font("Segoe UI", 8.0f),
                    Left = 16, Top = y + 18, AutoSize = true
                };
                parent.Controls.Add(sub);
            }
            var toggle = new ModernToggle
            {
                Left = parent.Width - 52, Top = string.IsNullOrEmpty(subtitle) ? y : y + 6
            };
            toggle.CheckedChanged += delegate { setter(toggle.Checked); };
            _syncActions.Add(() => toggle.SetCheckedSilent(getter()));

            parent.Controls.Add(lbl);
            parent.Controls.Add(toggle);
        }

        private void AddTwoToggleRow(
            Control parent, int y,
            string label1, Func<bool> get1, Action<bool> set1,
            string label2, Func<bool> get2, Action<bool> set2)
        {
            int half = parent.Width / 2;
            var l1 = new Label { Text = label1, ForeColor = UiPalette.TextPrimary, Left = 16, Top = y + 2, AutoSize = true };
            var t1 = new ModernToggle { Left = half - 52, Top = y };
            t1.CheckedChanged += delegate { set1(t1.Checked); };
            _syncActions.Add(() => t1.SetCheckedSilent(get1()));

            var l2 = new Label { Text = label2, ForeColor = UiPalette.TextPrimary, Left = half + 16, Top = y + 2, AutoSize = true };
            var t2 = new ModernToggle { Left = parent.Width - 52, Top = y };
            t2.CheckedChanged += delegate { set2(t2.Checked); };
            _syncActions.Add(() => t2.SetCheckedSilent(get2()));

            parent.Controls.Add(l1); parent.Controls.Add(t1);
            parent.Controls.Add(l2); parent.Controls.Add(t2);
        }

        private void AddInlineColorChip(
            Control parent, string label, int x, int y, int w,
            Func<Color> getter, Action<Color> setter)
        {
            var lbl = new Label
            {
                Text = label,
                ForeColor = UiPalette.TextMuted,
                Font = new Font("Segoe UI", 8.0f),
                Left = x, Top = y, AutoSize = true
            };
            var chip = new ColorPickerChip
            {
                Left = x, Top = y + 16, Width = w, Height = 28
            };
            chip.ColorChanged += delegate { setter(chip.SelectedColor); };
            _syncActions.Add(() => chip.SetColorSilent(getter()));

            parent.Controls.Add(lbl);
            parent.Controls.Add(chip);
        }

        private void AddCompactLabeledChip(
            Control parent, string label, int x, int y, int w,
            Func<Color> getter, Action<Color> setter)
        {
            var lbl = new Label
            {
                Text = label,
                ForeColor = UiPalette.TextMuted,
                Font = new Font("Segoe UI", 8.2f),
                Left = x, Top = y + 6, Width = 48, Height = 16
            };
            var chip = new ColorPickerChip
            {
                Left = x + 50, Top = y, Width = w - 50, Height = 26
            };
            chip.ColorChanged += delegate { setter(chip.SelectedColor); };
            _syncActions.Add(() => chip.SetColorSilent(getter()));

            parent.Controls.Add(lbl);
            parent.Controls.Add(chip);
        }

        private static string FormatRadius(int radius, int pillHeight)
        {
            if (radius <= 0) return "0 px (Sq)";
            if (radius >= pillHeight / 2) return radius + " px (Pill)";
            return radius + " px";
        }

        private static string FormatMinChars(int chars, int charsPerWord)
        {
            double words = chars / (double)Math.Max(1, charsPerWord);
            return string.Format("{0} ch ({1:0.0}w)", chars, words);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _settings.Changed -= OnSettingsChanged;
                _previewTimer.Stop();
                _previewTimer.Dispose();
                _toolTip.Dispose();
            }
            base.Dispose(disposing);
        }

        /// <summary>
        /// The product moment: a realistic live typing stage (Paper / Code / Glass)
        /// rendering the actual pill with real Gaussian frosted backdrop blur from the stage pixels underneath.
        /// </summary>
        private sealed class LiveStageControl : Control
        {
            private readonly AppSettings _settings;
            private readonly Stopwatch _stageClock = Stopwatch.StartNew();
            private StageBackdrop _backdrop = StageBackdrop.Paper;
            private int _wpm = 84;
            private bool _isLive = false;
            private string _typed = "";

            public StageBackdrop Backdrop
            {
                get { return _backdrop; }
                set { if (_backdrop != value) { _backdrop = value; Invalidate(); } }
            }

            public LiveStageControl(AppSettings settings)
            {
                _settings = settings;
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            }

            public void SetLiveState(int wpm, bool isLive)
            {
                if (_wpm != wpm || _isLive != isLive)
                {
                    _wpm = wpm;
                    _isLive = isLive;
                    Invalidate();
                }
            }

            public void SetTypedSnippet(string text)
            {
                string clean = text ?? "";
                if (clean.Length > 34) clean = clean.Substring(clean.Length - 34);
                if (_typed != clean)
                {
                    _typed = clean;
                    Invalidate();
                }
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                if (Width <= 4 || Height <= 4) return;

                // Render backdrop first to an offscreen bitmap so Glassmorphism blurs the REAL pixels behind the pill!
                using (var stageBmp = new Bitmap(Width, Height, PixelFormat.Format32bppArgb))
                using (Graphics g = Graphics.FromImage(stageBmp))
                {
                    g.SmoothingMode = SmoothingMode.HighQuality;
                    g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

                    int caretX, caretY, caretH;
                    DrawStageScene(g, out caretX, out caretY, out caretH);

                    Size pillLogical;
                    int shadowPad;
                    PillOverlay.MeasurePillMetrics(_wpm, 1.0f, _settings, out pillLogical, out shadowPad);

                    // Compute pill placement honoring position + X/Y offset + live >100 WPM shake
                    int pillX, pillY;
                    ComputePreviewPillPos(caretX, caretY, caretH, pillLogical, out pillX, out pillY);

                    double shakeEnv = PillOverlay.ComputeTargetShakeStrength(_wpm, true, _settings);
                    if (shakeEnv > 0.0)
                    {
                        double sdx, sdy;
                        PillOverlay.ComputeShakeOffset(_stageClock.Elapsed.TotalSeconds, shakeEnv, 1.0f, _settings.ShakeIntensityPercent, out sdx, out sdy);
                        pillX = Math.Max(4, Math.Min(Width - pillLogical.Width - 4, pillX + (int)Math.Round(sdx)));
                        pillY = Math.Max(4, Math.Min(Height - pillLogical.Height - 4, pillY + (int)Math.Round(sdy)));
                    }

                    Bitmap paddedBackdrop = null;
                    if (_settings.GlassEnabled)
                    {
                        int margin = Math.Max(4, _settings.GlassBlurRadius);
                        int capW = pillLogical.Width + margin * 2;
                        int capH = pillLogical.Height + margin * 2;
                        paddedBackdrop = new Bitmap(capW, capH, PixelFormat.Format32bppArgb);
                        using (Graphics bg = Graphics.FromImage(paddedBackdrop))
                        {
                            // Clamp-edge copy of the stage canvas directly beneath the pill
                            for (int dy = 0; dy < capH; dy++)
                            {
                                int sy = Math.Max(0, Math.Min(Height - 1, pillY - margin + dy));
                                int sx = Math.Max(0, pillX - margin);
                                int copyW = Math.Min(Width - sx, capW);
                                if (copyW > 0)
                                    bg.DrawImage(stageBmp, new Rectangle(Math.Max(0, margin - pillX), dy, copyW, 1), sx, sy, copyW, 1, GraphicsUnit.Pixel);
                            }
                        }
                    }

                    try
                    {
                        using (Bitmap pillBmp = PillOverlay.CreatePillBitmap(_wpm, 1.0f, _settings, paddedBackdrop, out pillLogical, out shadowPad))
                        using (var imgAttr = new ImageAttributes())
                        {
                            float opacity = Math.Max(0.25f, Math.Min(1.0f, _settings.OpacityPercent / 100f));
                            var cm = new ColorMatrix { Matrix33 = opacity };
                            imgAttr.SetColorMatrix(cm);

                            g.DrawImage(
                                pillBmp,
                                new Rectangle(pillX - shadowPad, pillY - shadowPad, pillBmp.Width, pillBmp.Height),
                                0, 0, pillBmp.Width, pillBmp.Height,
                                GraphicsUnit.Pixel,
                                imgAttr);
                        }
                    }
                    finally
                    {
                        if (paddedBackdrop != null) paddedBackdrop.Dispose();
                    }

                    // Quiet live indicator badge in top-right corner of stage
                    DrawStageBadge(g);

                    // Clip top two corners to match outer 12px stage card radius
                    e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                    using (GraphicsPath topClip = CreateTopRoundedPath(new RectangleF(0, 0, Width, Height), 11f))
                    {
                        e.Graphics.SetClip(topClip);
                        e.Graphics.DrawImageUnscaled(stageBmp, 0, 0);
                        e.Graphics.ResetClip();
                    }
                }
            }

            private void DrawStageScene(Graphics g, out int caretX, out int caretY, out int caretH)
            {
                caretH = 20;
                caretY = (Height - caretH) / 2;

                if (_backdrop == StageBackdrop.Paper)
                {
                    g.Clear(Color.FromArgb(245, 242, 234));
                    using (var rule = new Pen(Color.FromArgb(16, 31, 27, 22), 1f))
                    {
                        g.DrawLine(rule, 0, 22, Width, 22);
                        g.DrawLine(rule, 0, 72, Width, 72);
                    }
                    string sample = string.IsNullOrEmpty(_typed) ? "The quiet rhythm of keys finds its pace" : _typed;
                    using (var f = new Font("Georgia", 11.5f))
                    using (var metaFont = new Font("Segoe UI", 7.8f))
                    using (var tb = new SolidBrush(Color.FromArgb(31, 27, 22)))
                    using (var muted = new SolidBrush(Color.FromArgb(150, 142, 132)))
                    {
                        g.DrawString("Draft · Paragraph 2", metaFont, muted, 24, 6);
                        SizeF sz = g.MeasureString(sample, f);
                        int ty = (int)Math.Round((Height - sz.Height) / 2f);
                        g.DrawString(sample, f, tb, 24, ty);
                        caretX = Math.Min(Width - 110, 24 + (int)Math.Ceiling(sz.Width) - 2);
                    }
                    using (var cb = new SolidBrush(Color.FromArgb(31, 27, 22)))
                        g.FillRectangle(cb, caretX, caretY, 2, caretH);
                }
                else if (_backdrop == StageBackdrop.Code)
                {
                    g.Clear(Color.FromArgb(22, 22, 24));
                    using (var gutter = new SolidBrush(Color.FromArgb(18, 18, 20)))
                        g.FillRectangle(gutter, 0, 0, 44, Height);
                    using (var sep = new Pen(UiPalette.HairlineSoft, 1f))
                        g.DrawLine(sep, 44, 0, 44, Height);

                    using (var mf = new Font("Consolas", 10.5f))
                    using (var gCol = new SolidBrush(Color.FromArgb(78, 78, 86)))
                    using (var accentBrush = new SolidBrush(UiPalette.Accent))
                    using (var dim = new SolidBrush(Color.FromArgb(100, 100, 108)))
                    using (var main = new SolidBrush(Color.FromArgb(232, 232, 236)))
                    {
                        g.DrawString("14", mf, gCol, 14, 14);
                        g.DrawString("15", mf, accentBrush, 14, 38);
                        g.DrawString("16", mf, gCol, 14, 62);

                        g.DrawString("// rolling five-second typing cadence", mf, dim, 58, 14);
                        string line = string.IsNullOrEmpty(_typed) ? "const pace = measure(keys);" : _typed;
                        g.DrawString(line, mf, main, 58, 38);
                        g.DrawString("return Math.round(pace);", mf, dim, 58, 62);

                        SizeF sz = g.MeasureString(line, mf);
                        caretX = Math.Min(Width - 110, 58 + (int)Math.Ceiling(sz.Width) - 3);
                        caretY = 38;
                        caretH = 18;
                    }
                    using (var cb = new SolidBrush(UiPalette.Accent))
                        g.FillRectangle(cb, caretX, caretY, 2, caretH);
                }
                else
                {
                    // Vivid multi-stop luminous gradient backdrop so frosted glass blur, vibrancy & tint pop unmistakably!
                    using (var baseGrad = new LinearGradientBrush(new Rectangle(0, 0, Width, Height), Color.Black, Color.White, 12f))
                    {
                        var blend = new ColorBlend
                        {
                            Colors = new[] {
                                Color.FromArgb(24, 20, 44),
                                Color.FromArgb(124, 52, 138),
                                Color.FromArgb(236, 122, 72),
                                Color.FromArgb(248, 198, 92),
                                Color.FromArgb(52, 196, 178),
                                Color.FromArgb(32, 92, 178)
                            },
                            Positions = new[] { 0.0f, 0.24f, 0.48f, 0.64f, 0.82f, 1.0f }
                        };
                        baseGrad.InterpolationColors = blend;
                        g.FillRectangle(baseGrad, 0, 0, Width, Height);
                    }

                    // Smooth luminous diagonal color waves crossing right behind the floating pill so Gaussian blur reads clearly
                    using (var wave1 = new LinearGradientBrush(new Rectangle(220, 0, 260, Height),
                        Color.FromArgb(220, 255, 242, 210), Color.FromArgb(0, 255, 190, 120), 65f))
                    using (var wave2 = new LinearGradientBrush(new Rectangle(310, 0, 220, Height),
                        Color.FromArgb(190, 64, 24, 118), Color.FromArgb(0, 24, 118, 180), -35f))
                    {
                        var ribbon = new GraphicsPath();
                        ribbon.AddBezier(240, Height + 8, 305, 12, 370, 74, 470, -8);
                        using (var ribbonPen = new Pen(wave1, 22f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                            g.DrawPath(ribbonPen, ribbon);

                        var ribbon2 = new GraphicsPath();
                        ribbon2.AddBezier(290, -10, 345, 58, 415, 22, 520, Height + 10);
                        using (var ribbonPen2 = new Pen(wave2, 16f) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                            g.DrawPath(ribbonPen2, ribbon2);
                    }

                    // Subtle dark scrim on left so preview caption stays legible while right gradient stays vivid
                    using (var leftScrim = new LinearGradientBrush(new Rectangle(0, 0, 280, Height),
                        Color.FromArgb(145, 12, 12, 18), Color.FromArgb(0, 12, 12, 18), 0f))
                    {
                        leftScrim.WrapMode = WrapMode.TileFlipXY;
                        g.FillRectangle(leftScrim, 0, 0, 276, Height);
                    }

                    string line = string.IsNullOrEmpty(_typed) ? "Frosted gradient preview" : _typed;
                    using (var f = new Font("Segoe UI", 11.0f))
                    using (var tb = new SolidBrush(Color.FromArgb(248, 248, 252)))
                    {
                        SizeF sz = g.MeasureString(line, f);
                        int ty = (int)Math.Round((Height - sz.Height) / 2f);
                        g.DrawString(line, f, tb, 28, ty);
                        caretX = Math.Min(Width - 140, Math.Max(318, 28 + (int)Math.Ceiling(sz.Width) + 12));
                    }
                    using (var cb = new SolidBrush(Color.White))
                        g.FillRectangle(cb, caretX, caretY, 2, caretH);
                }
            }

            private void ComputePreviewPillPos(int caretX, int caretY, int caretH, Size pillLogical, out int px, out int py)
            {
                int cy = caretY + caretH / 2;
                int ox = _settings.OffsetX;
                int oy = _settings.OffsetY;

                switch (_settings.Position)
                {
                    case PillPosition.AboveRight:
                        px = caretX + 2 + ox;
                        py = caretY - pillLogical.Height - 6 + oy;
                        break;
                    case PillPosition.BelowRight:
                        px = caretX + 2 + ox;
                        py = caretY + caretH + 6 + oy;
                        break;
                    case PillPosition.Left:
                        px = caretX - pillLogical.Width - ox;
                        py = cy - pillLogical.Height / 2 + oy;
                        break;
                    case PillPosition.Above:
                        px = caretX + 1 - pillLogical.Width / 2 + ox;
                        py = caretY - pillLogical.Height - 6 + oy;
                        break;
                    case PillPosition.Below:
                        px = caretX + 1 - pillLogical.Width / 2 + ox;
                        py = caretY + caretH + 6 + oy;
                        break;
                    case PillPosition.Right:
                    default:
                        px = caretX + 2 + ox;
                        py = cy - pillLogical.Height / 2 + oy;
                        break;
                }

                // Keep pill cleanly inside the stage frame
                px = Math.Max(8, Math.Min(Width - pillLogical.Width - 8, px));
                py = Math.Max(6, Math.Min(Height - pillLogical.Height - 6, py));
            }

            private void DrawStageBadge(Graphics g)
            {
                string tag = _isLive ? ("Live  " + _wpm) : "Preview";
                bool lightBg = (_backdrop == StageBackdrop.Paper);
                Color fg = _isLive
                    ? (lightBg ? Color.FromArgb(148, 92, 18) : UiPalette.Accent)
                    : (lightBg ? Color.FromArgb(128, 120, 110) : Color.FromArgb(156, 158, 166));
                using (var f = new Font("Consolas", 8.0f))
                using (var b = new SolidBrush(fg))
                using (var sf = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Near })
                {
                    g.DrawString(tag, f, b, new RectangleF(0, 8, Width - 12, 16), sf);
                }
            }

            private static GraphicsPath CreateTopRoundedPath(RectangleF r, float rad)
            {
                float d = rad * 2f;
                var p = new GraphicsPath();
                p.AddArc(r.X, r.Y, d, d, 180, 90);
                p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
                p.AddLine(r.Right, r.Bottom, r.X, r.Bottom);
                p.CloseFigure();
                return p;
            }
        }
    }
}
