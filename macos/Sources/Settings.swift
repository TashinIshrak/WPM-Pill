import Cocoa

enum PillPosition: Int, Codable, CaseIterable {
    case right = 0
    case aboveRight = 1
    case belowRight = 2
    case left = 3
    case above = 4
    case below = 5
}

enum SpeedColorTarget: Int, Codable {
    case text = 0
    case background = 1
}

enum MeasureMode: Int, Codable {
    case characters = 0
    case words = 1
    case sentence = 2
}

struct RGBColor: Codable, Equatable {
    var r: Int
    var g: Int
    var b: Int

    init(_ r: Int, _ g: Int, _ b: Int) {
        self.r = max(0, min(255, r))
        self.g = max(0, min(255, g))
        self.b = max(0, min(255, b))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1.0)
    }

    func nsColor(alpha: CGFloat) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: alpha)
    }

    var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    static func from(_ color: NSColor) -> RGBColor {
        let c = color.usingColorSpace(.sRGB) ?? color
        return RGBColor(
            Int(round(c.redComponent * 255.0)),
            Int(round(c.greenComponent * 255.0)),
            Int(round(c.blueComponent * 255.0))
        )
    }

    func adjusted(brightness factor: CGFloat, alpha: CGFloat) -> NSColor {
        var rr = Int(round(CGFloat(r) * factor))
        var gg = Int(round(CGFloat(g) * factor))
        var bb = Int(round(CGFloat(b) * factor))
        if factor > 1.0 {
            if rr == r && r < 245 { rr += 5 }
            if gg == g && g < 245 { gg += 5 }
            if bb == b && b < 245 { bb += 5 }
        }
        return NSColor(
            srgbRed: CGFloat(max(0, min(255, rr))) / 255.0,
            green: CGFloat(max(0, min(255, gg))) / 255.0,
            blue: CGFloat(max(0, min(255, bb))) / 255.0,
            alpha: alpha
        )
    }
}

final class AppSettings: Codable {
    static let currentSettingsVersion = 5
    static let launchAgentLabel = "com.tashinsmotion.wpmpill"

    // Runtime-only state (excluded via CodingKeys)
    var paused: Bool = false
    var visualVersion: Int = 1
    var onChanged: (() -> Void)?

    // Persistence schema version
    var settingsVersion: Int = AppSettings.currentSettingsVersion

    // --- Appearance & Colors (Amber theme default) ---
    var backgroundColor = RGBColor(34, 27, 18)     // #221B12
    var textColor = RGBColor(244, 196, 114)        // #F4C472
    var borderColor = RGBColor(226, 164, 77)       // #E2A44D
    var borderAlpha: Int = 88                      // 0..255
    var showBorder: Bool = true
    var borderWidth: Double = 1.0                  // 0.5..3.0 px
    var opacityPercent: Int = 95                   // 25..100
    var showShadow: Bool = true

    // --- Glassmorphism ---
    var glassEnabled: Bool = false
    var glassBlurRadius: Int = 10                  // 2..24 px
    var glassTintPercent: Int = 36                 // 5..85 %
    var glassVibrancyPercent: Int = 125            // 100..180 %
    var glassHighlightPercent: Int = 55            // 0..100 %

    // --- Dynamic Speed Colors (ON by default, Fast >= 120 wpm) ---
    var useSpeedColors: Bool = true
    var speedColorTarget: SpeedColorTarget = .text
    var slowWpmThreshold: Int = 40                 // 10..200
    var fastWpmThreshold: Int = 120                // 20..300
    var slowColor = RGBColor(226, 164, 77)         // #E2A44D
    var normalColor = RGBColor(242, 242, 245)      // #F2F2F5
    var fastColor = RGBColor(76, 195, 138)         // #4CC38A

    // --- Shape & Typography (DM Sans default + 24 / 12 / 8 / 26 / 16 geometry) ---
    var cornerRadius: Int = 24                     // 0..24 px
    var pillHeight: Int = 16                       // 14..44 px minimum height
    var horizontalPadding: Int = 12                // 4..24 px
    var verticalPadding: Int = 8                   // 1..20 px
    var minWidth: Int = 26                         // 20..72 px
    var fontFamily: String = "DM Sans"
    var fontSize: Double = 12.0                    // 9..26 px
    var fontBold: Bool = true

    // --- WPM & Timing ---
    var measureBy: MeasureMode = .characters
    var charsPerWord: Int = 5                      // 3..8
    var minCharsToShow: Int = 3                    // 2..50
    var minWordsToShow: Int = 2                    // 1..15
    var windowSeconds: Double = 5.0                // 2.0..15.0 s
    var minWpmToShow: Int = 1                      // 0..150
    var maxWpmCap: Int = 300                       // 80..500
    var bubbleDurationSeconds: Double = 1.8        // 0.5..10.0 s
    var fadeOutSeconds: Double = 0.35              // 0.10..1.50 s
    var holdWpmWhileLingering: Bool = true
    var hideInPasswordFields: Bool = true

    // --- High-Speed Shake Animation (OFF by default) ---
    var shakeEnabled: Bool = false
    var shakeWpmThreshold: Int = 100               // 60..200
    var shakeIntensityPercent: Int = 100           // 25..200

