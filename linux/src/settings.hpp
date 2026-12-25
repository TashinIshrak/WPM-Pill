#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace wpmpill {

enum class PillPosition : int {
    Right = 0,
    AboveRight = 1,
    BelowRight = 2,
    Left = 3,
    Above = 4,
    Below = 5
};

enum class SpeedColorTarget : int {
    Text = 0,
    Background = 1
};

enum class MeasureMode : int {
    Characters = 0,
    Words = 1,
    Sentence = 2
};

struct RgbColor {
    uint8_t r = 0;
    uint8_t g = 0;
    uint8_t b = 0;

    RgbColor() = default;
    RgbColor(uint8_t red, uint8_t green, uint8_t blue) : r(red), g(green), b(blue) {}

    std::string toHex() const;
    static bool tryParseHex(const std::string& hex, RgbColor& out);
    RgbColor adjusted(double factor) const;
};

struct AppSettings {
    static constexpr int kCurrentSettingsVersion = 5;

    // Runtime-only state
    bool paused = false;
    int visualVersion = 1;
    std::vector<std::function<void()>> listeners;

    // --- Appearance & Colors (Amber theme default) ---
    RgbColor backgroundColor{34, 27, 18};    // #221B12
    RgbColor textColor{244, 196, 114};       // #F4C472
    RgbColor borderColor{226, 164, 77};      // #E2A44D
    int borderAlpha = 88;                    // 0..255
    bool showBorder = true;
    double borderWidth = 1.0;                // 0.5..3.0 px
    int opacityPercent = 95;                 // 25..100
    bool showShadow = true;

    // --- Glassmorphism ---
    bool glassEnabled = false;
    int glassBlurRadius = 10;                // 2..24 px
    int glassTintPercent = 36;               // 5..85 %
    int glassVibrancyPercent = 125;          // 100..180 %
    int glassHighlightPercent = 55;          // 0..100 %

    // --- Dynamic Speed Colors (ON by default, Fast >= 120 WPM) ---
    bool useSpeedColors = true;
    SpeedColorTarget speedColorTarget = SpeedColorTarget::Text;
    int slowWpmThreshold = 40;               // 10..200
    int fastWpmThreshold = 120;              // 20..300
    RgbColor slowColor{226, 164, 77};        // #E2A44D
    RgbColor normalColor{242, 242, 245};     // #F2F2F5
    RgbColor fastColor{76, 195, 138};        // #4CC38A

    // --- Shape & Typography (DM Sans default) ---
    int cornerRadius = 24;                   // 0..24 px
    int pillHeight = 16;                     // 14..44 px min height
    int horizontalPadding = 12;              // 4..24 px
    int verticalPadding = 8;                 // 1..20 px
    int minWidth = 26;                       // 20..72 px
    std::string fontFamily = "DM Sans";
    double fontSize = 12.0;                  // 9..26 px
    bool fontBold = true;

    // --- WPM & Timing ---
    MeasureMode measureBy = MeasureMode::Characters;
    int charsPerWord = 5;                    // 3..8
    int minCharsToShow = 3;                  // 2..50
    int minWordsToShow = 2;                  // 1..15
    double windowSeconds = 5.0;              // 2.0..15.0 s
    int minWpmToShow = 1;                    // 0..150
    int maxWpmCap = 300;                     // 80..500
    double bubbleDurationSeconds = 1.8;      // 0.5..10.0 s
    double fadeOutSeconds = 0.35;            // 0.10..1.50 s
    bool holdWpmWhileLingering = true;
    bool hideInPasswordFields = true;

    // --- High-Speed Shake Animation (OFF by default) ---
    bool shakeEnabled = false;
    int shakeWpmThreshold = 100;             // 60..200
    int shakeIntensityPercent = 100;         // 25..200

    // --- Position & Behavior ---
    PillPosition position = PillPosition::Right;
    int offsetX = 18;                        // -20..48 px
    int offsetY = 0;                         // -32..32 px
    int followSmoothness = 100;              // 0..100 %
    bool fallbackToMouse = true;
    bool startMinimized = false;
    bool autoUpdateEnabled = true;

    void notifyChanged();
    void clampAll();
    void resetToDefaults();
    void applyPreset(const std::string& name);

    static AppSettings load();
    void save() const;

    static std::string configFilePath();
    static bool isLaunchAtLoginEnabled();
    static void setLaunchAtLogin(bool enable);
    static std::string resolvedExecutablePath();
};

}  // namespace wpmpill
