import Cocoa
import CoreText
import QuartzCore

extension Notification.Name {
    static let wpmPillShowSettings = Notification.Name("com.tashinsmotion.wpmpill.showSettings")
}

/// Menu bar app lifecycle controller with event-driven 120Hz animation loop (0% idle CPU),
/// lazy Settings window allocation/deallocation, single-instance focus, and automatic
/// Accessibility permission recovery.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: AppSettings!
    private var stats: DailyStats!
    private var updater: AutoUpdater!
    private var wpm: WpmTracker!
    private var caret: CaretTracker!
    private var pill: PillOverlay!

    private var statusItem: NSStatusItem!
    private var restartUpdateMenuItem: NSMenuItem!
    private var pauseMenuItem: NSMenuItem!
    private var accessibilityMenuItem: NSMenuItem!
    private var settingsController: SettingsWindowController?

    private var frameTimer: Timer?
    private var accessRetryTimer: Timer?
    private var lastTickSeconds: Double = 0.0
    private var lastLiveWpm: Int = 0
    private var exiting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 1. Single-instance check: if already running, bring existing Settings window to front
        let bundleId = Bundle.main.bundleIdentifier ?? "com.tashinsmotion.wpmpill"
        let myPid = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        if running.contains(where: { $0.processIdentifier != myPid }) {
            DistributedNotificationCenter.default().post(name: .wpmPillShowSettings, object: nil)
            NSApp.terminate(nil)
            return
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalShowSettings),
            name: .wpmPillShowSettings,
            object: nil
        )

        FontLibrary.registerBundledFonts()

        let startMinimizedArg = CommandLine.arguments.contains { arg in
            arg.caseInsensitiveCompare("--minimized") == .orderedSame ||
            arg.caseInsensitiveCompare("-minimized") == .orderedSame
        }

        settings = AppSettings.load()
        stats = DailyStats.load()
        updater = AutoUpdater()
        wpm = WpmTracker(settings: settings)
        wpm.stats = stats
        caret = CaretTracker()
        pill = PillOverlay()

        updater.onStateChanged = { [weak self] in
            self?.onUpdaterStateChanged()
        }
        wpm.canRecordTyping = { [weak self] in
            self?.caret.isTextInputFocused ?? false
        }
        wpm.onTypingActivity = { [weak self] in
            self?.onTypingWake()
        }
        caret.onTextFocusLost = { [weak self] in
            self?.wpm.reset()
        }

        setupMenuBarItem()
        startTrackingOrWaitForAccessibility()

        if !startMinimizedArg && !settings.startMinimized {
            showSettingsWindow()
        }

        if settings.autoUpdateEnabled {
            updater.checkInBackground(autoDownload: true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        exiting = true
        stopFrameLoop()
        accessRetryTimer?.invalidate()
        accessRetryTimer = nil
        wpm?.reset()
        stats?.saveIfDirty()
        wpm?.stop()
        caret?.activeTracking = false
        pill?.hideImmediately()
        DistributedNotificationCenter.default().removeObserver(self)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return true
    }

    @objc private func handleExternalShowSettings() {
        DispatchQueue.main.async { [weak self] in
            self?.showSettingsWindow()
        }
    }

    private func startTrackingOrWaitForAccessibility() {
        let trusted = CaretTracker.isAccessibilityTrusted(prompt: true)
        let started = wpm.start()
        updateAccessibilityMenuVisibility(granted: trusted && started)

        if !started || !trusted {
            // Lightweight retry until user grants Accessibility permission, then invalidated immediately -> 0% idle CPU
            accessRetryTimer?.invalidate()
            let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] timer in
                guard let self = self, !self.exiting else {
                    timer.invalidate()
                    return
                }
                let okTrust = CaretTracker.isAccessibilityTrusted(prompt: false)
                let okTap = self.wpm.isTapActive || self.wpm.start()
                if okTrust && okTap {
                    self.updateAccessibilityMenuVisibility(granted: true)
                    self.settingsController?.updateAccessibilityBadge()
                    timer.invalidate()
                    self.accessRetryTimer = nil
                }
            }
            t.tolerance = 0.3
            RunLoop.main.add(t, forMode: .common)
            accessRetryTimer = t
        }
    }

    private func onTypingWake() {
        caret.requestRefresh()
        if frameTimer == nil && !exiting {
            lastTickSeconds = CACurrentMediaTime()
            caret.activeTracking = true
            let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
                autoreleasepool {
                    self?.onFrameTick()
                }
            }
            t.tolerance = 0.001
            RunLoop.main.add(t, forMode: .common)
            frameTimer = t
        }
    }

    private func onFrameTick() {
        let now = CACurrentMediaTime()
        var dt = now - lastTickSeconds
        lastTickSeconds = now
        if dt <= 0.0 || dt > 0.12 { dt = 0.008 }

        let sample = wpm.sample(at: now, dtSeconds: dt)
        var shouldShow = sample.shouldShow
        let currentWpm = sample.displayWpm
        lastLiveWpm = shouldShow ? currentWpm : 0

        let caretSample = shouldShow
            ? caret.getLatest(allowMouseFallback: settings.fallbackToMouse)
            : CaretSample()

        if !caretSample.isTextInputFocused || !caretSample.hasCaret || (settings.hideInPasswordFields && caretSample.isPasswordField) {
            shouldShow = false
        }

        pill.updateState(
            visibleTarget: shouldShow,
            wpm: currentWpm,
            isActivelyTyping: wpm.isActivelyTyping,
            caretRect: caretSample.rect,
            hasCaret: caretSample.hasCaret,
            settings: settings,
            dtSeconds: dt
        )

        let active = shouldShow || pill.isAnimatingOrVisible || wpm.isActivelyTyping
        if !active {
            // Stop 120Hz timer & caret worker completely when idle -> 0.00% idle CPU
            stopFrameLoop()
        }
    }

    private func stopFrameLoop() {
        frameTimer?.invalidate()
        frameTimer = nil
        caret?.activeTracking = false
        stats?.saveIfDirty()
    }

    // ============================================================
    // MENU BAR ICON & ACTIONS
    // ============================================================
    private func setupMenuBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: 32)
        if let btn = statusItem.button {
            btn.image = createMenuBarIcon()
            btn.toolTip = "WPMPill by TashinsMotion"
        }

        let menu = NSMenu()

        restartUpdateMenuItem = NSMenuItem(
            title: "Restart to apply update",
            action: #selector(menuRestartForUpdate),
            keyEquivalent: ""
        )
        restartUpdateMenuItem.target = self
        restartUpdateMenuItem.isHidden = true
        menu.addItem(restartUpdateMenuItem)

        let openItem = NSMenuItem(title: "Open Settings", action: #selector(menuOpenSettings), keyEquivalent: ",")
        openItem.target = self
        menu.addItem(openItem)

        accessibilityMenuItem = NSMenuItem(
            title: "Grant Accessibility Permission…",
            action: #selector(menuGrantAccessibility),
            keyEquivalent: ""
        )
        accessibilityMenuItem.target = self
        accessibilityMenuItem.isHidden = true
        menu.addItem(accessibilityMenuItem)

        menu.addItem(NSMenuItem.separator())

        pauseMenuItem = NSMenuItem(title: "Pause", action: #selector(menuTogglePause), keyEquivalent: "p")
        pauseMenuItem.target = self
        menu.addItem(pauseMenuItem)

        let checkItem = NSMenuItem(title: "Check for update", action: #selector(menuCheckForUpdate), keyEquivalent: "")
        checkItem.target = self
        menu.addItem(checkItem)

        menu.addItem(NSMenuItem.separator())

        let brandItem = NSMenuItem(title: "TashinsMotion · Linktree", action: #selector(menuOpenLinktree), keyEquivalent: "")
        brandItem.target = self
        menu.addItem(brandItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit WPMPill", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func updateAccessibilityMenuVisibility(granted: Bool) {
        accessibilityMenuItem?.isHidden = granted
    }

    private func onUpdaterStateChanged() {
        let ready = updater.status == .readyToRestart
        restartUpdateMenuItem?.isHidden = !ready
        if ready {
            restartUpdateMenuItem?.title = "Restart to apply \(updater.latestTag ?? "update")"
            statusItem.button?.toolTip = "WPMPill updated to \(updater.latestTag ?? "latest") — Click to restart"
        }
        settingsController?.updateStatusUi()
    }

    @objc private func menuRestartForUpdate() {
        updater.applyUpdateAndRestart { [weak self] in
            self?.exitApp()
        }
    }

    @objc private func menuCheckForUpdate() {
        updater.checkInBackground(autoDownload: true)
    }

    @objc private func menuOpenSettings() {
        showSettingsWindow()
    }

    @objc private func menuGrantAccessibility() {
        _ = CaretTracker.isAccessibilityTrusted(prompt: true)
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(u)
        }
    }

    @objc private func menuTogglePause() {
        togglePause()
    }

    @objc private func menuOpenLinktree() {
        SettingsWindowController.openUrl(SettingsWindowController.linktreeUrl)
    }

    @objc private func menuQuit() {
        exitApp()
    }

    private func showSettingsWindow() {
        guard !exiting else { return }
        if settingsController == nil {
            settingsController = SettingsWindowController(
                settings: settings,
                stats: stats,
                updater: updater,
                togglePauseCallback: { [weak self] in self?.togglePause() },
                exitCallback: { [weak self] in self?.exitApp() },
                liveWpmProvider: { [weak self] in self?.lastLiveWpm ?? 0 },
                onClosed: { [weak self] in
                    // Release Settings UI, GPU CoreImage preview cache, and system font list for minimal idle RAM
                    self?.settingsController = nil
                    PillRenderer.releasePreviewResources()
                    FontLibrary.clearSystemFontCache()
                }
            )
        }
        settingsController?.showAndFocus()
    }

    private func togglePause() {
        settings.paused = !settings.paused
        wpm.paused = settings.paused
        if settings.paused {
            pill.hideImmediately()
        }
        pauseMenuItem.state = settings.paused ? .on : .off
        pauseMenuItem.title = settings.paused ? "Resume" : "Pause"
        statusItem.button?.toolTip = settings.paused ? "WPMPill by TashinsMotion (Paused)" : "WPMPill by TashinsMotion"
        settingsController?.updatePauseBadge()
    }

    private func exitApp() {
        exiting = true
        stopFrameLoop()
        settingsController?.window.close()
        settingsController = nil
        NSApp.terminate(nil)
    }

    private func createMenuBarIcon() -> NSImage {
        let size = NSSize(width: 28, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let pillRect = CGRect(x: 1.5, y: 1.5, width: rect.width - 3, height: rect.height - 3)
            let path = PillRenderer.roundedRectPath(in: pillRect, radius: pillRect.height * 0.5)

            ctx.addPath(path)
            ctx.setFillColor(NSColor(srgbRed: 20/255, green: 20/255, blue: 22/255, alpha: 1).cgColor)
            ctx.fillPath()

            ctx.addPath(path)
            ctx.setStrokeColor(NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 235/255).cgColor)
            ctx.setLineWidth(1.4)
            ctx.strokePath()

            let font = FontLibrary.createFont(family: "DM Sans", size: 9.5, bold: true)
            let attr = NSAttributedString(string: "84", attributes: [
                .font: font,
                .foregroundColor: NSColor.white
            ])
            let line = CTLineCreateWithAttributedString(attr)
            let bounds = CTLineGetImageBounds(line, nil)
            let drawX = pillRect.midX - bounds.midX
            let drawY = pillRect.midY - bounds.midY
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: drawX, y: drawY)
            CTLineDraw(line, ctx)
            return true
        }
        img.isTemplate = false
        return img
    }
}
