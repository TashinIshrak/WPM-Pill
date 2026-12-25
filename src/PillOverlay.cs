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
    /// <summary>
    /// Borderless, click-through, focus-safe floating layered pill displaying only the WPM number.
    /// Supports both crisp matte surfaces and true live behind-the-pill Gaussian blur glassmorphism
    /// via WDA_EXCLUDEFROMCAPTURE + fast 3-pass separable blur + vibrancy + specular top rim.
    /// </summary>
    internal sealed class PillOverlay : Form
    {
        private const int WS_POPUP = unchecked((int)0x80000000);
        private const int WS_EX_LAYERED = 0x00080000;
        private const int WS_EX_TRANSPARENT = 0x00000020;
        private const int WS_EX_TOPMOST = 0x00000008;
        private const int WS_EX_TOOLWINDOW = 0x00000080;
        private const int WS_EX_NOACTIVATE = 0x08000000;

        private const int WM_NCHITTEST = 0x0084;
        private const int WM_MOUSEACTIVATE = 0x0021;
        private const int HTTRANSPARENT = -1;
        private const int MA_NOACTIVATE = 3;

        private const int ULW_ALPHA = 0x02;
        private const byte AC_SRC_OVER = 0x00;
        private const byte AC_SRC_ALPHA = 0x01;
        private const int SW_HIDE = 0;
        private const uint WDA_EXCLUDEFROMCAPTURE = 0x00000011;
        private const int SRCCOPY = 0x00CC0020;

        private static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
        private const uint SWP_NOSIZE = 0x0001;
        private const uint SWP_NOMOVE = 0x0002;
        private const uint SWP_NOACTIVATE = 0x0010;
        private const uint SWP_SHOWWINDOW = 0x0040;
        private const uint SWP_NOOWNERZORDER = 0x0200;

        private const uint MONITOR_DEFAULTTONEAREST = 2;
        private const int MDT_EFFECTIVE_DPI = 0;

        [StructLayout(LayoutKind.Sequential)]
        private struct POINT
        {
            public int X;
            public int Y;
            public POINT(int x, int y) { X = x; Y = y; }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct SIZE
        {
            public int cx;
            public int cy;
            public SIZE(int w, int h) { cx = w; cy = h; }
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct RECT
        {
            public int Left, Top, Right, Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MONITORINFO
        {
            public int cbSize;
            public RECT rcMonitor;
            public RECT rcWork;
            public uint dwFlags;
        }

        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct BLENDFUNCTION
        {
            public byte BlendOp;
            public byte BlendFlags;
            public byte SourceConstantAlpha;
            public byte AlphaFormat;
        }

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UpdateLayeredWindow(
            IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize,
            IntPtr hdcSrc, ref POINT pptSrc, uint crKey, ref BLENDFUNCTION pblend, uint dwFlags);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint dwAffinity);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetWindowPos(
            IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

        [DllImport("user32.dll")]
        private static extern IntPtr GetDC(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateCompatibleDC(IntPtr hDC);

        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateCompatibleBitmap(IntPtr hDC, int nWidth, int nHeight);

        [DllImport("gdi32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool BitBlt(
            IntPtr hdcDest, int xDest, int yDest, int width, int height,
            IntPtr hdcSrc, int xSrc, int ySrc, int rop);

        [DllImport("gdi32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool DeleteDC(IntPtr hdc);

        [DllImport("gdi32.dll")]
        private static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);

        [DllImport("gdi32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool DeleteObject(IntPtr hObject);

        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromPoint(POINT pt, uint dwFlags);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFO lpmi);

        [DllImport("shcore.dll")]
        private static extern int GetDpiForMonitor(IntPtr hmonitor, int dpiType, out uint dpiX, out uint dpiY);

        private Bitmap _surface;
        private IntPtr _cachedHBitmap = IntPtr.Zero;
        private int _renderedWpm = -1;
        private float _renderedScale = -1f;
        private int _renderedVisualVersion = -1;
        private int _measuredWpm = -1;
        private float _measuredScale = -1f;
        private int _measuredVisualVersion = -1;
        private int _shadowPad = 6;
        private Size _pillLogicalSize;

        // Critically damped 2D spring state (continuous velocity -> silky caret gliding)
        private bool _hasPos = false;
        private double _curX;
        private double _curY;
        private double _velX;
        private double _velY;
        private double _opacity = 0.0;
        private bool _isShown = false;
        private bool _affinityExcluded = false;

        // High-speed (>100 WPM) shake animation state
        private double _shakeEnvelope = 0.0;
        private readonly Stopwatch _animClock = Stopwatch.StartNew();

        // Fast move-only tracking (skip redundant DWM surface uploads when only position changes)
        private bool _surfaceDirty = true;
        private int _lastPushedX = int.MinValue;
        private int _lastPushedY = int.MinValue;
        private byte _lastPushedAlpha = 0;

        // Glass live backdrop throttle state
        private double _lastGlassSampleTime = -10.0;
        private int _lastGlassX = int.MinValue;
        private int _lastGlassY = int.MinValue;

        public bool IsAnimatingOrVisible
        {
            get { return _isShown || _opacity > 0.005; }
        }

        public PillOverlay()
        {
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            TopMost = true;
            Size = new Size(1, 1);
            Location = new Point(-10000, -10000);
        }

        protected override bool ShowWithoutActivation
        {
            get { return true; }
        }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.Style = WS_POPUP;
                cp.ExStyle |= WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
                return cp;
            }
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_NCHITTEST)
            {
                m.Result = new IntPtr(HTTRANSPARENT);
                return;
            }
            if (m.Msg == WM_MOUSEACTIVATE)
            {
                m.Result = new IntPtr(MA_NOACTIVATE);
                return;
            }
            base.WndProc(ref m);
        }

        public void EnsureHandleCreated()
        {
            if (!IsHandleCreated)
            {
                CreateHandle();
            }
            if (!_affinityExcluded && IsHandleCreated)
            {
                try
                {
                    _affinityExcluded = SetWindowDisplayAffinity(Handle, WDA_EXCLUDEFROMCAPTURE);
                }
                catch
                {
                    _affinityExcluded = false;
                }
            }
        }

        /// <summary>
        /// Updates overlay position (critically damped 2D spring), >100 WPM shake, opacity,
        /// live glass backdrop, and WPM bitmap smoothly at up to 120Hz.
        /// </summary>
        public void UpdateState(
            bool visibleTarget,
            int wpm,
            bool isActivelyTyping,
            Rectangle caretRect,
            bool hasCaret,
            AppSettings settings,
            double dtSeconds)
        {
            double maxOpacity = Math.Max(0.25, Math.Min(1.0, settings.OpacityPercent / 100.0));
            double targetOpacity = (visibleTarget && hasCaret && wpm > 0) ? maxOpacity : 0.0;

            double fadeOutDur = Math.Max(0.08, settings.FadeOutSeconds);
            double fadeRate = targetOpacity > _opacity ? 16.0 : (3.4 / fadeOutDur);
            _opacity += (targetOpacity - _opacity) * (1.0 - Math.Exp(-dtSeconds * fadeRate));
            if (Math.Abs(_opacity - targetOpacity) < 0.006)
                _opacity = targetOpacity;

            if (_opacity <= 0.005)
            {
                if (_isShown)
                {
                    if (IsHandleCreated)
                        ShowWindow(Handle, SW_HIDE);
                    _isShown = false;
                    _hasPos = false;
                    _velX = 0.0;
                    _velY = 0.0;
                    _shakeEnvelope = 0.0;
                    _lastPushedX = int.MinValue;
                    _lastPushedY = int.MinValue;
                    _lastPushedAlpha = 0;
                }
                return;
            }

            EnsureHandleCreated();
            float scale = hasCaret ? GetScaleForPoint(caretRect.Left, caretRect.Top) : 1.0f;
            int displayNumber = wpm > 0 ? wpm : Math.Max(1, _renderedWpm);

            // Cache pill metrics so zero GDI objects are allocated on unchanged frames
            if (_measuredWpm != displayNumber ||
                Math.Abs(_measuredScale - scale) > 0.02f ||
                _measuredVisualVersion != settings.VisualVersion)
            {
                Size measuredLogical;
                int measuredPad;
                MeasurePillMetrics(displayNumber, scale, settings, out measuredLogical, out measuredPad);
                _pillLogicalSize = measuredLogical;
                _shadowPad = measuredPad;
                _measuredWpm = displayNumber;
                _measuredScale = scale;
                _measuredVisualVersion = settings.VisualVersion;
            }

            if (hasCaret)
            {
                Point target = ComputeTargetTopLeft(caretRect, scale, settings);

                if (!_hasPos || settings.FollowSmoothness <= 1)
                {
                    _curX = target.X;
                    _curY = target.Y;
                    _velX = 0.0;
                    _velY = 0.0;
                    _hasPos = true;
                }
                else
                {
                    double dx = target.X - _curX;
                    double dy = target.Y - _curY;
                    double distSq = dx * dx + dy * dy;

                    // Cleanly teleport on large jumps (switching lines/windows/clicking far away)
                    if (distSq > 240.0 * 240.0)
                    {
                        _curX = target.X;
                        _curY = target.Y;
                        _velX = 0.0;
                        _velY = 0.0;
                    }
                    else
                    {
                        // Exact analytical critically damped 2D spring (C1 continuous velocity, zero overshoot)
                        double omega = 44.0 - (settings.FollowSmoothness / 100.0) * 32.0; // 44 (snappy) .. 12 (silky)
                        StepCriticallyDampedSpring(ref _curX, ref _velX, target.X, omega, dtSeconds);
                        StepCriticallyDampedSpring(ref _curY, ref _velY, target.Y, omega, dtSeconds);
                    }
                }
            }

            // High-speed overdrive shake animation when typing faster than threshold (default > 100 WPM)
            double targetShake = ComputeTargetShakeStrength(wpm, isActivelyTyping && visibleTarget, settings);
            double shakeRate = targetShake > _shakeEnvelope ? 15.0 : 10.0;
            _shakeEnvelope += (targetShake - _shakeEnvelope) * (1.0 - Math.Exp(-dtSeconds * shakeRate));
            if (_shakeEnvelope < 0.005 && targetShake == 0.0) _shakeEnvelope = 0.0;

            double shakeDx = 0.0, shakeDy = 0.0;
            if (_shakeEnvelope > 0.005)
            {
                ComputeShakeOffset(_animClock.Elapsed.TotalSeconds, _shakeEnvelope, scale, settings.ShakeIntensityPercent, out shakeDx, out shakeDy);
            }

            int pillX = (int)Math.Round(_curX + shakeDx);
            int pillY = (int)Math.Round(_curY + shakeDy);
            int winX = pillX - _shadowPad;
            int winY = pillY - _shadowPad;

            bool needsRebuild = _surface == null
                || _renderedWpm != displayNumber
                || Math.Abs(_renderedScale - scale) > 0.02f
                || _renderedVisualVersion != settings.VisualVersion;

            if (!needsRebuild && settings.GlassEnabled && _affinityExcluded)
            {
                double nowGlass = _animClock.Elapsed.TotalSeconds;
                bool moved = Math.Abs(pillX - _lastGlassX) >= 2 || Math.Abs(pillY - _lastGlassY) >= 2;
                if ((moved && (nowGlass - _lastGlassSampleTime) >= 0.032) || (nowGlass - _lastGlassSampleTime) >= 0.10)
                {
                    needsRebuild = true;
                }
            }

            if (needsRebuild)
            {
                Bitmap backdrop = null;
                if (settings.GlassEnabled && _affinityExcluded)
                {
                    int blurMargin = Math.Max(4, (int)Math.Round(settings.GlassBlurRadius * scale));
                    backdrop = CaptureDesktopPatch(
                        pillX - blurMargin,
                        pillY - blurMargin,
                        _pillLogicalSize.Width + blurMargin * 2,
                        _pillLogicalSize.Height + blurMargin * 2);
                    _lastGlassSampleTime = _animClock.Elapsed.TotalSeconds;
                    _lastGlassX = pillX;
                    _lastGlassY = pillY;
                }

                try
                {
                    RebuildSurface(displayNumber, scale, settings, backdrop);
                }
                finally
                {
                    if (backdrop != null) backdrop.Dispose();
                }
            }

            byte alphaByte = (byte)Math.Max(1, Math.Min(255, (int)Math.Round(_opacity * 255.0)));
            PushLayeredFrame(winX, winY, alphaByte);
        }

        /// <summary>
        /// Closed-form critically damped spring step (unconditionally stable at any dt, zero overshoot).
        /// </summary>
        internal static void StepCriticallyDampedSpring(ref double pos, ref double vel, double target, double omega, double dt)
        {
            double d = pos - target;
            double exp = Math.Exp(-omega * dt);
            double vPlusWd = vel + omega * d;
            pos = target + (d + vPlusWd * dt) * exp;
            vel = (vel - omega * vPlusWd * dt) * exp;

            // Snap cleanly once sub-pixel settled
            if (Math.Abs(pos - target) < 0.04 && Math.Abs(vel) < 0.5)
            {
                pos = target;
                vel = 0.0;
            }
        }

        /// <summary>
        /// Computes normalized shake energy (0 = calm, 0.45..1.45 = active overdrive shake above threshold).
        /// Shared by both live floating pill and Settings Live Stage preview.
        /// </summary>
        public static double ComputeTargetShakeStrength(int wpm, bool active, AppSettings settings)
        {
            if (!active || !settings.ShakeEnabled || wpm <= settings.ShakeWpmThreshold)
                return 0.0;

            double excess = wpm - settings.ShakeWpmThreshold;
            // Immediate crisp onset right past threshold (e.g. 101 WPM), scaling smoothly up to ~170+ WPM
            double normalized = 0.42 + Math.Min(1.03, (excess / 45.0) * 0.78);
            return normalized;
        }

        /// <summary>
        /// Multi-harmonic high-frequency tactile tremor (fast, kinetic, keeps digits sharp & readable).
        /// </summary>
        public static void ComputeShakeOffset(
            double timeSec, double envelope, float scale, int intensityPercent,
            out double dx, out double dy)
        {
            double amp = 1.65 * scale * (intensityPercent / 100.0) * envelope;
            double nx = Math.Sin(timeSec * 58.0) * 0.65 + Math.Cos(timeSec * 97.0) * 0.35;
            double ny = Math.Cos(timeSec * 69.0) * 0.62 + Math.Sin(timeSec * 113.0) * 0.38;
            dx = nx * amp;
            dy = ny * amp * 0.72;
        }

        private Point ComputeTargetTopLeft(Rectangle caret, float scale, AppSettings settings)
        {
            int gapX = (int)Math.Round(settings.OffsetX * scale);
            int gapY = (int)Math.Round(settings.OffsetY * scale);
            int pw = _pillLogicalSize.Width;
            int ph = _pillLogicalSize.Height;

            int caretCenterX = caret.Left + caret.Width / 2;
            int caretCenterY = caret.Top + caret.Height / 2;
            int x;
            int y;

            switch (settings.Position)
            {
                case PillPosition.AboveRight:
                    x = caret.Right + gapX;
                    y = caret.Top - ph - Math.Max(4, (int)Math.Round(6 * scale)) + gapY;
                    break;
                case PillPosition.BelowRight:
                    x = caret.Right + gapX;
                    y = caret.Bottom + Math.Max(4, (int)Math.Round(6 * scale)) + gapY;
                    break;
                case PillPosition.Left:
                    x = caret.Left - pw - gapX;
                    y = caretCenterY - ph / 2 + gapY;
                    break;
                case PillPosition.Above:
                    x = caretCenterX - pw / 2 + gapX;
                    y = caret.Top - ph - Math.Max(4, (int)Math.Round(6 * scale)) + gapY;
                    break;
                case PillPosition.Below:
                    x = caretCenterX - pw / 2 + gapX;
                    y = caret.Bottom + Math.Max(4, (int)Math.Round(6 * scale)) + gapY;
                    break;
                case PillPosition.Right:
                default:
                    x = caret.Right + gapX;
                    y = caretCenterY - ph / 2 + gapY;
                    break;
            }

            Rectangle bounds = GetMonitorWorkArea(caret.Left, caret.Top);
            int margin = (int)Math.Round(6 * scale);

            if (x + pw > bounds.Right - margin)
                x = caret.Left - pw - Math.Abs(gapX);
            if (x < bounds.Left + margin)
                x = bounds.Left + margin;
            if (x + pw > bounds.Right - margin)
                x = bounds.Right - pw - margin;

            if (y < bounds.Top + margin)
                y = caret.Bottom + (int)Math.Round(6 * scale);
            if (y + ph > bounds.Bottom - margin)
                y = bounds.Bottom - ph - margin;
            if (y < bounds.Top + margin)
                y = bounds.Top + margin;

            return new Point(x, y);
        }

        private void RebuildSurface(int wpm, float scale, AppSettings settings, Bitmap paddedBackdrop)
        {
            Size logicalSize;
            int shadowPad;
            Bitmap bmp = CreatePillBitmap(wpm, scale, settings, paddedBackdrop, out logicalSize, out shadowPad);

            if (_cachedHBitmap != IntPtr.Zero)
            {
                DeleteObject(_cachedHBitmap);
                _cachedHBitmap = IntPtr.Zero;
            }
            if (_surface != null) _surface.Dispose();

            _surface = bmp;
            _cachedHBitmap = _surface.GetHbitmap(Color.FromArgb(0));
            _pillLogicalSize = logicalSize;
            _shadowPad = shadowPad;
            _renderedWpm = wpm;
            _renderedScale = scale;
            _renderedVisualVersion = settings.VisualVersion;
            _surfaceDirty = true;
        }

        private struct TextInkMetrics
        {
            public int InkWidth;
            public int InkHeight;
            public float CenterOffsetX; // Distance from DrawString(0,0) origin to ink horizontal center
            public float CenterOffsetY; // Distance from DrawString(0,0) origin to ink vertical center
        }

        private struct RefYMetrics
        {
            public int InkHeight;
            public float CenterOffsetY;
        }

        // O(1) bounded memoization caches for glyph ink bounds (eliminates per-frame Bitmap+LockBits scanning!)
        private static readonly object _cacheSync = new object();
        private static readonly Dictionary<string, RefYMetrics> _refYCache = new Dictionary<string, RefYMetrics>(16);
        private static readonly Dictionary<string, TextInkMetrics> _inkCache = new Dictionary<string, TextInkMetrics>(128);
        private static byte[] _scanBuf;

        // Reusable zero-allocation scratch buffers for 3-pass separable glassmorphism blur
        private static byte[] _blurBufA;
        private static byte[] _blurBufB;
        private static byte[] _blurOut;

        private static TextInkMetrics MeasureRenderedInk(string text, Font font, string fontKey)
        {
            string fullKey = fontKey + "|" + text;
            lock (_cacheSync)
            {
                TextInkMetrics cached;
                if (_inkCache.TryGetValue(fullKey, out cached))
                    return cached;
            }

            int pad = (int)Math.Ceiling(font.Size * 0.6f) + 6;
            int w = Math.Max(32, (int)Math.Ceiling(font.Size * Math.Max(2, text.Length) * 1.15f) + pad * 2);
            int h = Math.Max(24, (int)Math.Ceiling(font.Size * 2.2f) + pad * 2);

            RefYMetrics refY;
            bool hasRefY;
            lock (_cacheSync) { hasRefY = _refYCache.TryGetValue(fontKey, out refY); }

            if (!hasRefY)
            {
                Rectangle refBounds = ScanGlyphInkBounds("08", font, w, h, pad);
                refY = new RefYMetrics
                {
                    InkHeight = Math.Max(1, refBounds.Height),
                    CenterOffsetY = (refBounds.Top + refBounds.Bottom) * 0.5f - pad
                };
                lock (_cacheSync)
                {
                    if (_refYCache.Count >= 32) _refYCache.Clear();
                    _refYCache[fontKey] = refY;
                }
            }

            Rectangle actualBounds = ScanGlyphInkBounds(text, font, w, h, pad);
            var metrics = new TextInkMetrics
            {
                InkWidth = Math.Max(1, actualBounds.Width),
                InkHeight = refY.InkHeight > 0 ? refY.InkHeight : Math.Max(1, actualBounds.Height),
                CenterOffsetX = (actualBounds.Left + actualBounds.Right) * 0.5f - pad,
                CenterOffsetY = refY.InkHeight > 0 ? refY.CenterOffsetY : ((actualBounds.Top + actualBounds.Bottom) * 0.5f - pad)
            };

            lock (_cacheSync)
            {
                if (_inkCache.Count >= 256) _inkCache.Clear();
                _inkCache[fullKey] = metrics;
            }
            return metrics;
        }

        private static Rectangle ScanGlyphInkBounds(string text, Font font, int w, int h, int pad)
        {
            using (var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb))
            {
                using (Graphics g = Graphics.FromImage(bmp))
                {
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                    g.Clear(Color.Transparent);
                    using (var sf = new StringFormat(StringFormat.GenericTypographic))
                    {
                        sf.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces;
                        g.DrawString(text, font, Brushes.White, pad, pad, sf);
                    }
                }

                BitmapData bd = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                try
                {
                    int stride = bd.Stride;
                    int needed = stride * h;
                    byte[] px;
                    lock (_cacheSync)
                    {
                        if (_scanBuf == null || _scanBuf.Length < needed) _scanBuf = new byte[needed];
                        px = _scanBuf;
                        Marshal.Copy(bd.Scan0, px, 0, needed);

                        int minX = w, minY = h, maxX = -1, maxY = -1;
                        for (int y = 0; y < h; y++)
                        {
                            int row = y * stride;
                            for (int x = 0; x < w; x++)
                            {
                                if (px[row + x * 4 + 3] >= 24)
                                {
                                    if (x < minX) minX = x;
                                    if (x > maxX) maxX = x;
                                    if (y < minY) minY = y;
                                    if (y > maxY) maxY = y;
                                }
                            }
                        }

                        if (maxX < minX || maxY < minY)
                            return new Rectangle(pad, pad, 1, 1);

                        return Rectangle.FromLTRB(minX, minY, maxX + 1, maxY + 1);
                    }
                }
                finally
                {
                    bmp.UnlockBits(bd);
                }
            }
        }

        public static void MeasurePillMetrics(
            int wpm, float scale, AppSettings settings,
            out Size pillLogicalSize, out int shadowPad)
        {
            TextInkMetrics ink;
            MeasurePillMetricsInternal(wpm, scale, settings, out pillLogicalSize, out shadowPad, out ink);
        }

        private static void MeasurePillMetricsInternal(
            int wpm, float scale, AppSettings settings,
            out Size pillLogicalSize, out int shadowPad, out TextInkMetrics ink)
        {
            string text = wpm.ToString();
            int padX = (int)Math.Round(settings.HorizontalPadding * scale);
            int padY = (int)Math.Round(settings.VerticalPadding * scale);
            int minW = (int)Math.Round(settings.MinWidth * scale);
            int minH = (int)Math.Round(settings.PillHeight * scale);
            shadowPad = settings.ShowShadow ? (int)Math.Round(7 * scale) : (int)Math.Round(2 * scale);

            float fontPx = settings.FontSize * scale;
            string fontKey = (settings.FontFamily ?? "") + "|" + ((int)Math.Round(fontPx * 10f)) + "|" + (settings.FontBold ? "1" : "0");

            // Fast path: O(1) cache hit without even allocating a Font!
            bool hit;
            lock (_cacheSync) { hit = _inkCache.TryGetValue(fontKey + "|" + text, out ink); }
            if (!hit)
            {
                using (var drawFont = FontLibrary.CreateFont(settings.FontFamily, fontPx, settings.FontBold))
                    ink = MeasureRenderedInk(text, drawFont, fontKey);
            }

            int pillW = Math.Max(minW, ink.InkWidth + padX * 2);
            int pillH = Math.Max(minH, ink.InkHeight + padY * 2);
            pillLogicalSize = new Size(pillW, pillH);
        }

        public static Bitmap CreatePillBitmap(
            int wpm, float scale, AppSettings settings,
            out Size pillLogicalSize, out int shadowPad)
        {
            return CreatePillBitmap(wpm, scale, settings, null, out pillLogicalSize, out shadowPad);
        }

        public static Bitmap CreatePillBitmap(
            int wpm,
            float scale,
            AppSettings settings,
            Bitmap paddedBackdrop,
            out Size pillLogicalSize,
            out int shadowPad)
        {
            TextInkMetrics ink;
            MeasurePillMetricsInternal(wpm, scale, settings, out pillLogicalSize, out shadowPad, out ink);

            string text = wpm.ToString();
            int pillW = pillLogicalSize.Width;
            int pillH = pillLogicalSize.Height;
            int bmpW = pillW + shadowPad * 2;
            int bmpH = pillH + shadowPad * 2;

            float fontPx = settings.FontSize * scale;

            var bmp = new Bitmap(bmpW, bmpH, PixelFormat.Format32bppPArgb);
            using (var drawFont = FontLibrary.CreateFont(settings.FontFamily, fontPx, settings.FontBold))
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                g.Clear(Color.Transparent);

                var pillRect = new RectangleF(shadowPad, shadowPad, pillW - 1f, pillH - 1f);
                float maxRadius = Math.Min(pillRect.Width, pillRect.Height) / 2f;
                float radius = Math.Min(settings.CornerRadius * scale, maxRadius);
                if (radius < 0f) radius = 0f;

                // Soft neutral drop shadow matching pill corner radius
                if (settings.ShowShadow)
                {
                    for (int s = 3; s >= 1; s--)
                    {
                        float expand = s * 1.15f * scale;
                        float dy = s * 0.70f * scale;
                        var shadowRect = new RectangleF(
                            pillRect.X - expand * 0.45f,
                            pillRect.Y + dy,
                            pillRect.Width + expand * 0.9f,
                            pillRect.Height + expand * 0.4f);
                        float shadowR = radius > 0.5f
                            ? Math.Min(radius + expand * 0.35f, Math.Min(shadowRect.Width, shadowRect.Height) / 2f)
                            : 1.0f * scale;
                        int shadowAlpha = (settings.GlassEnabled ? 12 : 15) * (4 - s);
                        using (GraphicsPath sp = CreateRoundedRectPath(shadowRect, shadowR))
                        using (var sb = new SolidBrush(Color.FromArgb(shadowAlpha, 0, 0, 0)))
                        {
                            g.FillPath(sb, sp);
                        }
                    }
                }

                // Resolve effective colors (with optional speed-reactive coloring)
                Color baseBg = settings.BackgroundColor;
                Color baseText = settings.TextColor;

                if (settings.UseSpeedColors)
                {
                    Color speedCol = wpm < settings.SlowWpmThreshold
                        ? settings.SlowColor
                        : (wpm >= settings.FastWpmThreshold ? settings.FastColor : settings.NormalColor);

                    if (settings.SpeedColorTarget == SpeedColorTarget.Text)
                        baseText = speedCol;
                    else
                        baseBg = speedCol;
                }

                using (GraphicsPath path = CreateRoundedRectPath(pillRect, radius))
                {
                    if (settings.GlassEnabled)
                    {
                        // 1. Live blurred + vibrancy-boosted backdrop clipped inside anti-aliased pill path
                        if (paddedBackdrop != null && paddedBackdrop.Width >= pillW && paddedBackdrop.Height >= pillH)
                        {
                            int blurPx = Math.Max(2, (int)Math.Round(settings.GlassBlurRadius * scale));
                            float satBoost = settings.GlassVibrancyPercent / 100f;
                            using (Bitmap frosted = CreateFrostedBackdrop(paddedBackdrop, pillW, pillH, blurPx, satBoost))
                            using (var texBrush = new TextureBrush(frosted))
                            {
                                texBrush.TranslateTransform(pillRect.X, pillRect.Y);
                                g.FillPath(texBrush, path);
                            }
                        }

                        // 2. Frosted translucent color tint over blurred backdrop
                        int tintAlpha = (int)Math.Round((settings.GlassTintPercent / 100.0) * 255.0);
                        tintAlpha = Math.Max(12, Math.Min(230, tintAlpha));
                        Color glassTop = AdjustBrightness(baseBg, 1.10f, tintAlpha);
                        Color glassBot = AdjustBrightness(baseBg, 0.90f, Math.Min(235, tintAlpha + 14));
                        using (var tintBrush = new LinearGradientBrush(pillRect, glassTop, glassBot, LinearGradientMode.Vertical))
                        {
                            g.FillPath(tintBrush, path);
                        }

                        // 3. Top optical specular sheen + subtle inner frost rim
                        if (settings.GlassHighlightPercent > 0)
                        {
                            float hf = settings.GlassHighlightPercent / 100f;
                            int sheenAlpha = (int)Math.Round(62 * hf);
                            var sheenRect = new RectangleF(pillRect.X, pillRect.Y, pillRect.Width, Math.Max(2f, pillRect.Height * 0.52f));
                            GraphicsState st = g.Save();
                            g.SetClip(path, CombineMode.Intersect);
                            using (var sheenBrush = new LinearGradientBrush(
                                sheenRect,
                                Color.FromArgb(sheenAlpha, 255, 255, 255),
                                Color.FromArgb(0, 255, 255, 255),
                                LinearGradientMode.Vertical))
                            {
                                g.FillRectangle(sheenBrush, sheenRect);
                            }

                            // Crisp inner 1px specular glass edge
                            var innerRect = new RectangleF(pillRect.X + 0.8f * scale, pillRect.Y + 0.8f * scale,
                                Math.Max(1f, pillRect.Width - 1.6f * scale), Math.Max(1f, pillRect.Height - 1.6f * scale));
                            float innerR = Math.Max(0f, radius - 0.8f * scale);
                            using (GraphicsPath innerPath = CreateRoundedRectPath(innerRect, innerR))
                            using (var specBrush = new LinearGradientBrush(
                                innerRect,
                                Color.FromArgb((int)Math.Round(135 * hf), 255, 255, 255),
                                Color.FromArgb((int)Math.Round(18 * hf), 255, 255, 255),
                                LinearGradientMode.Vertical))
                            using (var specPen = new Pen(specBrush, Math.Max(0.8f, 0.9f * scale)))
                            {
                                g.DrawPath(specPen, innerPath);
                            }
                            g.Restore(st);
                        }
                    }
                    else
                    {
                        // Crisp matte pill body with subtle single-neutral tone gradient
                        Color fillTop = AdjustBrightness(baseBg, 1.06f, 250);
                        Color fillBot = AdjustBrightness(baseBg, 0.94f, 250);
                        using (var bgBrush = new LinearGradientBrush(pillRect, fillTop, fillBot, LinearGradientMode.Vertical))
                        {
                            g.FillPath(bgBrush, path);
                        }
                    }

                    // Outer border hairline
                    if (settings.ShowBorder && settings.BorderAlpha > 0 && settings.BorderWidth >= 0.4f)
                    {
                        int effBorderAlpha = settings.GlassEnabled
                            ? Math.Max(settings.BorderAlpha, (int)Math.Round(40 + settings.GlassHighlightPercent * 0.7))
                            : settings.BorderAlpha;
                        effBorderAlpha = Math.Min(220, effBorderAlpha);
                        using (var borderPen = new Pen(Color.FromArgb(effBorderAlpha, settings.BorderColor), Math.Max(0.5f, settings.BorderWidth * scale)))
                        {
                            g.DrawPath(borderPen, path);
                        }
                    }
                }

                // Exact optical ink-centered WPM digits (true pixel-midpoint vertically & horizontally for any font!)
                using (var sf = new StringFormat(StringFormat.GenericTypographic))
                using (var textBrush = new SolidBrush(Color.FromArgb(255, baseText)))
                {
                    sf.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces;

                    float pillCenterX = shadowPad + pillW * 0.5f;
                    float pillCenterY = shadowPad + pillH * 0.5f;
                    float drawX = pillCenterX - ink.CenterOffsetX;
                    float drawY = pillCenterY - ink.CenterOffsetY;

                    g.DrawString(text, drawFont, textBrush, drawX, drawY, sf);
                }
            }

            return bmp;
        }

        private static Bitmap CaptureDesktopPatch(int x, int y, int width, int height)
        {
            if (width <= 0 || height <= 0) return null;
            IntPtr screenDc = GetDC(IntPtr.Zero);
            IntPtr memDc = CreateCompatibleDC(screenDc);
            IntPtr hBmp = CreateCompatibleBitmap(screenDc, width, height);
            IntPtr oldBmp = SelectObject(memDc, hBmp);
            try
            {
                BitBlt(memDc, 0, 0, width, height, screenDc, x, y, SRCCOPY);
                using (Bitmap raw = Image.FromHbitmap(hBmp))
                {
                    return raw.Clone(new Rectangle(0, 0, width, height), PixelFormat.Format32bppArgb);
                }
            }
            catch
            {
                return null;
            }
            finally
            {
                SelectObject(memDc, oldBmp);
                DeleteObject(hBmp);
                DeleteDC(memDc);
                ReleaseDC(IntPtr.Zero, screenDc);
            }
        }

        /// <summary>
        /// Zero-allocation 3-pass separable sliding-window box blur (= smooth Gaussian approximation)
        /// using reusable scratch buffers + fixed-point reciprocal multiplication (eliminates inner-loop divides).
        /// </summary>
        private static Bitmap CreateFrostedBackdrop(Bitmap paddedSrc, int outW, int outH, int blurRadius, float saturation)
        {
            int w = paddedSrc.Width;
            int h = paddedSrc.Height;
            int srcNeeded = w * h * 4;
            int outNeeded = outW * outH * 4;
            var rect = new Rectangle(0, 0, w, h);

            lock (_cacheSync)
            {
                if (_blurBufA == null || _blurBufA.Length < srcNeeded) _blurBufA = new byte[srcNeeded];
                if (_blurBufB == null || _blurBufB.Length < srcNeeded) _blurBufB = new byte[srcNeeded];
                if (_blurOut == null || _blurOut.Length < outNeeded) _blurOut = new byte[outNeeded];

                byte[] buf = _blurBufA;
                byte[] tmp = _blurBufB;
                byte[] outBuf = _blurOut;

                BitmapData srcData = paddedSrc.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
                try
                {
                    int stride = srcData.Stride;
                    if (stride == w * 4)
                    {
                        Marshal.Copy(srcData.Scan0, buf, 0, srcNeeded);
                    }
                    else
                    {
                        for (int y = 0; y < h; y++)
                            Marshal.Copy(IntPtr.Add(srcData.Scan0, y * stride), buf, y * w * 4, w * 4);
                    }
                }
                finally
                {
                    paddedSrc.UnlockBits(srcData);
                }

                // 3 passes of box blur of radius r ≈ Gaussian blur of sigma ~ r (O(W*H) independent of radius!)
                int r = Math.Max(1, Math.Min(16, (int)Math.Round(blurRadius * 0.65)));
                int invDiam = (65536 + r) / (r * 2 + 1); // Fixed-point Q16 reciprocal eliminates divides!
                for (int pass = 0; pass < 3; pass++)
                {
                    BoxBlurH(buf, tmp, w, h, r, invDiam);
                    BoxBlurV(tmp, buf, w, h, r, invDiam);
                }

                int offX = Math.Max(0, (w - outW) / 2);
                int offY = Math.Max(0, (h - outH) / 2);
                bool boostSat = saturation > 1.01f;

                for (int y = 0; y < outH; y++)
                {
                    int sy = offY + y;
                    if (sy >= h) sy = h - 1;
                    int sRow = sy * w;
                    int dRow = y * outW;
                    for (int x = 0; x < outW; x++)
                    {
                        int sx = offX + x;
                        if (sx >= w) sx = w - 1;
                        int si = (sRow + sx) << 2;
                        int di = (dRow + x) << 2;

                        float b = buf[si];
                        float g = buf[si + 1];
                        float rr = buf[si + 2];

                        if (boostSat)
                        {
                            float luma = 0.299f * rr + 0.587f * g + 0.114f * b;
                            rr = luma + (rr - luma) * saturation;
                            g = luma + (g - luma) * saturation;
                            b = luma + (b - luma) * saturation;
                        }

                        int hash = ((x * 73856093) ^ (y * 19349663)) & 7;
                        float grain = (hash - 3.5f) * 0.7f;

                        outBuf[di] = ClampByte(b + grain);
                        outBuf[di + 1] = ClampByte(g + grain);
                        outBuf[di + 2] = ClampByte(rr + grain);
                        outBuf[di + 3] = 255;
                    }
                }

                var result = new Bitmap(outW, outH, PixelFormat.Format32bppArgb);
                BitmapData dstData = result.LockBits(new Rectangle(0, 0, outW, outH), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                try
                {
                    int stride = dstData.Stride;
                    if (stride == outW * 4)
                    {
                        Marshal.Copy(outBuf, 0, dstData.Scan0, outNeeded);
                    }
                    else
                    {
                        for (int y = 0; y < outH; y++)
                            Marshal.Copy(outBuf, y * outW * 4, IntPtr.Add(dstData.Scan0, y * stride), outW * 4);
                    }
                }
                finally
                {
                    result.UnlockBits(dstData);
                }

                return result;
            }
        }

        private static void BoxBlurH(byte[] src, byte[] dst, int w, int h, int r, int invDiam)
        {
            for (int y = 0; y < h; y++)
            {
                int row = y * w;
                int sumB = 0, sumG = 0, sumR = 0;
                for (int k = -r; k <= r; k++)
                {
                    int sx = k < 0 ? 0 : (k >= w ? w - 1 : k);
                    int idx = (row + sx) << 2;
                    sumB += src[idx];
                    sumG += src[idx + 1];
                    sumR += src[idx + 2];
                }
                for (int x = 0; x < w; x++)
                {
                    int di = (row + x) << 2;
                    dst[di] = (byte)((sumB * invDiam) >> 16);
                    dst[di + 1] = (byte)((sumG * invDiam) >> 16);
                    dst[di + 2] = (byte)((sumR * invDiam) >> 16);
                    dst[di + 3] = 255;

                    int remX = x - r; if (remX < 0) remX = 0;
                    int addX = x + r + 1; if (addX >= w) addX = w - 1;
                    int ri = (row + remX) << 2;
                    int ai = (row + addX) << 2;
                    sumB += src[ai] - src[ri];
                    sumG += src[ai + 1] - src[ri + 1];
                    sumR += src[ai + 2] - src[ri + 2];
                }
            }
        }

        private static void BoxBlurV(byte[] src, byte[] dst, int w, int h, int r, int invDiam)
        {
            for (int x = 0; x < w; x++)
            {
                int sumB = 0, sumG = 0, sumR = 0;
                for (int k = -r; k <= r; k++)
                {
                    int sy = k < 0 ? 0 : (k >= h ? h - 1 : k);
                    int idx = (sy * w + x) << 2;
                    sumB += src[idx];
                    sumG += src[idx + 1];
                    sumR += src[idx + 2];
                }
                for (int y = 0; y < h; y++)
                {
                    int di = (y * w + x) << 2;
                    dst[di] = (byte)((sumB * invDiam) >> 16);
                    dst[di + 1] = (byte)((sumG * invDiam) >> 16);
                    dst[di + 2] = (byte)((sumR * invDiam) >> 16);
                    dst[di + 3] = 255;

                    int remY = y - r; if (remY < 0) remY = 0;
                    int addY = y + r + 1; if (addY >= h) addY = h - 1;
                    int ri = (remY * w + x) << 2;
                    int ai = (addY * w + x) << 2;
                    sumB += src[ai] - src[ri];
                    sumG += src[ai + 1] - src[ri + 1];
                    sumR += src[ai + 2] - src[ri + 2];
                }
            }
        }

        private static byte ClampByte(float v)
        {
            if (v <= 0f) return 0;
            if (v >= 255f) return 255;
            return (byte)v;
        }

        private void PushLayeredFrame(int x, int y, byte alpha)
        {
            if (_surface == null || _cachedHBitmap == IntPtr.Zero) return;
            EnsureHandleCreated();

            // Skip work completely when nothing changed this frame
            if (_isShown && !_surfaceDirty && x == _lastPushedX && y == _lastPushedY && alpha == _lastPushedAlpha)
                return;

            // Ultra-fast DWM move-only path when bitmap & alpha are unchanged (<0.02ms, tear-free 120Hz!)
            if (_isShown && !_surfaceDirty && alpha == _lastPushedAlpha)
            {
                SetWindowPos(
                    Handle, HWND_TOPMOST, x, y, 0, 0,
                    SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
                _lastPushedX = x;
                _lastPushedY = y;
                return;
            }

            IntPtr screenDc = GetDC(IntPtr.Zero);
            IntPtr memDc = CreateCompatibleDC(screenDc);
            IntPtr oldBitmap = IntPtr.Zero;

            try
            {
                oldBitmap = SelectObject(memDc, _cachedHBitmap);

                var dst = new POINT(x, y);
                var size = new SIZE(_surface.Width, _surface.Height);
                var src = new POINT(0, 0);
                var blend = new BLENDFUNCTION
                {
                    BlendOp = AC_SRC_OVER,
                    BlendFlags = 0,
                    SourceConstantAlpha = alpha,
                    AlphaFormat = AC_SRC_ALPHA
                };

                UpdateLayeredWindow(Handle, screenDc, ref dst, ref size, memDc, ref src, 0, ref blend, ULW_ALPHA);

                if (!_isShown)
                {
                    SetWindowPos(
                        Handle, HWND_TOPMOST, x, y, _surface.Width, _surface.Height,
                        SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
                    _isShown = true;
                }
                else
                {
                    SetWindowPos(
                        Handle, HWND_TOPMOST, 0, 0, 0, 0,
                        SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
                }

                _surfaceDirty = false;
                _lastPushedX = x;
                _lastPushedY = y;
                _lastPushedAlpha = alpha;
            }
            finally
            {
                if (oldBitmap != IntPtr.Zero) SelectObject(memDc, oldBitmap);
                DeleteDC(memDc);
                ReleaseDC(IntPtr.Zero, screenDc);
            }
        }

        public static GraphicsPath CreateRoundedRectPath(RectangleF rect, float radius)
        {
            var path = new GraphicsPath();
            if (radius <= 0.5f)
            {
                path.AddRectangle(rect);
                return path;
            }

            float d = Math.Min(radius * 2f, Math.Min(rect.Width, rect.Height));
            if (d <= 1.0f)
            {
                path.AddRectangle(rect);
                return path;
            }

            path.AddArc(rect.X, rect.Y, d, d, 180, 90);
            path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
            path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
            path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        private static Color AdjustBrightness(Color c, float factor, int alpha)
        {
            int r = (int)Math.Round(c.R * factor);
            int g = (int)Math.Round(c.G * factor);
            int b = (int)Math.Round(c.B * factor);
            if (factor > 1.0f && r == c.R && c.R < 245) r += 5;
            if (factor > 1.0f && g == c.G && c.G < 245) g += 5;
            if (factor > 1.0f && b == c.B && c.B < 245) b += 5;
            return Color.FromArgb(
                alpha,
                Math.Max(0, Math.Min(255, r)),
                Math.Max(0, Math.Min(255, g)),
                Math.Max(0, Math.Min(255, b)));
        }

        private static string ResolveFontFamily(string preferred)
        {
            string[] candidates = { preferred, "Segoe UI Variable Display", "Segoe UI Semibold", "Segoe UI", "Arial" };
            foreach (string name in candidates)
            {
                if (string.IsNullOrEmpty(name)) continue;
                try
                {
                    using (var ff = new FontFamily(name))
                        return ff.Name;
                }
                catch { }
            }
            return "Segoe UI";
        }

        private static Rectangle GetMonitorWorkArea(int x, int y)
        {
            try
            {
                IntPtr hMon = MonitorFromPoint(new POINT(x, y), MONITOR_DEFAULTTONEAREST);
                if (hMon != IntPtr.Zero)
                {
                    var mi = new MONITORINFO { cbSize = Marshal.SizeOf(typeof(MONITORINFO)) };
                    if (GetMonitorInfo(hMon, ref mi))
                    {
                        return Rectangle.FromLTRB(mi.rcWork.Left, mi.rcWork.Top, mi.rcWork.Right, mi.rcWork.Bottom);
                    }
                }
            }
            catch { }
            return Screen.FromPoint(new Point(x, y)).WorkingArea;
        }

        private static float GetScaleForPoint(int x, int y)
        {
            try
            {
                IntPtr hMon = MonitorFromPoint(new POINT(x, y), MONITOR_DEFAULTTONEAREST);
                if (hMon != IntPtr.Zero)
                {
                    uint dx, dy;
                    if (GetDpiForMonitor(hMon, MDT_EFFECTIVE_DPI, out dx, out dy) == 0 && dx >= 72 && dx <= 480)
                    {
                        return dx / 96.0f;
                    }
                }
            }
            catch { }
            return 1.0f;
        }

        protected override void Dispose(bool disposing)
        {
            if (_cachedHBitmap != IntPtr.Zero)
            {
                DeleteObject(_cachedHBitmap);
                _cachedHBitmap = IntPtr.Zero;
            }
            if (disposing && _surface != null)
            {
                _surface.Dispose();
                _surface = null;
            }
            base.Dispose(disposing);
        }
    }
}
