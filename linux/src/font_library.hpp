#pragma once

#include <pango/pango.h>
#include <string>
#include <vector>

namespace wpmpill {

class FontLibrary {
public:
    /// Registers bundled DM Sans TTF files into Fontconfig for the running process.
    static void registerBundledFonts();

    /// Curated default fonts list with DM Sans always first.
    static const std::vector<std::string>& defaultFonts();

    /// Sorted list of all installed system font families via Pango/Fontconfig.
    static const std::vector<std::string>& systemFonts();

    /// Releases cached system font list when Settings window closes.
    static void releaseSystemFontCache();

    /// Creates a PangoFontDescription for the given family, size (in px), and bold weight.
    static PangoFontDescription* createDescription(const std::string& family, double sizePx, bool bold);
};

}  // namespace wpmpill
