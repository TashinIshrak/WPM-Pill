using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace LiveWPM
{
    internal static class Program
    {
        private const string MutexName = "Local\\WPMPill_SingleInstance_v1";
        private const string ShowEventName = "Local\\WPMPill_ShowSettings_v1";

        private static readonly IntPtr DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = new IntPtr(-4);

        [DllImport("user32.dll")]
        private static extern bool SetProcessDpiAwarenessContext(IntPtr value);

        [DllImport("shcore.dll")]
        private static extern int SetProcessDpiAwareness(int awareness);

        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [STAThread]
        private static void Main(string[] args)
        {
            EnablePerMonitorDpiAwareness();

            bool startMinimizedArg = false;
            if (args != null)
            {
                foreach (string a in args)
                {
                    if (string.Equals(a, "--minimized", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(a, "/minimized", StringComparison.OrdinalIgnoreCase))
                    {
                        startMinimizedArg = true;
                    }
                }
            }

            bool createdNew;
            using (var mutex = new Mutex(true, MutexName, out createdNew))
            {
                if (!createdNew)
                {
                    // Signal the running instance to pop up its Settings window!
                    try
                    {
                        using (EventWaitHandle showEvt = EventWaitHandle.OpenExisting(ShowEventName))
                            showEvt.Set();
                    }
                    catch { }
                    return;
                }

                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);

                using (var showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, ShowEventName))
                using (var app = new LiveWpmAppContext(showEvent, startMinimizedArg))
                {
                    Application.Run(app);
                }
            }
        }

        private static void EnablePerMonitorDpiAwareness()
        {
            try
            {
                if (SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2))
                    return;
            }
            catch { }

            try
            {
                if (SetProcessDpiAwareness(2) == 0)
                    return;
            }
            catch { }

            try
            {
                SetProcessDPIAware();
            }
            catch { }
        }
    }

    internal sealed class LiveWpmAppContext : ApplicationContext
    {
        private readonly AppSettings _settings;
        private readonly DailyStats _stats;
        private readonly AutoUpdater _updater;
        private readonly WpmTracker _wpm;
        private readonly CaretTracker _caret;
        private readonly PillOverlay _pill;
        private readonly NotifyIcon _tray;
        private readonly Icon _trayIcon;
        private readonly System.Windows.Forms.Timer _frameTimer;
        private readonly Stopwatch _frameClock = Stopwatch.StartNew();
        private readonly EventWaitHandle _showEvent;
        private readonly Thread _wakeListener;

        private volatile bool _exiting = false;
        private double _lastTickSeconds = 0.0;
        private int _lastLiveWpm = 0;
        private bool _highPrecisionActive = false;
        private bool _loopRunning = false;
        private bool _updateBalloonShown = false;
        private ToolStripMenuItem _pauseItem;
        private ToolStripMenuItem _restartUpdateItem;
        private SettingsForm _settingsForm;

        [DllImport("winmm.dll")]
        private static extern uint timeBeginPeriod(uint uPeriod);

        [DllImport("winmm.dll")]
        private static extern uint timeEndPeriod(uint uPeriod);

        [DllImport("kernel32.dll")]
        private static extern IntPtr GetCurrentProcess();

        [DllImport("kernel32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetProcessWorkingSetSize(IntPtr hProcess, IntPtr minSize, IntPtr maxSize);

        public LiveWpmAppContext(EventWaitHandle showEvent, bool startMinimizedArg)
        {
            _showEvent = showEvent;
            _settings = AppSettings.Load();
            _stats = DailyStats.Load();
            _updater = new AutoUpdater();
            _wpm = new WpmTracker(_settings);
            _wpm.Stats = _stats;
            _caret = new CaretTracker();
            _pill = new PillOverlay();
            _pill.EnsureHandleCreated();

            _updater.StateChanged += OnUpdaterStateChanged;
            _wpm.CanRecordTyping = () => _caret.IsTextInputFocused;
            _wpm.TypingActivity += OnTypingWake;
            _caret.TextFocusLost += OnTextFocusLost;
            _wpm.Start();
            _caret.Start();

            _trayIcon = CreateTrayIcon();
            _tray = new NotifyIcon
            {
                Icon = _trayIcon,
                Text = "WPMPill by TashinsMotion — Click for Settings",
                ContextMenuStrip = BuildTrayMenu(),
                Visible = true
            };
            _tray.MouseClick += delegate(object s, MouseEventArgs me)
            {
                if (me.Button == MouseButtons.Left)
                    ShowSettingsWindow();
            };
            _tray.DoubleClick += delegate { ShowSettingsWindow(); };
            _tray.BalloonTipClicked += delegate
            {
                if (_updater.Status == UpdateStatus.ReadyToRestart)
                    _updater.ApplyUpdateAndRestart(ExitApp);
                else
                    ShowSettingsWindow();
            };

            // Event-driven 120Hz animation timer: STOPPED completely when idle (0.00% idle CPU!)
            _frameTimer = new System.Windows.Forms.Timer { Interval = 8 };
            _frameTimer.Tick += OnFrameTick;

            // Pure OS kernel wait (zero periodic polling wakeups!)
            _wakeListener = new Thread(WakeListenerLoop) { IsBackground = true, Name = "WPMPill-Wake" };
            _wakeListener.Start();

            if (!startMinimizedArg && !_settings.StartMinimized)
            {
                ShowSettingsWindow();
            }
            else
            {
                TrimWorkingSet();
            }

            if (_settings.AutoUpdateEnabled)
            {
                _updater.CheckInBackground(true);
            }
        }

        private void OnTypingWake()
        {
            _caret.RequestRefresh();
            if (!_loopRunning && !_exiting)
            {
                _loopRunning = true;
                _lastTickSeconds = _frameClock.Elapsed.TotalSeconds;
                SetHighPrecisionMode(true);
                _caret.ActiveTracking = true;
                _frameTimer.Start();
            }
        }

        private void WakeListenerLoop()
        {
            while (!_exiting)
            {
                try
                {
                    // Pure blocking wait — wakes ONLY when second launch or Exit signals _showEvent!
                    _showEvent.WaitOne();
                    if (_exiting) break;
                    if (_pill.IsHandleCreated)
                        _pill.BeginInvoke((Action)ShowSettingsWindow);
                }
                catch
                {
                    break;
                }
            }
        }

        private void OnTextFocusLost()
        {
            // Clear typing buffer when focus leaves a text field (e.g. entering a game or clicking desktop)
            _wpm.Reset();
        }

        private void OnFrameTick(object sender, EventArgs e)
        {
            double now = _frameClock.Elapsed.TotalSeconds;
            double dt = now - _lastTickSeconds;
            _lastTickSeconds = now;
            if (dt <= 0.0 || dt > 0.12) dt = 0.008;

            bool shouldShow;
            int wpm;
            _wpm.Sample(dt, out shouldShow, out wpm);
            _lastLiveWpm = shouldShow ? wpm : 0;

            CaretSample caret = shouldShow
                ? _caret.GetLatest(_settings.FallbackToMouse)
                : new CaretSample { HasCaret = false, IsTextInputFocused = false };

            if (!caret.IsTextInputFocused || !caret.HasCaret || (_settings.HideInPasswordFields && caret.IsPasswordField))
                shouldShow = false;

            _pill.UpdateState(shouldShow, wpm, _wpm.IsActivelyTyping, caret.Rect, caret.HasCaret, _settings, dt);

            bool active = shouldShow || _pill.IsAnimatingOrVisible || _wpm.IsActivelyTyping;
            if (!active)
            {
                // Completely stop 120Hz timer & caret worker when hidden -> true 0.00% idle CPU!
                _frameTimer.Stop();
                _loopRunning = false;
                _caret.ActiveTracking = false;
                SetHighPrecisionMode(false);
                _stats.SaveIfDirty();
            }
        }

        private void SetHighPrecisionMode(bool enable)
        {
            if (enable == _highPrecisionActive) return;
            _highPrecisionActive = enable;
            try
            {
                if (enable) timeBeginPeriod(1);
                else timeEndPeriod(1);
            }
            catch { }
        }

        private static void TrimWorkingSet()
        {
            try
            {
                GC.Collect(GC.MaxGeneration, GCCollectionMode.Optimized, false);
                SetProcessWorkingSetSize(GetCurrentProcess(), new IntPtr(-1), new IntPtr(-1));
            }
            catch { }
        }

        private void OnUpdaterStateChanged()
        {
            if (_exiting) return;
            Action apply = delegate
            {
                if (_exiting) return;
                bool ready = _updater.Status == UpdateStatus.ReadyToRestart;
                if (_restartUpdateItem != null)
                {
                    _restartUpdateItem.Visible = ready;
                    if (ready)
                        _restartUpdateItem.Text = "Restart to apply " + (_updater.LatestTag ?? "update");
                }
                if (ready && !_updateBalloonShown)
                {
                    _updateBalloonShown = true;
                    _tray.Text = "WPMPill updated to " + (_updater.LatestTag ?? "latest") + " — Click to restart";
                    try
                    {
                        _tray.ShowBalloonTip(
                            6000,
                            "WPMPill updated to " + (_updater.LatestTag ?? "latest"),
                            "This app has been updated. Click here to restart.",
                            ToolTipIcon.Info);
                    }
                    catch { }
                }
                if (_settingsForm != null && !_settingsForm.IsDisposed)
                    _settingsForm.UpdateStatusUi();
            };

            if (_pill.IsHandleCreated)
                _pill.BeginInvoke(apply);
        }

        private void ShowSettingsWindow()
        {
            if (_exiting) return;
            if (_settingsForm == null || _settingsForm.IsDisposed)
            {
                _settingsForm = new SettingsForm(
                    _settings,
                    _stats,
                    _updater,
                    _trayIcon,
                    TogglePause,
                    ExitApp,
                    () => _lastLiveWpm);
                // Dispose SettingsForm completely on close (rebuilt lazily in ~25ms when reopened)
                // to release all UI controls, GDI handles & RAM while running quietly in the tray!
                _settingsForm.FormClosed += delegate
                {
                    if (_settingsForm != null)
                    {
                        _settingsForm.Dispose();
                        _settingsForm = null;
                    }
                    TrimWorkingSet();
                };
            }
            if (!_settingsForm.Visible)
                _settingsForm.Show();
            if (_settingsForm.WindowState == FormWindowState.Minimized)
                _settingsForm.WindowState = FormWindowState.Normal;
            _settingsForm.Activate();
            _settingsForm.BringToFront();
        }

        private ContextMenuStrip BuildTrayMenu()
        {
            var menu = new ContextMenuStrip
            {
                Renderer = new DarkMenuRenderer(),
                ShowImageMargin = false
            };

            _restartUpdateItem = new ToolStripMenuItem("Restart to apply update", null, delegate
            {
                _updater.ApplyUpdateAndRestart(ExitApp);
            }) { Visible = false };
            _restartUpdateItem.Font = new Font(_restartUpdateItem.Font, FontStyle.Bold);
            _restartUpdateItem.ForeColor = UiPalette.Accent;
            menu.Items.Add(_restartUpdateItem);

            var openItem = new ToolStripMenuItem("Open Settings", null, delegate { ShowSettingsWindow(); });
            openItem.Font = new Font(openItem.Font, FontStyle.Bold);
            menu.Items.Add(openItem);
            menu.Items.Add(new ToolStripSeparator());

            _pauseItem = new ToolStripMenuItem("Pause", null, delegate { TogglePause(); });
            menu.Items.Add(_pauseItem);

            var checkUpdateItem = new ToolStripMenuItem("Check for update", null, delegate
            {
                _updater.CheckInBackground(true);
            });
            menu.Items.Add(checkUpdateItem);
            menu.Items.Add(new ToolStripSeparator());

            var brandItem = new ToolStripMenuItem("TashinsMotion · Linktree", null, delegate { SettingsForm.OpenUrl(SettingsForm.LinktreeUrl); });
            menu.Items.Add(brandItem);
            menu.Items.Add(new ToolStripSeparator());

            var exitItem = new ToolStripMenuItem("Quit WPMPill", null, delegate { ExitApp(); });
            menu.Items.Add(exitItem);

            return menu;
        }

        private void TogglePause()
        {
            _settings.Paused = !_settings.Paused;
            _wpm.Paused = _settings.Paused;
            _pauseItem.Checked = _settings.Paused;
            _pauseItem.Text = _settings.Paused ? "Resume" : "Pause";
            _tray.Text = _settings.Paused ? "WPMPill by TashinsMotion (Paused)" : "WPMPill by TashinsMotion — Click for Settings";
            if (_settingsForm != null && !_settingsForm.IsDisposed)
                _settingsForm.UpdatePauseBadge();
        }

        private void ExitApp()
        {
            _exiting = true;
            try { _showEvent.Set(); } catch { }
            _frameTimer.Stop();
            _tray.Visible = false;
            if (_settingsForm != null && !_settingsForm.IsDisposed)
            {
                _settingsForm.Dispose();
                _settingsForm = null;
            }
            ExitThread();
        }

        [DllImport("user32.dll")]
        private static extern bool DestroyIcon(IntPtr handle);

        private static Icon CreateTrayIcon()
        {
            using (var bmp = new Bitmap(32, 32))
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                g.Clear(Color.Transparent);

                var rect = new RectangleF(1, 5, 29, 21);
                using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, rect.Height / 2f))
                using (var fill = new SolidBrush(Color.FromArgb(255, 20, 20, 22)))
                using (var pen = new Pen(Color.FromArgb(225, 226, 164, 77), 1.6f))
                {
                    g.FillPath(fill, path);
                    g.DrawPath(pen, path);
                }

                using (var font = new Font("Segoe UI", 10.5f, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var brush = new SolidBrush(Color.White))
                using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                {
                    g.DrawString("84", font, brush, new RectangleF(1, 5, 29, 21), sf);
                }

                IntPtr hIcon = bmp.GetHicon();
                try
                {
                    return (Icon)Icon.FromHandle(hIcon).Clone();
                }
                finally
                {
                    DestroyIcon(hIcon);
                }
            }
        }

        protected override void Dispose(bool disposing)
        {
            _exiting = true;
            SetHighPrecisionMode(false);
            try { _showEvent.Set(); } catch { }
            if (disposing)
            {
                _frameTimer.Stop();
                _frameTimer.Dispose();
                _wpm.Dispose();
                _stats.SaveIfDirty();
                _caret.Dispose();
                _pill.Dispose();
                if (_settingsForm != null && !_settingsForm.IsDisposed) _settingsForm.Dispose();
                _tray.Visible = false;
                _tray.Dispose();
                _trayIcon.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
