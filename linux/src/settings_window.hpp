#pragma once

#include "auto_updater.hpp"
#include "daily_stats.hpp"
#include "input_caret_engine.hpp"
#include "settings.hpp"
#include "wpm_tracker.hpp"

#include <functional>
#include <gtk/gtk.h>
#include <string>
#include <vector>

namespace wpmpill {

/**
 * Unslopped Graphite + Warm Brass (#E2A44D) GTK3 Settings window with:
 * - Live interactive typing stage (Paper / Code / Glass with real Gaussian blur)
 * - Separated Solid & Glass presets, full color/speed/glass/shape/font/WPM/position controls
 * - Bundled DM Sans default + searchable System fonts menu
 * - Built-in automatic update banner & Check for update section
 * - TashinsMotion top link (Facebook) + Made by TashinsMotion creator card with 5 social links
 * - Destroyed cleanly on close to release UI & font caches (minimal idle RAM, 0% idle CPU)
 */
class SettingsWindow {
public:
    SettingsWindow(
        GtkApplication* app,
        AppSettings& settings,
        DailyStats& stats,
        AutoUpdater& updater,
        WpmTracker& tracker,
        InputCaretEngine& input,
        std::function<void()> onClosed,
        std::function<void(bool)> onPauseToggled,
        std::function<void()> onExitRequested
    );
    ~SettingsWindow();

    void present();
    void close();
    void syncPauseLabel();
    void syncUpdateUi();

private:
    enum class StageMode { Paper = 0, Code = 1, Glass = 2 };

    void installThemeCss();
    void buildUi();
    GtkWidget* buildSidebar();
    GtkWidget* buildStageArea();
    GtkWidget* buildAppearancePage();
    GtkWidget* buildShapeTypePage();
    GtkWidget* buildWpmTimingPage();
    GtkWidget* buildStatsPage();
    GtkWidget* buildPositionAppPage();
    void refreshStatsUi(bool force);
    void drawStatsChart(cairo_t* cr, int width, int height);
    void updateStatsChartHover(double mx, double my);

    GtkWidget* makeCard(const char* title, GtkWidget*& outBody);
    GtkWidget* makeSliderRow(
        const char* label,
        double minVal,
        double maxVal,
        double step,
        double initialVal,
        std::function<std::string(double)> formatFn,
        std::function<void(double)> onChange,
        GtkWidget** outScale = nullptr,
        GtkWidget** outValLabel = nullptr
    );
    GtkWidget* makeToggleRow(
        const char* label,
        const char* subtitle,
        bool initialVal,
        std::function<void(bool)> onToggle,
        GtkWidget** outSwitch = nullptr
    );
    GtkWidget* makeColorRow(
        const char* label,
        const RgbColor& initialCol,
        std::function<void(const RgbColor&)> onColor,
        GtkWidget** outBtn = nullptr,
        GtkWidget** outHex = nullptr
    );

    void populateSystemFontList(const std::string& filter);
    void refreshAllControlsFromSettings();
    void drawStage(cairo_t* cr, int width, int height);
    bool tickStage();
    void openUrl(const char* url);

    GtkApplication* app_ = nullptr;
    AppSettings& settings_;
    DailyStats& stats_;
    AutoUpdater& updater_;
    WpmTracker& tracker_;
    InputCaretEngine& input_;
    std::function<void()> onClosed_;
    std::function<void(bool)> onPauseToggled_;
    std::function<void()> onExitRequested_;

    GtkWidget* window_ = nullptr;
    GtkWidget* stack_ = nullptr;
    GtkWidget* navButtons_[5]{nullptr, nullptr, nullptr, nullptr, nullptr};
    GtkWidget* pauseBtn_ = nullptr;
    GtkWidget* sidebarUpdateBtn_ = nullptr;
    GtkWidget* updateStatusLbl_ = nullptr;
    GtkWidget* checkUpdateBtn_ = nullptr;
    GtkWidget* autoUpdateSwitch_ = nullptr;

    // Daily stats UI
    GtkWidget* wordsCardTitleLbl_ = nullptr;
    GtkWidget* charsCardTitleLbl_ = nullptr;
    GtkWidget* todayWordsValLbl_ = nullptr;
    GtkWidget* todayWordsSubLbl_ = nullptr;
    GtkWidget* todayCharsValLbl_ = nullptr;
    GtkWidget* todayCharsSubLbl_ = nullptr;
    GtkWidget* recordsBox_ = nullptr;
    GtkWidget* statsChartArea_ = nullptr;
    GtkWidget* chartReadoutLbl_ = nullptr;
    GtkWidget* statsRangeBtns_[3]{nullptr, nullptr, nullptr};
    GtkWidget* statsMetricBtns_[2]{nullptr, nullptr};
    StatsRange statsRange_ = StatsRange::Monthly;
    bool statsChartShowChars_ = false;
    std::vector<StatsBarPoint> chartPoints_;
    int chartHoverIdx_ = -1;
    int64_t lastRenderedStatsChars_ = -1;
    int64_t lastRenderedStatsWords_ = -1;

