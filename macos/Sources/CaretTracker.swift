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
/// Automatically detects secure password fields (AXSecureTextField) and supports mouse fallback.
final class CaretTracker {
    private let queue = DispatchQueue(label: "com.tashinsmotion.wpmpill.caret", qos: .userInteractive)
    private let lock = NSLock()

    private var latest = CaretSample()
    private var lastFrontPid: pid_t = -1
    private var pollTimer: DispatchSourceTimer?
    private var _activeTracking: Bool = false
    private var pendingRefresh: Bool = false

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

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    deinit {
        stopContinuousPolling()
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
            self.pollFocusedCaret()
        }
    }

    func getLatest(allowMouseFallback: Bool) -> CaretSample {
        let now = CACurrentMediaTime()
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1

        lock.lock()
        if frontPid != -1 && frontPid != lastFrontPid {
            lastFrontPid = frontPid
            if now - latest.timestamp > 0.15 {
                latest.hasCaret = false
                latest.isPasswordField = false
            }
        }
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
            timer.schedule(deadline: .now() + .milliseconds(24), repeating: .milliseconds(24))
            timer.setEventHandler { [weak self] in
                self?.pollFocusedCaret()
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

        // 1. Check secure password field subrole
        var subroleObj: CFTypeRef?
        let isPassword: Bool
        if AXUIElementCopyAttributeValue(focused, kAXSubroleAttribute as CFString, &subroleObj) == .success,
           let subrole = subroleObj as? String,
           subrole == kAXSecureTextFieldSubrole {
            isPassword = true
        } else {
            isPassword = false
        }

        // 2. Try exact selected text range caret bounds
        if let axRect = queryExactCaretRect(element: focused) {
            let cocoaRect = axRectToCocoa(axRect)
            publish(rect: cocoaRect, isPassword: isPassword)
            return
        }

        // 3. Fallback: single-line text box right edge
        if let boxRect = querySingleLineBoxFallback(element: focused) {
            let cocoaRect = axRectToCocoa(boxRect)
            publish(rect: cocoaRect, isPassword: isPassword)
            return
        }

        if isPassword {
            publish(rect: .zero, isPassword: true)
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

        // Direct caret position (end of selection)
        let caretLoc = selRange.location + selRange.length
        if let direct = boundsForRange(element: element, range: CFRange(location: caretLoc, length: 0)),
           isReasonableCaretRect(direct) {
            return CGRect(x: direct.maxX, y: direct.minY, width: max(1, direct.width), height: max(12, direct.height))
        }

        // End-of-line trick (same as Windows UIA3): query character immediately left of caret and use its right edge!
        if caretLoc > 0,
           let prevChar = boundsForRange(element: element, range: CFRange(location: caretLoc - 1, length: 1)),
           isReasonableCaretRect(prevChar) {
            return CGRect(x: prevChar.maxX, y: prevChar.minY, width: 2, height: max(12, prevChar.height))
        }

        // Start-of-line trick: query character immediately right of caret and use its left edge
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
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        let cocoaY = primaryHeight - ax.origin.y - ax.size.height
        return NSRect(x: ax.origin.x, y: cocoaY, width: ax.size.width, height: ax.size.height)
    }

    private func publish(rect: NSRect, isPassword: Bool) {
        let now = CACurrentMediaTime()
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        lock.lock()
        if pid != -1 { lastFrontPid = pid }
        latest = CaretSample(
            hasCaret: !rect.isEmpty,
            isPasswordField: isPassword,
            rect: rect,
            timestamp: now
        )
        lock.unlock()
    }
}