    // --- Position & Behavior (Offset X=18, Y=0, Smoothness=100%) ---
    var position: PillPosition = .right
    var offsetX: Int = 18                          // -20..48 px
    var offsetY: Int = 0                           // -32..32 px
    var followSmoothness: Int = 100                // 0..100 %
    var fallbackToMouse: Bool = true
    var startMinimized: Bool = false
    private var _autoUpdateEnabled: Bool?
    var autoUpdateEnabled: Bool {
        get { _autoUpdateEnabled ?? true }
        set { _autoUpdateEnabled = newValue }
    }

    enum CodingKeys: String, CodingKey {
        case settingsVersion
        case backgroundColor, textColor, borderColor, borderAlpha, showBorder, borderWidth, opacityPercent, showShadow
        case glassEnabled, glassBlurRadius, glassTintPercent, glassVibrancyPercent, glassHighlightPercent
        case useSpeedColors, speedColorTarget, slowWpmThreshold, fastWpmThreshold, slowColor, normalColor, fastColor
        case cornerRadius, pillHeight, horizontalPadding, verticalPadding, minWidth, fontFamily, fontSize, fontBold
        case measureBy, charsPerWord, minCharsToShow, minWordsToShow, windowSeconds, minWpmToShow, maxWpmCap
        case bubbleDurationSeconds, fadeOutSeconds, holdWpmWhileLingering, hideInPasswordFields
        case shakeEnabled, shakeWpmThreshold, shakeIntensityPercent
        case position, offsetX, offsetY, followSmoothness, fallbackToMouse, startMinimized
        case _autoUpdateEnabled = "autoUpdateEnabled"
    }

    init() {}

    func notifyChanged() {
        visualVersion &+= 1
        onChanged?()
    }

    func resetToDefaults() {
        let d = AppSettings()
        backgroundColor = d.backgroundColor
        textColor = d.textColor
        borderColor = d.borderColor
        borderAlpha = d.borderAlpha
        showBorder = d.showBorder
        borderWidth = d.borderWidth
        opacityPercent = d.opacityPercent
        showShadow = d.showShadow

        glassEnabled = d.glassEnabled
        glassBlurRadius = d.glassBlurRadius
        glassTintPercent = d.glassTintPercent
        glassVibrancyPercent = d.glassVibrancyPercent
        glassHighlightPercent = d.glassHighlightPercent

        useSpeedColors = d.useSpeedColors
        speedColorTarget = d.speedColorTarget
        slowWpmThreshold = d.slowWpmThreshold
        fastWpmThreshold = d.fastWpmThreshold
        slowColor = d.slowColor
        normalColor = d.normalColor
        fastColor = d.fastColor

        cornerRadius = d.cornerRadius
        pillHeight = d.pillHeight
        horizontalPadding = d.horizontalPadding
        verticalPadding = d.verticalPadding
        minWidth = d.minWidth
        fontFamily = d.fontFamily
        fontSize = d.fontSize
        fontBold = d.fontBold

        measureBy = d.measureBy
        charsPerWord = d.charsPerWord
        minCharsToShow = d.minCharsToShow
        minWordsToShow = d.minWordsToShow
        windowSeconds = d.windowSeconds
        minWpmToShow = d.minWpmToShow
        maxWpmCap = d.maxWpmCap
        bubbleDurationSeconds = d.bubbleDurationSeconds
        fadeOutSeconds = d.fadeOutSeconds
        holdWpmWhileLingering = d.holdWpmWhileLingering
        hideInPasswordFields = d.hideInPasswordFields

        shakeEnabled = d.shakeEnabled
        shakeWpmThreshold = d.shakeWpmThreshold
        shakeIntensityPercent = d.shakeIntensityPercent

        position = d.position
        offsetX = d.offsetX
        offsetY = d.offsetY
        followSmoothness = d.followSmoothness
        fallbackToMouse = d.fallbackToMouse
        startMinimized = d.startMinimized
        autoUpdateEnabled = d.autoUpdateEnabled

        notifyChanged()
        save()
    }

