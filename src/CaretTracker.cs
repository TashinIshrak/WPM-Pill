using System;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using Accessibility;

namespace LiveWPM
{
    internal struct CaretSample
    {
        public bool HasCaret;
        public bool IsPasswordField;
        public Rectangle Rect; // Physical screen pixels
        public double TimestampSeconds;
    }

    /// <summary>
    /// Tracks the active text caret across Windows apps using a 4-layer strategy:
    /// 1. Real-time WinEvent hook (EVENT_OBJECT_LOCATIONCHANGE for OBJID_CARET)
    /// 2. Win32 GetGUIThreadInfo (classic Win32 Edit/RichEdit/Scintilla/etc.)
    /// 3. MSAA AccessibleObjectFromWindow(OBJID_CARET) (Chromium/Firefox/Electron/VS Code/Office)
    /// 4. Native UIA3 COM (CUIAutomation8 TextPattern2.GetCaretRange / TextPattern.GetSelection)
    ///    on a dedicated background MTA thread so typing and rendering never block.
    /// </summary>
    internal sealed class CaretTracker : IDisposable
    {
        private const uint EVENT_OBJECT_LOCATIONCHANGE = 0x800B;
        private const uint WINEVENT_OUTOFCONTEXT = 0x0000;
        private const uint WINEVENT_SKIPOWNPROCESS = 0x0002;
        private const int OBJID_CARET = -8;
        private const int CHILDID_SELF = 0;

        private const int UIA_TextPatternId = 10014;
        private const int UIA_TextPattern2Id = 10024;
        private const int TextUnit_Character = 0;
        private const int TextPatternRangeEndpoint_Start = 0;
        private const int TextPatternRangeEndpoint_End = 1;

        private static Guid IID_IAccessible = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");

        private delegate void WinEventDelegate(
            IntPtr hWinEventHook, uint eventType, IntPtr hwnd,
            int idObject, int idChild, uint dwEventThread, uint dwmsEventTime);

