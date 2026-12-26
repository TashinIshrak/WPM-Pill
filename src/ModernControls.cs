using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Windows.Forms;

namespace LiveWPM
{
    /// <summary>
    /// Graphite neutral ramp with a single restrained warm brass/amber accent (#E2A44D).
    /// Surfaces stay strictly neutral; richness lives in the Live Stage preview.
    /// </summary>
    internal static class UiPalette
    {
        public static readonly Color Sidebar = Color.FromArgb(15, 15, 16);        // #0F0F10
        public static readonly Color Canvas = Color.FromArgb(20, 20, 21);         // #141415
        public static readonly Color Surface = Color.FromArgb(25, 25, 27);        // #19191B
        public static readonly Color Raised = Color.FromArgb(35, 35, 37);         // #232325
        public static readonly Color Hover = Color.FromArgb(43, 43, 46);          // #2B2B2E
        public static readonly Color InputBg = Color.FromArgb(17, 17, 19);        // #111113
        public static readonly Color TrackBg = Color.FromArgb(46, 46, 50);        // #2E2E32

        public static readonly Color Hairline = Color.FromArgb(22, 237, 237, 237);// 8.5% white
        public static readonly Color HairlineSoft = Color.FromArgb(14, 237, 237, 237);
        public static readonly Color TopHighlight = Color.FromArgb(28, 255, 255, 255);

        public static readonly Color TextPrimary = Color.FromArgb(237, 237, 237); // #EDEDED
        public static readonly Color TextSecondary = Color.FromArgb(161, 161, 166);// #A1A1A6
        public static readonly Color TextMuted = Color.FromArgb(142, 142, 148);   // #8E8E94

        // Single instrument accent (warm brass amber) + quiet semantic dots
        public static readonly Color Accent = Color.FromArgb(226, 164, 77);       // #E2A44D
        public static readonly Color AccentHover = Color.FromArgb(236, 178, 96);
        public static readonly Color Positive = Color.FromArgb(76, 195, 138);     // #4CC38A
        public static readonly Color Negative = Color.FromArgb(229, 72, 77);      // #E5484D
    }

    internal enum NavIconKind
    {
        Appearance = 0,
        Glass = 1,
        Shape = 2,
        Timing = 3,
        Stats = 4,
        Position = 5
    }

    internal enum SocialIconKind
    {
        Linktree = 0,
        YouTube = 1,
        Instagram = 2,
        Facebook = 3,
        Website = 4
    }

    /// <summary>
    /// Dark graphite renderer for popup menus and tray context menus.
    /// </summary>
    internal sealed class DarkMenuRenderer : ToolStripProfessionalRenderer
    {
        public DarkMenuRenderer() : base(new DarkColorTable()) { }

        protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e)
        {
            using (var b = new SolidBrush(UiPalette.Surface))
                e.Graphics.FillRectangle(b, e.AffectedBounds);
        }

        protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e)
        {
            using (var p = new Pen(Color.FromArgb(44, 44, 48)))
                e.Graphics.DrawRectangle(p, 0, 0, e.AffectedBounds.Width - 1, e.AffectedBounds.Height - 1);
        }

        protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
        {
            Rectangle r = new Rectangle(4, 2, e.Item.Width - 8, e.Item.Height - 4);
            if (e.Item.Selected && e.Item.Enabled)
            {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(r, 6f))
                using (var b = new SolidBrush(UiPalette.Raised))
                    e.Graphics.FillPath(b, path);
            }
        }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            e.TextColor = e.Item.Enabled ? UiPalette.TextPrimary : UiPalette.TextMuted;
            base.OnRenderItemText(e);
        }

        protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
        {
            int y = e.Item.Height / 2;
            using (var p = new Pen(Color.FromArgb(36, 36, 40)))
                e.Graphics.DrawLine(p, 8, y, e.Item.Width - 8, y);
        }

        private sealed class DarkColorTable : ProfessionalColorTable
        {
            public override Color ImageMarginGradientBegin { get { return UiPalette.Surface; } }
            public override Color ImageMarginGradientMiddle { get { return UiPalette.Surface; } }
            public override Color ImageMarginGradientEnd { get { return UiPalette.Surface; } }
            public override Color MenuItemBorder { get { return Color.Transparent; } }
            public override Color MenuBorder { get { return Color.FromArgb(44, 44, 48); } }
            public override Color ToolStripDropDownBackground { get { return UiPalette.Surface; } }
        }
    }

    /// <summary>
    /// Quiet sidebar navigation row with 16x16 1.5px vector line icon, raised neutral active state,
    /// and a 2px warm amber indicator tick (never a shouting solid accent block).
    /// </summary>
    internal sealed class NavItem : Control
    {
        private bool _hover = false;
        private bool _active = false;
        public NavIconKind IconKind = NavIconKind.Appearance;

        public bool Active
        {
            get { return _active; }
            set { if (_active != value) { _active = value; Invalidate(); } }
        }

        public NavItem()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI", 9.5f, FontStyle.Regular);
            Size = new Size(176, 36);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Sidebar);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            if (_active || _hover)
            {
                Color fill = _active ? UiPalette.Raised : Color.FromArgb(24, 24, 26);
                using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, 8f))
                using (var fb = new SolidBrush(fill))
                {
                    g.FillPath(fb, path);
                    if (_active)
                    {
                        using (var hp = new Pen(UiPalette.Hairline, 1f))
                            g.DrawPath(hp, path);
                        using (var top = new Pen(UiPalette.TopHighlight, 1f))
                            g.DrawLine(top, rect.X + 8, rect.Y + 0.5f, rect.Right - 8, rect.Y + 0.5f);
                    }
                }
            }

            // Signature 2px warm brass active tick on left
            if (_active)
            {
                var tickRect = new RectangleF(2f, (Height - 14f) / 2f, 2.5f, 14f);
                using (GraphicsPath tp = PillOverlay.CreateRoundedRectPath(tickRect, 1.25f))
                using (var ab = new SolidBrush(UiPalette.Accent))
                    g.FillPath(ab, tp);
            }

            // 16x16 line icon at fixed x=14
            Color iconCol = _active ? UiPalette.TextPrimary : (_hover ? UiPalette.TextSecondary : UiPalette.TextMuted);
            DrawVectorIcon(g, IconKind, 14f, (Height - 16f) / 2f, iconCol);

            // Label at fixed x=40 (14 + 16 + 10)
            Color textCol = _active ? UiPalette.TextPrimary : (_hover ? UiPalette.TextPrimary : UiPalette.TextSecondary);
            using (var tb = new SolidBrush(textCol))
            using (var sf = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center })
            {
                g.DrawString(Text, Font, tb, new RectangleF(40f, 0f, Width - 48f, Height), sf);
            }
        }

        private static void DrawVectorIcon(Graphics g, NavIconKind kind, float x, float y, Color color)
        {
            using (var pen = new Pen(color, 1.5f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
            {
                switch (kind)
                {
                    case NavIconKind.Appearance:
                        // Minimal droplet / color swatch ring
                        g.DrawEllipse(pen, x + 2f, y + 2f, 12f, 12f);
                        g.DrawArc(pen, x + 5f, y + 5f, 6f, 6f, -35f, 180f);
                        break;
                    case NavIconKind.Glass:
                        // Two overlapping rounded translucent panes
                        using (GraphicsPath p1 = PillOverlay.CreateRoundedRectPath(new RectangleF(x + 1.5f, y + 1.5f, 9f, 9f), 2.5f))
                        using (GraphicsPath p2 = PillOverlay.CreateRoundedRectPath(new RectangleF(x + 5.5f, y + 5.5f, 9f, 9f), 2.5f))
                        {
                            g.DrawPath(pen, p1);
                            g.DrawPath(pen, p2);
                        }
                        break;
                    case NavIconKind.Shape:
                        // Rounded corner caliper + capsule preview
                        using (GraphicsPath rp = PillOverlay.CreateRoundedRectPath(new RectangleF(x + 1.5f, y + 4f, 13f, 8f), 4f))
                            g.DrawPath(pen, rp);
                        g.DrawLine(pen, x + 5f, y + 8f, x + 11f, y + 8f);
                        break;
                    case NavIconKind.Timing:
                        // Precision cadence stopwatch
                        g.DrawEllipse(pen, x + 2f, y + 3.5f, 12f, 11.5f);
                        g.DrawLine(pen, x + 6f, y + 1.5f, x + 10f, y + 1.5f);
                        g.DrawLine(pen, x + 8f, y + 9.2f, x + 11f, y + 6.8f);
                        break;
                    case NavIconKind.Stats:
                        // Quiet 3-bar daily rhythm icon
                        g.DrawLine(pen, x + 3.5f, y + 13.5f, x + 3.5f, y + 9.0f);
                        g.DrawLine(pen, x + 8.0f, y + 13.5f, x + 8.0f, y + 3.5f);
                        g.DrawLine(pen, x + 12.5f, y + 13.5f, x + 12.5f, y + 6.5f);
                        break;
                    case NavIconKind.Position:
                        // Text I-beam caret + small floating pill beside it
                        g.DrawLine(pen, x + 3f, y + 2.5f, x + 6f, y + 2.5f);
                        g.DrawLine(pen, x + 4.5f, y + 2.5f, x + 4.5f, y + 13.5f);
                        g.DrawLine(pen, x + 3f, y + 13.5f, x + 6f, y + 13.5f);
                        using (GraphicsPath pp = PillOverlay.CreateRoundedRectPath(new RectangleF(x + 8.5f, y + 5.5f, 6.5f, 5f), 2.5f))
                            g.DrawPath(pen, pp);
                        break;
                }
            }
        }
    }

    /// <summary>
    /// Precision graphite slider with warm amber active track and subtle circular thumb.
    /// </summary>
    internal sealed class ModernSlider : Control
    {
        private double _min = 0;
        private double _max = 100;
        private double _step = 1;
        private double _value = 50;
        private bool _dragging = false;
        private bool _hovering = false;

        public event EventHandler ValueChanged;

        public double Minimum
        {
            get { return _min; }
            set { _min = value; if (_value < _min) _value = _min; Invalidate(); }
        }

        public double Maximum
        {
            get { return _max; }
            set { _max = value; if (_value > _max) _value = _max; Invalidate(); }
        }

        public double Step
        {
            get { return _step; }
            set { _step = value > 0 ? value : 1; }
        }

        public double Value
        {
            get { return _value; }
            set
            {
                double v = Snap(value);
                if (Math.Abs(v - _value) > 1e-9)
                {
                    _value = v;
                    Invalidate();
                    EventHandler h = ValueChanged;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }
        }

        public void SetValueSilent(double value)
        {
            _value = Snap(value);
            Invalidate();
        }

        public ModernSlider()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Height = 24;
        }

        private double Snap(double raw)
        {
            if (raw < _min) raw = _min;
            if (raw > _max) raw = _max;
            double steps = Math.Round((raw - _min) / _step);
            double snapped = _min + steps * _step;
            if (snapped < _min) snapped = _min;
            if (snapped > _max) snapped = _max;
            return Math.Round(snapped, 4);
        }

        private void UpdateFromMouseX(int mouseX)
        {
            float pad = 8f;
            float trackW = Math.Max(1f, Width - pad * 2f);
            double t = (mouseX - pad) / trackW;
            if (t < 0) t = 0;
            if (t > 1) t = 1;
            Value = _min + t * (_max - _min);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left)
            {
                _dragging = true;
                Focus();
                UpdateFromMouseX(e.X);
                Invalidate();
            }
        }

        protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); if (_dragging) UpdateFromMouseX(e.X); }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); if (_dragging) { _dragging = false; Invalidate(); } }
        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hovering = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hovering = false; Invalidate(); }
        protected override void OnMouseWheel(MouseEventArgs e) { base.OnMouseWheel(e); Value = _value + (e.Delta > 0 ? _step : -_step); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Surface);

            float pad = 8f;
            float cy = Height / 2f;
            float trackH = 3.5f;
            float trackW = Math.Max(1f, Width - pad * 2f);
            double ratio = (_max > _min) ? (_value - _min) / (_max - _min) : 0.0;
            if (ratio < 0) ratio = 0;
            if (ratio > 1) ratio = 1;
            float thumbX = pad + (float)(ratio * trackW);

            var trackRect = new RectangleF(pad, cy - trackH / 2f, trackW, trackH);
            using (GraphicsPath tp = PillOverlay.CreateRoundedRectPath(trackRect, trackH / 2f))
            using (var tb = new SolidBrush(UiPalette.TrackBg))
                g.FillPath(tb, tp);

            if (ratio > 0.002)
            {
                float activeW = Math.Max(trackH, Math.Min(trackW, thumbX - pad));
                var activeRect = new RectangleF(pad, cy - trackH / 2f, activeW, trackH);
                using (GraphicsPath ap = PillOverlay.CreateRoundedRectPath(activeRect, trackH / 2f))
                using (var ab = new SolidBrush(Enabled ? UiPalette.Accent : UiPalette.TextMuted))
                    g.FillPath(ab, ap);
            }

            float r = _dragging ? 6.5f : (_hovering ? 6.0f : 5.5f);
            var thumbRect = new RectangleF(thumbX - r, cy - r, r * 2f, r * 2f);
            using (var fill = new SolidBrush(Enabled ? UiPalette.TextPrimary : UiPalette.TextMuted))
            using (var rim = new Pen(Color.FromArgb(140, 0, 0, 0), 1f))
            {
                g.FillEllipse(fill, thumbRect);
                g.DrawEllipse(rim, thumbRect);
            }
        }
    }

    /// <summary>
    /// Quiet graphite toggle switch with warm brass active state.
    /// </summary>
    internal sealed class ModernToggle : Control
    {
        private bool _checked = false;
        private bool _hovering = false;

        public event EventHandler CheckedChanged;

        public bool Checked
        {
            get { return _checked; }
            set
            {
                if (_checked != value)
                {
                    _checked = value;
                    Invalidate();
                    EventHandler h = CheckedChanged;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }
        }

        public void SetCheckedSilent(bool value) { _checked = value; Invalidate(); }

        public ModernToggle()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Size = new Size(36, 20);
        }

        protected override void OnClick(EventArgs e) { base.OnClick(e); Checked = !_checked; }
        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hovering = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hovering = false; Invalidate(); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Surface);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            float rad = rect.Height / 2f;

            Color bg = _checked
                ? (_hovering ? UiPalette.AccentHover : UiPalette.Accent)
                : (_hovering ? Color.FromArgb(56, 56, 62) : UiPalette.TrackBg);

            using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, rad))
            using (var fill = new SolidBrush(bg))
                g.FillPath(fill, path);

            float knobSize = rect.Height - 5f;
            float kx = _checked ? (rect.Right - knobSize - 2.5f) : (rect.Left + 2.5f);
            float ky = rect.Top + 2.5f;
            using (var kb = new SolidBrush(_checked ? Color.FromArgb(20, 18, 15) : UiPalette.TextPrimary))
                g.FillEllipse(kb, kx, ky, knobSize, knobSize);
        }
    }

    /// <summary>
    /// Quiet recessed segmented control (nested radius: outer 8px, inner 6px) — zero loud solid-accent fills.
    /// </summary>
    internal sealed class SegmentedControl : Control
    {
        private string[] _items = new string[0];
        private int _selectedIndex = 0;
        private int _hoverIndex = -1;

        public event EventHandler SelectedIndexChanged;

        public string[] Items
        {
            get { return _items; }
            set { _items = value ?? new string[0]; Invalidate(); }
        }

        public int SelectedIndex
        {
            get { return _selectedIndex; }
            set
            {
                if (value >= 0 && value < _items.Length && _selectedIndex != value)
                {
                    _selectedIndex = value;
                    Invalidate();
                    EventHandler h = SelectedIndexChanged;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }
        }

        public void SetSelectedSilent(int idx)
        {
            if (idx >= 0 && idx < _items.Length)
            {
                _selectedIndex = idx;
                Invalidate();
            }
        }

        public SegmentedControl()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI", 8.5f, FontStyle.Regular);
            Height = 28;
        }

        private int HitIndex(int x)
        {
            if (_items.Length == 0) return -1;
            int idx = (int)((x / (float)Math.Max(1, Width)) * _items.Length);
            return Math.Max(0, Math.Min(_items.Length - 1, idx));
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            int h = HitIndex(e.X);
            if (h != _hoverIndex) { _hoverIndex = h; Invalidate(); }
        }

        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hoverIndex = -1; Invalidate(); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left) SelectedIndex = HitIndex(e.X);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Surface);

            var outer = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            using (GraphicsPath op = PillOverlay.CreateRoundedRectPath(outer, 8f))
            using (var ob = new SolidBrush(UiPalette.InputBg))
            using (var pen = new Pen(UiPalette.Hairline, 1f))
            {
                g.FillPath(ob, op);
                g.DrawPath(pen, op);
            }

            if (_items.Length == 0) return;

            float pad = 2.5f;
            float segW = (Width - pad * 2f) / _items.Length;
            using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            {
                for (int i = 0; i < _items.Length; i++)
                {
                    var seg = new RectangleF(pad + i * segW, pad, segW, Height - pad * 2f);
                    bool sel = (i == _selectedIndex);
                    bool hov = (i == _hoverIndex && !sel);

                    if (sel || hov)
                    {
                        var pill = new RectangleF(seg.X + 0.5f, seg.Y, seg.Width - 1f, seg.Height);
                        using (GraphicsPath sp = PillOverlay.CreateRoundedRectPath(pill, 5.5f))
                        using (var sb = new SolidBrush(sel ? UiPalette.Raised : Color.FromArgb(26, 26, 29)))
                        {
                            g.FillPath(sb, sp);
                            if (sel)
                            {
                                using (var hp = new Pen(UiPalette.Hairline, 1f))
                                    g.DrawPath(hp, sp);
                                using (var top = new Pen(UiPalette.TopHighlight, 1f))
                                    g.DrawLine(top, pill.X + 6, pill.Y + 0.5f, pill.Right - 6, pill.Y + 0.5f);
                            }
                        }
                    }

                    Color tc = sel ? UiPalette.TextPrimary : (hov ? UiPalette.TextPrimary : UiPalette.TextMuted);
                    using (var tb = new SolidBrush(tc))
                        g.DrawString(_items[i], Font, tb, seg, sf);
                }
            }
        }
    }

    /// <summary>
    /// Custom dark graphite dropdown selector (replaces ugly native WinForms white ComboBox).
    /// Supports muted placeholder text when no item in this menu is currently selected.
    /// </summary>
    internal sealed class ModernSelect : Control
    {
        private string[] _items = new string[0];
        private string _selected = "";
        private string _placeholder = "";
        private bool _hover = false;

        public event EventHandler SelectedChanged;

        public string[] Items
        {
            get { return _items; }
            set { _items = value ?? new string[0]; Invalidate(); }
        }

        public string Placeholder
        {
            get { return _placeholder; }
            set { _placeholder = value ?? ""; Invalidate(); }
        }

        public string SelectedItem
        {
            get { return _selected; }
            set
            {
                if (_selected != value)
                {
                    _selected = value ?? "";
                    Invalidate();
                    EventHandler h = SelectedChanged;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }
        }

        public void SetSelectedSilent(string item)
        {
            _selected = item ?? "";
            Invalidate();
        }

        public ModernSelect()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI", 9.0f, FontStyle.Regular);
            Size = new Size(200, 28);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnClick(EventArgs e)
        {
            base.OnClick(e);
            var menu = new ContextMenuStrip
            {
                Renderer = new DarkMenuRenderer(),
                ShowImageMargin = false,
                Font = Font
            };
            foreach (string item in _items)
            {
                string val = item;
                var mi = new ToolStripMenuItem(val);
                if (string.Equals(val, _selected, StringComparison.OrdinalIgnoreCase))
                    mi.Font = new Font(Font, FontStyle.Bold);
                mi.Click += delegate { SelectedItem = val; };
                menu.Items.Add(mi);
            }
            menu.Show(this, new Point(0, Height + 4));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Surface);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, 7f))
            using (var bg = new SolidBrush(_hover ? UiPalette.Hover : UiPalette.Raised))
            using (var pen = new Pen(_hover ? Color.FromArgb(44, 237, 237, 237) : UiPalette.Hairline, 1f))
            {
                g.FillPath(bg, path);
                g.DrawPath(pen, path);
            }

            bool hasVal = !string.IsNullOrEmpty(_selected);
            string display = hasVal ? _selected : _placeholder;
            using (var tb = new SolidBrush(hasVal ? UiPalette.TextPrimary : UiPalette.TextMuted))
            using (var sf = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap })
                g.DrawString(display, Font, tb, new RectangleF(10f, 0f, Width - 30f, Height), sf);

            // Subtle downward chevron
            float cx = Width - 15f;
            float cy = Height / 2f - 1.5f;
            using (var cp = new Pen(UiPalette.TextMuted, 1.5f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
            {
                g.DrawLine(cp, cx - 3.5f, cy, cx, cy + 3.5f);
                g.DrawLine(cp, cx, cy + 3.5f, cx + 3.5f, cy);
            }
        }
    }

    /// <summary>
    /// Searchable dark graphite selector for browsing hundreds of installed Windows system fonts
    /// without ugly native scrollbars or lag.
    /// </summary>
    internal sealed class SystemFontSelect : Control
    {
        private string[] _fonts;
        private Func<string[]> _fontsProvider;
        private string _selected = "";
        private string _placeholder = "Browse system fonts";
        private bool _hover = false;

        public event EventHandler FontSelected;

        public Func<string[]> FontsProvider
        {
            get { return _fontsProvider; }
            set { _fontsProvider = value; }
        }

        public string[] Fonts
        {
            get { return _fonts ?? new string[0]; }
            set
            {
                _fonts = value ?? new string[0];
                _placeholder = _fonts.Length > 0 ? ("Browse system fonts (" + _fonts.Length + ")") : "Browse system fonts";
                Invalidate();
            }
        }

        public string SelectedFont
        {
            get { return _selected; }
            set
            {
                if (_selected != value)
                {
                    _selected = value ?? "";
                    Invalidate();
                    EventHandler h = FontSelected;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }
        }

        public void SetSelectedSilent(string fontName)
        {
            _selected = fontName ?? "";
            Invalidate();
        }

        public SystemFontSelect()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Font = new Font("Segoe UI", 9.0f, FontStyle.Regular);
            Size = new Size(208, 28);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnClick(EventArgs e)
        {
            base.OnClick(e);
            if (_fonts == null && _fontsProvider != null)
            {
                Fonts = _fontsProvider();
            }
            if (_fonts == null || _fonts.Length == 0) return;

            Point screenPt = PointToScreen(new Point(0, Height + 4));
            var popup = new SystemFontPopup(_fonts, _selected, chosen =>
            {
                SelectedFont = chosen;
            });

            // Keep popup inside current screen bounds
            Rectangle wa = Screen.FromPoint(screenPt).WorkingArea;
            int px = Math.Min(screenPt.X, wa.Right - popup.Width - 8);
            int py = screenPt.Y;
            if (py + popup.Height > wa.Bottom - 8)
                py = PointToScreen(new Point(0, 0)).Y - popup.Height - 4;
            popup.Location = new Point(Math.Max(wa.Left + 8, px), Math.Max(wa.Top + 8, py));
            popup.Show(FindForm());
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Surface);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, 7f))
            using (var bg = new SolidBrush(_hover ? UiPalette.Hover : UiPalette.Raised))
            using (var pen = new Pen(_hover ? Color.FromArgb(44, 237, 237, 237) : UiPalette.Hairline, 1f))
            {
                g.FillPath(bg, path);
                g.DrawPath(pen, path);
            }

            bool hasVal = !string.IsNullOrEmpty(_selected);
            string display = hasVal ? _selected : _placeholder;
            using (var tb = new SolidBrush(hasVal ? UiPalette.TextPrimary : UiPalette.TextMuted))
            using (var sf = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap })
                g.DrawString(display, Font, tb, new RectangleF(10f, 0f, Width - 30f, Height), sf);

            float cx = Width - 15f;
            float cy = Height / 2f - 1.5f;
            using (var cp = new Pen(UiPalette.TextMuted, 1.5f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
            {
                g.DrawLine(cp, cx - 3.5f, cy, cx, cy + 3.5f);
                g.DrawLine(cp, cx, cy + 3.5f, cx + 3.5f, cy);
            }
        }

        private sealed class SystemFontPopup : Form
        {
            private const int EM_SETCUEBANNER = 0x1501;

            [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
            private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, string lParam);

            private readonly string[] _allFonts;
            private readonly System.Collections.Generic.List<string> _filtered = new System.Collections.Generic.List<string>();
            private readonly Action<string> _onChoose;
            private readonly string _current;
            private readonly TextBox _searchBox;
            private readonly FontListPanel _listPanel;

            public SystemFontPopup(string[] allFonts, string current, Action<string> onChoose)
            {
                _allFonts = allFonts;
                _current = current ?? "";
                _onChoose = onChoose;

                FormBorderStyle = FormBorderStyle.None;
                ShowInTaskbar = false;
                StartPosition = FormStartPosition.Manual;
                TopMost = true;
                BackColor = UiPalette.Surface;
                ClientSize = new Size(256, 296);
                DoubleBuffered = true;

                // Search input header
                var searchHost = new Panel { Left = 8, Top = 8, Width = 240, Height = 28, BackColor = UiPalette.InputBg };
                searchHost.Paint += delegate(object s, PaintEventArgs pe)
                {
                    pe.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                    using (GraphicsPath p = PillOverlay.CreateRoundedRectPath(new RectangleF(0.5f, 0.5f, searchHost.Width - 2f, searchHost.Height - 2f), 6f))
                    using (var bg = new SolidBrush(UiPalette.InputBg))
                    using (var pen = new Pen(UiPalette.Hairline, 1f))
                    {
                        pe.Graphics.FillPath(bg, p);
                        pe.Graphics.DrawPath(pen, p);
                    }
                };
                _searchBox = new TextBox
                {
                    Left = 8, Top = 6, Width = 224, Height = 16,
                    BorderStyle = BorderStyle.None,
                    BackColor = UiPalette.InputBg,
                    ForeColor = UiPalette.TextPrimary,
                    Font = new Font("Segoe UI", 8.8f)
                };
                _searchBox.HandleCreated += delegate
                {
                    SendMessage(_searchBox.Handle, EM_SETCUEBANNER, new IntPtr(1), "Search fonts");
                };
                _searchBox.TextChanged += delegate { ApplyFilter(); };
                _searchBox.KeyDown += OnSearchKeyDown;
                searchHost.Controls.Add(_searchBox);
                Controls.Add(searchHost);

                _listPanel = new FontListPanel
                {
                    Left = 4, Top = 42, Width = 248, Height = 248
                };
                _listPanel.ItemClicked += name =>
                {
                    if (_onChoose != null) _onChoose(name);
                    Close();
                };
                Controls.Add(_listPanel);

                ApplyFilter();

                Deactivate += delegate { Close(); };
                Shown += delegate { _searchBox.Focus(); };
            }

            private void ApplyFilter()
            {
                string q = (_searchBox.Text ?? "").Trim();
                _filtered.Clear();
                foreach (string f in _allFonts)
                {
                    if (q.Length == 0 || f.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0)
                        _filtered.Add(f);
                }
                _listPanel.SetItems(_filtered, _current);
            }

            private void OnSearchKeyDown(object sender, KeyEventArgs e)
            {
                if (e.KeyCode == Keys.Escape)
                {
                    e.SuppressKeyPress = true;
                    Close();
                }
                else if (e.KeyCode == Keys.Down)
                {
                    e.SuppressKeyPress = true;
                    _listPanel.MoveSelection(1);
                }
                else if (e.KeyCode == Keys.Up)
                {
                    e.SuppressKeyPress = true;
                    _listPanel.MoveSelection(-1);
                }
                else if (e.KeyCode == Keys.Enter)
                {
                    e.SuppressKeyPress = true;
                    string picked = _listPanel.GetHighlightedOrFirst();
                    if (!string.IsNullOrEmpty(picked) && _onChoose != null)
                        _onChoose(picked);
                    Close();
                }
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                base.OnPaint(e);
                using (var pen = new Pen(Color.FromArgb(48, 48, 54), 1f))
                    e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
            }
        }

        private sealed class FontListPanel : Control
        {
            private const int RowH = 26;
            private System.Collections.Generic.List<string> _items = new System.Collections.Generic.List<string>();
            private string _selected = "";
            private int _scrollOffset = 0;
            private int _hoverIdx = -1;

            public event Action<string> ItemClicked;

            public FontListPanel()
            {
                SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
                BackColor = UiPalette.Surface;
                Cursor = Cursors.Hand;
                Font = new Font("Segoe UI", 8.8f);
            }

            public void SetItems(System.Collections.Generic.List<string> items, string current)
            {
                _items = items;
                _selected = current ?? "";
                _scrollOffset = 0;
                _hoverIdx = _items.Count > 0 ? 0 : -1;

                // Scroll to currently selected system font if present
                for (int i = 0; i < _items.Count; i++)
                {
                    if (string.Equals(_items[i], _selected, StringComparison.OrdinalIgnoreCase))
                    {
                        _hoverIdx = i;
                        int vis = Math.Max(1, Height / RowH);
                        _scrollOffset = Math.Max(0, i - vis / 2);
                        ClampScroll();
                        break;
                    }
                }
                Invalidate();
            }

            public void MoveSelection(int delta)
            {
                if (_items.Count == 0) return;
                _hoverIdx = Math.Max(0, Math.Min(_items.Count - 1, _hoverIdx + delta));
                int vis = Math.Max(1, Height / RowH);
                if (_hoverIdx < _scrollOffset) _scrollOffset = _hoverIdx;
                if (_hoverIdx >= _scrollOffset + vis) _scrollOffset = _hoverIdx - vis + 1;
                ClampScroll();
                Invalidate();
            }

            public string GetHighlightedOrFirst()
            {
                if (_items.Count == 0) return null;
                if (_hoverIdx >= 0 && _hoverIdx < _items.Count) return _items[_hoverIdx];
                return _items[0];
            }

            private void ClampScroll()
            {
                int vis = Math.Max(1, Height / RowH);
                int maxScroll = Math.Max(0, _items.Count - vis);
                if (_scrollOffset < 0) _scrollOffset = 0;
                if (_scrollOffset > maxScroll) _scrollOffset = maxScroll;
            }

            protected override void OnMouseWheel(MouseEventArgs e)
            {
                base.OnMouseWheel(e);
                _scrollOffset += (e.Delta > 0 ? -3 : 3);
                ClampScroll();
                Invalidate();
            }

            protected override void OnMouseMove(MouseEventArgs e)
            {
                base.OnMouseMove(e);
                int idx = _scrollOffset + (e.Y / RowH);
                if (idx < 0 || idx >= _items.Count) idx = -1;
                if (idx != _hoverIdx) { _hoverIdx = idx; Invalidate(); }
            }

            protected override void OnMouseDown(MouseEventArgs e)
            {
                base.OnMouseDown(e);
                if (e.Button != MouseButtons.Left) return;
                int idx = _scrollOffset + (e.Y / RowH);
                if (idx >= 0 && idx < _items.Count)
                {
                    Action<string> h = ItemClicked;
                    if (h != null) h(_items[idx]);
                }
            }

            protected override void OnPaint(PaintEventArgs e)
            {
                Graphics g = e.Graphics;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
                g.Clear(UiPalette.Surface);

                if (_items.Count == 0)
                {
                    using (var tb = new SolidBrush(UiPalette.TextMuted))
                    using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                        g.DrawString("No matching fonts", Font, tb, ClientRectangle, sf);
                    return;
                }

                int vis = (Height / RowH) + 1;
                int end = Math.Min(_items.Count, _scrollOffset + vis);
                int contentW = Width - 10;

                using (var sf = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap })
                {
                    for (int i = _scrollOffset; i < end; i++)
                    {
                        int y = (i - _scrollOffset) * RowH;
                        string name = _items[i];
                        bool isSel = string.Equals(name, _selected, StringComparison.OrdinalIgnoreCase);
                        bool isHov = (i == _hoverIdx);

                        if (isHov || isSel)
                        {
                            var rr = new RectangleF(4f, y + 1f, contentW - 6f, RowH - 2f);
                            using (GraphicsPath p = PillOverlay.CreateRoundedRectPath(rr, 6f))
                            using (var b = new SolidBrush(isHov ? UiPalette.Raised : Color.FromArgb(30, 30, 33)))
                                g.FillPath(b, p);
                        }

                        Color tc = isSel ? UiPalette.Accent : (isHov ? UiPalette.TextPrimary : UiPalette.TextSecondary);
                        using (var tb = new SolidBrush(tc))
                            g.DrawString(name, Font, tb, new RectangleF(12f, y, contentW - 18f, RowH), sf);
                    }
                }

                // Minimal custom dark graphite scrollbar thumb
                int totalVis = Math.Max(1, Height / RowH);
                if (_items.Count > totalVis)
                {
                    float thumbH = Math.Max(22f, (totalVis / (float)_items.Count) * (Height - 8f));
                    float maxScroll = Math.Max(1f, _items.Count - totalVis);
                    float thumbY = 4f + (_scrollOffset / maxScroll) * (Height - 8f - thumbH);
                    var tr = new RectangleF(Width - 6f, thumbY, 3.5f, thumbH);
                    using (GraphicsPath tp = PillOverlay.CreateRoundedRectPath(tr, 1.75f))
                    using (var tb = new SolidBrush(Color.FromArgb(72, 72, 78)))
                        g.FillPath(tb, tp);
                }
            }
        }
    }

    /// <summary>
    /// Quiet graphite flat button (supports optional swatch dot and right-aligned meta label).
    /// </summary>
    internal sealed class FlatButton : Control
    {
        private bool _hover = false;
        public Color? SwatchColor = null;
        public Color? HoverForeColor = null;
        public string RightMeta = null;
        public int Radius = 7;
        public bool LeftAlign = false;

        public FlatButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            ForeColor = UiPalette.TextPrimary;
            Font = new Font("Segoe UI", 8.8f, FontStyle.Regular);
            Size = new Size(92, 32);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Surface);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, Radius))
            using (var fill = new SolidBrush(_hover ? UiPalette.Hover : UiPalette.Raised))
            using (var border = new Pen(_hover ? Color.FromArgb(40, 237, 237, 237) : UiPalette.Hairline, 1f))
            {
                g.FillPath(fill, path);
                g.DrawPath(border, path);
            }

            float left = 10f;
            if (SwatchColor.HasValue)
            {
                float sw = 8f;
                using (var sb = new SolidBrush(SwatchColor.Value))
                using (var sp = new Pen(Color.FromArgb(70, 255, 255, 255), 1f))
                {
                    g.FillEllipse(sb, 10f, (Height - sw) / 2f, sw, sw);
                    g.DrawEllipse(sp, 10f, (Height - sw) / 2f, sw, sw);
                }
                left = 24f;
            }

            Color tc = (_hover && HoverForeColor.HasValue) ? HoverForeColor.Value : ForeColor;
            using (var tb = new SolidBrush(tc))
            using (var sf = new StringFormat { LineAlignment = StringAlignment.Center })
            {
                if (LeftAlign || !string.IsNullOrEmpty(RightMeta))
                {
                    sf.Alignment = StringAlignment.Near;
                    g.DrawString(Text, Font, tb, new RectangleF(left, 0f, Width - left - 10f, Height), sf);
                }
                else
                {
                    sf.Alignment = StringAlignment.Center;
                    float xOff = SwatchColor.HasValue ? 18f : 0f;
                    g.DrawString(Text, Font, tb, new RectangleF(xOff, 0f, Width - xOff - (SwatchColor.HasValue ? 4f : 0f), Height), sf);
                }
            }

            if (!string.IsNullOrEmpty(RightMeta))
            {
                using (var mf = new Font("Consolas", 8.0f))
                using (var mb = new SolidBrush(UiPalette.TextMuted))
                using (var sf = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center })
                {
                    g.DrawString(RightMeta, mf, mb, new RectangleF(0f, 0f, Width - 10f, Height), sf);
                }
            }
        }
    }

    /// <summary>
    /// Hairline-ruled graphite settings group panel with optional horizontal row dividers.
    /// </summary>
    internal sealed class RuledGroup : Panel
    {
        public string Title = "";
        public int[] DividerYs = new int[0];

        public RuledGroup()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = UiPalette.Surface;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Canvas);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, 12f))
            using (var bg = new SolidBrush(UiPalette.Surface))
            using (var border = new Pen(UiPalette.Hairline, 1f))
            {
                g.FillPath(bg, path);
                g.DrawPath(border, path);
            }

            if (!string.IsNullOrEmpty(Title))
            {
                using (var f = new Font("Segoe UI", 9.0f, FontStyle.Bold))
                using (var b = new SolidBrush(UiPalette.TextSecondary))
                    g.DrawString(Title, f, b, 16, 10);
            }

            if (DividerYs != null && DividerYs.Length > 0)
            {
                using (var p = new Pen(UiPalette.HairlineSoft, 1f))
                {
                    foreach (int y in DividerYs)
                        g.DrawLine(p, 16, y, Width - 16, y);
                }
            }
        }
    }

    /// <summary>
    /// Compact color swatch chip with hex code readout and native ColorDialog on click.
    /// </summary>
    internal sealed class ColorPickerChip : Control
    {
        private Color _color = Color.Black;
        private bool _hover = false;

        public event EventHandler ColorChanged;

        public Color SelectedColor
        {
            get { return _color; }
            set
            {
                if (_color.ToArgb() != value.ToArgb())
                {
                    _color = Color.FromArgb(255, value.R, value.G, value.B);
                    Invalidate();
                    EventHandler h = ColorChanged;
                    if (h != null) h(this, EventArgs.Empty);
                }
            }
        }

        public void SetColorSilent(Color c)
        {
            _color = Color.FromArgb(255, c.R, c.G, c.B);
            Invalidate();
        }

        public ColorPickerChip()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Size = new Size(112, 28);
            Font = new Font("Consolas", 8.8f, FontStyle.Regular);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnClick(EventArgs e)
        {
            base.OnClick(e);
            using (var dlg = new ColorDialog { Color = _color, FullOpen = true })
            {
                if (dlg.ShowDialog(FindForm()) == DialogResult.OK)
                    SelectedColor = dlg.Color;
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Surface);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, 7f))
            using (var bg = new SolidBrush(_hover ? UiPalette.Hover : UiPalette.InputBg))
            using (var border = new Pen(_hover ? Color.FromArgb(55, 237, 237, 237) : UiPalette.Hairline, 1f))
            {
                g.FillPath(bg, path);
                g.DrawPath(border, path);
            }

            var swRect = new RectangleF(6f, 5f, 16f, Height - 11f);
            using (GraphicsPath sp = PillOverlay.CreateRoundedRectPath(swRect, 4f))
            using (var sb = new SolidBrush(_color))
            using (var sBorder = new Pen(Color.FromArgb(70, 255, 255, 255), 1f))
            {
                g.FillPath(sb, sp);
                g.DrawPath(sBorder, sp);
            }

            string hex = AppSettings.ToHexColor(_color);
            using (var tb = new SolidBrush(UiPalette.TextPrimary))
            using (var sf = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center })
                g.DrawString(hex, Font, tb, new RectangleF(28f, 0f, Width - 32f, Height), sf);
        }
    }

    /// <summary>
    /// Compact 1.5px vector social link icon button matching the graphite + warm brass instrument theme.
    /// </summary>
    internal sealed class SocialIconButton : Control
    {
        private bool _hover = false;
        public SocialIconKind Kind = SocialIconKind.Linktree;
        public string Url = "";

        public SocialIconButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            Size = new Size(40, 30);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hover = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = false; Invalidate(); }

        protected override void OnClick(EventArgs e)
        {
            base.OnClick(e);
            if (!string.IsNullOrEmpty(Url))
            {
                try
                {
                    System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Url) { UseShellExecute = true });
                }
                catch { }
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Sidebar);

            var rect = new RectangleF(0.5f, 0.5f, Width - 2f, Height - 2f);
            using (GraphicsPath path = PillOverlay.CreateRoundedRectPath(rect, 7f))
            using (var bg = new SolidBrush(_hover ? UiPalette.Raised : UiPalette.Surface))
            using (var border = new Pen(_hover ? Color.FromArgb(46, 226, 164, 77) : UiPalette.Hairline, 1f))
            {
                g.FillPath(bg, path);
                g.DrawPath(border, path);
            }

            Color col = _hover ? UiPalette.Accent : UiPalette.TextSecondary;
            float cx = Width / 2f;
            float cy = Height / 2f;

            using (var pen = new Pen(col, 1.5f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
            using (var fill = new SolidBrush(col))
            {
                switch (Kind)
                {
                    case SocialIconKind.Linktree:
                        // Recognizable Linktree star/branch glyph
                        g.DrawLine(pen, cx, cy - 6f, cx, cy + 1.5f);
                        g.DrawLine(pen, cx, cy + 2.5f, cx, cy + 6f);
                        g.DrawLine(pen, cx - 5.2f, cy - 1.2f, cx + 5.2f, cy - 1.2f);
                        g.DrawLine(pen, cx - 3.8f, cy - 4.8f, cx + 3.8f, cy + 2.4f);
                        g.DrawLine(pen, cx + 3.8f, cy - 4.8f, cx - 3.8f, cy + 2.4f);
                        break;

                    case SocialIconKind.YouTube:
                        using (GraphicsPath box = PillOverlay.CreateRoundedRectPath(new RectangleF(cx - 7.5f, cy - 5.2f, 15f, 10.4f), 3f))
                            g.DrawPath(pen, box);
                        var tri = new PointF[] {
                            new PointF(cx - 2f, cy - 2.6f),
                            new PointF(cx - 2f, cy + 2.6f),
                            new PointF(cx + 3f, cy)
                        };
                        g.FillPolygon(fill, tri);
                        break;

                    case SocialIconKind.Instagram:
                        using (GraphicsPath sq = PillOverlay.CreateRoundedRectPath(new RectangleF(cx - 6f, cy - 6f, 12f, 12f), 3.2f))
                            g.DrawPath(pen, sq);
                        g.DrawEllipse(pen, cx - 2.8f, cy - 2.8f, 5.6f, 5.6f);
                        g.FillEllipse(fill, cx + 2.7f, cy - 4.2f, 1.8f, 1.8f);
                        break;

                    case SocialIconKind.Facebook:
                        // Clean rounded-stroke lowercase 'f' glyph
                        g.DrawArc(pen, cx - 0.5f, cy - 6.2f, 6.2f, 5.6f, 180f, 95f);
                        g.DrawLine(pen, cx - 0.5f, cy - 3.4f, cx - 0.5f, cy + 6.2f);
                        g.DrawLine(pen, cx - 3.2f, cy - 0.4f, cx + 2.4f, cy - 0.4f);
                        break;

                    case SocialIconKind.Website:
                        g.DrawEllipse(pen, cx - 6f, cy - 6f, 12f, 12f);
                        g.DrawEllipse(pen, cx - 2.8f, cy - 6f, 5.6f, 12f);
                        g.DrawLine(pen, cx - 5.6f, cy, cx + 5.6f, cy);
                        break;
                }
            }
        }
    }

    /// <summary>
    /// Crisp two-tone compound wordmark ("WPM" in primary ivory + "Pill" in warm brass)
    /// rendered with typographic kerning so both halves read seamlessly as one brand mark.
    /// </summary>
    internal sealed class TwoToneWordmark : Control
    {
        public string PartOne = "WPM ";
        public string PartTwo = "Pill";
        public Color ColorOne = UiPalette.TextPrimary;
        public Color ColorTwo = UiPalette.Accent;

        public TwoToneWordmark()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            Font = new Font("Segoe UI", 14.0f, FontStyle.Bold);
            Size = new Size(168, 26);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(Parent != null ? Parent.BackColor : UiPalette.Sidebar);

            using (var sf = new StringFormat(StringFormat.GenericTypographic))
            using (var b1 = new SolidBrush(ColorOne))
            using (var b2 = new SolidBrush(ColorTwo))
            {
                sf.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces;
                SizeF s1 = g.MeasureString(PartOne, Font, PointF.Empty, sf);
                float y = (Height - s1.Height) * 0.5f;
                g.DrawString(PartOne, Font, b1, 0f, y, sf);
                g.DrawString(PartTwo, Font, b2, s1.Width + 0.5f, y, sf);
            }
        }
    }

    /// <summary>
    /// Smooth owner-drawn scrollable daily records table (no harsh light Win32 scrollbars).
    /// Displays daily calendar records of words and characters typed with hairline dividers.
    /// </summary>
    internal sealed class DailyRecordsListControl : Control
    {
        private const int RowH = 26;
        private List<DailyStatEntry> _entries = new List<DailyStatEntry>();
        private int _scrollOffset = 0;
        private readonly Font _dateFont = new Font("Segoe UI", 8.8f);
        private readonly Font _countFont = new Font("Consolas", 8.8f);

        public DailyRecordsListControl()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = UiPalette.Surface;
        }

        public void SetEntries(List<DailyStatEntry> entries)
        {
            _entries = entries ?? new List<DailyStatEntry>();
            ClampScroll();
            Invalidate();
        }

        private void ClampScroll()
        {
            int vis = Math.Max(1, Height / RowH);
            int maxScroll = Math.Max(0, _entries.Count - vis);
            if (_scrollOffset < 0) _scrollOffset = 0;
            if (_scrollOffset > maxScroll) _scrollOffset = maxScroll;
        }

        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            _scrollOffset += (e.Delta > 0 ? -2 : 2);
            ClampScroll();
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(UiPalette.Surface);

            if (_entries.Count == 0)
            {
                using (var tb = new SolidBrush(UiPalette.TextMuted))
                using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                    g.DrawString("Start typing to record daily stats", _dateFont, tb, ClientRectangle, sf);
                return;
            }

            int vis = Math.Max(1, Height / RowH);
            bool hasScroll = _entries.Count > vis;
            int rightPad = hasScroll ? 14 : 4;
            int end = Math.Min(_entries.Count, _scrollOffset + vis + 1);

            using (var divPen = new Pen(UiPalette.HairlineSoft, 1f))
            using (var sfLeft = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap, Trimming = StringTrimming.EllipsisCharacter })
            using (var sfRight = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            {
                for (int i = _scrollOffset; i < end; i++)
                {
                    int rowTop = (i - _scrollOffset) * RowH;
                    if (rowTop >= Height) break;

                    if (i > _scrollOffset)
                    {
                        g.DrawLine(divPen, 4, rowTop, Width - rightPad, rowTop);
                    }

                    DailyStatEntry d = _entries[i];
                    bool isToday = (i == 0);
                    string dateLabel = DailyStats.FormatFriendlyDate(d.DateKey);
                    string countLabel = string.Format("{0:N0} words  ·  {1:N0} chars", d.Words, d.Chars);

                    using (var lb = new SolidBrush(isToday ? UiPalette.TextPrimary : UiPalette.TextSecondary))
                        g.DrawString(dateLabel, _dateFont, lb, new RectangleF(4f, rowTop, 210f, RowH), sfLeft);

                    using (var cb = new SolidBrush(isToday ? UiPalette.Accent : UiPalette.TextSecondary))
                        g.DrawString(countLabel, _countFont, cb, new RectangleF(214f, rowTop, Width - 214f - rightPad, RowH), sfRight);
                }
            }

            if (hasScroll)
            {
                float thumbH = Math.Max(20f, (vis / (float)_entries.Count) * (Height - 6f));
                float maxScroll = Math.Max(1f, _entries.Count - vis);
                float thumbY = 3f + (_scrollOffset / maxScroll) * (Height - 6f - thumbH);
                var tr = new RectangleF(Width - 6f, thumbY, 3.5f, thumbH);
                using (GraphicsPath tp = PillOverlay.CreateRoundedRectPath(tr, 1.75f))
                using (var tb = new SolidBrush(Color.FromArgb(72, 72, 78)))
                    g.FillPath(tb, tp);
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                _dateFont.Dispose();
                _countFont.Dispose();
            }
            base.Dispose(disposing);
        }
    }

    /// <summary>
    /// Precision graphite + warm brass vector bar graph for Daily (24h), Weekly (7d), and Monthly (30d)
    /// word/character typing activity with interactive hover inspection.
    /// </summary>
    internal sealed class StatsChartControl : Control
    {
        private List<StatsBarPoint> _points = new List<StatsBarPoint>();
        private StatsRange _range = StatsRange.Monthly;
        private bool _showChars = false;
        private int _hoveredIndex = -1;
        private readonly Font _axisFont = new Font("Consolas", 7.6f);

        public event Action<StatsBarPoint?> HoverChanged;

        public StatsChartControl()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.ResizeRedraw, true);
            BackColor = UiPalette.Surface;
        }

        public void SetData(List<StatsBarPoint> points, StatsRange range, bool showChars)
        {
            _points = points ?? new List<StatsBarPoint>();
            _range = range;
            _showChars = showChars;
            if (_hoveredIndex >= _points.Count) _hoveredIndex = -1;
            Invalidate();
        }

        private float PlotLeft { get { return 8f; } }
        private float PlotRight { get { return Width - 42f; } }
        private float PlotTop { get { return 10f; } }
        private float PlotBottom { get { return Height - 22f; } }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            int idx = -1;
            float plotW = PlotRight - PlotLeft;
            if (_points.Count > 0 && plotW > 8f && e.X >= PlotLeft && e.X <= PlotRight && e.Y >= 0 && e.Y <= PlotBottom + 4)
            {
                float slotW = plotW / _points.Count;
                idx = (int)((e.X - PlotLeft) / slotW);
                if (idx < 0 || idx >= _points.Count) idx = -1;
            }
            if (idx != _hoveredIndex)
            {
                _hoveredIndex = idx;
                Invalidate();
                Action<StatsBarPoint?> h = HoverChanged;
                if (h != null) h(idx >= 0 ? (StatsBarPoint?)_points[idx] : null);
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (_hoveredIndex != -1)
            {
                _hoveredIndex = -1;
                Invalidate();
                Action<StatsBarPoint?> h = HoverChanged;
                if (h != null) h(null);
            }
        }

        private static long NiceCeiling(long maxVal)
        {
            if (maxVal <= 10) return 10;
            double exp = Math.Pow(10.0, Math.Floor(Math.Log10(maxVal)));
            double frac = maxVal / exp;
            double nice = frac <= 1.0 ? 1.0 : (frac <= 2.0 ? 2.0 : (frac <= 5.0 ? 5.0 : 10.0));
            return Math.Max(10L, (long)Math.Ceiling(nice * exp));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            g.Clear(UiPalette.Surface);

            float pLeft = PlotLeft;
            float pRight = PlotRight;
            float pTop = PlotTop;
            float pBottom = PlotBottom;
            float pW = Math.Max(10f, pRight - pLeft);
            float pH = Math.Max(10f, pBottom - pTop);

            long rawMax = 0;
            for (int i = 0; i < _points.Count; i++)
            {
                long v = _showChars ? _points[i].Chars : _points[i].Words;
                if (v > rawMax) rawMax = v;
            }
            long ceilVal = NiceCeiling(rawMax);

            // 3 quiet horizontal hairline gridlines (top / mid / baseline) + right Y-axis labels
            using (var gridPen = new Pen(UiPalette.HairlineSoft, 1f))
            using (var basePen = new Pen(UiPalette.Hairline, 1f))
            using (var axisBrush = new SolidBrush(UiPalette.TextMuted))
            using (var sfRight = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center })
            {
                float midY = pTop + pH * 0.5f;
                g.DrawLine(gridPen, pLeft, pTop, pRight, pTop);
                g.DrawLine(gridPen, pLeft, midY, pRight, midY);
                g.DrawLine(basePen, pLeft, pBottom, pRight, pBottom);

                g.DrawString(DailyStats.FormatCompact(ceilVal), _axisFont, axisBrush, new RectangleF(pRight + 2f, pTop - 7f, 38f, 14f), sfRight);
                g.DrawString(DailyStats.FormatCompact(ceilVal / 2), _axisFont, axisBrush, new RectangleF(pRight + 2f, midY - 7f, 38f, 14f), sfRight);
                g.DrawString("0", _axisFont, axisBrush, new RectangleF(pRight + 2f, pBottom - 7f, 38f, 14f), sfRight);
            }

            if (_points.Count == 0) return;

            int n = _points.Count;
            float slotW = pW / n;
            float gap = (n <= 7) ? 14f : (n <= 24 ? 4f : 3f);
            float barW = Math.Max(3f, Math.Min(34f, slotW - gap));

            using (var hoverBg = new SolidBrush(Color.FromArgb(16, 226, 164, 77)))
            using (var barActive = new SolidBrush(UiPalette.Accent))
            using (var barHover = new SolidBrush(UiPalette.AccentHover))
            using (var barNormal = new SolidBrush(Color.FromArgb(150, 226, 164, 77)))
            using (var barEmpty = new SolidBrush(Color.FromArgb(24, 237, 237, 237)))
            {
                for (int i = 0; i < n; i++)
                {
                    float slotX = pLeft + i * slotW;
                    float bx = slotX + (slotW - barW) * 0.5f;

                    if (i == _hoveredIndex)
                    {
                        g.FillRectangle(hoverBg, slotX + 1f, pTop, Math.Max(2f, slotW - 2f), pH);
                    }

                    long v = _showChars ? _points[i].Chars : _points[i].Words;
                    if (v <= 0)
                    {
                        g.FillRectangle(barEmpty, bx, pBottom - 2f, barW, 2f);
                    }
                    else
                    {
                        float bh = Math.Max(3f, (float)((v / (double)ceilVal) * (pH - 2f)));
                        float by = pBottom - bh;
                        var br = new RectangleF(bx, by, barW, bh);
                        float rad = Math.Min(3.5f, Math.Min(barW * 0.4f, bh * 0.4f));
                        Brush fill = (i == _hoveredIndex) ? barHover : (_points[i].IsCurrent ? barActive : barNormal);
                        using (GraphicsPath bp = PillOverlay.CreateRoundedRectPath(br, rad))
                            g.FillPath(fill, bp);
                    }
                }
            }

            // X-axis labels spaced cleanly with zero overlap
            using (var axisBrush = new SolidBrush(UiPalette.TextMuted))
            using (var todayBrush = new SolidBrush(UiPalette.TextSecondary))
            using (var sfCenter = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            {
                for (int i = 0; i < n; i++)
                {
                    bool drawTick = false;
                    if (_range == StatsRange.Weekly)
                        drawTick = true;
                    else if (_range == StatsRange.Daily)
                        drawTick = (i == 0 || i == 6 || i == 12 || i == 18 || i == 23);
                    else
                        drawTick = (i == 0 || i == 9 || i == 19 || i == n - 1);

                    if (!drawTick) continue;
                    float cx = pLeft + (i + 0.5f) * slotW;
                    float lw = (_range == StatsRange.Monthly) ? 46f : 38f;
                    float lx = Math.Max(pLeft, Math.Min(pRight - lw, cx - lw * 0.5f));
                    g.DrawString(_points[i].Label, _axisFont, _points[i].IsCurrent ? todayBrush : axisBrush, new RectangleF(lx, pBottom + 4f, lw, 16f), sfCenter);
                }
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) _axisFont.Dispose();
            base.Dispose(disposing);
        }
    }
}