    // Live stage
    GtkWidget* stageArea_ = nullptr;
    GtkWidget* stageModeBtns_[3]{nullptr, nullptr, nullptr};
    GtkWidget* testEntry_ = nullptr;
    StageMode stageMode_ = StageMode::Paper;
    unsigned int stageTimerId_ = 0;
    int previewWpm_ = 94;
    double lastStageTick_ = 0.0;
    double stageShakeEnv_ = 0.0;

    // Key dynamic widgets synced on preset/reset
    bool suppressSignals_ = false;
    GtkWidget* bgColorBtn_ = nullptr;
    GtkWidget* bgHexLbl_ = nullptr;
    GtkWidget* textColorBtn_ = nullptr;
    GtkWidget* textHexLbl_ = nullptr;
    GtkWidget* borderColorBtn_ = nullptr;
    GtkWidget* borderHexLbl_ = nullptr;
    GtkWidget* slowColorBtn_ = nullptr;
    GtkWidget* slowHexLbl_ = nullptr;
    GtkWidget* normalColorBtn_ = nullptr;
    GtkWidget* normalHexLbl_ = nullptr;
    GtkWidget* fastColorBtn_ = nullptr;
    GtkWidget* fastHexLbl_ = nullptr;

    GtkWidget* glassSwitch_ = nullptr;
    GtkWidget* glassBlurScale_ = nullptr;
    GtkWidget* glassTintScale_ = nullptr;
    GtkWidget* glassVibScale_ = nullptr;
    GtkWidget* glassHiScale_ = nullptr;
    GtkWidget* opacityScale_ = nullptr;
    GtkWidget* borderWidthScale_ = nullptr;
    GtkWidget* showBorderSwitch_ = nullptr;
    GtkWidget* showShadowSwitch_ = nullptr;
    GtkWidget* speedColorsSwitch_ = nullptr;
    GtkWidget* speedTargetCombo_ = nullptr;
    GtkWidget* slowThreshScale_ = nullptr;
    GtkWidget* fastThreshScale_ = nullptr;

    GtkWidget* radiusScale_ = nullptr;
    GtkWidget* padXScale_ = nullptr;
    GtkWidget* padYScale_ = nullptr;
    GtkWidget* minWScale_ = nullptr;
    GtkWidget* minHScale_ = nullptr;
    GtkWidget* defaultFontCombo_ = nullptr;
    GtkWidget* sysFontSearch_ = nullptr;
    GtkWidget* sysFontList_ = nullptr;
    GtkWidget* activeFontLbl_ = nullptr;
    GtkWidget* fontSizeScale_ = nullptr;
    GtkWidget* fontBoldSwitch_ = nullptr;

    GtkWidget* measureCombo_ = nullptr;
    GtkWidget* charsPerWordScale_ = nullptr;
    GtkWidget* minCharsScale_ = nullptr;
    GtkWidget* minWordsScale_ = nullptr;
    GtkWidget* windowSecScale_ = nullptr;
    GtkWidget* minWpmScale_ = nullptr;
    GtkWidget* maxWpmScale_ = nullptr;
    GtkWidget* bubbleDurScale_ = nullptr;
    GtkWidget* fadeOutScale_ = nullptr;
    GtkWidget* holdLingerSwitch_ = nullptr;
    GtkWidget* hidePwdSwitch_ = nullptr;
    GtkWidget* shakeSwitch_ = nullptr;
    GtkWidget* shakeThreshScale_ = nullptr;
    GtkWidget* shakeIntScale_ = nullptr;

    GtkWidget* posCombo_ = nullptr;
    GtkWidget* offsetXScale_ = nullptr;
    GtkWidget* offsetYScale_ = nullptr;
    GtkWidget* smoothScale_ = nullptr;
    GtkWidget* mouseFallbackSwitch_ = nullptr;
    GtkWidget* autostartSwitch_ = nullptr;
    GtkWidget* startMinSwitch_ = nullptr;

    // Heap-owned callback holders freed automatically on destruction
    struct CallbackHolder {
        virtual ~CallbackHolder() = default;
    };
    std::vector<CallbackHolder*> callbacks_;

    template <typename Fn>
    struct TypedCallback : CallbackHolder {
        Fn fn;
        explicit TypedCallback(Fn f) : fn(std::move(f)) {}
    };

    template <typename Fn>
    TypedCallback<Fn>* ownCallback(Fn fn) {
        auto* p = new TypedCallback<Fn>(std::move(fn));
        callbacks_.push_back(p);
        return p;
    }
};

}  // namespace wpmpill
