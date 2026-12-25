import Cocoa
import CoreText

/// Manages the bundled DM Sans fonts inside WPMPill.app/Contents/Resources/Fonts,
/// curated default fonts, O(1) bounded NSFont caching, and lazy access to macOS system fonts.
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

    private struct FontKey: Hashable {
        let family: String
        let sizeTenths: Int
        let bold: Bool
    }

    private static let lock = NSLock()
    private static var registeredBundled = false
    private static var cachedSystemFonts: [String]?
    private static var fontCache: [FontKey: NSFont] = [:]

    static func registerBundledFonts() {
        lock.lock()
        if registeredBundled {
            lock.unlock()
            return
        }
        registeredBundled = true
        lock.unlock()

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
        lock.lock()
        if let cached = cachedSystemFonts {
            lock.unlock()
            return cached
        }
        lock.unlock()

        registerBundledFonts()
        let families = NSFontManager.shared.availableFontFamilies
            .filter { !$0.isEmpty && !$0.hasPrefix(".") }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        lock.lock()
        cachedSystemFonts = families
        lock.unlock()
        return families
    }

    /// Releases the system font name list when the Settings window closes to keep idle RAM minimal.
    static func clearSystemFontCache() {
        lock.lock()
        cachedSystemFonts = nil
        lock.unlock()
    }

    /// Creates a font for any default or system family with O(1) bounded caching and safe fallback.
    static func createFont(family preferred: String, size: CGFloat, bold: Bool) -> NSFont {
        let key = FontKey(family: preferred, sizeTenths: Int(round(size * 10.0)), bold: bold)
        lock.lock()
        if let hit = fontCache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        registerBundledFonts()

        let resolved: NSFont
        if preferred.caseInsensitiveCompare("SF Pro Display") == .orderedSame {
            resolved = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        } else if preferred.caseInsensitiveCompare("SF Mono") == .orderedSame {
            resolved = NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        } else if let f = tryCreate(family: preferred, size: size, bold: bold) {
            resolved = f
        } else if preferred.caseInsensitiveCompare("DM Sans") == .orderedSame,
                  let fallbackDm = findDmSansFallback(size: size, bold: bold) {
            resolved = fallbackDm
        } else {
            resolved = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        }

        lock.lock()
        if fontCache.count >= 32 { fontCache.removeAll(keepingCapacity: true) }
        fontCache[key] = resolved
        lock.unlock()
        return resolved
    }

    private static func findDmSansFallback(size: CGFloat, bold: Bool) -> NSFont? {
        for fam in NSFontManager.shared.availableFontFamilies where fam.lowercased().hasPrefix("dm sans") {
            if let f = tryCreate(family: fam, size: size, bold: bold) {
                return f
            }
        }
        return nil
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