        [StructLayout(LayoutKind.Sequential)]
        private struct RECT
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct POINT
        {
            public int X;
            public int Y;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct GUITHREADINFO
        {
            public int cbSize;
            public int flags;
            public IntPtr hwndActive;
            public IntPtr hwndFocus;
            public IntPtr hwndCapture;
            public IntPtr hwndMenuOwner;
            public IntPtr hwndMoveSize;
            public IntPtr hwndCaret;
            public RECT rcCaret;
        }

        [DllImport("user32.dll")]
        private static extern IntPtr SetWinEventHook(
            uint eventMin, uint eventMax, IntPtr hmodWinEventProc,
            WinEventDelegate lpfnWinEventProc, uint idProcess, uint idThread, uint dwFlags);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UnhookWinEvent(IntPtr hWinEventHook);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetGUIThreadInfo(uint idThread, ref GUITHREADINFO lpgui);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool ClientToScreen(IntPtr hWnd, ref POINT lpPoint);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetCursorPos(out POINT lpPoint);

        [DllImport("oleacc.dll")]
        private static extern int AccessibleObjectFromWindow(
            IntPtr hwnd, uint dwId, ref Guid riid,
            [MarshalAs(UnmanagedType.Interface)] out object ppvObject);

        [DllImport("oleacc.dll")]
        private static extern int AccessibleObjectFromEvent(
            IntPtr hwnd, int dwId, int dwChildId,
            [MarshalAs(UnmanagedType.Interface)] out IAccessible ppacc,
            out object pvarChild);

        // --- Verified UIAutomationCore.dll COM interfaces (exact vtable order) ---

        [ComImport, Guid("e22ad333-b25f-460c-83d0-0581107395c9")]
        private class CUIAutomation8 { }

        [ComImport, Guid("30cbe57d-d9d0-452a-ab13-7ac5ac4825ee"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IUIAutomation
        {
            [PreserveSig] int _0_CompareElements();
            [PreserveSig] int _1_CompareRuntimeIds();
            [PreserveSig] int _2_GetRootElement();
            [PreserveSig] int _3_ElementFromHandle();
            [PreserveSig] int _4_ElementFromPoint();
            [PreserveSig] int GetFocusedElement(out IUIAutomationElement element);
        }

        [ComImport, Guid("d22108aa-8ac5-49a5-837b-37bbb3d7591e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IUIAutomationElement
        {
            [PreserveSig] int _0_SetFocus();
            [PreserveSig] int _1_GetRuntimeId();
            [PreserveSig] int _2_FindFirst();
            [PreserveSig] int _3_FindAll();
            [PreserveSig] int _4_FindFirstBuildCache();
            [PreserveSig] int _5_FindAllBuildCache();
            [PreserveSig] int _6_BuildUpdatedCache();
            [PreserveSig] int _7_GetCurrentPropertyValue();
            [PreserveSig] int _8_GetCurrentPropertyValueEx();
            [PreserveSig] int _9_GetCachedPropertyValue();
            [PreserveSig] int _10_GetCachedPropertyValueEx();
            [PreserveSig] int _11_GetCurrentPatternAs();
            [PreserveSig] int _12_GetCachedPatternAs();
            [PreserveSig] int GetCurrentPattern(int patternId, [MarshalAs(UnmanagedType.IUnknown)] out object patternObject);
            [PreserveSig] int _14_GetCachedPattern();
            [PreserveSig] int _15_GetCachedParent();
            [PreserveSig] int _16_GetCachedChildren();
            [PreserveSig] int _17_CurrentProcessId();
            [PreserveSig] int _18_CurrentControlType();
            [PreserveSig] int _19_CurrentLocalizedControlType();
            [PreserveSig] int _20_CurrentName();
            [PreserveSig] int _21_CurrentAcceleratorKey();
            [PreserveSig] int _22_CurrentAccessKey();
            [PreserveSig] int _23_CurrentHasKeyboardFocus();
            [PreserveSig] int _24_CurrentIsKeyboardFocusable();
            [PreserveSig] int _25_CurrentIsEnabled();
            [PreserveSig] int _26_CurrentAutomationId();
            [PreserveSig] int _27_CurrentClassName();
            [PreserveSig] int _28_CurrentHelpText();
            [PreserveSig] int _29_CurrentCulture();
            [PreserveSig] int _30_CurrentIsControlElement();
            [PreserveSig] int _31_CurrentIsContentElement();
            [PreserveSig] int get_CurrentIsPassword(out int retVal);
            [PreserveSig] int _33_CurrentNativeWindowHandle();
            [PreserveSig] int _34_CurrentItemType();
            [PreserveSig] int _35_CurrentIsOffscreen();
            [PreserveSig] int _36_CurrentOrientation();
            [PreserveSig] int _37_CurrentFrameworkId();
            [PreserveSig] int _38_CurrentIsRequiredForForm();
            [PreserveSig] int _39_CurrentItemStatus();
            [PreserveSig] int get_CurrentBoundingRectangle(out RECT retVal);
        }

        [ComImport, Guid("32eba289-3583-42c9-9c59-3b6d9a1e9b6a"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IUIAutomationTextPattern
        {
            [PreserveSig] int _0_RangeFromPoint();
            [PreserveSig] int _1_RangeFromChild();
            [PreserveSig] int GetSelection(out IUIAutomationTextRangeArray ranges);
            [PreserveSig] int _3_GetVisibleRanges();
            [PreserveSig] int _4_DocumentRange();
            [PreserveSig] int _5_SupportedTextSelection();
        }

        [ComImport, Guid("506a921a-fcc9-409f-b23b-37eb74106872"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IUIAutomationTextPattern2
        {
            // Inherited IUIAutomationTextPattern vtable slots (0..5)
            [PreserveSig] int _0_RangeFromPoint();
            [PreserveSig] int _1_RangeFromChild();
            [PreserveSig] int GetSelection(out IUIAutomationTextRangeArray ranges);
            [PreserveSig] int _3_GetVisibleRanges();
            [PreserveSig] int _4_DocumentRange();
            [PreserveSig] int _5_SupportedTextSelection();
            // IUIAutomationTextPattern2 own vtable slots (6..7)
            [PreserveSig] int _6_RangeFromAnnotation();
            [PreserveSig] int GetCaretRange(out int isActive, out IUIAutomationTextRange range);
        }

        [ComImport, Guid("ce4ae76a-e717-4c98-81ea-47371d028eb6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IUIAutomationTextRangeArray
        {
            [PreserveSig] int get_Length(out int length);
            [PreserveSig] int GetElement(int index, out IUIAutomationTextRange element);
        }

        [ComImport, Guid("a543cc6a-f4ae-494b-8239-c814481187a8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IUIAutomationTextRange
        {
            [PreserveSig] int Clone(out IUIAutomationTextRange clonedRange);
            [PreserveSig] int _1_Compare();
            [PreserveSig] int _2_CompareEndpoints();
            [PreserveSig] int ExpandToEnclosingUnit(int unit);
            [PreserveSig] int _4_FindAttribute();
            [PreserveSig] int _5_FindText();
            [PreserveSig] int _6_GetAttributeValue();
            [PreserveSig] int GetBoundingRectangles([MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_R8)] out double[] boundingRects);
            [PreserveSig] int _8_GetEnclosingElement();
            [PreserveSig] int _9_GetText();
            [PreserveSig] int _10_Move();
            [PreserveSig] int MoveEndpointByUnit(int endpoint, int unit, int count, out int moved);
        }

        private readonly WinEventDelegate _winEventProc;
        private IntPtr _winEventHook = IntPtr.Zero;
        private readonly Stopwatch _clock = Stopwatch.StartNew();

        private readonly object _sync = new object();
        private CaretSample _latest;
        private bool _focusedIsPassword = false;
        private IntPtr _lastForegroundHwnd = IntPtr.Zero;
        private IntPtr _lastPwdCheckFg = IntPtr.Zero;
        private IntPtr _lastPwdCheckFocus = IntPtr.Zero;
        private double _lastPwdCheckTime = -100.0;
        private double _lastWinEventTime = -100.0;
        private volatile bool _activeTracking = false;

        public bool ActiveTracking
        {
            get { return _activeTracking; }
            set { _activeTracking = value; }
        }

        private readonly AutoResetEvent _pollSignal = new AutoResetEvent(false);
        private Thread _workerThread;
        private volatile bool _disposed = false;

        public CaretTracker()
        {
            _winEventProc = WinEventCallback;
        }

        public void Start()
        {
            if (_winEventHook == IntPtr.Zero)
            {
                _winEventHook = SetWinEventHook(
                    EVENT_OBJECT_LOCATIONCHANGE,
                    EVENT_OBJECT_LOCATIONCHANGE,
                    IntPtr.Zero,
                    _winEventProc,
                    0, 0,
                    WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
            }

            if (_workerThread == null)
            {
                _workerThread = new Thread(WorkerLoop);
                _workerThread.Name = "LiveWPM-CaretWorker";
                _workerThread.IsBackground = true;
                // MTA is recommended by Microsoft for UIA client calls to prevent cross-apartment deadlocks
                _workerThread.SetApartmentState(ApartmentState.MTA);
                _workerThread.Start();
            }
        }

        /// <summary>
        /// Signals the background worker to refresh caret location (non-blocking, coalesced).
        /// Kept ultra-fast so the low-level keyboard hook never stalls.
        /// </summary>
        public void RequestRefresh()
        {
            if (_disposed) return;

            try
            {
                _pollSignal.Set();
            }
            catch
            {
                // Ignore if disposed during shutdown
            }
        }

        public CaretSample GetLatest(bool allowMouseFallback)
        {
            double now = _clock.Elapsed.TotalSeconds;
            IntPtr fg = GetForegroundWindow();

            CaretSample snap;
            lock (_sync)
            {
                // If user switched foreground window, invalidate stale caret from the previous window
                if (fg != IntPtr.Zero && fg != _lastForegroundHwnd)
                {
                    _lastForegroundHwnd = fg;
                    _focusedIsPassword = false;
                    if (now - _latest.TimestampSeconds > 0.15)
                    {
                        _latest.HasCaret = false;
                        _latest.IsPasswordField = false;
                    }
                }
                snap = _latest;
                snap.IsPasswordField = _focusedIsPassword;
            }

            if (snap.IsPasswordField)
                return snap;

            // Caret sample valid for up to 2.5s within the same window
            if (snap.HasCaret && (now - snap.TimestampSeconds) < 2.5)
                return snap;

            if (allowMouseFallback)
            {
                POINT pt;
                if (GetCursorPos(out pt))
                {
                    return new CaretSample
                    {
                        HasCaret = true,
                        IsPasswordField = false,
                        Rect = new Rectangle(pt.X, pt.Y, 2, 20),
                        TimestampSeconds = now
                    };
                }
            }

            return new CaretSample { HasCaret = false, IsPasswordField = false };
        }

        private void WinEventCallback(
            IntPtr hWinEventHook, uint eventType, IntPtr hwnd,
            int idObject, int idChild, uint dwEventThread, uint dwmsEventTime)
        {
            if (idObject != OBJID_CARET || hwnd == IntPtr.Zero) return;

            try
            {
                IAccessible acc;
                object varChild;
                int hr = AccessibleObjectFromEvent(hwnd, idObject, idChild, out acc, out varChild);
                if (hr == 0 && acc != null)
                {
                    try
                    {
                        int x, y, w, h;
                        acc.accLocation(out x, out y, out w, out h, varChild ?? CHILDID_SELF);
                        if (IsReasonableCaretRect(x, y, w, h))
                        {
                            PublishCaret(new Rectangle(x, y, Math.Max(1, w), Math.Max(12, h)), true);
                        }
                    }
                    finally
                    {
                        Marshal.ReleaseComObject(acc);
                    }
                }
            }
            catch
            {
                // Target app may close or deny accessibility queries mid-event.
            }
        }

        private void WorkerLoop()
        {
            IUIAutomation uia = null;
            bool uiaTried = false;

            while (!_disposed)
            {
                // Poll continuously at ~40Hz while the pill is actively visible, or sleep completely when idle
                int waitMs = _activeTracking ? 24 : Timeout.Infinite;
                bool signaled = _pollSignal.WaitOne(waitMs);
                if (_disposed) break;

                if (signaled)
                {
                    // Short 6ms settle lets the target app commit the new caret position after WM_KEYDOWN
                    Thread.Sleep(6);
                    if (_disposed) break;
                    _pollSignal.Reset();
                }

                try
                {
                    PollActiveCaret(ref uia, ref uiaTried);
                }
                catch
                {
                    // Never crash worker on misbehaving target apps
                }
            }

            if (uia != null)
            {
                try { Marshal.ReleaseComObject(uia); } catch { }
            }
        }

        private void PollActiveCaret(ref IUIAutomation uia, ref bool uiaTried)
        {
            double now = _clock.Elapsed.TotalSeconds;

            IntPtr fg = GetForegroundWindow();
            IntPtr focusHwnd = fg;
            Rectangle guiRect = Rectangle.Empty;
            bool gotGui = TryGetGuiThreadInfoSnapshot(fg, out focusHwnd, out guiRect);

            // 1. Check if WinEvent pushed an ultra-fresh caret within the last 80ms
            bool recentWinEvent;
            lock (_sync)
            {
                recentWinEvent = _latest.HasCaret && (now - _lastWinEventTime) < 0.08;
            }

            bool publishedFastCaret = false;
            if (!recentWinEvent)
            {
                // 2. Ultra-fast Win32 GetGUIThreadInfo (<0.05ms)
                if (gotGui)
                {
                    PublishCaret(guiRect, false);
                    publishedFastCaret = true;
                }
                else
                {
                    // 3. Fast MSAA OBJID_CARET (~0.4ms — Chrome, Edge, VS Code, Electron, Firefox, Discord, Office)
                    Rectangle msaaRect;
                    if (TryGetMsaaCaret(focusHwnd, out msaaRect))
                    {
                        PublishCaret(msaaRect, false);
                        publishedFastCaret = true;
                    }
                }
            }

            // 4. Lazy-init UIA3 only when actually needed (avoids loading UIAutomationCore.dll & RPC threads while idle)
            bool needPwdCheck = (fg != _lastPwdCheckFg) || (focusHwnd != _lastPwdCheckFocus) || ((now - _lastPwdCheckTime) >= 0.30);
            bool needCaretFromUia = !recentWinEvent && !publishedFastCaret;
            if (needCaretFromUia || needPwdCheck)
            {
                if (!uiaTried)
                {
                    uiaTried = true;
                    try { uia = (IUIAutomation)new CUIAutomation8(); } catch { uia = null; }
                }
                if (uia != null)
                {
                    bool isPassword = false;
                    Rectangle uiaExactRect = Rectangle.Empty;
                    Rectangle uiaBoxFallback = Rectangle.Empty;
                    bool gotUiaBox = false;

                    bool gotUiaExact = TryGetUiaCaret(uia, needCaretFromUia, out uiaExactRect, out uiaBoxFallback, out gotUiaBox, out isPassword);
                    _lastPwdCheckFg = fg;
                    _lastPwdCheckFocus = focusHwnd;
                    _lastPwdCheckTime = now;
                    SetPasswordState(isPassword);

                    if (needCaretFromUia)
                    {
                        if (gotUiaExact && IsReasonableCaretRect(uiaExactRect.X, uiaExactRect.Y, uiaExactRect.Width, uiaExactRect.Height))
                        {
                            PublishCaret(uiaExactRect, false);
                        }
                        else if (gotUiaBox)
                        {
                            PublishCaret(uiaBoxFallback, false);
                        }
                    }
                }
            }
        }

        private static bool TryGetGuiThreadInfoSnapshot(IntPtr fg, out IntPtr focusHwnd, out Rectangle rect)
        {
            focusHwnd = fg;
            rect = Rectangle.Empty;
            if (fg == IntPtr.Zero) return false;

            uint pid;
            uint tid = GetWindowThreadProcessId(fg, out pid);
            if (tid == 0) return false;

            var info = new GUITHREADINFO();
            info.cbSize = Marshal.SizeOf(typeof(GUITHREADINFO));
            if (!GetGUIThreadInfo(tid, ref info)) return false;

            if (info.hwndFocus != IntPtr.Zero)
                focusHwnd = info.hwndFocus;

            if (info.hwndCaret == IntPtr.Zero) return false;

            int w = info.rcCaret.Right - info.rcCaret.Left;
            int h = info.rcCaret.Bottom - info.rcCaret.Top;
            if (h <= 0 && w <= 0) return false;

            var pt = new POINT { X = info.rcCaret.Left, Y = info.rcCaret.Top };
            if (!ClientToScreen(info.hwndCaret, ref pt)) return false;

            if (!IsReasonableCaretRect(pt.X, pt.Y, w, h)) return false;
            rect = new Rectangle(pt.X, pt.Y, Math.Max(1, w), Math.Max(12, h));
            return true;
        }

        private static bool TryGetMsaaCaret(IntPtr targetHwnd, out Rectangle rect)
        {
            rect = Rectangle.Empty;
            if (targetHwnd == IntPtr.Zero) return false;

            object obj;
            Guid iid = IID_IAccessible;
            int hr = AccessibleObjectFromWindow(targetHwnd, unchecked((uint)OBJID_CARET), ref iid, out obj);
            if (hr != 0 || obj == null) return false;

            try
            {
                IAccessible acc = obj as IAccessible;
                if (acc == null) return false;

                int x, y, w, h;
                acc.accLocation(out x, out y, out w, out h, CHILDID_SELF);
                if (!IsReasonableCaretRect(x, y, w, h)) return false;

                rect = new Rectangle(x, y, Math.Max(1, w), Math.Max(12, h));
                return true;
            }
            catch
            {
                return false;
            }
            finally
            {
                Marshal.ReleaseComObject(obj);
            }
        }

        private static bool TryGetUiaCaret(
            IUIAutomation uia,
            bool queryCaretRect,
            out Rectangle exactRect,
            out Rectangle boxFallback,
            out bool hasBoxFallback,
            out bool isPassword)
        {
            exactRect = Rectangle.Empty;
            boxFallback = Rectangle.Empty;
            hasBoxFallback = false;
            isPassword = false;

            IUIAutomationElement focused = null;
            try
            {
                if (uia.GetFocusedElement(out focused) != 0 || focused == null)
                    return false;

                int pwd;
                if (focused.get_CurrentIsPassword(out pwd) == 0 && pwd != 0)
                {
                    isPassword = true;
                }

                if (!queryCaretRect)
                    return false;

                // Try TextPattern2.GetCaretRange first (most accurate in modern Windows apps)
                object tp2Obj = null;
                if (focused.GetCurrentPattern(UIA_TextPattern2Id, out tp2Obj) == 0 && tp2Obj != null)
                {
                    try
                    {
                        var tp2 = tp2Obj as IUIAutomationTextPattern2;
                        if (tp2 != null)
                        {
                            int isActive;
                            IUIAutomationTextRange range;
                            if (tp2.GetCaretRange(out isActive, out range) == 0 && range != null)
                            {
                                try
                                {
                                    if (TryExtractCaretFromRange(range, out exactRect))
                                        return true;
                                }
                                finally
                                {
                                    Marshal.ReleaseComObject(range);
                                }
                            }
                        }
                    }
                    finally
                    {
                        Marshal.ReleaseComObject(tp2Obj);
                    }
                }

                // Fallback to TextPattern.GetSelection
                object tpObj = null;
                if (focused.GetCurrentPattern(UIA_TextPatternId, out tpObj) == 0 && tpObj != null)
                {
                    try
                    {
                        var tp = tpObj as IUIAutomationTextPattern;
                        if (tp != null)
                        {
                            IUIAutomationTextRangeArray arr;
                            if (tp.GetSelection(out arr) == 0 && arr != null)
                            {
                                try
                                {
                                    int len;
                                    if (arr.get_Length(out len) == 0 && len > 0)
                                    {
                                        IUIAutomationTextRange range;
                                        if (arr.GetElement(0, out range) == 0 && range != null)
                                        {
                                            try
                                            {
                                                if (TryExtractCaretFromRange(range, out exactRect))
                                                    return true;
                                            }
                                            finally
                                            {
                                                Marshal.ReleaseComObject(range);
                                            }
                                        }
                                    }
                                }
                                finally
                                {
                                    Marshal.ReleaseComObject(arr);
                                }
                            }
                        }
                    }
                    finally
                    {
                        Marshal.ReleaseComObject(tpObj);
                    }
                }

                // Record single-line text box bounding rect ONLY as a lower-priority fallback after Win32 & MSAA
                RECT elemRect;
                if (focused.get_CurrentBoundingRectangle(out elemRect) == 0)
                {
                    int ew = elemRect.Right - elemRect.Left;
                    int eh = elemRect.Bottom - elemRect.Top;
                    if (ew >= 40 && ew <= 1400 && eh >= 16 && eh <= 64 &&
                        IsReasonableCaretRect(elemRect.Right - 4, elemRect.Top, 2, eh))
                    {
                        boxFallback = new Rectangle(elemRect.Right - 4, elemRect.Top, 2, eh);
                        hasBoxFallback = true;
                    }
                }
            }
            catch
            {
                return false;
            }
            finally
            {
                if (focused != null)
                    try { Marshal.ReleaseComObject(focused); } catch { }
            }

            return false;
        }

        private static bool TryExtractCaretFromRange(IUIAutomationTextRange range, out Rectangle rect)
        {
            rect = Rectangle.Empty;

            // Direct bounding rectangle of the caret / selection range
            double[] rects;
            if (range.GetBoundingRectangles(out rects) == 0 && rects != null && rects.Length >= 4)
            {
                // Use the last rect's right edge (end of selection or caret rect itself)
                int i = rects.Length - 4;
                int x = (int)Math.Round(rects[i] + rects[i + 2]);
                int y = (int)Math.Round(rects[i + 1]);
                int h = (int)Math.Round(rects[i + 3]);
                if (IsReasonableCaretRect(x, y, 2, h))
                {
                    rect = new Rectangle(x, y, 2, Math.Max(12, h));
                    return true;
                }
            }

            // Degenerate caret range at end-of-line often returns empty bounding rects;
            // clone and step Start back 1 character so its right edge gives the exact caret position!
            IUIAutomationTextRange clone = null;
            try
            {
                if (range.Clone(out clone) == 0 && clone != null)
                {
                    int moved;
                    if (clone.MoveEndpointByUnit(TextPatternRangeEndpoint_Start, TextUnit_Character, -1, out moved) == 0 && moved != 0)
                    {
                        if (clone.GetBoundingRectangles(out rects) == 0 && rects != null && rects.Length >= 4)
                        {
                            int i = rects.Length - 4;
                            int x = (int)Math.Round(rects[i] + rects[i + 2]);
                            int y = (int)Math.Round(rects[i + 1]);
                            int h = (int)Math.Round(rects[i + 3]);
                            if (IsReasonableCaretRect(x, y, 2, h))
                            {
                                rect = new Rectangle(x, y, 2, Math.Max(12, h));
                                return true;
                            }
                        }
                    }

                    // If at start of text, try expanding forward 1 character and take its left edge
                    if (clone.MoveEndpointByUnit(TextPatternRangeEndpoint_End, TextUnit_Character, 1, out moved) == 0 && moved != 0)
                    {
                        if (clone.GetBoundingRectangles(out rects) == 0 && rects != null && rects.Length >= 4)
                        {
                            int x = (int)Math.Round(rects[0]);
                            int y = (int)Math.Round(rects[1]);
                            int h = (int)Math.Round(rects[3]);
                            if (IsReasonableCaretRect(x, y, 2, h))
                            {
                                rect = new Rectangle(x, y, 2, Math.Max(12, h));
                                return true;
                            }
                        }
                    }
                }
            }
            catch
            {
                // Ignore clone failures
            }
            finally
            {
                if (clone != null)
                    try { Marshal.ReleaseComObject(clone); } catch { }
            }

            return false;
        }

        private void SetPasswordState(bool isPassword)
        {
            lock (_sync)
            {
                _focusedIsPassword = isPassword;
                _latest.IsPasswordField = isPassword;
            }
        }

        private void PublishCaret(Rectangle rect, bool fromWinEvent)
        {
            double now = _clock.Elapsed.TotalSeconds;
            IntPtr fg = GetForegroundWindow();
            lock (_sync)
            {
                if (fg != IntPtr.Zero) _lastForegroundHwnd = fg;
                _latest = new CaretSample
                {
                    HasCaret = !rect.IsEmpty,
                    IsPasswordField = _focusedIsPassword,
                    Rect = rect,
                    TimestampSeconds = now
                };
                if (fromWinEvent) _lastWinEventTime = now;
            }
        }

        private static bool IsReasonableCaretRect(int x, int y, int w, int h)
        {
            // Reject uninitialized (0,0) and absurdly huge rectangles
            if (x == 0 && y == 0 && w <= 2 && h <= 2) return false;
            if (x < -16000 || x > 32000 || y < -16000 || y > 32000) return false;
            if (h < 4 || h > 240) return false;
            if (w < 0 || w > 120) return false;
            return true;
        }

        public void Dispose()
        {
            _disposed = true;
            if (_winEventHook != IntPtr.Zero)
            {
                UnhookWinEvent(_winEventHook);
                _winEventHook = IntPtr.Zero;
            }
            try { _pollSignal.Set(); } catch { }
            if (_workerThread != null && _workerThread.IsAlive)
            {
                _workerThread.Join(300);
            }
            _pollSignal.Dispose();
        }
    }
}
