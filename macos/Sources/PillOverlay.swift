import Cocoa
import QuartzCore

/// Non-activating, click-through, always-on-top floating NSPanel showing only the live WPM pill.
/// Performance-optimized matching Windows WPMPill:
/// - O(1) WindowServer IPC elision: skips setFrame/alphaValue when unchanged
/// - Fast setFrameOrigin() path when only (x, y) moves (avoids full AppKit relayout)
/// - Cached glass maskImage (regenerated only when pill size or corner radius changes)
/// - Cached screen visibleFrame (avoids allocating NSScreen.screens 120x/sec)
final class PillOverlay {
    private let panel: NSPanel
    private let rootView: NSView
    private let glassView: NSVisualEffectView
    private let pillView: PillDrawView

    private var hasPos = false
    private var curX: Double = 0
    private var curY: Double = 0
    private var velX: Double = 0
    private var velY: Double = 0
    private var opacity: Double = 0
    private var isShown = false
    private var shakeEnvelope: Double = 0

    private var renderedWpm = -1
    private var renderedVisualVersion = -1
    private var lastMaskSize: CGSize = .zero
    private var lastMaskRadius: CGFloat = -1

    // WindowServer dirty-diff state (zero redundant IPC while lingering stationary)
    private var lastPushedFrame: NSRect = .zero
    private var lastPushedAlphaByte: Int = -1

    // Cached screen bounds to avoid NSScreen.screens allocations at 120Hz
    private var cachedScreenFrame: NSRect = .zero
    private var cachedVisibleFrame: NSRect = .zero
    private var screenObserver: NSObjectProtocol?

    private var currentMetrics = PillMetrics(
        logicalSize: CGSize(width: 44, height: 26),
        shadowPad: 7,
        inkWidth: 16,
        inkHeight: 10,
        inkCenterOffsetX: 8,
        inkCenterOffsetY: 5
    )

    var isAnimatingOrVisible: Bool {
        isShown || opacity > 0.005
    }

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: -10000, y: -10000, width: 60, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none

        rootView = NSView(frame: NSRect(x: 0, y: 0, width: 60, height: 40))
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = NSColor.clear.cgColor

        glassView = NSVisualEffectView(frame: NSRect(x: 7, y: 7, width: 46, height: 26))
        glassView.blendingMode = .behindWindow
        glassView.state = .active
        glassView.material = .hudWindow
        glassView.isHidden = true

        pillView = PillDrawView(frame: rootView.bounds)
        pillView.autoresizingMask = [.width, .height]

