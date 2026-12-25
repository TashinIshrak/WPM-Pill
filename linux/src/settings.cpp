#include "settings.hpp"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <sstream>
#include <unistd.h>

namespace fs = std::filesystem;

namespace wpmpill {

namespace {

template <typename T>
T clampVal(T v, T lo, T hi) {
    return std::max(lo, std::min(hi, v));
}

std::string trim(const std::string& s) {
    size_t start = 0;
    while (start < s.size() && (s[start] == ' ' || s[start] == '\t' || s[start] == '\r' || s[start] == '\n')) {
        ++start;
    }
    size_t end = s.size();
    while (end > start && (s[end - 1] == ' ' || s[end - 1] == '\t' || s[end - 1] == '\r' || s[end - 1] == '\n')) {
        --end;
    }
    return s.substr(start, end - start);
}

bool parseBool(const std::string& v, bool& out) {
    if (v == "true" || v == "True" || v == "1") {
        out = true;
        return true;
    }
    if (v == "false" || v == "False" || v == "0") {
        out = false;
        return true;
    }
    return false;
}

bool parseInt(const std::string& v, int& out) {
    try {
        size_t idx = 0;
        int val = std::stoi(v, &idx);
        if (idx == 0) return false;
        out = val;
        return true;
    } catch (...) {
        return false;
    }
}

bool parseDouble(const std::string& v, double& out) {
    try {
        size_t idx = 0;
        double val = std::stod(v, &idx);
        if (idx == 0) return false;
        out = val;
        return true;
    } catch (...) {
        return false;
    }
}

std::string configBaseDir() {
    const char* xdg = std::getenv("XDG_CONFIG_HOME");
    if (xdg && xdg[0] != '\0') return std::string(xdg);
    const char* home = std::getenv("HOME");
    if (home && home[0] != '\0') return std::string(home) + "/.config";
    return "/tmp";
}

}  // namespace

std::string RgbColor::toHex() const {
    char buf[16];
    std::snprintf(buf, sizeof(buf), "#%02X%02X%02X", r, g, b);
    return std::string(buf);
}

bool RgbColor::tryParseHex(const std::string& hex, RgbColor& out) {
    std::string s = trim(hex);
    if (!s.empty() && s[0] == '#') s.erase(0, 1);
    if (s.size() != 6) return false;
    unsigned int val = 0;
    for (char c : s) {
        val <<= 4;
        if (c >= '0' && c <= '9') val |= static_cast<unsigned int>(c - '0');
        else if (c >= 'a' && c <= 'f') val |= static_cast<unsigned int>(10 + c - 'a');
        else if (c >= 'A' && c <= 'F') val |= static_cast<unsigned int>(10 + c - 'A');
        else return false;
    }
    out.r = static_cast<uint8_t>((val >> 16) & 0xFF);
    out.g = static_cast<uint8_t>((val >> 8) & 0xFF);
    out.b = static_cast<uint8_t>(val & 0xFF);
    return true;
}

RgbColor RgbColor::adjusted(double factor) const {
    int rr = static_cast<int>(std::lround(r * factor));
    int gg = static_cast<int>(std::lround(g * factor));
    int bb = static_cast<int>(std::lround(b * factor));
    if (factor > 1.0) {
        if (rr == r && r < 245) rr += 5;
        if (gg == g && g < 245) gg += 5;
        if (bb == b && b < 245) bb += 5;
    }
    return RgbColor(
        static_cast<uint8_t>(clampVal(rr, 0, 255)),
        static_cast<uint8_t>(clampVal(gg, 0, 255)),
        static_cast<uint8_t>(clampVal(bb, 0, 255))
    );
}

void AppSettings::notifyChanged() {
    visualVersion++;
    for (auto& fn : listeners) {
        if (fn) fn();
    }
}

void AppSettings::clampAll() {
    borderAlpha = clampVal(borderAlpha, 0, 255);
    borderWidth = clampVal(borderWidth, 0.5, 3.0);
    opacityPercent = clampVal(opacityPercent, 25, 100);
    glassBlurRadius = clampVal(glassBlurRadius, 2, 24);
    glassTintPercent = clampVal(glassTintPercent, 5, 85);
    glassVibrancyPercent = clampVal(glassVibrancyPercent, 100, 180);
    glassHighlightPercent = clampVal(glassHighlightPercent, 0, 100);

    slowWpmThreshold = clampVal(slowWpmThreshold, 10, 200);
    fastWpmThreshold = clampVal(fastWpmThreshold, slowWpmThreshold + 5, 300);

    cornerRadius = clampVal(cornerRadius, 0, 24);
    pillHeight = clampVal(pillHeight, 14, 44);
    horizontalPadding = clampVal(horizontalPadding, 4, 24);
    verticalPadding = clampVal(verticalPadding, 1, 20);
    minWidth = clampVal(minWidth, 20, 72);
    fontSize = clampVal(fontSize, 9.0, 26.0);
    if (fontFamily.empty()) fontFamily = "DM Sans";

    charsPerWord = clampVal(charsPerWord, 3, 8);
    minCharsToShow = clampVal(minCharsToShow, 2, 50);
    minWordsToShow = clampVal(minWordsToShow, 1, 15);
    windowSeconds = clampVal(windowSeconds, 2.0, 15.0);
    minWpmToShow = clampVal(minWpmToShow, 0, 150);
    maxWpmCap = clampVal(maxWpmCap, 80, 500);
    bubbleDurationSeconds = clampVal(bubbleDurationSeconds, 0.5, 10.0);
    fadeOutSeconds = clampVal(fadeOutSeconds, 0.1, 1.5);

    shakeWpmThreshold = clampVal(shakeWpmThreshold, 60, 200);
    shakeIntensityPercent = clampVal(shakeIntensityPercent, 25, 200);

    offsetX = clampVal(offsetX, -20, 48);
    offsetY = clampVal(offsetY, -32, 32);
    followSmoothness = clampVal(followSmoothness, 0, 100);
}

void AppSettings::resetToDefaults() {
    auto savedListeners = listeners;
    bool wasPaused = paused;
    int ver = visualVersion;
    *this = AppSettings{};
    listeners = std::move(savedListeners);
    paused = wasPaused;
    visualVersion = ver;
    notifyChanged();
    save();
}

void AppSettings::applyPreset(const std::string& name) {
    if (name == "Amber") {
        glassEnabled = false;
        backgroundColor = {34, 27, 18};
        textColor = {244, 196, 114};
        borderColor = {226, 164, 77};
        borderAlpha = 88;
        showBorder = true;
        opacityPercent = 95;
        showShadow = true;
    } else if (name == "Graphite" || name == "Dark") {
        glassEnabled = false;
        backgroundColor = {20, 20, 22};
        textColor = {242, 242, 245};
        borderColor = {255, 255, 255};
        borderAlpha = 38;
        showBorder = true;
        opacityPercent = 94;
        showShadow = true;
    } else if (name == "Paper" || name == "Light") {
        glassEnabled = false;
        backgroundColor = {248, 246, 241};
        textColor = {26, 24, 21};
        borderColor = {30, 26, 22};
        borderAlpha = 42;
        showBorder = true;
        opacityPercent = 96;
        showShadow = true;
    } else if (name == "Forest") {
        glassEnabled = false;
        backgroundColor = {18, 32, 26};
        textColor = {148, 232, 184};
        borderColor = {76, 195, 138};
        borderAlpha = 84;
        showBorder = true;
        opacityPercent = 95;
        showShadow = true;
    } else if (name == "Smoke" || name == "Smoke Glass") {
        glassEnabled = true;
        glassBlurRadius = 12;
        glassTintPercent = 42;
        glassVibrancyPercent = 125;
        glassHighlightPercent = 60;
        backgroundColor = {18, 19, 22};
        textColor = {248, 248, 250};
        borderColor = {255, 255, 255};
        borderAlpha = 68;
        showBorder = true;
        opacityPercent = 98;
        showShadow = true;
    } else if (name == "Ice" || name == "Ice Glass") {
        glassEnabled = true;
        glassBlurRadius = 14;
        glassTintPercent = 34;
        glassVibrancyPercent = 135;
        glassHighlightPercent = 82;
        backgroundColor = {245, 247, 252};
        textColor = {20, 22, 26};
        borderColor = {255, 255, 255};
        borderAlpha = 135;
        showBorder = true;
        opacityPercent = 98;
        showShadow = true;
    } else if (name == "Clear lens") {
        glassEnabled = true;
        glassBlurRadius = 8;
        glassTintPercent = 18;
        glassVibrancyPercent = 145;
        glassHighlightPercent = 92;
        backgroundColor = {26, 28, 32};
        textColor = {250, 250, 252};
        borderColor = {255, 255, 255};
        borderAlpha = 96;
        showBorder = true;
        opacityPercent = 98;
        showShadow = true;
    } else if (name == "Warm frost") {
        glassEnabled = true;
        glassBlurRadius = 14;
        glassTintPercent = 38;
        glassVibrancyPercent = 130;
        glassHighlightPercent = 68;
        backgroundColor = {46, 36, 24};
        textColor = {252, 232, 196};
        borderColor = {246, 212, 156};
        borderAlpha = 92;
        showBorder = true;
        opacityPercent = 98;
        showShadow = true;
    }
    notifyChanged();
    save();
}

std::string AppSettings::configFilePath() {
    return configBaseDir() + "/wpmpill/settings.ini";
}

AppSettings AppSettings::load() {
    AppSettings s;
    std::ifstream in(configFilePath());
    if (!in.is_open()) {
        s.save();
        return s;
    }

    std::vector<std::string> lines;
    std::string line;
    int fileVer = 1;
    while (std::getline(in, line)) {
        std::string t = trim(line);
        if (t.empty() || t[0] == '#') continue;
        lines.push_back(t);
        if (t.rfind("SettingsVersion=", 0) == 0) {
            parseInt(t.substr(16), fileVer);
        }
    }

    if (fileVer < kCurrentSettingsVersion) {
        s.save();
        return s;
    }

    for (const auto& entry : lines) {
        size_t eq = entry.find('=');
        if (eq == std::string::npos || eq == 0) continue;
        std::string k = trim(entry.substr(0, eq));
        std::string v = trim(entry.substr(eq + 1));

        int iv = 0;
        double dv = 0.0;
        bool bv = false;
        RgbColor cv;

        if (k == "BackgroundColor" && RgbColor::tryParseHex(v, cv)) s.backgroundColor = cv;
        else if (k == "TextColor" && RgbColor::tryParseHex(v, cv)) s.textColor = cv;
        else if (k == "BorderColor" && RgbColor::tryParseHex(v, cv)) s.borderColor = cv;
        else if (k == "BorderAlpha" && parseInt(v, iv)) s.borderAlpha = iv;
        else if (k == "ShowBorder" && parseBool(v, bv)) s.showBorder = bv;
        else if (k == "BorderWidth" && parseDouble(v, dv)) s.borderWidth = dv;
        else if (k == "OpacityPercent" && parseInt(v, iv)) s.opacityPercent = iv;
        else if (k == "ShowShadow" && parseBool(v, bv)) s.showShadow = bv;
        else if (k == "GlassEnabled" && parseBool(v, bv)) s.glassEnabled = bv;
        else if (k == "GlassBlurRadius" && parseInt(v, iv)) s.glassBlurRadius = iv;
        else if (k == "GlassTintPercent" && parseInt(v, iv)) s.glassTintPercent = iv;
        else if (k == "GlassVibrancyPercent" && parseInt(v, iv)) s.glassVibrancyPercent = iv;
        else if (k == "GlassHighlightPercent" && parseInt(v, iv)) s.glassHighlightPercent = iv;
        else if (k == "UseSpeedColors" && parseBool(v, bv)) s.useSpeedColors = bv;
        else if (k == "SpeedColorTarget" && parseInt(v, iv) && (iv == 0 || iv == 1))
            s.speedColorTarget = static_cast<SpeedColorTarget>(iv);
        else if (k == "SlowWpmThreshold" && parseInt(v, iv)) s.slowWpmThreshold = iv;
        else if (k == "FastWpmThreshold" && parseInt(v, iv)) s.fastWpmThreshold = iv;
        else if (k == "SlowColor" && RgbColor::tryParseHex(v, cv)) s.slowColor = cv;
        else if (k == "NormalColor" && RgbColor::tryParseHex(v, cv)) s.normalColor = cv;
        else if (k == "FastColor" && RgbColor::tryParseHex(v, cv)) s.fastColor = cv;
        else if (k == "CornerRadius" && parseInt(v, iv)) s.cornerRadius = iv;
        else if (k == "PillHeight" && parseInt(v, iv)) s.pillHeight = iv;
        else if (k == "HorizontalPadding" && parseInt(v, iv)) s.horizontalPadding = iv;
        else if (k == "VerticalPadding" && parseInt(v, iv)) s.verticalPadding = iv;
        else if (k == "MinWidth" && parseInt(v, iv)) s.minWidth = iv;
        else if (k == "FontFamily" && !v.empty()) s.fontFamily = v;
        else if (k == "FontSize" && parseDouble(v, dv)) s.fontSize = dv;
        else if (k == "FontBold" && parseBool(v, bv)) s.fontBold = bv;
        else if (k == "MeasureBy" && parseInt(v, iv) && iv >= 0 && iv <= 2)
            s.measureBy = static_cast<MeasureMode>(iv);
        else if (k == "CharsPerWord" && parseInt(v, iv)) s.charsPerWord = iv;
        else if (k == "MinCharsToShow" && parseInt(v, iv)) s.minCharsToShow = iv;
        else if (k == "MinWordsToShow" && parseInt(v, iv)) s.minWordsToShow = iv;
        else if (k == "WindowSeconds" && parseDouble(v, dv)) s.windowSeconds = dv;
        else if (k == "MinWpmToShow" && parseInt(v, iv)) s.minWpmToShow = iv;
        else if (k == "MaxWpmCap" && parseInt(v, iv)) s.maxWpmCap = iv;
        else if (k == "BubbleDurationSeconds" && parseDouble(v, dv)) s.bubbleDurationSeconds = dv;
        else if (k == "FadeOutSeconds" && parseDouble(v, dv)) s.fadeOutSeconds = dv;
        else if (k == "HoldWpmWhileLingering" && parseBool(v, bv)) s.holdWpmWhileLingering = bv;
        else if (k == "HideInPasswordFields" && parseBool(v, bv)) s.hideInPasswordFields = bv;
        else if (k == "ShakeEnabled" && parseBool(v, bv)) s.shakeEnabled = bv;
        else if (k == "ShakeWpmThreshold" && parseInt(v, iv)) s.shakeWpmThreshold = iv;
        else if (k == "ShakeIntensityPercent" && parseInt(v, iv)) s.shakeIntensityPercent = iv;
        else if (k == "Position" && parseInt(v, iv) && iv >= 0 && iv <= 5)
            s.position = static_cast<PillPosition>(iv);
        else if (k == "OffsetX" && parseInt(v, iv)) s.offsetX = iv;
        else if (k == "OffsetY" && parseInt(v, iv)) s.offsetY = iv;
        else if (k == "FollowSmoothness" && parseInt(v, iv)) s.followSmoothness = iv;
        else if (k == "FallbackToMouse" && parseBool(v, bv)) s.fallbackToMouse = bv;
        else if (k == "StartMinimized" && parseBool(v, bv)) s.startMinimized = bv;
        else if (k == "AutoUpdateEnabled" && parseBool(v, bv)) s.autoUpdateEnabled = bv;
    }

    s.clampAll();
    return s;
}

void AppSettings::save() const {
    try {
        fs::path path(configFilePath());
        fs::create_directories(path.parent_path());
        fs::path tmp = path;
        tmp += ".tmp";

        std::ofstream out(tmp, std::ios::trunc);
        if (!out.is_open()) return;
        out << std::fixed << std::setprecision(2);
        auto bstr = [](bool b) { return b ? "true" : "false"; };

        out << "SettingsVersion=" << kCurrentSettingsVersion << "\n";
        out << "BackgroundColor=" << backgroundColor.toHex() << "\n";
        out << "TextColor=" << textColor.toHex() << "\n";
        out << "BorderColor=" << borderColor.toHex() << "\n";
        out << "BorderAlpha=" << borderAlpha << "\n";
        out << "ShowBorder=" << bstr(showBorder) << "\n";
        out << "BorderWidth=" << borderWidth << "\n";
        out << "OpacityPercent=" << opacityPercent << "\n";
        out << "ShowShadow=" << bstr(showShadow) << "\n";

        out << "GlassEnabled=" << bstr(glassEnabled) << "\n";
        out << "GlassBlurRadius=" << glassBlurRadius << "\n";
        out << "GlassTintPercent=" << glassTintPercent << "\n";
        out << "GlassVibrancyPercent=" << glassVibrancyPercent << "\n";
        out << "GlassHighlightPercent=" << glassHighlightPercent << "\n";

        out << "UseSpeedColors=" << bstr(useSpeedColors) << "\n";
        out << "SpeedColorTarget=" << static_cast<int>(speedColorTarget) << "\n";
        out << "SlowWpmThreshold=" << slowWpmThreshold << "\n";
        out << "FastWpmThreshold=" << fastWpmThreshold << "\n";
        out << "SlowColor=" << slowColor.toHex() << "\n";
        out << "NormalColor=" << normalColor.toHex() << "\n";
        out << "FastColor=" << fastColor.toHex() << "\n";

        out << "CornerRadius=" << cornerRadius << "\n";
        out << "PillHeight=" << pillHeight << "\n";
        out << "HorizontalPadding=" << horizontalPadding << "\n";
        out << "VerticalPadding=" << verticalPadding << "\n";
        out << "MinWidth=" << minWidth << "\n";
        out << "FontFamily=" << fontFamily << "\n";
        out << "FontSize=" << std::setprecision(1) << fontSize << std::setprecision(2) << "\n";
        out << "FontBold=" << bstr(fontBold) << "\n";

        out << "MeasureBy=" << static_cast<int>(measureBy) << "\n";
        out << "CharsPerWord=" << charsPerWord << "\n";
        out << "MinCharsToShow=" << minCharsToShow << "\n";
        out << "MinWordsToShow=" << minWordsToShow << "\n";
        out << "WindowSeconds=" << windowSeconds << "\n";
        out << "MinWpmToShow=" << minWpmToShow << "\n";
        out << "MaxWpmCap=" << maxWpmCap << "\n";
        out << "BubbleDurationSeconds=" << bubbleDurationSeconds << "\n";
        out << "FadeOutSeconds=" << fadeOutSeconds << "\n";
        out << "HoldWpmWhileLingering=" << bstr(holdWpmWhileLingering) << "\n";
        out << "HideInPasswordFields=" << bstr(hideInPasswordFields) << "\n";
        out << "ShakeEnabled=" << bstr(shakeEnabled) << "\n";
        out << "ShakeWpmThreshold=" << shakeWpmThreshold << "\n";
        out << "ShakeIntensityPercent=" << shakeIntensityPercent << "\n";

        out << "Position=" << static_cast<int>(position) << "\n";
        out << "OffsetX=" << offsetX << "\n";
        out << "OffsetY=" << offsetY << "\n";
        out << "FollowSmoothness=" << followSmoothness << "\n";
        out << "FallbackToMouse=" << bstr(fallbackToMouse) << "\n";
        out << "StartMinimized=" << bstr(startMinimized) << "\n";
        out << "AutoUpdateEnabled=" << bstr(autoUpdateEnabled) << "\n";

        out.close();
        fs::rename(tmp, path);
    } catch (...) {
        // Non-fatal
    }
}

std::string AppSettings::resolvedExecutablePath() {
    char buf[4096];
    ssize_t len = ::readlink("/proc/self/exe", buf, sizeof(buf) - 1);
    if (len > 0) {
        buf[len] = '\0';
        return std::string(buf);
    }
    return "/usr/bin/wpmpill";
}

bool AppSettings::isLaunchAtLoginEnabled() {
    fs::path p = fs::path(configBaseDir()) / "autostart" / "wpmpill.desktop";
    return fs::exists(p);
}

void AppSettings::setLaunchAtLogin(bool enable) {
    try {
        fs::path p = fs::path(configBaseDir()) / "autostart" / "wpmpill.desktop";
        if (!enable) {
            fs::remove(p);
            return;
        }
        fs::create_directories(p.parent_path());
        std::ofstream out(p, std::ios::trunc);
        if (!out.is_open()) return;
        const char* appImageEnv = std::getenv("APPIMAGE");
        const std::string launchTarget = (appImageEnv && appImageEnv[0] != '\0')
            ? std::string(appImageEnv)
            : resolvedExecutablePath();
        out << "[Desktop Entry]\n"
            << "Type=Application\n"
            << "Name=WPMPill\n"
            << "Comment=Live typing speed pill beside your cursor\n"
            << "Exec=\"" << launchTarget << "\" --minimized\n"
            << "Icon=wpmpill\n"
            << "Terminal=false\n"
            << "X-GNOME-Autostart-enabled=true\n";
    } catch (...) {
        // Non-fatal
    }
}

}  // namespace wpmpill
