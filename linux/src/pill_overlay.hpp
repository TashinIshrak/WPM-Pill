#pragma once

#include "input_caret_engine.hpp"
#include "pill_renderer.hpp"
#include "settings.hpp"
#include "wpm_tracker.hpp"

#include <functional>
#include <gtk/gtk.h>

namespace wpmpill {

/**
 * Click-through, transparent RGBA, non-activating 120Hz floating WPM pill window.
 * - Completely stops its 8ms animation timer when faded out -> 0.00% idle CPU.
 * - Sets _KDE_NET_WM_BLUR_BEHIND_REGION on X11 for real GPU Kawase behind-window blur
 *   on KWin / Picom / supported compositors, and renders crisp translucent glass everywhere.
 */
class PillOverlay {
public:
    PillOverlay(AppSettings& settings, WpmTracker& tracker, InputCaretEngine& input);
    ~PillOverlay();

    void wake();
    void hideImmediately();

    std::function<void()> onIdle;

private:
    static gboolean onTickStatic(gpointer userData);
    static gboolean onDrawStatic(GtkWidget* widget, cairo_t* cr, gpointer userData);

    bool onTick();
    void onDraw(cairo_t* cr);
    void stopTimer();
    void updateWindowBlurHint(bool enable, int x, int y, int w, int h, int radius);
    void computeTargetTopLeft(const CaretRect& anchor, double& outX, double& outY) const;

    AppSettings& settings_;
    WpmTracker& tracker_;
    InputCaretEngine& input_;

    GtkWidget* window_ = nullptr;
    unsigned int timerId_ = 0;
    double lastTickSec_ = 0.0;

    bool visible_ = false;
    bool hasPos_ = false;
    SpringAxis springX_{};
    SpringAxis springY_{};
    double opacity_ = 0.0;
    double shakeEnvelope_ = 0.0;
    double shakeDx_ = 0.0;
    double shakeDy_ = 0.0;

    int displayedWpm_ = 0;
    int lastVisualVersion_ = -1;
    PillMetrics metrics_{};
    int lastWinW_ = 0;
    int lastWinH_ = 0;
    int lastWinX_ = -99999;
    int lastWinY_ = -99999;
    bool blurHintActive_ = false;
};

}  // namespace wpmpill
