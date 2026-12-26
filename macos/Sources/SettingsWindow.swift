import Cocoa
import CoreGraphics
import QuartzCore

enum StageBackdrop: Int {
    case paper = 0
    case code = 1
    case glass = 2
}

/// Unslopped precision graphite Settings window (864x640, strict 4px grid, zero scrollbars)
/// with 100% feature, preset, default, and branding parity with Windows WPMPill.
final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    static let brandName = "TashinsMotion"
    static let linktreeUrl = "https://linktr.ee/tashinsmotion"
    static let youtubeUrl = "https://www.youtube.com/@tashinsmotion"
    static let instagramUrl = "https://www.instagram.com/tashinsmotion"
    static let facebookUrl = "https://www.facebook.com/tashinishrak/"
    static let websiteUrl = "https://tashinsmotion.framer.website/"

    let window: NSWindow
    private let settings: AppSettings
    private let stats: DailyStats
    private let updater: AutoUpdater
    private let togglePauseCallback: () -> Void
    private let exitCallback: () -> Void
    private let liveWpmProvider: () -> Int
    private let onClosed: () -> Void

    private var navItems: [NavItem] = []
    private var tabPages: [FlippedView] = []
    private var syncActions: [() -> Void] = []

    private var stageView: LiveStageView!
    private var backdropSeg: SegmentedControl!
    private var sampleSpeedSeg: SegmentedControl!
    private var sandboxField: NSTextField!
    private var statusBtn: FlatButton!
    private var sidebarUpdateBtn: FlatButton?
    private var updateStatusLbl: NSTextField?
    private var checkUpdateBtn: FlatButton?
    private var accessibilityBtn: FlatButton?

    // Daily stats UI
    private var wordsCard: RuledGroup?
    private var charsCard: RuledGroup?
    private var todayWordsValLbl: NSTextField?
    private var todayWordsSubLbl: NSTextField?
    private var todayCharsValLbl: NSTextField?
    private var todayCharsSubLbl: NSTextField?
    private var recordsListView: DailyRecordsListView?
    private var statsChartView: StatsChartView?
    private var chartReadoutLbl: NSTextField?
    private var statsRange: StatsRange = .monthly
    private var statsChartShowChars = false
    private var lastRenderedStatsChars: Int64 = -1
    private var lastRenderedStatsWords: Int64 = -1

    private var previewSampleWpm = 84
    private var syncingControls = false
    private var previewTimer: Timer?
    private var previewInterval: TimeInterval = 0.08

    init(
        settings: AppSettings,
        stats: DailyStats,
        updater: AutoUpdater,
        togglePauseCallback: @escaping () -> Void,
        exitCallback: @escaping () -> Void,
        liveWpmProvider: @escaping () -> Int,
        onClosed: @escaping () -> Void
    ) {
        self.settings = settings
        self.stats = stats
        self.updater = updater
        self.togglePauseCallback = togglePauseCallback
        self.exitCallback = exitCallback
        self.liveWpmProvider = liveWpmProvider
        self.onClosed = onClosed

        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 864, height: 640),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.title = "WPM Pill — \(Self.brandName)"
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = UiPalette.canvas
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.center()

        super.init()
        window.delegate = self

        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 864, height: 640))
        root.bgColor = UiPalette.canvas
        window.contentView = root

        buildLayout(in: root)
        syncAllControls()

        settings.onChanged = { [weak self] in
            DispatchQueue.main.async {
                self?.onSettingsChanged()
            }
        }

        startPreviewTimer(interval: 0.08)
    }

    deinit {
        previewTimer?.invalidate()
        previewTimer = nil
    }

    func showAndFocus() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func updatePauseBadge() {
        guard let btn = statusBtn else { return }
        btn.title = settings.paused ? "Paused" : "Active"
        btn.rightMeta = settings.paused ? "Off" : "On"
        btn.swatchColor = settings.paused ? UiPalette.accent : UiPalette.positive
        btn.needsDisplay = true
    }

    func updateAccessibilityBadge() {
        guard let btn = accessibilityBtn else { return }
        let trusted = CaretTracker.isAccessibilityTrusted(prompt: false)
        btn.isHidden = trusted
    }

    func updateStatusUi() {
        let ready = updater.status == .readyToRestart
        let busy = updater.status == .checking || updater.status == .downloading

        if let sb = sidebarUpdateBtn {
            sb.isHidden = !ready
            if ready {
                sb.title = "Updated · Restart"
                sb.rightMeta = updater.latestTag ?? ""
                sb.toolTip = "This app has been updated. Click to restart."
            }
            sb.needsDisplay = true
        }

        if let lbl = updateStatusLbl {
            lbl.stringValue = updater.statusMessage
            lbl.textColor = ready ? UiPalette.accent : UiPalette.textSecondary
        }

        if let btn = checkUpdateBtn {
            if ready {
                btn.title = "Click to restart"
                btn.textColor = UiPalette.accent
                btn.hoverTextColor = UiPalette.accentHover
                btn.swatchColor = UiPalette.accent
            } else {
                btn.title = busy ? "Checking..." : "Check for update"
                btn.textColor = UiPalette.textPrimary
                btn.hoverTextColor = UiPalette.accent
                btn.swatchColor = nil
            }
            btn.needsDisplay = true
        }
    }

    func windowWillClose(_ notification: Notification) {
        previewTimer?.invalidate()
        previewTimer = nil
        settings.onChanged = nil
        syncActions.removeAll()
        navItems.removeAll()
        tabPages.removeAll()
        recordsListView = nil
        statsChartView = nil
        window.contentView = nil
        onClosed()
    }

    private func startPreviewTimer(interval: TimeInterval) {
        previewTimer?.invalidate()
        previewInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.onPreviewTick()
        }
        RunLoop.main.add(t, forMode: .common)
        previewTimer = t
    }

    private func onPreviewTick() {
        guard window.isVisible else { return }
        let live = liveWpmProvider()
        let shown = live > 0 ? live : previewSampleWpm
        stageView.setLiveState(wpm: shown, isLive: live > 0)
        let shaking = settings.shakeEnabled && shown > settings.shakeWpmThreshold
        let desired: TimeInterval = shaking ? 0.016 : 0.08
        if abs(desired - previewInterval) > 0.005 {
            startPreviewTimer(interval: desired)
        }
        if shaking {
            stageView.needsDisplay = true
        }
        refreshDailyStatsUi(force: false)
        updateAccessibilityBadge()
    }

    private func onSettingsChanged() {
        if !syncingControls {
            syncAllControls()
        } else {
            stageView.needsDisplay = true
        }
    }

    private func syncAllControls() {
        syncingControls = true
        for sync in syncActions { sync() }
        updatePauseBadge()
        updateAccessibilityBadge()
        updateStatusUi()
        stageView.needsDisplay = true
        syncingControls = false
    }

    // ============================================================
    // MASTER LAYOUT (864 x 640, 208px sidebar, 608px right column)
    // ============================================================
    private func buildLayout(in root: FlippedView) {
        let winH: CGFloat = 640

        // --- Sidebar (208px, #0F0F10, 4px grid) ---
        let sidebar = FlippedView(frame: NSRect(x: 0, y: 0, width: 208, height: winH))
        sidebar.bgColor = UiPalette.sidebar
        sidebar.customDraw = { ctx, b in
            ctx.setStrokeColor(UiPalette.hairline.cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: b.width - 0.5, y: 0))
            ctx.addLine(to: CGPoint(x: b.width - 0.5, y: b.height))
            ctx.strokePath()
            ctx.setStrokeColor(UiPalette.hairlineSoft.cgColor)
            ctx.move(to: CGPoint(x: 16, y: 160.5))
            ctx.addLine(to: CGPoint(x: b.width - 16, y: 160.5))
            ctx.strokePath()
        }
        root.addSubview(sidebar)

        let wordmark = TwoToneWordmark(frame: NSRect(x: 20, y: 18, width: 168, height: 26))
        sidebar.addSubview(wordmark)

        let byLink = ClickableLabel(frame: NSRect(x: 20, y: 44, width: 168, height: 18))
        byLink.text = Self.brandName
        byLink.font = UiFonts.sans(11.5)
        byLink.normalColor = UiPalette.textMuted
        byLink.hoverColor = UiPalette.accent
        byLink.toolTip = "facebook.com/tashinishrak"
        byLink.onClick = { Self.openUrl(Self.facebookUrl) }
        sidebar.addSubview(byLink)

        statusBtn = FlatButton(frame: NSRect(x: 16, y: 74, width: 176, height: 32))
        statusBtn.title = "Active"
        statusBtn.rightMeta = "On"
        statusBtn.leftAlign = true
        statusBtn.swatchColor = UiPalette.positive
        statusBtn.cornerRadius = 8
        statusBtn.onClick = { [weak self] in
            self?.togglePauseCallback()
            self?.updatePauseBadge()
        }
        sidebar.addSubview(statusBtn)

        // Top menu: Daily stats (above Configure, separated by gap + quiet hairline)
        let dailyNav = NavItem(frame: NSRect(x: 16, y: 120, width: 176, height: 32))
        dailyNav.title = "Daily stats"
        dailyNav.iconKind = .stats
        dailyNav.onClick = { [weak self] in self?.selectTab(0) }
        sidebar.addSubview(dailyNav)
        navItems.append(dailyNav)

        sidebar.addSubview(UiDraw.makeLabel(
            "Configure",
            frame: NSRect(x: 20, y: 170, width: 160, height: 16),
            font: UiFonts.sans(11.5),
            color: UiPalette.textMuted
        ))

        let navDefs: [(String, NavIconKind)] = [
            ("Appearance", .appearance),
            ("Glassmorphism", .glass),
            ("Shape and type", .shape),
            ("WPM and timing", .timing),
            ("Position and app", .position)
        ]

        for (i, def) in navDefs.enumerated() {
            let tabIdx = i + 1
            let item = NavItem(frame: NSRect(x: 16, y: 192 + CGFloat(i) * 36, width: 176, height: 32))
            item.title = def.0
            item.iconKind = def.1
            item.onClick = { [weak self] in self?.selectTab(tabIdx) }
            sidebar.addSubview(item)
            navItems.append(item)
        }

        let sbUpdate = FlatButton(frame: NSRect(x: 16, y: 382, width: 176, height: 36))
        sbUpdate.title = "Updated · Restart"
        sbUpdate.rightMeta = ""
        sbUpdate.leftAlign = true
        sbUpdate.swatchColor = UiPalette.accent
        sbUpdate.textColor = UiPalette.accent
        sbUpdate.hoverTextColor = UiPalette.accentHover
        sbUpdate.cornerRadius = 8
        sbUpdate.isHidden = true
        sbUpdate.onClick = { [weak self] in
            guard let self = self else { return }
            self.updater.applyUpdateAndRestart(exitCurrentApp: self.exitCallback)
        }
        sidebarUpdateBtn = sbUpdate
        sidebar.addSubview(sbUpdate)

        sidebar.addSubview(UiDraw.makeLabel(
            Self.brandName,
            frame: NSRect(x: 20, y: winH - 156, width: 96, height: 16),
            font: UiFonts.sans(11.0),
            color: UiPalette.textMuted
        ))

        sidebar.addSubview(UiDraw.makeLabel(
            AutoUpdater.currentVersionTag,
            frame: NSRect(x: 112, y: winH - 156, width: 80, height: 16),
            font: UiFonts.mono(10.5),
            color: UiPalette.textMuted,
            alignment: .right
        ))

        addSocialRow(to: sidebar, startX: 16, y: winH - 134, btnW: 32, btnH: 30, gap: 4)

        let resetBtn = FlatButton(frame: NSRect(x: 16, y: winH - 88, width: 176, height: 32))
        resetBtn.title = "Reset defaults"
        resetBtn.textColor = UiPalette.textSecondary
        resetBtn.hoverTextColor = UiPalette.textPrimary
        resetBtn.cornerRadius = 8
        resetBtn.onClick = { [weak self] in
            self?.settings.resetToDefaults()
            self?.syncAllControls()
        }
        sidebar.addSubview(resetBtn)

        let quitBtn = FlatButton(frame: NSRect(x: 16, y: winH - 48, width: 176, height: 32))
        quitBtn.title = "Quit"
        quitBtn.textColor = UiPalette.textMuted
        quitBtn.hoverTextColor = UiPalette.negative
        quitBtn.cornerRadius = 8
        quitBtn.onClick = { [weak self] in
            self?.exitCallback()
        }
        sidebar.addSubview(quitBtn)

        // --- Right Main Area (Left=232, Width=608, 24px horizontal padding) ---
        let mainLeft: CGFloat = 232
        let mainW: CGFloat = 608

        buildLiveStage(in: root, left: mainLeft, top: 20, width: mainW, height: 136)

        let pageTop: CGFloat = 172
        let pageH: CGFloat = 448

        tabPages = [
            buildStatsTab(left: mainLeft, top: pageTop, width: mainW, height: pageH),
            buildAppearanceTab(left: mainLeft, top: pageTop, width: mainW, height: pageH),
            buildGlassTab(left: mainLeft, top: pageTop, width: mainW, height: pageH),
            buildShapeTab(left: mainLeft, top: pageTop, width: mainW, height: pageH),
            buildTimingTab(left: mainLeft, top: pageTop, width: mainW, height: pageH),
            buildPositionTab(left: mainLeft, top: pageTop, width: mainW, height: pageH)
        ]

        for p in tabPages {
            root.addSubview(p)
        }
        selectTab(0)
    }

    private func buildLiveStage(in root: FlippedView, left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) {
        let stageFrame = FlippedView(frame: NSRect(x: left, y: top, width: width, height: height))
        stageFrame.customDraw = { ctx, b in
            let r = CGRect(x: 0.5, y: 0.5, width: b.width - 1.5, height: b.height - 1.5)
            UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: r, radius: 12, fill: UiPalette.surface, stroke: UiPalette.hairline)
            ctx.setStrokeColor(UiPalette.hairlineSoft.cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: 1, y: 96.5))
            ctx.addLine(to: CGPoint(x: b.width - 2, y: 96.5))
            ctx.strokePath()
        }
        root.addSubview(stageFrame)

        stageView = LiveStageView(frame: NSRect(x: 1, y: 1, width: width - 2, height: 95), settings: settings)
        stageFrame.addSubview(stageView)

        let inputHost = FlippedView(frame: NSRect(x: 12, y: 102, width: 296, height: 28))
        inputHost.customDraw = { ctx, b in
            let r = CGRect(x: 0.5, y: 0.5, width: b.width - 1.5, height: b.height - 1.5)
            UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: r, radius: 7, fill: UiPalette.inputBg, stroke: UiPalette.hairline)
        }

        sandboxField = NSTextField(frame: NSRect(x: 10, y: 5, width: 276, height: 18))
        sandboxField.isBezeled = false
        sandboxField.isBordered = false
        sandboxField.drawsBackground = false
        sandboxField.focusRingType = .none
        sandboxField.font = UiFonts.sans(12.0)
        sandboxField.textColor = UiPalette.textPrimary
        sandboxField.placeholderAttributedString = NSAttributedString(
            string: "Type to test live WPM",
            attributes: [.font: UiFonts.sans(12.0), .foregroundColor: UiPalette.textMuted]
        )
        sandboxField.delegate = self
        inputHost.addSubview(sandboxField)
        stageFrame.addSubview(inputHost)

        backdropSeg = SegmentedControl(frame: NSRect(x: 320, y: 102, width: 160, height: 28))
        backdropSeg.items = ["Paper", "Code", "Glass"]
        backdropSeg.onSelectedIndexChanged = { [weak self] idx in
            self?.stageView.backdrop = StageBackdrop(rawValue: idx) ?? .paper
        }
        stageFrame.addSubview(backdropSeg)

        let sampleSpeeds = [34, 84, 128]
        sampleSpeedSeg = SegmentedControl(frame: NSRect(x: 488, y: 102, width: 108, height: 28))
        sampleSpeedSeg.items = ["34", "84", "128"]
        sampleSpeedSeg.setSelectedSilent(1)
        sampleSpeedSeg.onSelectedIndexChanged = { [weak self] idx in
            guard let self = self else { return }
            self.previewSampleWpm = sampleSpeeds[idx]
            self.stageView.setLiveState(wpm: self.previewSampleWpm, isLive: false)
        }
        stageFrame.addSubview(sampleSpeedSeg)
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === sandboxField {
            stageView.setTypedSnippet(sandboxField.stringValue)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === sandboxField && commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            sandboxField.stringValue = ""
            stageView.setTypedSnippet("")
            return true
        }
        return false
    }

    func selectTab(_ idx: Int) {
        for i in 0..<tabPages.count {
            tabPages[i].isHidden = (i != idx)
            navItems[i].isActive = (i == idx)
        }
        if idx == 2 {
            backdropSeg.selectedIndex = StageBackdrop.glass.rawValue
        }
        if idx == 0 {
            refreshDailyStatsUi(force: true)
        }
    }

    private func createPage(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> FlippedView {
        let p = FlippedView(frame: NSRect(x: left, y: top, width: width, height: height))
        p.bgColor = UiPalette.canvas
        p.isHidden = true
        return p
    }

    // ============================================================
    // TAB 0: APPEARANCE
    // ============================================================
    private func buildAppearanceTab(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> FlippedView {
        let page = createPage(left: left, top: top, width: width, height: height)

        // Group 1: Presets — Solid and Glass separated cleanly
        let presetsGroup = RuledGroup(frame: NSRect(x: 0, y: 0, width: width, height: 116))
        presetsGroup.title = "Presets"
        presetsGroup.dividerYs = [72]

        presetsGroup.addSubview(UiDraw.makeLabel("Solid", frame: NSRect(x: 16, y: 42, width: 44, height: 16), font: UiFonts.sans(11.0), color: UiPalette.textMuted))

        let solidDefs: [(String, NSColor)] = [
            ("Amber", NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 1)),
            ("Graphite", NSColor(srgbRed: 24/255, green: 24/255, blue: 26/255, alpha: 1)),
            ("Paper", NSColor(srgbRed: 246/255, green: 243/255, blue: 236/255, alpha: 1)),
            ("Forest", NSColor(srgbRed: 76/255, green: 195/255, blue: 138/255, alpha: 1))
        ]
        let pStart: CGFloat = 64
        let pGap: CGFloat = 8
        let pBtnW = floor((width - pStart - 16 - pGap * 3) / 4)

        for (i, def) in solidDefs.enumerated() {
            let btn = FlatButton(frame: NSRect(x: pStart + CGFloat(i) * (pBtnW + pGap), y: 36, width: pBtnW, height: 28))
            btn.title = def.0
            btn.swatchColor = def.1
            btn.font = UiFonts.sans(11.2)
            btn.cornerRadius = 7
            btn.onClick = { [weak self] in
                self?.settings.applyPreset(def.0)
                self?.syncAllControls()
            }
            presetsGroup.addSubview(btn)
        }

        presetsGroup.addSubview(UiDraw.makeLabel("Glass", frame: NSRect(x: 16, y: 86, width: 44, height: 16), font: UiFonts.sans(11.0), color: UiPalette.textMuted))

        let glassDefs: [(String, NSColor)] = [
            ("Smoke", NSColor(srgbRed: 62/255, green: 66/255, blue: 74/255, alpha: 1)),
            ("Ice", NSColor(srgbRed: 224/255, green: 234/255, blue: 246/255, alpha: 1)),
            ("Clear lens", NSColor(srgbRed: 148/255, green: 152/255, blue: 160/255, alpha: 1)),
            ("Warm frost", NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 1))
        ]

        for (i, def) in glassDefs.enumerated() {
            let btn = FlatButton(frame: NSRect(x: pStart + CGFloat(i) * (pBtnW + pGap), y: 80, width: pBtnW, height: 28))
            btn.title = def.0
            btn.swatchColor = def.1
            btn.font = UiFonts.sans(11.2)
            btn.cornerRadius = 7
            btn.onClick = { [weak self] in
                self?.settings.applyPreset(def.0)
                self?.backdropSeg.selectedIndex = StageBackdrop.glass.rawValue
                self?.syncAllControls()
            }
            presetsGroup.addSubview(btn)
        }
        page.addSubview(presetsGroup)

        // Group 2: Surface (y=128, h=176)
        let surfaceGroup = RuledGroup(frame: NSRect(x: 0, y: 128, width: width, height: 176))
        surfaceGroup.title = "Surface"
        surfaceGroup.dividerYs = [82, 114, 144]

        let colW = floor((width - 32 - 24) / 3)
        addInlineColorChip(to: surfaceGroup, label: "Background", x: 16, y: 32, width: colW,
            getter: { self.settings.backgroundColor },
            setter: { self.settings.backgroundColor = $0; self.settings.notifyChanged(); self.settings.save() })
        addInlineColorChip(to: surfaceGroup, label: "Number text", x: 16 + colW + 12, y: 32, width: colW,
            getter: { self.settings.textColor },
            setter: { self.settings.textColor = $0; self.settings.notifyChanged(); self.settings.save() })
        addInlineColorChip(to: surfaceGroup, label: "Border", x: 16 + (colW + 12) * 2, y: 32, width: colW,
            getter: { self.settings.borderColor },
            setter: { self.settings.borderColor = $0; self.settings.notifyChanged(); self.settings.save() })

        _ = addSliderRow(to: surfaceGroup, label: "Opacity", y: 86, min: 25, max: 100, step: 1,
            getter: { Double(self.settings.opacityPercent) },
            setter: { self.settings.opacityPercent = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0)))%" })

        _ = addSliderRow(to: surfaceGroup, label: "Border width", y: 118, min: 0.5, max: 3.0, step: 0.5,
            getter: { self.settings.borderWidth },
            setter: { self.settings.borderWidth = $0; self.settings.notifyChanged(); self.settings.save() },
            formatter: { String(format: "%.1f px", $0) })

        addTwoToggleRow(to: surfaceGroup, y: 150,
            label1: "Show border",
            get1: { self.settings.showBorder },
            set1: { self.settings.showBorder = $0; self.settings.notifyChanged(); self.settings.save() },
            label2: "Drop shadow",
            get2: { self.settings.showShadow },
            set2: { self.settings.showShadow = $0; self.settings.notifyChanged(); self.settings.save() })

        page.addSubview(surfaceGroup)

        // Group 3: Speed colors (y=316, h=132 -> ends at 448)
        let speedGroup = RuledGroup(frame: NSRect(x: 0, y: 316, width: width, height: 132))
        speedGroup.title = "Speed colors"
        speedGroup.dividerYs = [64, 98]

        speedGroup.addSubview(UiDraw.makeLabel("Tint by speed", frame: NSRect(x: 16, y: 38, width: 104, height: 16)))
        let spdToggle = ModernToggle(frame: NSRect(x: 128, y: 36, width: 36, height: 20))
        spdToggle.onCheckedChanged = { [weak self] b in
            self?.settings.useSpeedColors = b
            self?.settings.notifyChanged()
            self?.settings.save()
        }
        syncActions.append { [weak self] in
            if let s = self { spdToggle.setCheckedSilent(s.settings.useSpeedColors) }
        }
        speedGroup.addSubview(spdToggle)

        speedGroup.addSubview(UiDraw.makeLabel("Apply to", frame: NSRect(x: 356, y: 38, width: 60, height: 16), color: UiPalette.textMuted))
        let tgtSeg = SegmentedControl(frame: NSRect(x: 420, y: 32, width: 172, height: 26))
        tgtSeg.items = ["Text", "Background"]
        tgtSeg.onSelectedIndexChanged = { [weak self] idx in
            self?.settings.speedColorTarget = SpeedColorTarget(rawValue: idx) ?? .text
            self?.settings.notifyChanged()
            self?.settings.save()
        }
        syncActions.append { [weak self] in
            if let s = self { tgtSeg.setSelectedSilent(s.settings.speedColorTarget.rawValue) }
        }
        speedGroup.addSubview(tgtSeg)

        addCompactLabeledChip(to: speedGroup, label: "Slow", x: 16, y: 68, width: colW,
            getter: { self.settings.slowColor },
            setter: { self.settings.slowColor = $0; self.settings.notifyChanged(); self.settings.save() })
        addCompactLabeledChip(to: speedGroup, label: "Normal", x: 16 + colW + 12, y: 68, width: colW,
            getter: { self.settings.normalColor },
            setter: { self.settings.normalColor = $0; self.settings.notifyChanged(); self.settings.save() })
        addCompactLabeledChip(to: speedGroup, label: "Fast", x: 16 + (colW + 12) * 2, y: 68, width: colW,
            getter: { self.settings.fastColor },
            setter: { self.settings.fastColor = $0; self.settings.notifyChanged(); self.settings.save() })

        addCompactHalfSlider(to: speedGroup, label: "Slow <", x: 16, y: 102, width: 280, min: 15, max: 140, step: 5,
            getter: { Double(self.settings.slowWpmThreshold) },
            setter: {
                self.settings.slowWpmThreshold = Int(round($0))
                if self.settings.fastWpmThreshold < self.settings.slowWpmThreshold + 5 {
                    self.settings.fastWpmThreshold = self.settings.slowWpmThreshold + 5
                }
                self.settings.notifyChanged()
                self.settings.save()
            },
            formatter: { "\(Int(round($0))) wpm" })

        addCompactHalfSlider(to: speedGroup, label: "Fast \u{2265}", x: 312, y: 102, width: 280, min: 30, max: 220, step: 5,
            getter: { Double(self.settings.fastWpmThreshold) },
            setter: {
                self.settings.fastWpmThreshold = max(self.settings.slowWpmThreshold + 5, Int(round($0)))
                self.settings.notifyChanged()
                self.settings.save()
            },
            formatter: { "\(Int(round($0))) wpm" })

        page.addSubview(speedGroup)
        return page
    }

    // ============================================================
    // TAB 1: GLASSMORPHISM
    // ============================================================
    private func buildGlassTab(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> FlippedView {
        let page = createPage(left: left, top: top, width: width, height: height)

        let glassGroup = RuledGroup(frame: NSRect(x: 0, y: 0, width: width, height: 244))
        glassGroup.title = "Frosted glass"
        glassGroup.dividerYs = [84, 124, 164, 204]

        addToggleRow(to: glassGroup, label: "Enable glassmorphism", subtitle: "Blurs live desktop pixels behind the floating pill", y: 38,
            getter: { self.settings.glassEnabled },
            setter: { b in
                self.settings.glassEnabled = b
                if b && self.settings.opacityPercent < 95 { self.settings.opacityPercent = 98 }
                self.settings.notifyChanged()
                self.settings.save()
            })

        _ = addSliderRow(to: glassGroup, label: "Blur radius", y: 92, min: 2, max: 24, step: 1,
            getter: { Double(self.settings.glassBlurRadius) },
            setter: { self.settings.glassBlurRadius = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0))) px" })

        _ = addSliderRow(to: glassGroup, label: "Tint opacity", y: 132, min: 5, max: 85, step: 1,
            getter: { Double(self.settings.glassTintPercent) },
            setter: { self.settings.glassTintPercent = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0)))%" })

        _ = addSliderRow(to: glassGroup, label: "Vibrancy", y: 172, min: 100, max: 180, step: 5,
            getter: { Double(self.settings.glassVibrancyPercent) },
            setter: { self.settings.glassVibrancyPercent = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0)))%" })

        _ = addSliderRow(to: glassGroup, label: "Specular edge", y: 212, min: 0, max: 100, step: 5,
            getter: { Double(self.settings.glassHighlightPercent) },
            setter: { self.settings.glassHighlightPercent = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0)))%" })

        page.addSubview(glassGroup)

        let matGroup = RuledGroup(frame: NSRect(x: 0, y: 260, width: width, height: 96))
        matGroup.title = "Glass materials"

        let recipes: [(String, NSColor)] = [
            ("Smoke", NSColor(srgbRed: 40/255, green: 42/255, blue: 48/255, alpha: 1)),
            ("Ice", NSColor(srgbRed: 228/255, green: 236/255, blue: 248/255, alpha: 1)),
            ("Clear lens", NSColor(srgbRed: 148/255, green: 152/255, blue: 160/255, alpha: 1)),
            ("Warm frost", NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 1))
        ]
        let gap: CGFloat = 10
        let rw = floor((width - 32 - gap * CGFloat(recipes.count - 1)) / CGFloat(recipes.count))

        for (i, r) in recipes.enumerated() {
            let btn = FlatButton(frame: NSRect(x: 16 + CGFloat(i) * (rw + gap), y: 40, width: rw, height: 36))
            btn.title = r.0
            btn.swatchColor = r.1
            btn.cornerRadius = 8
            btn.onClick = { [weak self] in
                self?.settings.applyPreset(r.0)
                self?.syncAllControls()
            }
            matGroup.addSubview(btn)
        }
        page.addSubview(matGroup)
        return page
    }

    // ============================================================
    // TAB 2: SHAPE AND TYPE
    // ============================================================
    private func buildShapeTab(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> FlippedView {
        let page = createPage(left: left, top: top, width: width, height: height)

        let shapeGroup = RuledGroup(frame: NSRect(x: 0, y: 0, width: width, height: 228))
        shapeGroup.title = "Geometry"
        shapeGroup.dividerYs = [72, 110, 148, 186]

        let effectivePillH: () -> Int = {
            max(self.settings.pillHeight, Int(round(self.settings.fontSize * 0.8)) + self.settings.verticalPadding * 2)
        }

        let radiusValLbl = addSliderRow(to: shapeGroup, label: "Corner radius", y: 40, min: 0, max: 24, step: 1,
            getter: { Double(self.settings.cornerRadius) },
            setter: { self.settings.cornerRadius = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { Self.formatRadius(Int(round($0)), pillHeight: effectivePillH()) })

        _ = addSliderRow(to: shapeGroup, label: "Horizontal padding", y: 78, min: 4, max: 24, step: 1,
            getter: { Double(self.settings.horizontalPadding) },
            setter: { self.settings.horizontalPadding = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0))) px" })

        _ = addSliderRow(to: shapeGroup, label: "Vertical padding", y: 116, min: 1, max: 20, step: 1,
            getter: { Double(self.settings.verticalPadding) },
            setter: {
                self.settings.verticalPadding = Int(round($0))
                radiusValLbl.stringValue = Self.formatRadius(self.settings.cornerRadius, pillHeight: effectivePillH())
                self.settings.notifyChanged()
                self.settings.save()
            },
            formatter: { "\(Int(round($0))) px" })

        _ = addSliderRow(to: shapeGroup, label: "Minimum width", y: 154, min: 20, max: 72, step: 2,
            getter: { Double(self.settings.minWidth) },
            setter: { self.settings.minWidth = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0))) px" })

        _ = addSliderRow(to: shapeGroup, label: "Minimum height", y: 192, min: 14, max: 44, step: 1,
            getter: { Double(self.settings.pillHeight) },
            setter: {
                self.settings.pillHeight = Int(round($0))
                radiusValLbl.stringValue = Self.formatRadius(self.settings.cornerRadius, pillHeight: effectivePillH())
                self.settings.notifyChanged()
                self.settings.save()
            },
            formatter: { "\(Int(round($0))) px" })

        page.addSubview(shapeGroup)

        let typeGroup = RuledGroup(frame: NSRect(x: 0, y: 240, width: width, height: 204))
        typeGroup.title = "Typography"
        typeGroup.dividerYs = [76, 116, 156]

        typeGroup.addSubview(UiDraw.makeLabel("Default fonts", frame: NSRect(x: 16, y: 44, width: 160, height: 18)))
        let defFontSelect = ModernSelect(frame: NSRect(x: width - 256, y: 38, width: 240, height: 28))
        defFontSelect.items = FontLibrary.defaultFonts
        defFontSelect.placeholder = "Choose default font"

        typeGroup.addSubview(UiDraw.makeLabel("System fonts", frame: NSRect(x: 16, y: 86, width: 160, height: 18)))
        let sysFontSelect = SystemFontSelect(frame: NSRect(x: width - 256, y: 80, width: 240, height: 28))
        sysFontSelect.fontsProvider = { FontLibrary.getSystemFonts() }

        let syncFontSelectors: () -> Void = { [weak self] in
            guard let self = self else { return }
            let isDef = FontLibrary.isDefaultFont(self.settings.fontFamily)
            defFontSelect.setSelectedSilent(isDef ? self.settings.fontFamily : "")
            sysFontSelect.setSelectedSilent(isDef ? "" : self.settings.fontFamily)
        }

        defFontSelect.onSelectedChanged = { [weak self] chosen in
            guard let self = self, !chosen.isEmpty else { return }
            self.settings.fontFamily = chosen
            syncFontSelectors()
            self.settings.notifyChanged()
            self.settings.save()
        }
        sysFontSelect.onFontSelected = { [weak self] chosen in
            guard let self = self, !chosen.isEmpty else { return }
            self.settings.fontFamily = chosen
            syncFontSelectors()
            self.settings.notifyChanged()
            self.settings.save()
        }
        syncActions.append(syncFontSelectors)

        typeGroup.addSubview(defFontSelect)
        typeGroup.addSubview(sysFontSelect)

        _ = addSliderRow(to: typeGroup, label: "Font size", y: 124, min: 9, max: 26, step: 0.5,
            getter: { self.settings.fontSize },
            setter: { self.settings.fontSize = $0; self.settings.notifyChanged(); self.settings.save() },
            formatter: { String(format: "%.1f px", $0) })

        addToggleRow(to: typeGroup, label: "Bold digits", subtitle: nil, y: 168,
            getter: { self.settings.fontBold },
            setter: { self.settings.fontBold = $0; self.settings.notifyChanged(); self.settings.save() })

        page.addSubview(typeGroup)
        return page
    }

    // ============================================================
    // TAB 3: WPM AND TIMING
    // ============================================================
    private func buildTimingTab(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> FlippedView {
        let page = createPage(left: left, top: top, width: width, height: height)

        let durGroup = RuledGroup(frame: NSRect(x: 0, y: 0, width: width, height: 172))
        durGroup.title = "Bubble and shake"
        durGroup.dividerYs = [68, 102, 136]

        addCompactHalfSlider(to: durGroup, label: "Stay", x: 16, y: 36, width: 280, min: 0.5, max: 10.0, step: 0.1,
            getter: { self.settings.bubbleDurationSeconds },
            setter: { self.settings.bubbleDurationSeconds = $0; self.settings.notifyChanged(); self.settings.save() },
            formatter: { String(format: "%.1f s", $0) })

        addCompactHalfSlider(to: durGroup, label: "Fade", x: 312, y: 36, width: 280, min: 0.1, max: 1.5, step: 0.05,
            getter: { self.settings.fadeOutSeconds },
            setter: { self.settings.fadeOutSeconds = $0; self.settings.notifyChanged(); self.settings.save() },
            formatter: { String(format: "%.2f s", $0) })

        addTwoToggleRow(to: durGroup, y: 76,
            label1: "Hold final speed",
            get1: { self.settings.holdWpmWhileLingering },
            set1: { self.settings.holdWpmWhileLingering = $0; self.settings.notifyChanged(); self.settings.save() },
            label2: "Hide in passwords",
            get2: { self.settings.hideInPasswordFields },
            set2: { self.settings.hideInPasswordFields = $0; self.settings.notifyChanged(); self.settings.save() })

        durGroup.addSubview(UiDraw.makeLabel("High-speed shake", frame: NSRect(x: 16, y: 110, width: 150, height: 18)))
        let shakeToggle = ModernToggle(frame: NSRect(x: 252, y: 108, width: 36, height: 20))
        shakeToggle.onCheckedChanged = { [weak self] b in
            self?.settings.shakeEnabled = b
            self?.settings.notifyChanged()
            self?.settings.save()
        }
        syncActions.append { [weak self] in
            if let s = self { shakeToggle.setCheckedSilent(s.settings.shakeEnabled) }
        }
        durGroup.addSubview(shakeToggle)

        addCompactHalfSlider(to: durGroup, label: "Over", x: 312, y: 106, width: 280, min: 60, max: 200, step: 5,
            getter: { Double(self.settings.shakeWpmThreshold) },
            setter: { self.settings.shakeWpmThreshold = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0))) wpm" })

        _ = addSliderRow(to: durGroup, label: "Shake intensity", y: 142, min: 25, max: 200, step: 5,
            getter: { Double(self.settings.shakeIntensityPercent) },
            setter: { self.settings.shakeIntensityPercent = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0)))%" })

        page.addSubview(durGroup)

        // Group 2: Measurement and speed (y=188, h=256)
        let wpmGroup = RuledGroup(frame: NSRect(x: 0, y: 188, width: width, height: 256))
        wpmGroup.title = "Measurement and speed"
        wpmGroup.dividerYs = [76, 118, 160, 202]

        wpmGroup.addSubview(UiDraw.makeLabel("Measure by", frame: NSRect(x: 16, y: 44, width: 160, height: 18)))
        let modeSeg = SegmentedControl(frame: NSRect(x: 188, y: 38, width: width - 204, height: 28))
        modeSeg.items = ["Characters", "Words", "Sentence"]
        wpmGroup.addSubview(modeSeg)

        let cpwLbl = UiDraw.makeLabel("Characters per word", frame: NSRect(x: 16, y: 87, width: 164, height: 18))
        let cpwVal = UiDraw.makeLabel("", frame: NSRect(x: width - 116, y: 86, width: 100, height: 20), font: UiFonts.mono(11.5), color: UiPalette.textSecondary, alignment: .right)
        let cpwSlider = ModernSlider(frame: NSRect(x: 188, y: 84, width: width - 312, height: 24))
        cpwSlider.minimum = 3; cpwSlider.maximum = 8; cpwSlider.step = 1
        wpmGroup.addSubview(cpwLbl); wpmGroup.addSubview(cpwSlider); wpmGroup.addSubview(cpwVal)

        let minLbl = UiDraw.makeLabel("Minimum characters", frame: NSRect(x: 16, y: 129, width: 164, height: 18))
        let minVal = UiDraw.makeLabel("", frame: NSRect(x: width - 116, y: 128, width: 100, height: 20), font: UiFonts.mono(11.5), color: UiPalette.textSecondary, alignment: .right)
        let minSlider = ModernSlider(frame: NSRect(x: 188, y: 126, width: width - 312, height: 24))
        minSlider.minimum = 2; minSlider.maximum = 50; minSlider.step = 1
        wpmGroup.addSubview(minLbl); wpmGroup.addSubview(minSlider); wpmGroup.addSubview(minVal)

        let winLbl = UiDraw.makeLabel("Average window", frame: NSRect(x: 16, y: 171, width: 164, height: 18))
        let winVal = UiDraw.makeLabel("", frame: NSRect(x: width - 116, y: 170, width: 100, height: 20), font: UiFonts.mono(11.5), color: UiPalette.textSecondary, alignment: .right)
        let winSlider = ModernSlider(frame: NSRect(x: 188, y: 168, width: width - 312, height: 24))
        winSlider.minimum = 2.0; winSlider.maximum = 15.0; winSlider.step = 0.5
        wpmGroup.addSubview(winLbl); wpmGroup.addSubview(winSlider); wpmGroup.addSubview(winVal)

        let refreshModeRows: () -> Void = { [weak self] in
            guard let self = self else { return }
            let m = self.settings.measureBy
            modeSeg.setSelectedSilent(m.rawValue)

            let usesCpw = (m != .words)
            cpwSlider.isEnabled = usesCpw
            cpwLbl.textColor = usesCpw ? UiPalette.textPrimary : UiPalette.textMuted
            cpwSlider.setValueSilent(Double(self.settings.charsPerWord))
            cpwVal.stringValue = usesCpw ? "\(self.settings.charsPerWord) ch" : "Word count"

            if m == .words {
                minLbl.stringValue = "Minimum words"
                minSlider.minimum = 1
                minSlider.maximum = 15
                minSlider.step = 1
                minSlider.setValueSilent(Double(self.settings.minWordsToShow))
                minVal.stringValue = self.settings.minWordsToShow == 1 ? "1 word" : "\(self.settings.minWordsToShow) words"
            } else {
                minLbl.stringValue = m == .sentence ? "Min sentence chars" : "Minimum characters"
                minSlider.minimum = 2
                minSlider.maximum = 50
                minSlider.step = 1
                minSlider.setValueSilent(Double(self.settings.minCharsToShow))
                minVal.stringValue = Self.formatMinChars(self.settings.minCharsToShow, charsPerWord: self.settings.charsPerWord)
            }

            let usesWin = (m != .sentence)
            winSlider.isEnabled = usesWin
            winLbl.textColor = usesWin ? UiPalette.textPrimary : UiPalette.textMuted
            winSlider.setValueSilent(self.settings.windowSeconds)
            winVal.stringValue = usesWin ? String(format: "%.1f s", self.settings.windowSeconds) : "Full line"
        }

        modeSeg.onSelectedIndexChanged = { [weak self] idx in
            self?.settings.measureBy = MeasureMode(rawValue: idx) ?? .characters
            refreshModeRows()
            self?.settings.notifyChanged()
            self?.settings.save()
        }
        cpwSlider.onValueChanged = { [weak self] v in
            self?.settings.charsPerWord = Int(round(v))
            refreshModeRows()
            self?.settings.notifyChanged()
            self?.settings.save()
        }
        minSlider.onValueChanged = { [weak self] v in
            guard let self = self else { return }
            if self.settings.measureBy == .words {
                self.settings.minWordsToShow = Int(round(v))
            } else {
                self.settings.minCharsToShow = Int(round(v))
            }
            refreshModeRows()
            self.settings.notifyChanged()
            self.settings.save()
        }
        winSlider.onValueChanged = { [weak self] v in
            self?.settings.windowSeconds = v
            refreshModeRows()
            self?.settings.notifyChanged()
            self?.settings.save()
        }
        syncActions.append(refreshModeRows)

        addCompactHalfSlider(to: wpmGroup, label: "Min", x: 16, y: 214, width: 280, min: 0, max: 150, step: 1,
            getter: { Double(self.settings.minWpmToShow) },
            setter: { self.settings.minWpmToShow = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { Int(round($0)) <= 1 ? "Any" : "\u{2265} \(Int(round($0)))" })

        addCompactHalfSlider(to: wpmGroup, label: "Max", x: 312, y: 214, width: 280, min: 80, max: 500, step: 10,
            getter: { Double(self.settings.maxWpmCap) },
            setter: { self.settings.maxWpmCap = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0))) wpm" })

        page.addSubview(wpmGroup)
        return page
    }

    // ============================================================
    // TAB 0: DAILY STATS (Summary Cards -> Daily Records -> Activity Graph)
    // ============================================================
    private func buildStatsTab(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> FlippedView {
        let page = createPage(left: left, top: top, width: width, height: height)
        let halfW = floor((width - 12) / 2)

        // Row 1 (y=0, h=88): Words & Characters summary cards
        let wCard = RuledGroup(frame: NSRect(x: 0, y: 0, width: halfW, height: 88))
        wCard.title = "Words · 30 days"
        let wordsVal = UiDraw.makeLabel(
            "0",
            frame: NSRect(x: 16, y: 30, width: halfW - 32, height: 32),
            font: UiFonts.mono(25.0, weight: .bold),
            color: UiPalette.accent
        )
        let wordsSub = UiDraw.makeLabel(
            "Today",
            frame: NSRect(x: 16, y: 64, width: halfW - 32, height: 16),
            font: UiFonts.sans(11.0),
            color: UiPalette.textMuted
        )
        wCard.addSubview(wordsVal)
        wCard.addSubview(wordsSub)
        wordsCard = wCard
        todayWordsValLbl = wordsVal
        todayWordsSubLbl = wordsSub
        page.addSubview(wCard)

        let charsW = width - (halfW + 12)
        let cCard = RuledGroup(frame: NSRect(x: halfW + 12, y: 0, width: charsW, height: 88))
        cCard.title = "Characters · 30 days"
        let charsVal = UiDraw.makeLabel(
            "0",
            frame: NSRect(x: 16, y: 30, width: charsW - 32, height: 32),
            font: UiFonts.mono(25.0, weight: .bold),
            color: UiPalette.textPrimary
        )
        let charsSub = UiDraw.makeLabel(
            "Text fields only · zero logging",
            frame: NSRect(x: 16, y: 64, width: charsW - 32, height: 16),
            font: UiFonts.sans(11.0),
            color: UiPalette.textMuted
        )
        cCard.addSubview(charsVal)
        cCard.addSubview(charsSub)
        charsCard = cCard
        todayCharsValLbl = charsVal
        todayCharsSubLbl = charsSub
        page.addSubview(cCard)

        // Row 2 (y=98, h=152): Scrollable Daily Records (above graph)
        let recordsGroup = RuledGroup(frame: NSRect(x: 0, y: 98, width: width, height: 152))
        recordsGroup.title = "Daily records"

        let resetBtn = FlatButton(frame: NSRect(x: width - 112, y: 7, width: 96, height: 22))
        resetBtn.title = "Reset today"
        resetBtn.font = UiFonts.sans(10.8)
        resetBtn.textColor = UiPalette.textMuted
        resetBtn.hoverTextColor = UiPalette.textPrimary
        resetBtn.cornerRadius = 6
        resetBtn.onClick = { [weak self] in
            self?.stats.resetToday()
            self?.refreshDailyStatsUi(force: true)
        }
        recordsGroup.addSubview(resetBtn)

        let recList = DailyRecordsListView(frame: NSRect(x: 12, y: 34, width: width - 24, height: 110))
        recordsListView = recList
        recordsGroup.addSubview(recList)
        page.addSubview(recordsGroup)

        // Row 3 (y=260, h=186): Activity Graph BELOW daily records
        let chartGroup = RuledGroup(frame: NSRect(x: 0, y: 260, width: width, height: 186))
        chartGroup.title = "Activity"

        let readout = UiDraw.makeLabel(
            "Last 30 days",
            frame: NSRect(x: 82, y: 10, width: 222, height: 18),
            font: UiFonts.mono(10.5),
            color: UiPalette.textMuted
        )
        chartReadoutLbl = readout
        chartGroup.addSubview(readout)

        let metricSeg = SegmentedControl(frame: NSRect(x: width - 294, y: 6, width: 102, height: 24))
        metricSeg.items = ["Words", "Chars"]
        metricSeg.setSelectedSilent(0)
        metricSeg.onSelectedIndexChanged = { [weak self] idx in
            self?.statsChartShowChars = (idx == 1)
            self?.refreshDailyStatsUi(force: true)
        }
        chartGroup.addSubview(metricSeg)

        let rangeSeg = SegmentedControl(frame: NSRect(x: width - 186, y: 6, width: 172, height: 24))
        rangeSeg.items = ["Daily", "Weekly", "Monthly"]
        rangeSeg.setSelectedSilent(statsRange.rawValue)
        rangeSeg.onSelectedIndexChanged = { [weak self] idx in
            self?.statsRange = StatsRange(rawValue: idx) ?? .monthly
            self?.refreshDailyStatsUi(force: true)
        }
        chartGroup.addSubview(rangeSeg)

        let chart = StatsChartView(frame: NSRect(x: 12, y: 36, width: width - 24, height: 142))
        chart.onHoverChanged = { [weak self] pt in
            guard let self = self, let lbl = self.chartReadoutLbl else { return }
            if let p = pt {
                lbl.textColor = UiPalette.accent
                lbl.stringValue = "\(p.detailLabel) · \(DailyStats.formatCount(p.words)) w · \(DailyStats.formatCount(p.chars)) ch"
            } else {
                lbl.textColor = UiPalette.textMuted
                lbl.stringValue = Self.defaultChartSubtitle(for: self.statsRange)
            }
        }
        statsChartView = chart
        chartGroup.addSubview(chart)
        page.addSubview(chartGroup)

        syncActions.append { [weak self] in
            self?.refreshDailyStatsUi(force: true)
        }
        return page
    }

    private static func defaultChartSubtitle(for range: StatsRange) -> String {
        switch range {
        case .daily: return "Today by hour"
        case .weekly: return "Last 7 days"
        case .monthly: return "Last 30 days"
        }
    }

    private func refreshDailyStatsUi(force: Bool) {
        guard let wordsVal = todayWordsValLbl,
              let wordsSub = todayWordsSubLbl,
              let charsVal = todayCharsValLbl,
              let charsSub = todayCharsSubLbl else { return }

        let today = stats.today()
        if !force && today.chars == lastRenderedStatsChars && today.words == lastRenderedStatsWords {
            return
        }
        lastRenderedStatsChars = today.chars
        lastRenderedStatsWords = today.words

        let totals = stats.rangeTotals(statsRange)
        switch statsRange {
        case .daily:
            wordsCard?.title = "Words today"
            charsCard?.title = "Characters today"
            let yest = stats.yesterday()
            wordsSub.stringValue = yest.words > 0
                ? "vs \(DailyStats.formatCount(yest.words)) yesterday"
                : DailyStats.formatFriendlyDate(today.dateKey)
        case .weekly:
            wordsCard?.title = "Words · 7 days"
            charsCard?.title = "Characters · 7 days"
            let avgDay = totals.activeDays > 0 ? totals.words / Int64(totals.activeDays) : 0
            wordsSub.stringValue = totals.activeDays > 0
                ? "\(DailyStats.formatCount(avgDay))/day across \(totals.activeDays) active \(totals.activeDays == 1 ? "day" : "days")"
                : "Last 7 calendar days"
        case .monthly:
            wordsCard?.title = "Words · 30 days"
            charsCard?.title = "Characters · 30 days"
            let avgDay = totals.activeDays > 0 ? totals.words / Int64(totals.activeDays) : 0
            wordsSub.stringValue = totals.activeDays > 0
                ? "\(DailyStats.formatCount(avgDay))/day across \(totals.activeDays) active \(totals.activeDays == 1 ? "day" : "days")"
                : "Last 30 calendar days"
        }
        wordsCard?.needsDisplay = true
        charsCard?.needsDisplay = true

        wordsVal.stringValue = DailyStats.formatCount(totals.words)
        charsVal.stringValue = DailyStats.formatCount(totals.chars)
        if totals.words > 0 {
            let avg = Double(totals.chars) / Double(totals.words)
            charsSub.stringValue = String(format: "%.1f chars per word", avg)
        } else {
            charsSub.stringValue = "Text fields only · zero logging"
        }

        recordsListView?.setEntries(stats.recordsForRange(statsRange))
        statsChartView?.setData(
            points: stats.series(for: statsRange),
            range: statsRange,
            showChars: statsChartShowChars
        )
        if force, let lbl = chartReadoutLbl {
            lbl.textColor = UiPalette.textMuted
            lbl.stringValue = Self.defaultChartSubtitle(for: statsRange)
        }
    }

    // ============================================================
    // TAB 5: POSITION AND APP
    // ============================================================
    private func buildPositionTab(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> FlippedView {
        let page = createPage(left: left, top: top, width: width, height: height)

        let posGroup = RuledGroup(frame: NSRect(x: 0, y: 0, width: width, height: 208))
        posGroup.title = "Cursor placement"
        posGroup.dividerYs = [68, 102, 136, 170]

        let anchorSeg = SegmentedControl(frame: NSRect(x: 16, y: 34, width: width - 32, height: 26))
        anchorSeg.items = ["Right", "Above-right", "Below-right", "Left", "Above", "Below"]
        anchorSeg.onSelectedIndexChanged = { [weak self] idx in
            self?.settings.position = PillPosition(rawValue: idx) ?? .right
            self?.settings.notifyChanged()
            self?.settings.save()
        }
        syncActions.append { [weak self] in
            if let s = self { anchorSeg.setSelectedSilent(s.settings.position.rawValue) }
        }
        posGroup.addSubview(anchorSeg)

        _ = addSliderRow(to: posGroup, label: "Horizontal offset", y: 74, min: -20, max: 48, step: 1,
            getter: { Double(self.settings.offsetX) },
            setter: { self.settings.offsetX = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0))) px" })

        _ = addSliderRow(to: posGroup, label: "Vertical offset", y: 108, min: -32, max: 32, step: 1,
            getter: { Double(self.settings.offsetY) },
            setter: { self.settings.offsetY = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { "\(Int(round($0))) px" })

        _ = addSliderRow(to: posGroup, label: "Follow smoothness", y: 142, min: 0, max: 100, step: 5,
            getter: { Double(self.settings.followSmoothness) },
            setter: { self.settings.followSmoothness = Int(round($0)); self.settings.notifyChanged(); self.settings.save() },
            formatter: { Int(round($0)) == 0 ? "Instant" : "\(Int(round($0)))%" })

        addToggleRow(to: posGroup, label: "Follow mouse if caret hidden", subtitle: nil, y: 180,
            getter: { self.settings.fallbackToMouse },
            setter: { self.settings.fallbackToMouse = $0; self.settings.notifyChanged(); self.settings.save() })

        page.addSubview(posGroup)

        // Group 2: Application & Updates (y=218, h=158 -> ends at 376)
        let appGroup = RuledGroup(frame: NSRect(x: 0, y: 218, width: width, height: 158))
        appGroup.title = "Application and updates"
        appGroup.dividerYs = [68, 106]

        let accBtn = FlatButton(frame: NSRect(x: width - 204, y: 6, width: 188, height: 22))
        accBtn.title = "Grant Accessibility access"
        accBtn.swatchColor = UiPalette.accent
        accBtn.font = UiFonts.sans(10.5)
        accBtn.textColor = UiPalette.accent
        accBtn.hoverTextColor = UiPalette.accentHover
        accBtn.cornerRadius = 6
        accBtn.onClick = {
            _ = CaretTracker.isAccessibilityTrusted(prompt: true)
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(u)
            }
        }
        accessibilityBtn = accBtn
        appGroup.addSubview(accBtn)

        addTwoToggleRow(to: appGroup, y: 38,
            label1: "Start at login", get1: { AppSettings.isLaunchAtLoginEnabled() }, set1: { AppSettings.setLaunchAtLogin($0) },
            label2: "Start minimized", get2: { self.settings.startMinimized }, set2: { self.settings.startMinimized = $0; self.settings.save() })

        addToggleRow(to: appGroup, label: "Automatic updates", subtitle: nil, y: 78,
            getter: { self.settings.autoUpdateEnabled },
            setter: {
                self.settings.autoUpdateEnabled = $0
                self.settings.save()
                if $0 { self.updater.checkInBackground(autoDownload: true) }
            })

        let statusLbl = UiDraw.makeLabel(
            updater.statusMessage,
            frame: NSRect(x: 16, y: 123, width: width - 196, height: 18),
            font: UiFonts.sans(11.5),
            color: UiPalette.textSecondary
        )
        statusLbl.lineBreakMode = .byTruncatingTail
        updateStatusLbl = statusLbl
        appGroup.addSubview(statusLbl)

        let updBtn = FlatButton(frame: NSRect(x: width - 172, y: 117, width: 156, height: 28))
        updBtn.title = "Check for update"
        updBtn.textColor = UiPalette.textPrimary
        updBtn.hoverTextColor = UiPalette.accent
        updBtn.cornerRadius = 7
        updBtn.onClick = { [weak self] in
            guard let self = self else { return }
            if self.updater.status == .readyToRestart {
                self.updater.applyUpdateAndRestart(exitCurrentApp: self.exitCallback)
            } else if self.updater.status != .checking && self.updater.status != .downloading {
                self.updater.checkInBackground(autoDownload: true)
            }
        }
        checkUpdateBtn = updBtn
        appGroup.addSubview(updBtn)

        page.addSubview(appGroup)

        // Group 3: About TashinsMotion + Social links (y=386, h=58 -> ends at 444 <= 448)
        let aboutGroup = RuledGroup(frame: NSRect(x: 0, y: 386, width: width, height: 58))
        aboutGroup.title = ""

        aboutGroup.addSubview(UiDraw.makeLabel(
            "Made by \(Self.brandName)",
            frame: NSRect(x: 16, y: 11, width: 220, height: 18),
            font: UiFonts.sans(12.8, weight: .semibold),
            color: UiPalette.textPrimary
        ))

        let linkSub = ClickableLabel(frame: NSRect(x: 16, y: 31, width: 200, height: 16))
        linkSub.text = "linktr.ee/tashinsmotion"
        linkSub.font = UiFonts.mono(10.8)
        linkSub.normalColor = UiPalette.textMuted
        linkSub.hoverColor = UiPalette.accent
        linkSub.onClick = { Self.openUrl(Self.linktreeUrl) }
        aboutGroup.addSubview(linkSub)

        let linktreeBtn = FlatButton(frame: NSRect(x: width - 314, y: 14, width: 104, height: 30))
        linktreeBtn.title = "Linktree \u{2197}"
        linktreeBtn.textColor = UiPalette.accent
        linktreeBtn.hoverTextColor = UiPalette.accentHover
        linktreeBtn.cornerRadius = 7
        linktreeBtn.onClick = { Self.openUrl(Self.linktreeUrl) }
        aboutGroup.addSubview(linktreeBtn)

        addSocialRow(to: aboutGroup, startX: width - 202, y: 14, btnW: 34, btnH: 30, gap: 4)
        page.addSubview(aboutGroup)
        return page
    }

    private func addSocialRow(to parent: NSView, startX: CGFloat, y: CGFloat, btnW: CGFloat, btnH: CGFloat, gap: CGFloat) {
        let items: [(SocialIconKind, String, String)] = [
            (.linktree, Self.linktreeUrl, "Linktree · linktr.ee/tashinsmotion"),
            (.youtube, Self.youtubeUrl, "YouTube · @tashinsmotion"),
            (.instagram, Self.instagramUrl, "Instagram · @tashinsmotion"),
            (.facebook, Self.facebookUrl, "Facebook · facebook.com/tashinishrak"),
            (.website, Self.websiteUrl, "Website · tashinsmotion.framer.website")
        ]
        for (i, item) in items.enumerated() {
            let btn = SocialIconButton(frame: NSRect(x: startX + CGFloat(i) * (btnW + gap), y: y, width: btnW, height: btnH))
            btn.kind = item.0
            btn.url = item.1
            btn.toolTip = item.2
            parent.addSubview(btn)
        }
    }

    static func openUrl(_ url: String) {
        if let u = URL(string: url) {
            NSWorkspace.shared.open(u)
        }
    }

    // ============================================================
    // ALIGNED ROW HELPERS
    // ============================================================
    private func addSliderRow(
        to parent: NSView, label: String, y: CGFloat,
        min: Double, max: Double, step: Double,
        getter: @escaping () -> Double,
        setter: @escaping (Double) -> Void,
        formatter: @escaping (Double) -> String
    ) -> NSTextField {
        let w = parent.bounds.width
        let lbl = UiDraw.makeLabel(label, frame: NSRect(x: 16, y: y + 3, width: 164, height: 18))
        let valLbl = UiDraw.makeLabel("", frame: NSRect(x: w - 116, y: y + 2, width: 100, height: 20), font: UiFonts.mono(11.5), color: UiPalette.textSecondary, alignment: .right)
        let slider = ModernSlider(frame: NSRect(x: 188, y: y, width: w - 312, height: 24))
        slider.minimum = min; slider.maximum = max; slider.step = step
        slider.onValueChanged = { v in
            setter(v)
            valLbl.stringValue = formatter(v)
        }
        syncActions.append {
            let v = getter()
            slider.setValueSilent(v)
            valLbl.stringValue = formatter(v)
        }
        parent.addSubview(lbl)
        parent.addSubview(slider)
        parent.addSubview(valLbl)
        return valLbl
    }

    private func addCompactHalfSlider(
        to parent: NSView, label: String, x: CGFloat, y: CGFloat, width: CGFloat,
        min: Double, max: Double, step: Double,
        getter: @escaping () -> Double,
        setter: @escaping (Double) -> Void,
        formatter: @escaping (Double) -> String
    ) {
        let lbl = UiDraw.makeLabel(label, frame: NSRect(x: x, y: y + 3, width: 52, height: 18), font: UiFonts.sans(11.5), color: UiPalette.textSecondary)
        let valLbl = UiDraw.makeLabel("", frame: NSRect(x: x + width - 56, y: y + 2, width: 56, height: 20), font: UiFonts.mono(11.2), color: UiPalette.textSecondary, alignment: .right)
        let slider = ModernSlider(frame: NSRect(x: x + 56, y: y, width: width - 116, height: 24))
        slider.minimum = min; slider.maximum = max; slider.step = step
        slider.onValueChanged = { v in
            setter(v)
            valLbl.stringValue = formatter(v)
        }
        syncActions.append {
            let v = getter()
            slider.setValueSilent(v)
            valLbl.stringValue = formatter(v)
        }
        parent.addSubview(lbl)
        parent.addSubview(slider)
        parent.addSubview(valLbl)
    }

    private func addToggleRow(
        to parent: NSView, label: String, subtitle: String?, y: CGFloat,
        getter: @escaping () -> Bool, setter: @escaping (Bool) -> Void
    ) {
        let w = parent.bounds.width
        parent.addSubview(UiDraw.makeLabel(label, frame: NSRect(x: 16, y: y, width: w - 84, height: 18)))
        if let sub = subtitle, !sub.isEmpty {
            parent.addSubview(UiDraw.makeLabel(sub, frame: NSRect(x: 16, y: y + 18, width: w - 84, height: 16), font: UiFonts.sans(10.8), color: UiPalette.textMuted))
        }
        let toggle = ModernToggle(frame: NSRect(x: w - 52, y: (subtitle == nil || subtitle!.isEmpty) ? y : y + 6, width: 36, height: 20))
        toggle.onCheckedChanged = setter
        syncActions.append { toggle.setCheckedSilent(getter()) }
        parent.addSubview(toggle)
    }

    private func addTwoToggleRow(
        to parent: NSView, y: CGFloat,
        label1: String, get1: @escaping () -> Bool, set1: @escaping (Bool) -> Void,
        label2: String, get2: @escaping () -> Bool, set2: @escaping (Bool) -> Void
    ) {
        let w = parent.bounds.width
        let half = floor(w / 2)
        parent.addSubview(UiDraw.makeLabel(label1, frame: NSRect(x: 16, y: y + 2, width: half - 76, height: 18)))
        let t1 = ModernToggle(frame: NSRect(x: half - 52, y: y, width: 36, height: 20))
        t1.onCheckedChanged = set1
        syncActions.append { t1.setCheckedSilent(get1()) }
        parent.addSubview(t1)

        parent.addSubview(UiDraw.makeLabel(label2, frame: NSRect(x: half + 16, y: y + 2, width: w - half - 76, height: 18)))
        let t2 = ModernToggle(frame: NSRect(x: w - 52, y: y, width: 36, height: 20))
        t2.onCheckedChanged = set2
        syncActions.append { t2.setCheckedSilent(get2()) }
        parent.addSubview(t2)
    }

    private func addInlineColorChip(
        to parent: NSView, label: String, x: CGFloat, y: CGFloat, width: CGFloat,
        getter: @escaping () -> RGBColor, setter: @escaping (RGBColor) -> Void
    ) {
        parent.addSubview(UiDraw.makeLabel(label, frame: NSRect(x: x, y: y, width: width, height: 15), font: UiFonts.sans(10.8), color: UiPalette.textMuted))
        let chip = ColorPickerChip(frame: NSRect(x: x, y: y + 16, width: width, height: 28))
        chip.onColorChanged = setter
        syncActions.append { chip.setColorSilent(getter()) }
        parent.addSubview(chip)
    }

    private func addCompactLabeledChip(
        to parent: NSView, label: String, x: CGFloat, y: CGFloat, width: CGFloat,
        getter: @escaping () -> RGBColor, setter: @escaping (RGBColor) -> Void
    ) {
        parent.addSubview(UiDraw.makeLabel(label, frame: NSRect(x: x, y: y + 5, width: 48, height: 16), font: UiFonts.sans(11.0), color: UiPalette.textMuted))
        let chip = ColorPickerChip(frame: NSRect(x: x + 50, y: y, width: width - 50, height: 26))
        chip.onColorChanged = setter
        syncActions.append { chip.setColorSilent(getter()) }
        parent.addSubview(chip)
    }

    private static func formatRadius(_ radius: Int, pillHeight: Int) -> String {
        if radius <= 0 { return "0 px (Sq)" }
        if radius >= pillHeight / 2 { return "\(radius) px (Pill)" }
        return "\(radius) px"
    }

    private static func formatMinChars(_ chars: Int, charsPerWord: Int) -> String {
        let words = Double(chars) / Double(max(1, charsPerWord))
        return String(format: "%d ch (%.1fw)", chars, words)
    }
}

