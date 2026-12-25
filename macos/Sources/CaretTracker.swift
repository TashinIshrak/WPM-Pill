import Cocoa
import ApplicationServices
import QuartzCore

struct CaretSample {
    var hasCaret: Bool = false
    var isTextInputFocused: Bool = false
    var isPasswordField: Bool = false
    var rect: NSRect = .zero // Cocoa global screen coords (bottom-left origin)
    var timestamp: Double = 0
}

/// Multi-layer macOS Accessibility caret tracker matching Windows WPMPill's reliability across all apps:
/// - Enables AXEnhancedUserInterface + AXManualAccessibility once per frontmost PID so Chrome, Arc,
///   Brave, Edge, VS Code, Cursor, Notion, Discord, Slack, and Electron apps expose exact caret bounds.
/// - Layer 1A: AXSelectedTextRange -> AXBoundsForRange (queries prev-char right edge FIRST to avoid
///   bogus top-left zero-length rects returned by NSTextView / Electron at end-of-line).
/// - Layer 1B: AXSelectedTextMarkerRange -> AXBoundsForTextMarkerRange (Safari, Apple Notes, Mail,
///   Pages, WebKit, and Chrome/Electron AXWebAreas) with AXPreviousTextMarker fallback.
/// - Layer 2: Validates caret rect against element bounds and converts using Cocoa primary screen height
///   (exact on Retina MacBooks and multi-monitor setups).
/// - Layer 3: Smart caret-position estimate inside single-line boxes (never throws the pill to the far-right edge!).
final class CaretTracker {
    private let queue = DispatchQueue(label: "com.tashinsmotion.wpmpill.caret", qos: .userInteractive)
    private let lock = NSLock()

    private var latest = CaretSample()
    private var _isTextInputFocused: Bool = false
    private var frontmostPid: pid_t = -1
    private var enabledAxPids = Set<pid_t>()
    private var lastPwdCheckPid: pid_t = -1
    private var lastPwdCheckTime: Double = -100.0
    private var lastKeyRecheckTime: Double = -100.0
    private var cachedIsPassword: Bool = false
    private var cachedPrimaryHeight: CGFloat = 0

    private var pollTimer: DispatchSourceTimer?
    private var _activeTracking: Bool = false
    private var pendingRefresh: Bool = false
    private var workspaceObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var mouseClickMonitor: Any?

    var onTextFocusLost: (() -> Void)?

    /// Fast lock-protected gate used on CGEventTap hot path so games & non-text windows
    /// never measure WPM or wake the 120Hz loop.
    var isTextInputFocused: Bool {
        lock.lock()
        let focused = _isTextInputFocused
        let now = CACurrentMediaTime()
        let shouldProbe = !focused && (now - lastKeyRecheckTime) >= 0.22
        if shouldProbe { lastKeyRecheckTime = now }
        lock.unlock()
        if shouldProbe {
            requestRefresh()
        }
        return focused
    }

    var activeTracking: Bool {
        get {
            lock.lock(); defer { lock.unlock() }
            return _activeTracking
        }
        set {
            lock.lock()
            let changed = (_activeTracking != newValue)
            _activeTracking = newValue
            lock.unlock()
            if changed {
                if newValue { startContinuousPolling() }
                else { stopContinuousPolling() }
            }
        }
    }

    init() {
        cachedPrimaryHeight = Self.resolvePrimaryScreenHeight()
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        frontmostPid = pid
        if pid > 0 {
            enableAccessibilityForPidAsync(pid)
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] note in
            guard let self = self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let newPid = app?.processIdentifier ?? -1
            var lost = false
            self.lock.lock()
            if newPid != -1 && newPid != self.frontmostPid {
                self.frontmostPid = newPid
                self.cachedIsPassword = false
                self.lastPwdCheckPid = -1
                self.lastPwdCheckTime = -100.0
                if self._isTextInputFocused { lost = true }
                self._isTextInputFocused = false
                self.latest.hasCaret = false
                self.latest.isTextInputFocused = false
                self.latest.isPasswordField = false
            }
            self.lock.unlock()
            if lost { self.onTextFocusLost?() }
            if newPid > 0 {
                self.enableAccessibilityForPidAsync(newPid)
                self.requestRefresh()
            }
        }

