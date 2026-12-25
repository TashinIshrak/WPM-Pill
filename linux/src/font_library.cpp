#include "font_library.hpp"
#include "settings.hpp"

#include <algorithm>
#include <filesystem>
#include <fontconfig/fontconfig.h>
#include <pango/pangocairo.h>

namespace fs = std::filesystem;

namespace wpmpill {

namespace {
std::vector<std::string> g_systemFonts;
bool g_systemFontsLoaded = false;
}  // namespace

void FontLibrary::registerBundledFonts() {
    static bool registered = false;
    if (registered) return;
    registered = true;

    fs::path exePath(AppSettings::resolvedExecutablePath());
    fs::path exeDir = exePath.parent_path();

    const std::vector<fs::path> candidateDirs = {
        exeDir / "fonts",
        exeDir.parent_path() / "share" / "wpmpill" / "fonts",
        fs::path("/usr/share/wpmpill/fonts"),
        fs::path("/usr/local/share/wpmpill/fonts"),
        exeDir.parent_path().parent_path() / "assets",
        fs::current_path() / "assets"
    };

    const char* files[] = {"DMSans-Regular.ttf", "DMSans-Bold.ttf"};
    for (const auto& dir : candidateDirs) {
        bool foundAny = false;
        for (const char* f : files) {
            fs::path full = dir / f;
            if (fs::exists(full)) {
                FcConfigAppFontAddFile(
                    nullptr,
                    reinterpret_cast<const FcChar8*>(full.string().c_str())
                );
                foundAny = true;
            }
        }
        if (foundAny) break;
    }
}

const std::vector<std::string>& FontLibrary::defaultFonts() {
    static const std::vector<std::string> kDefaults = {
        "DM Sans",
        "Inter",
        "Ubuntu",
        "Cantarell",
        "Noto Sans",
        "DejaVu Sans",
        "Liberation Sans",
        "JetBrains Mono",
        "Monospace"
    };
    return kDefaults;
}

const std::vector<std::string>& FontLibrary::systemFonts() {
    if (g_systemFontsLoaded) return g_systemFonts;

    PangoFontMap* fontMap = pango_cairo_font_map_get_default();
    if (fontMap) {
        PangoFontFamily** families = nullptr;
        int nFamilies = 0;
        pango_font_map_list_families(fontMap, &families, &nFamilies);
        g_systemFonts.reserve(static_cast<size_t>(std::max(0, nFamilies)));
        for (int i = 0; i < nFamilies; ++i) {
            const char* name = pango_font_family_get_name(families[i]);
            if (name && name[0] != '\0') {
                g_systemFonts.emplace_back(name);
            }
        }
        g_free(families);
    }

    std::sort(g_systemFonts.begin(), g_systemFonts.end());
    g_systemFonts.erase(std::unique(g_systemFonts.begin(), g_systemFonts.end()), g_systemFonts.end());
    g_systemFontsLoaded = true;
    return g_systemFonts;
}

void FontLibrary::releaseSystemFontCache() {
    std::vector<std::string>().swap(g_systemFonts);
    g_systemFontsLoaded = false;
}

PangoFontDescription* FontLibrary::createDescription(const std::string& family, double sizePx, bool bold) {
    PangoFontDescription* desc = pango_font_description_new();
    std::string chosen = family.empty() ? "DM Sans" : family;
    pango_font_description_set_family(desc, chosen.c_str());
    pango_font_description_set_weight(desc, bold ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_NORMAL);
    pango_font_description_set_absolute_size(desc, sizePx * PANGO_SCALE);
    return desc;
}

}  // namespace wpmpill