/// Interactive Live Typing Stage (Paper / Code / Glass luminous gradient backdrop)
/// rendering the real pill with live CoreImage frosted Gaussian blur from the pixels underneath.
final class LiveStageView: NSView {
    private let settings: AppSettings
    private var wpm: Int = 84
    private var isLive: Bool = false
    private var typed: String = ""

    // Cached offscreen buffer & backdrop image (zero 920KB bitmap reallocations during 60Hz shake or slider drags)
    private var reusableCtx: CGContext?
    private var reusablePxW: Int = 0
    private var reusablePxH: Int = 0
    private var cachedBackdropImg: CGImage?
    private var cachedBackdropKey: String = ""
    private var cachedCaretX: CGFloat = 0
    private var cachedCaretY: CGFloat = 0
    private var cachedCaretH: CGFloat = 20

    var backdrop: StageBackdrop = .paper {
        didSet {
            if backdrop != oldValue { needsDisplay = true }
        }
    }

    override var isFlipped: Bool { false }

    init(frame: NSRect, settings: AppSettings) {
        self.settings = settings
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setLiveState(wpm: Int, isLive: Bool) {
        if self.wpm != wpm || self.isLive != isLive {
            self.wpm = wpm
            self.isLive = isLive
            needsDisplay = true
        }
    }

    func setTypedSnippet(_ text: String) {
        let clean = text.count > 34 ? String(text.suffix(34)) : text
        if typed != clean {
            typed = clean
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 4, bounds.height > 4,
              let screenCtx = NSGraphicsContext.current?.cgContext else { return }

        let w = bounds.width
        let h = bounds.height
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let pxW = max(1, Int(round(w * scale)))
        let pxH = max(1, Int(round(h * scale)))

        if reusableCtx == nil || reusablePxW != pxW || reusablePxH != pxH {
            reusableCtx = CGContext(
                data: nil,
                width: pxW,
                height: pxH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            reusablePxW = pxW
            reusablePxH = pxH
            cachedBackdropImg = nil
            cachedBackdropKey = ""
        }
        guard let offCtx = reusableCtx else { return }

        offCtx.setAllowsAntialiasing(true)
        offCtx.setShouldAntialias(true)

        // 1. Render or reuse cached stage backdrop (avoids redrawing gradients/ribbons/text during 60Hz shake & slider drags)
        let bKey = "\(backdrop.rawValue)|\(typed)|\(pxW)x\(pxH)"
        if cachedBackdropImg == nil || cachedBackdropKey != bKey {
            var cx: CGFloat = 0
            var cy: CGFloat = 0
            var ch: CGFloat = 20

            offCtx.saveGState()
            offCtx.translateBy(x: 0, y: CGFloat(pxH))
            offCtx.scaleBy(x: scale, y: -scale)

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: offCtx, flipped: true)
            drawStageScene(in: offCtx, width: w, height: h, caretX: &cx, caretY: &cy, caretH: &ch)
            NSGraphicsContext.restoreGraphicsState()
            offCtx.restoreGState()

            cachedBackdropImg = offCtx.makeImage()
            cachedBackdropKey = bKey
            cachedCaretX = cx
            cachedCaretY = cy
            cachedCaretH = ch
        } else if let bgImg = cachedBackdropImg {
            offCtx.saveGState()
            offCtx.draw(bgImg, in: CGRect(x: 0, y: 0, width: CGFloat(pxW), height: CGFloat(pxH)))
            offCtx.restoreGState()
        }

        let caretX = cachedCaretX
        let caretY = cachedCaretY
        let caretH = cachedCaretH

        // 2. Measure pill & compute top-left position + optional >100 WPM shake
        let metrics = PillRenderer.measureMetrics(wpm: wpm, settings: settings)
        let pillSize = metrics.logicalSize
        var (pillX, pillY) = computePreviewPillPos(caretX: caretX, caretY: caretY, caretH: caretH, pillSize: pillSize, width: w, height: h)

        let shakeEnv = PillRenderer.computeTargetShakeStrength(wpm: wpm, active: true, settings: settings)
        if shakeEnv > 0.0 {
            let off = PillRenderer.computeShakeOffset(
                timeSec: CACurrentMediaTime(),
                envelope: shakeEnv,
                intensityPercent: settings.shakeIntensityPercent
            )
            pillX = max(4, min(w - pillSize.width - 4, pillX + CGFloat(round(off.dx))))
            pillY = max(4, min(h - pillSize.height - 4, pillY + CGFloat(round(off.dy))))
        }

        // 3. Crop real stage pixels underneath pill for CoreImage Gaussian glass blur
        var croppedBackdrop: CGImage? = nil
        if settings.glassEnabled, let stageImg = cachedBackdropImg {
            let cropX = max(0, min(CGFloat(pxW - 1), floor(pillX * scale)))
            let cropY = max(0, min(CGFloat(pxH - 1), floor(pillY * scale)))
            let cropW = max(1, min(CGFloat(pxW) - cropX, ceil(pillSize.width * scale)))
            let cropH = max(1, min(CGFloat(pxH) - cropY, ceil(pillSize.height * scale)))
            croppedBackdrop = stageImg.cropping(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH))
        }

        // 4. Draw pill in bottom-left logical coordinates (matches PillRenderer.drawPill)
        offCtx.saveGState()
        offCtx.scaleBy(x: scale, y: scale)
        let pillAlpha = max(0.25, min(1.0, CGFloat(settings.opacityPercent) / 100.0))
        offCtx.setAlpha(pillAlpha)
        let pillRectBottomLeft = CGRect(
            x: pillX,
            y: h - pillY - pillSize.height,
            width: pillSize.width,
            height: pillSize.height
        )
        PillRenderer.drawPill(
            in: offCtx,
            pillRect: pillRectBottomLeft,
            wpm: wpm,
            metrics: metrics,
            settings: settings,
            stageBackdrop: croppedBackdrop,
            useLiveVisualEffectBehind: false
        )
        offCtx.restoreGState()

        // 5. Draw quiet Live / Preview badge in top-right corner
        offCtx.saveGState()
        offCtx.translateBy(x: 0, y: CGFloat(pxH))
        offCtx.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: offCtx, flipped: true)
        drawStageBadge(width: w)
        NSGraphicsContext.restoreGraphicsState()
        offCtx.restoreGState()

        // 6. Blit composited stage clipped to top-rounded 11px corners into non-flipped view
        if let finalImage = offCtx.makeImage() {
            screenCtx.saveGState()
            screenCtx.addPath(createTopRoundedPathBottomLeft(in: bounds, radius: 11.0))
            screenCtx.clip()
            screenCtx.draw(finalImage, in: bounds)
            screenCtx.restoreGState()
        }
    }