        rootView.addSubview(glassView)
        rootView.addSubview(pillView)
        panel.contentView = rootView

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cachedScreenFrame = .zero
            self?.cachedVisibleFrame = .zero
        }
    }

    deinit {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func hideImmediately() {
        panel.orderOut(nil)
        isShown = false
        hasPos = false
        velX = 0; velY = 0
        opacity = 0
        shakeEnvelope = 0
        lastPushedFrame = .zero
        lastPushedAlphaByte = -1
    }

    func updateState(
        visibleTarget: Bool,
        wpm: Int,
        isActivelyTyping: Bool,
        caretRect: NSRect,
        hasCaret: Bool,
        settings: AppSettings,
        dtSeconds: Double
    ) {
        let maxOpacity = max(0.25, min(1.0, Double(settings.opacityPercent) / 100.0))
        let targetOpacity = (visibleTarget && hasCaret && wpm > 0) ? maxOpacity : 0.0

        let fadeOutDur = max(0.08, settings.fadeOutSeconds)
        let fadeRate = targetOpacity > opacity ? 16.0 : (3.4 / fadeOutDur)
        opacity += (targetOpacity - opacity) * (1.0 - exp(-dtSeconds * fadeRate))
        if abs(opacity - targetOpacity) < 0.006 {
            opacity = targetOpacity
        }

        if opacity <= 0.005 {
            if isShown {
                hideImmediately()
            }
            return
        }

        let displayNum = wpm > 0 ? wpm : max(1, renderedWpm)
        if renderedWpm != displayNum || renderedVisualVersion != settings.visualVersion {
            currentMetrics = PillRenderer.measureMetrics(wpm: displayNum, settings: settings)
            rebuildAppearance(wpm: displayNum, settings: settings)
        }

        if hasCaret {
            let target = computeTargetOrigin(caret: caretRect, settings: settings)
            if !hasPos || settings.followSmoothness <= 1 {
                curX = Double(target.x)
                curY = Double(target.y)
                velX = 0; velY = 0
                hasPos = true
            } else {
                let dx = Double(target.x) - curX
                let dy = Double(target.y) - curY
                if dx * dx + dy * dy > 240.0 * 240.0 {
                    curX = Double(target.x)
                    curY = Double(target.y)
                    velX = 0; velY = 0
                } else {
                    let omega = 44.0 - (Double(settings.followSmoothness) / 100.0) * 32.0
                    PillRenderer.stepCriticallyDampedSpring(pos: &curX, vel: &velX, target: Double(target.x), omega: omega, dt: dtSeconds)
                    PillRenderer.stepCriticallyDampedSpring(pos: &curY, vel: &velY, target: Double(target.y), omega: omega, dt: dtSeconds)
                }
            }
        }

        // High-speed overdrive shake (> threshold WPM)
        let targetShake = PillRenderer.computeTargetShakeStrength(wpm: wpm, active: isActivelyTyping && visibleTarget, settings: settings)
        let shakeRate = targetShake > shakeEnvelope ? 15.0 : 10.0
        shakeEnvelope += (targetShake - shakeEnvelope) * (1.0 - exp(-dtSeconds * shakeRate))
        if shakeEnvelope < 0.005 && targetShake == 0.0 { shakeEnvelope = 0.0 }

        var shakeDx = 0.0
        var shakeDy = 0.0
        if shakeEnvelope > 0.005 {
            let off = PillRenderer.computeShakeOffset(
                timeSec: CACurrentMediaTime(),
                envelope: shakeEnvelope,
                intensityPercent: settings.shakeIntensityPercent
            )
            shakeDx = off.dx
            shakeDy = off.dy
        }

        let pad = currentMetrics.shadowPad
        let winX = round(curX + shakeDx) - Double(pad)
        let winY = round(curY + shakeDy) - Double(pad)
        let winW = Double(currentMetrics.logicalSize.width + pad * 2.0)
        let winH = Double(currentMetrics.logicalSize.height + pad * 2.0)

        let newFrame = NSRect(x: winX, y: winY, width: winW, height: winH)
        let alphaByte = max(0, min(255, Int(round(opacity * 255.0))))

        // O(1) dirty-diff WindowServer elision: skip IPC completely when stationary
        if alphaByte != lastPushedAlphaByte {
            panel.alphaValue = CGFloat(alphaByte) / 255.0
            lastPushedAlphaByte = alphaByte
        }

        if newFrame != lastPushedFrame {
            if isShown && newFrame.size == lastPushedFrame.size {
                // Fast move-only path: skips subview layout/resize overhead
                panel.setFrameOrigin(newFrame.origin)
            } else {
                panel.setFrame(newFrame, display: false)
            }
            lastPushedFrame = newFrame
        }

        if !isShown {
            panel.orderFrontRegardless()
            isShown = true
        }
    }

    private func rebuildAppearance(wpm: Int, settings: AppSettings) {
        let pad = currentMetrics.shadowPad
        let pillSize = currentMetrics.logicalSize
        let totalSize = NSSize(width: pillSize.width + pad * 2.0, height: pillSize.height + pad * 2.0)

        if rootView.frame.size != totalSize {
            rootView.frame = NSRect(origin: .zero, size: totalSize)
            pillView.frame = rootView.bounds
        }

        if settings.glassEnabled {
            glassView.isHidden = false
            let newGlassFrame = NSRect(x: pad, y: pad, width: pillSize.width, height: pillSize.height)
            if glassView.frame != newGlassFrame {
                glassView.frame = newGlassFrame
            }
            let desiredMat: NSVisualEffectView.Material
            if settings.glassBlurRadius <= 8 {
                desiredMat = .popover
            } else if settings.glassBlurRadius <= 15 {
                desiredMat = .hudWindow
            } else {
                desiredMat = .fullScreenUI
            }
            if glassView.material != desiredMat {
                glassView.material = desiredMat
            }
            let maxR = min(pillSize.width, pillSize.height) * 0.5
            let rad = max(0.0, min(CGFloat(settings.cornerRadius), maxR))
            if lastMaskSize != pillSize || abs(lastMaskRadius - rad) > 0.25 {
                glassView.maskImage = PillRenderer.createGlassMaskImage(size: pillSize, radius: rad)
                lastMaskSize = pillSize
                lastMaskRadius = rad
            }
        } else {
            glassView.isHidden = true
        }

        pillView.wpm = wpm
        pillView.metrics = currentMetrics
        pillView.settings = settings
        pillView.needsDisplay = true

        renderedWpm = wpm
        renderedVisualVersion = settings.visualVersion
    }

    private func computeTargetOrigin(caret: NSRect, settings: AppSettings) -> NSPoint {
        let gapX = CGFloat(settings.offsetX)
        let gapY = CGFloat(settings.offsetY)
        let pw = currentMetrics.logicalSize.width
        let ph = currentMetrics.logicalSize.height

        var x: CGFloat
        var y: CGFloat

        switch settings.position {
        case .aboveRight:
            x = caret.maxX + gapX
            y = caret.maxY + 6.0 - gapY
        case .belowRight:
            x = caret.maxX + gapX
            y = caret.minY - ph - 6.0 - gapY
        case .left:
            x = caret.minX - pw - gapX
            y = caret.midY - ph * 0.5 - gapY
        case .above:
            x = caret.midX - pw * 0.5 + gapX
            y = caret.maxY + 6.0 - gapY
        case .below:
            x = caret.midX - pw * 0.5 + gapX
            y = caret.minY - ph - 6.0 - gapY
        case .right:
            x = caret.maxX + gapX
            y = caret.midY - ph * 0.5 - gapY
        }

        if let bounds = visibleFrameContaining(point: NSPoint(x: caret.midX, y: caret.midY)) {
            let margin: CGFloat = 6.0
            if x + pw > bounds.maxX - margin { x = caret.minX - pw - abs(gapX) }
            if x < bounds.minX + margin { x = bounds.minX + margin }
            if x + pw > bounds.maxX - margin { x = bounds.maxX - pw - margin }

            if y + ph > bounds.maxY - margin { y = caret.minY - ph - 6.0 }
            if y < bounds.minY + margin { y = bounds.minY + margin }
            if y + ph > bounds.maxY - margin { y = bounds.maxY - ph - margin }
        }

        return NSPoint(x: x, y: y)
    }

    private func visibleFrameContaining(point: NSPoint) -> NSRect? {
        if !cachedScreenFrame.isEmpty && cachedScreenFrame.contains(point) {
            return cachedVisibleFrame
        }
        for s in NSScreen.screens where s.frame.contains(point) {
            cachedScreenFrame = s.frame
            cachedVisibleFrame = s.visibleFrame
            return cachedVisibleFrame
        }
        if let m = NSScreen.main {
            cachedScreenFrame = m.frame
            cachedVisibleFrame = m.visibleFrame
            return cachedVisibleFrame
        }
        return nil
    }

    private final class PillDrawView: NSView {
        var wpm: Int = 84
        var metrics = PillMetrics(
            logicalSize: CGSize(width: 44, height: 26),
            shadowPad: 7,
            inkWidth: 16,
            inkHeight: 10,
            inkCenterOffsetX: 8,
            inkCenterOffsetY: 5
        )
        var settings: AppSettings?

        override var isOpaque: Bool { false }

        override func draw(_ dirtyRect: NSRect) {
            guard let settings = settings, let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.clear(bounds)
            let pad = metrics.shadowPad
            let pillRect = CGRect(x: pad, y: pad, width: metrics.logicalSize.width, height: metrics.logicalSize.height)
            PillRenderer.drawPill(
                in: ctx,
                pillRect: pillRect,
                wpm: wpm,
                metrics: metrics,
                settings: settings,
                stageBackdrop: nil,
                useLiveVisualEffectBehind: settings.glassEnabled
            )
        }
    }
}
