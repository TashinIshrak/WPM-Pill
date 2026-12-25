import Cocoa
import ApplicationServices
import QuartzCore

struct CaretSample {
    var hasCaret: Bool = false
    var isPasswordField: Bool = false
    var rect: NSRect = .zero // Cocoa global screen coords (bottom-left origin)
    var timestamp: Double = 0
}

/// Tracks the active text caret across macOS apps using the Accessibility API (AXUIElement)
/// on a dedicated high-priority background queue so typing and 120Hz rendering never block.
/// Optimized for minimal CPU & zero idle polling:
/// - Event-driven NSWorkspace app-switch observer (zero 120Hz frontmostApplication IPC)
/// - Cached primary display height updated on screen parameter change
/// - Cached password-field subrole check (throttled to 120ms within same app, instant on switch)
/// - autoreleasepool per background poll so ObjC/CF temporaries never accumulate
final class CaretTracker {
    private let queue = DispatchQueue(label: "com.tashinsmotion.wpmpill.caret", qos: .userInteractive)
    private let lock = NSLock()

    private var latest = CaretSample()
    private var frontmostPid: pid_t = -1
    private var lastPwdCheckPid: pid_t = -1
    private var lastPwdCheckTime: Double = -100.0
    private var cachedIsPassword: Bool = false
    private var cachedPrimaryHeight: CGFloat = CGDisplayBounds(CGMainDisplayID()).height

    private var pollTimer: DispatchSourceTimer?
    private var _activeTracking: Bool = false
    private var pendingRefresh: Bool = false
    private var workspaceObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?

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
        frontmostPid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] note in
            guard let self = self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier ?? -1
            self.lock.lock()
            if pid != -1 && pid != self.frontmostPid {
                self.frontmostPid = pid
                self.cachedIsPassword = false
                self.lastPwdCheckPid = -1
                self.lastPwdCheckTime = -100.0
                self.latest.hasCaret = false
                self.latest.isPasswordField = false
            }
            self.lock.unlock()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self = self else { return }
            let h = CGDisplayBounds(CGMainDisplayID()).height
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
    }

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    /// Non-blocking coalesced refresh triggered on keystrokes (6ms settle lets target app move its caret).
    func requestRefresh() {
        lock.lock()
        if pendingRefresh {
            lock.unlock()
            return
        }
        pendingRefresh = true
        lock.unlock()

        queue.asyncAfter(deadline: .now() + .milliseconds(6)) { [weak self] in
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
        lock.unlock()

        if snap.isPasswordField { return snap }
        if snap.hasCaret && (now - snap.timestamp) < 2.5 { return snap }

        if allowMouseFallback {
            let pt = NSEvent.mouseLocation
            return CaretSample(
                hasCaret: true,
                isPasswordField: false,
                rect: NSRect(x: pt.x, y: pt.y - 10, width: 2, height: 20),
                timestamp: now
            )
        }
        return CaretSample()
    }

    private func startContinuousPolling() {
        queue.async { [weak self] in
            guard let self = self, self.pollTimer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + .milliseconds(24), repeating: .milliseconds(24), leeway: .milliseconds(4))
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
        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
              let focusedRef = focusedObj,
              CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else {
            return
        }
        let focused = focusedRef as! AXUIElement

        // 1. Password field detection (cached up to 120ms within same frontmost app, instant on app switch)
        let now = CACurrentMediaTime()
        lock.lock()
        let pid = frontmostPid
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
            publish(rect: .zero, isPassword: true)
            return
        }

        // 2. Try exact selected text range caret bounds
        if let axRect = queryExactCaretRect(element: focused) {
            let cocoaRect = axRectToCocoa(axRect)
            publish(rect: cocoaRect, isPassword: false)
            return
        }

        // 3. Fallback: single-line text box right edge
        if let boxRect = querySingleLineBoxFallback(element: focused) {
            let cocoaRect = axRectToCocoa(boxRect)
            publish(rect: cocoaRect, isPassword: false)
            return
        }
    }

    private func queryExactCaretRect(element: AXUIElement) -> CGRect? {
        var rangeObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeObj) == .success,
              let rangeRef = rangeObj,
              CFGetTypeID(rangeRef) == AXValueGetTypeID() else {
            return nil
        }
        let rangeVal = rangeRef as! AXValue
        var selRange = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeVal, .cfRange, &selRange) else { return nil }

        let caretLoc = selRange.location + selRange.length
        if let direct = boundsForRange(element: element, range: CFRange(location: caretLoc, length: 0)),
           isReasonableCaretRect(direct) {
            return CGRect(x: direct.maxX, y: direct.minY, width: max(1, direct.width), height: max(12, direct.height))
        }

        if caretLoc > 0,
           let prevChar = boundsForRange(element: element, range: CFRange(location: caretLoc - 1, length: 1)),
           isReasonableCaretRect(prevChar) {
            return CGRect(x: prevChar.maxX, y: prevChar.minY, width: 2, height: max(12, prevChar.height))
        }

        if let nextChar = boundsForRange(element: element, range: CFRange(location: caretLoc, length: 1)),
           isReasonableCaretRect(nextChar) {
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

    private func querySingleLineBoxFallback(element: AXUIElement) -> CGRect? {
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

        if size.width >= 40 && size.width <= 1400 && size.height >= 16 && size.height <= 64 {
            let r = CGRect(x: pos.x + size.width - 4, y: pos.y, width: 2, height: size.height)
            if isReasonableCaretRect(r) { return r }
        }
        return nil
    }

    private func isReasonableCaretRect(_ r: CGRect) -> Bool {
        if r.origin == .zero && r.size.width <= 2 && r.size.height <= 2 { return false }
        if r.origin.x < -16000 || r.origin.x > 32000 || r.origin.y < -16000 || r.origin.y > 32000 { return false }
        if r.size.height < 4 || r.size.height > 240 { return false }
        if r.size.width < 0 || r.size.width > 120 { return false }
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

    private func publish(rect: NSRect, isPassword: Bool) {
        let now = CACurrentMediaTime()
        lock.lock()
        latest = CaretSample(
            hasCaret: !rect.isEmpty,
            isPasswordField: isPassword,
            rect: rect,
            timestamp: now
        )
        lock.unlock()
    }
}