    private func drawStageScene(in ctx: CGContext, width w: CGFloat, height h: CGFloat, caretX: inout CGFloat, caretY: inout CGFloat, caretH: inout CGFloat) {
        caretH = 20
        caretY = floor((h - caretH) * 0.5)

        switch backdrop {
        case .paper:
            ctx.setFillColor(NSColor(srgbRed: 245/255, green: 242/255, blue: 234/255, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setStrokeColor(NSColor(srgbRed: 31/255, green: 27/255, blue: 22/255, alpha: 16/255).cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: 0, y: 22.5)); ctx.addLine(to: CGPoint(x: w, y: 22.5))
            ctx.move(to: CGPoint(x: 0, y: 72.5)); ctx.addLine(to: CGPoint(x: w, y: 72.5))
            ctx.strokePath()

            let metaAttrs: [NSAttributedString.Key: Any] = [
                .font: UiFonts.sans(10.5),
                .foregroundColor: NSColor(srgbRed: 150/255, green: 142/255, blue: 132/255, alpha: 1)
            ]
            NSAttributedString(string: "Draft · Paragraph 2", attributes: metaAttrs).draw(at: NSPoint(x: 24, y: 6))

            let sample = typed.isEmpty ? "The quiet rhythm of keys finds its pace" : typed
            let font = NSFont(name: "Georgia", size: 15.0) ?? UiFonts.sans(14.5)
            let sampleAttr = NSAttributedString(string: sample, attributes: [
                .font: font,
                .foregroundColor: NSColor(srgbRed: 31/255, green: 27/255, blue: 22/255, alpha: 1)
            ])
            let sz = sampleAttr.size()
            let ty = round((h - sz.height) * 0.5)
            sampleAttr.draw(at: NSPoint(x: 24, y: ty))
            caretX = min(w - 110, 24 + ceil(sz.width) + 1)

            ctx.setFillColor(NSColor(srgbRed: 31/255, green: 27/255, blue: 22/255, alpha: 1).cgColor)
            ctx.fill(CGRect(x: caretX, y: caretY, width: 2, height: caretH))

        case .code:
            ctx.setFillColor(NSColor(srgbRed: 22/255, green: 22/255, blue: 24/255, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(NSColor(srgbRed: 18/255, green: 18/255, blue: 20/255, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 44, height: h))
            ctx.setStrokeColor(UiPalette.hairlineSoft.cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: 44.5, y: 0)); ctx.addLine(to: CGPoint(x: 44.5, y: h))
            ctx.strokePath()

            let mf = UiFonts.mono(13.0)
            let gCol = NSColor(srgbRed: 78/255, green: 78/255, blue: 86/255, alpha: 1)
            let dimCol = NSColor(srgbRed: 100/255, green: 100/255, blue: 108/255, alpha: 1)
            let mainCol = NSColor(srgbRed: 232/255, green: 232/255, blue: 236/255, alpha: 1)

            NSAttributedString(string: "14", attributes: [.font: mf, .foregroundColor: gCol]).draw(at: NSPoint(x: 14, y: 14))
            NSAttributedString(string: "15", attributes: [.font: mf, .foregroundColor: UiPalette.accent]).draw(at: NSPoint(x: 14, y: 38))
            NSAttributedString(string: "16", attributes: [.font: mf, .foregroundColor: gCol]).draw(at: NSPoint(x: 14, y: 62))

            NSAttributedString(string: "// rolling five-second typing cadence", attributes: [.font: mf, .foregroundColor: dimCol]).draw(at: NSPoint(x: 58, y: 14))
            let line = typed.isEmpty ? "const pace = measure(keys);" : typed
            let lineAttr = NSAttributedString(string: line, attributes: [.font: mf, .foregroundColor: mainCol])
            lineAttr.draw(at: NSPoint(x: 58, y: 38))
            NSAttributedString(string: "return Math.round(pace);", attributes: [.font: mf, .foregroundColor: dimCol]).draw(at: NSPoint(x: 58, y: 62))

            caretX = min(w - 110, 58 + ceil(lineAttr.size().width) + 1)
            caretY = 38
            caretH = 18
            ctx.setFillColor(UiPalette.accent.cgColor)
            ctx.fill(CGRect(x: caretX, y: caretY, width: 2, height: caretH))

        case .glass:
            // Seamless multi-stop luminous gradient backdrop matching Windows 1:1
            let space = CGColorSpaceCreateDeviceRGB()
            let baseColors: [CGColor] = [
                NSColor(srgbRed: 24/255, green: 20/255, blue: 44/255, alpha: 1).cgColor,
                NSColor(srgbRed: 124/255, green: 52/255, blue: 138/255, alpha: 1).cgColor,
                NSColor(srgbRed: 236/255, green: 122/255, blue: 72/255, alpha: 1).cgColor,
                NSColor(srgbRed: 248/255, green: 198/255, blue: 92/255, alpha: 1).cgColor,
                NSColor(srgbRed: 52/255, green: 196/255, blue: 178/255, alpha: 1).cgColor,
                NSColor(srgbRed: 32/255, green: 92/255, blue: 178/255, alpha: 1).cgColor
            ]
            let locs: [CGFloat] = [0.0, 0.24, 0.48, 0.64, 0.82, 1.0]
            if let grad = CGGradient(colorsSpace: space, colors: baseColors as CFArray, locations: locs) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: w, y: h * 0.22),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }

            // Two intersecting smooth luminous ribbons crossing directly behind the pill
            ctx.saveGState()
            let r1 = CGMutablePath()
            r1.move(to: CGPoint(x: 240, y: h + 8))
            r1.addCurve(to: CGPoint(x: 470, y: -8), control1: CGPoint(x: 305, y: 12), control2: CGPoint(x: 370, y: 74))
            ctx.addPath(r1)
            ctx.setLineWidth(22.0)
            ctx.setLineCap(.round)
            ctx.setStrokeColor(NSColor(srgbRed: 255/255, green: 236/255, blue: 196/255, alpha: 145/255).cgColor)
            ctx.strokePath()

            let r2 = CGMutablePath()
            r2.move(to: CGPoint(x: 290, y: -10))
            r2.addCurve(to: CGPoint(x: 520, y: h + 10), control1: CGPoint(x: 345, y: 58), control2: CGPoint(x: 415, y: 22))
            ctx.addPath(r2)
            ctx.setLineWidth(16.0)
            ctx.setLineCap(.round)
            ctx.setStrokeColor(NSColor(srgbRed: 64/255, green: 24/255, blue: 118/255, alpha: 130/255).cgColor)
            ctx.strokePath()
            ctx.restoreGState()

            // Subtle dark left scrim so preview caption stays crisp
            let scrimLocs: [CGFloat] = [0.0, 1.0]
            if let scrim = CGGradient(
                colorsSpace: space,
                colors: [
                    NSColor(srgbRed: 12/255, green: 12/255, blue: 18/255, alpha: 145/255).cgColor,
                    NSColor(srgbRed: 12/255, green: 12/255, blue: 18/255, alpha: 0).cgColor
                ] as CFArray,
                locations: scrimLocs
            ) {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: 0, width: 276, height: h))
                ctx.drawLinearGradient(scrim, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 276, y: 0), options: [])
                ctx.restoreGState()
            }

            let line = typed.isEmpty ? "Frosted gradient preview" : typed
            let lineAttr = NSAttributedString(string: line, attributes: [
                .font: UiFonts.sans(14.5),
                .foregroundColor: NSColor(srgbRed: 248/255, green: 248/255, blue: 252/255, alpha: 1)
            ])
            let sz = lineAttr.size()
            let ty = round((h - sz.height) * 0.5)
            lineAttr.draw(at: NSPoint(x: 28, y: ty))
            caretX = min(w - 140, max(318, 28 + ceil(sz.width) + 12))

            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(CGRect(x: caretX, y: caretY, width: 2, height: caretH))
        }
    }

    private func computePreviewPillPos(caretX: CGFloat, caretY: CGFloat, caretH: CGFloat, pillSize: CGSize, width w: CGFloat, height h: CGFloat) -> (CGFloat, CGFloat) {
        let cy = caretY + caretH * 0.5
        let ox = CGFloat(settings.offsetX)
        let oy = CGFloat(settings.offsetY)

        var px: CGFloat
        var py: CGFloat
        switch settings.position {
        case .aboveRight:
            px = caretX + 2 + ox
            py = caretY - pillSize.height - 6 + oy
        case .belowRight:
            px = caretX + 2 + ox
            py = caretY + caretH + 6 + oy
        case .left:
            px = caretX - pillSize.width - ox
            py = cy - pillSize.height * 0.5 + oy
        case .above:
            px = caretX + 1 - pillSize.width * 0.5 + ox
            py = caretY - pillSize.height - 6 + oy
        case .below:
            px = caretX + 1 - pillSize.width * 0.5 + ox
            py = caretY + caretH + 6 + oy
        case .right:
            px = caretX + 2 + ox
            py = cy - pillSize.height * 0.5 + oy
        }

        px = max(8, min(w - pillSize.width - 8, px))
        py = max(6, min(h - pillSize.height - 6, py))
        return (px, py)
    }

    private func drawStageBadge(width w: CGFloat) {
        let tag = isLive ? "Live  \(wpm)" : "Preview"
        let lightBg = (backdrop == .paper)
        let fg: NSColor
        if isLive {
            fg = lightBg ? NSColor(srgbRed: 148/255, green: 92/255, blue: 18/255, alpha: 1) : UiPalette.accent
        } else {
            fg = lightBg ? NSColor(srgbRed: 128/255, green: 120/255, blue: 110/255, alpha: 1) : NSColor(srgbRed: 156/255, green: 158/255, blue: 166/255, alpha: 1)
        }
        UiDraw.drawText(tag, in: CGRect(x: 0, y: 6, width: w - 12, height: 16), font: UiFonts.mono(10.5), color: fg, alignment: .right)
    }

    private func createTopRoundedPathBottomLeft(in r: CGRect, radius rad: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rad))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - rad, y: r.maxY), radius: rad)
        p.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - rad), radius: rad)
        p.closeSubpath()
        return p
    }
}