    func applyPreset(_ name: String) {
        switch name {
        case "Graphite", "Dark":
            glassEnabled = false
            backgroundColor = RGBColor(20, 20, 22)
            textColor = RGBColor(242, 242, 245)
            borderColor = RGBColor(255, 255, 255)
            borderAlpha = 38
            showBorder = true
            opacityPercent = 94
            showShadow = true
        case "Paper", "Light":
            glassEnabled = false
            backgroundColor = RGBColor(248, 246, 241)
            textColor = RGBColor(26, 24, 21)
            borderColor = RGBColor(30, 26, 22)
            borderAlpha = 42
            showBorder = true
            opacityPercent = 96
            showShadow = true
        case "Amber":
            glassEnabled = false
            backgroundColor = RGBColor(34, 27, 18)
            textColor = RGBColor(244, 196, 114)
            borderColor = RGBColor(226, 164, 77)
            borderAlpha = 88
            showBorder = true
            opacityPercent = 95
            showShadow = true
        case "Forest":
            glassEnabled = false
            backgroundColor = RGBColor(18, 32, 26)
            textColor = RGBColor(148, 232, 184)
            borderColor = RGBColor(76, 195, 138)
            borderAlpha = 84
            showBorder = true
            opacityPercent = 95
            showShadow = true
        case "Smoke", "Smoke Glass":
            glassEnabled = true
            glassBlurRadius = 12
            glassTintPercent = 42
            glassVibrancyPercent = 125
            glassHighlightPercent = 60
            backgroundColor = RGBColor(18, 19, 22)
            textColor = RGBColor(248, 248, 250)
            borderColor = RGBColor(255, 255, 255)
            borderAlpha = 68
            showBorder = true
            opacityPercent = 98
            showShadow = true
        case "Ice", "Ice Glass":
            glassEnabled = true
            glassBlurRadius = 14
            glassTintPercent = 34
            glassVibrancyPercent = 135
            glassHighlightPercent = 82
            backgroundColor = RGBColor(245, 247, 252)
            textColor = RGBColor(20, 22, 26)
            borderColor = RGBColor(255, 255, 255)
            borderAlpha = 135
            showBorder = true
            opacityPercent = 98
            showShadow = true
        case "Clear lens":
            glassEnabled = true
            glassBlurRadius = 8
            glassTintPercent = 18
            glassVibrancyPercent = 145
            glassHighlightPercent = 92
            backgroundColor = RGBColor(26, 28, 32)
            textColor = RGBColor(250, 250, 252)
            borderColor = RGBColor(255, 255, 255)
            borderAlpha = 96
            showBorder = true
            opacityPercent = 98
            showShadow = true
        case "Warm frost":
            glassEnabled = true
            glassBlurRadius = 14
            glassTintPercent = 38
            glassVibrancyPercent = 130
            glassHighlightPercent = 68
            backgroundColor = RGBColor(46, 36, 24)
            textColor = RGBColor(252, 232, 196)
            borderColor = RGBColor(246, 212, 156)
            borderAlpha = 92
            showBorder = true
            opacityPercent = 98
            showShadow = true
        default:
            break
        }
        notifyChanged()
        save()
    }

    private static var settingsFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("WPMPill/settings.json")
    }

    static func load() -> AppSettings {
        let url = settingsFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data),
              decoded.settingsVersion >= currentSettingsVersion else {
            let fresh = AppSettings()
            fresh.save()
            return fresh
        }
        decoded.clampAll()
        return decoded
    }

    func save() {
        settingsVersion = AppSettings.currentSettingsVersion
        let url = AppSettings.settingsFileURL
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: url, options: .atomic)
        } catch {
            // Non-fatal
        }
    }

    private func clampAll() {
        borderAlpha = max(0, min(255, borderAlpha))
        borderWidth = max(0.5, min(3.0, borderWidth))
        opacityPercent = max(25, min(100, opacityPercent))
        glassBlurRadius = max(2, min(24, glassBlurRadius))
        glassTintPercent = max(5, min(85, glassTintPercent))
        glassVibrancyPercent = max(100, min(180, glassVibrancyPercent))
        glassHighlightPercent = max(0, min(100, glassHighlightPercent))
        slowWpmThreshold = max(10, min(200, slowWpmThreshold))
        fastWpmThreshold = max(slowWpmThreshold + 5, min(300, fastWpmThreshold))
        cornerRadius = max(0, min(24, cornerRadius))
        pillHeight = max(14, min(44, pillHeight))
        horizontalPadding = max(4, min(24, horizontalPadding))
        verticalPadding = max(1, min(20, verticalPadding))
        minWidth = max(20, min(72, minWidth))
        fontSize = max(9.0, min(26.0, fontSize))
        charsPerWord = max(3, min(8, charsPerWord))
        minCharsToShow = max(2, min(50, minCharsToShow))
        minWordsToShow = max(1, min(15, minWordsToShow))
        windowSeconds = max(2.0, min(15.0, windowSeconds))
        minWpmToShow = max(0, min(150, minWpmToShow))
        maxWpmCap = max(80, min(500, maxWpmCap))
        bubbleDurationSeconds = max(0.5, min(10.0, bubbleDurationSeconds))
        fadeOutSeconds = max(0.1, min(1.5, fadeOutSeconds))
        shakeWpmThreshold = max(60, min(200, shakeWpmThreshold))
        shakeIntensityPercent = max(25, min(200, shakeIntensityPercent))
        offsetX = max(-20, min(48, offsetX))
        offsetY = max(-32, min(32, offsetY))
        followSmoothness = max(0, min(100, followSmoothness))
    }

    // --- Launch at Login via ~/Library/LaunchAgents plist (zero extra frameworks, works on macOS 12+) ---
    private static var launchAgentURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    static func isLaunchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    static func setLaunchAtLogin(_ enable: Bool) {
        let url = launchAgentURL
        if !enable {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard let execPath = Bundle.main.executablePath else { return }
        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": [execPath, "--minimized"],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: url, options: .atomic)
        } catch {
            // Ignore write errors
        }
    }
}
