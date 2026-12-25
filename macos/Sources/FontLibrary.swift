import Cocoa
import CoreText

/// Manages the bundled DM Sans fonts inside WPMPill.app/Contents/Resources/Fonts,
/// curated default fonts, and lazy access to all installed macOS system fonts.
final class FontLibrary {
    static let defaultFonts: [String] = [
        "DM Sans",
        "SF Pro Display",
        "Helvetica Neue",
        "Menlo",
        "SF Mono",
        "Avenir Next",
        "Calibri",
        "Arial",
        "Verdana"
    ]

    private static var registeredBundled = false
    private static var cachedSystemFonts: [String]?

    static func registerBundledFonts() {
        guard !registeredBundled else { return }
        registeredBundled = true

        let resourceDirs: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            Bundle.main.resourceURL
        ]
        let fileNames = ["DMSans-Regular.ttf", "DMSans-Bold.ttf"]
        for dir in resourceDirs {
            guard let dir = dir else { continue }
            for fn in fileNames {
                let url = dir.appendingPathComponent(fn)
                if FileManager.default.fileExists(atPath: url.path) {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                }
            }
        }
    }

    static func isDefaultFont(_ name: String) -> Bool {
        defaultFonts.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    static func getSystemFonts() -> [String] {
        if let cached = cachedSystemFonts { return cached }
        registerBundledFonts()
        let families = NSFontManager.shared.availableFontFamilies
            .filter { !$0.isEmpty && !$0.hasPrefix(".") }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        cachedSystemFonts = families
        return families
    }

    /// Creates a font for any default or system family with safe bold/regular fallback.
    static func createFont(family preferred: String, size: CGFloat, bold: Bool) -> NSFont {
        registerBundledFonts()

        if preferred.caseInsensitiveCompare("SF Pro Display") == .orderedSame {
            return NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        }
        if preferred.caseInsensitiveCompare("SF Mono") == .orderedSame {
            return NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        }

        if let f = tryCreate(family: preferred, size: size, bold: bold) {
            return f
        }

        // Optical-size prefix fallback (e.g. "DM Sans 14pt" if installed separately)
        if preferred.caseInsensitiveCompare("DM Sans") == .orderedSame {
            for fam in getSystemFonts() where fam.lowercased().hasPrefix("dm sans") {
                if let f = tryCreate(family: fam, size: size, bold: bold) {
                    return f
                }
            }
        }

        return NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    private static func tryCreate(family: String, size: CGFloat, bold: Bool) -> NSFont? {
        let traits: NSFontTraitMask = bold ? .boldFontMask : []
        let weight = bold ? 9 : 5
        if let f = NSFontManager.shared.font(withFamily: family, traits: traits, weight: weight, size: size) {
            return f
        }
        if bold, let f = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) {
            return f
        }
        return NSFont(name: family, size: size)
    }
}