        // Event-driven click monitor (0% idle CPU): immediately detects clicking into or out of text boxes
        mouseClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            self?.requestRefresh()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            let h = Self.resolvePrimaryScreenHeight()
            self.lock.lock()
            self.cachedPrimaryHeight = h
            self.lock.unlock()
        }
    }

    deinit {
        stopContinuousPolling()
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let mon = mouseClickMonitor {
            NSEvent.removeMonitor(mon)
        }
    }

    private static func resolvePrimaryScreenHeight() -> CGFloat {
        // In Cocoa, NSScreen.screens[0] is ALWAYS the menu-bar primary display whose top-left is AX (0,0).
        if let first = NSScreen.screens.first {
            return first.frame.height
        }
        return CGDisplayBounds(CGMainDisplayID()).height
    }

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    /// Tells Chromium / Electron / Firefox / WebKit apps to expose live AX caret bounds.
    private func enableAccessibilityForPidAsync(_ pid: pid_t) {
        lock.lock()
        let already = enabledAxPids.contains(pid)
        if !already {
            if enabledAxPids.count >= 64 { enabledAxPids.removeAll() }
            enabledAxPids.insert(pid)
        }
        lock.unlock()
        if already { return }

        queue.async {
            let appEl = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
    }

    /// Non-blocking coalesced refresh triggered on keystrokes (8ms settle lets target app move its caret).
    func requestRefresh() {
        lock.lock()
        if pendingRefresh {
            lock.unlock()
            return
        }
        pendingRefresh = true
        lock.unlock()

        queue.asyncAfter(deadline: .now() + .milliseconds(8)) { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            self.pendingRefresh = false
            self.lock.unlock()
            autoreleasepool {
                self.pollFocusedCaret()
            }
        }
    }

    /// O(1) lock-guarded snapshot with zero IPC on the 120Hz frame loop.
    func getLatest(allowMouseFallback: Bool) -> CaretSample {
        let now = CACurrentMediaTime()

        lock.lock()
        let snap = latest
        let textFocused = _isTextInputFocused
        lock.unlock()

        if snap.isPasswordField || !textFocused {
            return CaretSample(hasCaret: false, isTextInputFocused: false, isPasswordField: snap.isPasswordField, rect: .zero, timestamp: now)
        }
        if snap.hasCaret && (now - snap.timestamp) < 2.5 { return snap }

        // Mouse fallback ONLY when confirmed inside a real editable text input!
        if allowMouseFallback && textFocused {
            let pt = NSEvent.mouseLocation
            return CaretSample(
                hasCaret: true,
                isTextInputFocused: true,
                isPasswordField: false,
                rect: NSRect(x: pt.x, y: pt.y - 10, width: 2, height: 20),
                timestamp: now
            )
        }
        return CaretSample(hasCaret: false, isTextInputFocused: textFocused, isPasswordField: false, rect: .zero, timestamp: now)
    }

    private func startContinuousPolling() {
        queue.async { [weak self] in
            guard let self = self, self.pollTimer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20), leeway: .milliseconds(3))
            timer.setEventHandler { [weak self] in
                autoreleasepool {
                    self?.pollFocusedCaret()
                }
            }
            timer.resume()
            self.pollTimer = timer
        }
    }

    private func stopContinuousPolling() {
        queue.async { [weak self] in
            self?.pollTimer?.cancel()
            self?.pollTimer = nil
        }
    }

    private func pollFocusedCaret() {
        lock.lock()
        let pid = frontmostPid
        lock.unlock()

        guard let focused = resolveFocusedElement(frontmostPid: pid) else {
            publishTextFocusLost()
            return
        }

        // Ensure AXEnhancedUserInterface / AXManualAccessibility is enabled on the focused element's PID
        var elemPid: pid_t = 0
        if AXUIElementGetPid(focused, &elemPid) == .success && elemPid > 0 {
            enableAccessibilityForPidAsync(elemPid)
        }

        // 1. Password field detection (cached up to 120ms within same frontmost app)
        let now = CACurrentMediaTime()
        lock.lock()
        let needPwdCheck = (pid != lastPwdCheckPid) || ((now - lastPwdCheckTime) >= 0.12)
        var isPassword = cachedIsPassword
        lock.unlock()

        if needPwdCheck {
            var subroleObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(focused, kAXSubroleAttribute as CFString, &subroleObj) == .success,
               let subrole = subroleObj as? String,
               subrole == kAXSecureTextFieldSubrole {
                isPassword = true
            } else {
                isPassword = false
            }
            lock.lock()
            lastPwdCheckPid = pid
            lastPwdCheckTime = now
            cachedIsPassword = isPassword
            lock.unlock()
        }

        if isPassword {
            publish(rect: .zero, isTextFocused: true, isPassword: true)
            return
        }

        // Strict editable text-input verification (rejects games, buttons, read-only web pages, desktop)
        guard isEditableTextElement(focused) else {
            publishTextFocusLost()
            return
        }

        let elemFrame = queryElementFrame(focused)

        // 2A. Layer 1A: Exact character bounds via AXSelectedTextRange + AXBoundsForRange
        if let axRect = queryExactCaretByRange(element: focused, elemFrame: elemFrame) {
            publish(rect: axRectToCocoa(axRect), isTextFocused: true, isPassword: false)
            return
        }

        // 2B. Layer 1B: Exact caret bounds via AXSelectedTextMarkerRange (Safari, Notes, Mail, Chrome, Electron)
        if let axRect = queryExactCaretByTextMarker(element: focused, elemFrame: elemFrame) {
            publish(rect: axRectToCocoa(axRect), isTextFocused: true, isPassword: false)
            return
        }

        // 3. Layer 2: Estimated caret inside single-line input box (never pinned to far-right edge!)
        if let boxRect = queryEstimatedSingleLineFallback(element: focused, elemFrame: elemFrame) {
            publish(rect: axRectToCocoa(boxRect), isTextFocused: true, isPassword: false)
            return
        }

        // Element is confirmed editable text even if exact rect wasn't available yet
        publish(rect: .zero, isTextFocused: true, isPassword: false)
    }

    private func isEditableTextElement(_ element: AXUIElement) -> Bool {
        var roleObj: CFTypeRef?
        let role = (AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleObj) == .success)
            ? (roleObj as? String ?? "")
            : ""

        // Native text inputs & terminals (Terminal.app / iTerm2 expose AXTextArea)
        if role == (kAXTextFieldRole as String) || role == (kAXTextAreaRole as String) || role == "AXSearchField" {
            return true
        }

        var valueSettable = DarwinBoolean(false)
        let hasSettableValue = (AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &valueSettable) == .success) && valueSettable.boolValue

        if role == (kAXComboBoxRole as String) {
            return hasSettableValue
        }

        // Explicit AXEditable boolean (Safari / WebKit / Chrome / Electron contenteditable)
        var editObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editObj) == .success,
           let editable = editObj as? Bool, editable {
            return true
        }

        // Chromium / Electron / Monaco editors where AXSelectedText or AXValue is settable
        var selSettable = DarwinBoolean(false)
        let hasSettableSel = (AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &selSettable) == .success) && selSettable.boolValue
        if hasSettableValue || hasSettableSel {
            return true
        }

        return false
    }

    private func publishTextFocusLost() {
        let now = CACurrentMediaTime()
        var lost = false
        lock.lock()
        if _isTextInputFocused { lost = true }
        _isTextInputFocused = false
        latest = CaretSample(hasCaret: false, isTextInputFocused: false, isPasswordField: false, rect: .zero, timestamp: now)
        lock.unlock()
        if lost {
            onTextFocusLost?()
        }
    }

    private func resolveFocusedElement(frontmostPid: pid_t) -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
           let ref = focusedObj,
           CFGetTypeID(ref) == AXUIElementGetTypeID() {
            return (ref as! AXUIElement)
        }

        if frontmostPid > 0 {
            let appEl = AXUIElementCreateApplication(frontmostPid)
            var appFocused: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &appFocused) == .success,
               let ref = appFocused,
               CFGetTypeID(ref) == AXUIElementGetTypeID() {
                return (ref as! AXUIElement)
            }
        }
        return nil
    }

    private func queryElementFrame(_ element: AXUIElement) -> CGRect? {
        var posObj: CFTypeRef?
        var sizeObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posObj) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeObj) == .success,
              let pRef = posObj, CFGetTypeID(pRef) == AXValueGetTypeID(),
              let sRef = sizeObj, CFGetTypeID(sRef) == AXValueGetTypeID() else {
            return nil
        }
        var pos = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(pRef as! AXValue, .cgPoint, &pos),
              AXValueGetValue(sRef as! AXValue, .cgSize, &size) else { return nil }
        guard size.width >= 10 && size.height >= 10 else { return nil }
        return CGRect(origin: pos, size: size)
    }

    /// Queries exact caret via CFRange. Tries `caretLoc - 1` (previous character right edge) FIRST
    /// because many macOS text views return a bogus origin for zero-length ranges at end-of-line.
    private func queryExactCaretByRange(element: AXUIElement, elemFrame: CGRect?) -> CGRect? {
        var rangeObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeObj) == .success,
              let rangeRef = rangeObj,
              CFGetTypeID(rangeRef) == AXValueGetTypeID() else {
            return nil
        }
        var selRange = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeRef as! AXValue, .cfRange, &selRange) else { return nil }
        guard selRange.location >= 0 else { return nil }

        let caretLoc = selRange.location + max(0, selRange.length)

        // 1. Previous character right edge (most reliable across AppKit, Chrome, VS Code, Electron)
        if caretLoc > 0,
           let prevChar = boundsForRange(element: element, range: CFRange(location: caretLoc - 1, length: 1)),
           isReasonableCaretRect(prevChar, elemFrame: elemFrame) {
            return CGRect(x: prevChar.maxX, y: prevChar.minY, width: 2, height: max(12, prevChar.height))
        }

        // 2. Direct zero-length range at caret
        if let direct = boundsForRange(element: element, range: CFRange(location: caretLoc, length: 0)),
           isReasonableCaretRect(direct, elemFrame: elemFrame) {
            return CGRect(x: direct.maxX, y: direct.minY, width: max(2, direct.width), height: max(12, direct.height))
        }

        // 3. Next character left edge (start of field / empty line)
        if let nextChar = boundsForRange(element: element, range: CFRange(location: caretLoc, length: 1)),
           isReasonableCaretRect(nextChar, elemFrame: elemFrame) {
            return CGRect(x: nextChar.minX, y: nextChar.minY, width: 2, height: max(12, nextChar.height))
        }

        return nil
    }

    private func boundsForRange(element: AXUIElement, range: CFRange) -> CGRect? {
        var r = range
        guard let axRange = AXValueCreate(.cfRange, &r) else { return nil }
        var boundsObj: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            axRange,
            &boundsObj
        ) == .success,
              let boundsRef = boundsObj,
              CFGetTypeID(boundsRef) == AXValueGetTypeID() else {
            return nil
        }
        var rect = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    /// Queries exact caret bounds via WebKit / Chromium AXTextMarker APIs
    /// (Safari, Apple Notes, Apple Mail, Pages, Chrome, Arc, Notion, Discord, Slack).
    private func queryExactCaretByTextMarker(element: AXUIElement, elemFrame: CGRect?) -> CGRect? {
        var markerRangeObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &markerRangeObj) == .success,
              let markerRange = markerRangeObj else {
            return nil
        }

        // 1. Try previous-character marker range [prevMarker, endMarker] -> right edge!
        var endMarkerObj: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(
            element,
            "AXEndTextMarkerForTextMarkerRange" as CFString,
            markerRange,
            &endMarkerObj
        ) == .success, let endMarker = endMarkerObj {
            var prevMarkerObj: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element,
                "AXPreviousTextMarkerForTextMarker" as CFString,
                endMarker,
                &prevMarkerObj
            ) == .success, let prevMarker = prevMarkerObj {
                var prevRangeObj: CFTypeRef?
                let pair: CFArray = [prevMarker, endMarker] as CFArray
                if AXUIElementCopyParameterizedAttributeValue(
                    element,
                    "AXTextMarkerRangeForUnorderedTextMarkers" as CFString,
                    pair,
                    &prevRangeObj
                ) == .success, let prevRange = prevRangeObj {
                    if let r = boundsForTextMarkerRange(element: element, markerRange: prevRange),
                       isReasonableCaretRect(r, elemFrame: elemFrame) {
                        return CGRect(x: r.maxX, y: r.minY, width: 2, height: max(12, r.height))
                    }
                }
            }
        }

        // 2. Direct AXBoundsForTextMarkerRange on selected marker range
        if let direct = boundsForTextMarkerRange(element: element, markerRange: markerRange),
           isReasonableCaretRect(direct, elemFrame: elemFrame) {
            return CGRect(x: direct.maxX, y: direct.minY, width: max(2, direct.width), height: max(12, direct.height))
        }

        return nil
    }

    private func boundsForTextMarkerRange(element: AXUIElement, markerRange: CFTypeRef) -> CGRect? {
        var boundsObj: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            "AXBoundsForTextMarkerRange" as CFString,
            markerRange,
            &boundsObj
        ) == .success,
              let boundsRef = boundsObj,
              CFGetTypeID(boundsRef) == AXValueGetTypeID() else {
            return nil
        }
        var rect = CGRect.zero
        guard AXValueGetValue(boundsRef as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    /// Smart fallback for single-line text inputs that do not expose character rects:
    /// estimates X smoothly from caret character index instead of pinning to the far-right edge of the box.
    private func queryEstimatedSingleLineFallback(element: AXUIElement, elemFrame: CGRect?) -> CGRect? {
        guard let frame = elemFrame else { return nil }
        guard frame.width >= 40 && frame.width <= 1400 && frame.height >= 16 && frame.height <= 64 else {
            return nil
        }

        var charPos: Int? = nil
        var rangeObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeObj) == .success,
           let rRef = rangeObj, CFGetTypeID(rRef) == AXValueGetTypeID() {
            var r = CFRange(location: 0, length: 0)
            if AXValueGetValue(rRef as! AXValue, .cfRange, &r), r.location >= 0 {
                charPos = r.location + max(0, r.length)
            }
        }
        if charPos == nil {
            var numObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &numObj) == .success,
               let n = numObj as? NSNumber {
                charPos = max(0, n.intValue)
            }
        }

        guard let chars = charPos else { return nil }
        let estX = min(frame.maxX - 10, frame.minX + 10 + CGFloat(chars) * 7.6)
        return CGRect(x: estX, y: frame.minY + 2, width: 2, height: max(14, frame.height - 4))
    }

    private func isReasonableCaretRect(_ r: CGRect, elemFrame: CGRect?) -> Bool {
        if r.origin == .zero && r.size.width <= 2 && r.size.height <= 2 { return false }
        if !r.origin.x.isFinite || !r.origin.y.isFinite || !r.size.width.isFinite || !r.size.height.isFinite { return false }
        if r.origin.x < -16000 || r.origin.x > 32000 || r.origin.y < -16000 || r.origin.y > 32000 { return false }
        if r.size.height < 4 || r.size.height > 240 { return false }
        if r.size.width < 0 || r.size.width > 120 { return false }

        // Reject bogus (0, 0) or far-off-element coordinates returned by buggy AX implementations
        if let ef = elemFrame {
            let expanded = ef.insetBy(dx: -80, dy: -80)
            if !expanded.intersects(CGRect(x: r.minX, y: r.minY, width: max(1, r.width), height: max(1, r.height))) {
                return false
            }
        }
        return true
    }

    /// Converts macOS AX top-left global screen coordinates into Cocoa bottom-left screen coordinates.
    private func axRectToCocoa(_ ax: CGRect) -> NSRect {
        lock.lock()
        let primaryHeight = cachedPrimaryHeight
        lock.unlock()
        let cocoaY = primaryHeight - ax.origin.y - ax.size.height
        return NSRect(x: ax.origin.x, y: cocoaY, width: ax.size.width, height: ax.size.height)
    }

    private func publish(rect: NSRect, isTextFocused: Bool, isPassword: Bool) {
        let now = CACurrentMediaTime()
        lock.lock()
        _isTextInputFocused = isTextFocused
        if !rect.isEmpty {
            latest = CaretSample(
                hasCaret: true,
                isTextInputFocused: isTextFocused,
                isPasswordField: isPassword,
                rect: rect,
                timestamp: now
            )
        } else {
            latest.isTextInputFocused = isTextFocused
            latest.isPasswordField = isPassword
            if isPassword || !isTextFocused {
                latest.hasCaret = false
            }
        }
        lock.unlock()
    }
}
