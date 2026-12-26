#include "pill_overlay.hpp"

#include <algorithm>
#include <cmath>
#include <gdk/gdkx.h>

#include <X11/Xatom.h>
#include <X11/Xlib.h>

#undef Above
#undef Below
#undef None
#undef Bool
#undef Status
#undef Success

namespace wpmpill {

PillOverlay::PillOverlay(AppSettings& settings, WpmTracker& tracker, InputCaretEngine& input)
    : settings_(settings), tracker_(tracker), input_(input) {
    window_ = gtk_window_new(GTK_WINDOW_POPUP);
    gtk_window_set_decorated(GTK_WINDOW(window_), FALSE);
    gtk_window_set_skip_taskbar_hint(GTK_WINDOW(window_), TRUE);
    gtk_window_set_skip_pager_hint(GTK_WINDOW(window_), TRUE);
    gtk_window_set_accept_focus(GTK_WINDOW(window_), FALSE);
    gtk_window_set_focus_on_map(GTK_WINDOW(window_), FALSE);
    gtk_window_set_keep_above(GTK_WINDOW(window_), TRUE);
    gtk_window_stick(GTK_WINDOW(window_));
    gtk_window_set_type_hint(GTK_WINDOW(window_), GDK_WINDOW_TYPE_HINT_TOOLTIP);
    gtk_widget_set_app_paintable(window_, TRUE);

    GdkScreen* screen = gtk_widget_get_screen(window_);
    if (screen) {
        GdkVisual* rgba = gdk_screen_get_rgba_visual(screen);
        if (rgba) {
            gtk_widget_set_visual(window_, rgba);
        }
    }

    g_signal_connect(window_, "draw", G_CALLBACK(onDrawStatic), this);
    gtk_widget_realize(window_);

    // Make window 100% click-through (never intercepts mouse clicks or scrolls)
    cairo_region_t* emptyRegion = cairo_region_create();
    gtk_widget_input_shape_combine_region(window_, emptyRegion);
    cairo_region_destroy(emptyRegion);
}

PillOverlay::~PillOverlay() {
    stopTimer();
    if (window_) {
        gtk_widget_destroy(window_);
        window_ = nullptr;
    }
}

void PillOverlay::wake() {
    if (timerId_ != 0) return;
    lastTickSec_ = WpmTracker::nowSeconds();
    // 8ms interval (~120 Hz) only while actively typing or fading out
    timerId_ = g_timeout_add(8, onTickStatic, this);
}

void PillOverlay::stopTimer() {
    if (timerId_ != 0) {
        g_source_remove(timerId_);
        timerId_ = 0;
    }
}

void PillOverlay::hideImmediately() {
    stopTimer();
    if (visible_ && window_) {
        gtk_widget_hide(window_);
    }
    visible_ = false;
    hasPos_ = false;
    springX_.vel = 0.0;
    springY_.vel = 0.0;
    opacity_ = 0.0;
    shakeEnvelope_ = 0.0;
    shakeDx_ = 0.0;
    shakeDy_ = 0.0;
    blurHintActive_ = false;
    if (onIdle) onIdle();
}

gboolean PillOverlay::onTickStatic(gpointer userData) {
    auto* self = static_cast<PillOverlay*>(userData);
    return self->onTick() ? G_SOURCE_CONTINUE : G_SOURCE_REMOVE;
}

gboolean PillOverlay::onDrawStatic(GtkWidget*, cairo_t* cr, gpointer userData) {
    auto* self = static_cast<PillOverlay*>(userData);
    self->onDraw(cr);
    return TRUE;
}

bool PillOverlay::onTick() {
    const double now = WpmTracker::nowSeconds();
    const double dt = std::clamp(now - lastTickSec_, 0.001, 0.10);
    lastTickSec_ = now;

    WpmSample sample = tracker_.sample(dt);
    bool shouldShow = sample.shouldShow;
    if (!input_.isFocusedTextInput() || (settings_.hideInPasswordFields && input_.isFocusedPassword())) {
        shouldShow = false;
    }

    CaretRect anchor = shouldShow ? input_.resolveAnchor(settings_.fallbackToMouse) : CaretRect{};
    if (!anchor.valid) {
        shouldShow = false;
    }

    const double maxOpacity = std::clamp(static_cast<double>(settings_.opacityPercent) / 100.0, 0.25, 1.0);
    const double targetOpacity = (shouldShow && sample.displayWpm > 0) ? maxOpacity : 0.0;
    const double fadeDur = std::max(0.08, settings_.fadeOutSeconds);
    const double fadeRate = (targetOpacity > opacity_) ? 18.0 : (3.6 / fadeDur);

    opacity_ += (targetOpacity - opacity_) * (1.0 - std::exp(-dt * fadeRate));
    if (std::abs(opacity_ - targetOpacity) < 0.006) opacity_ = targetOpacity;

    if (opacity_ <= 0.005) {
        hideImmediately();
        return false;  // Stops timer completely -> 0.00% idle CPU
    }

    const int displayNum = (sample.displayWpm > 0) ? sample.displayWpm : std::max(1, displayedWpm_);
    bool needsRedraw = false;
    if (displayNum != displayedWpm_ || settings_.visualVersion != lastVisualVersion_) {
        metrics_ = PillRenderer::measureMetrics(displayNum, settings_);
        displayedWpm_ = displayNum;
        lastVisualVersion_ = settings_.visualVersion;
        needsRedraw = true;
    }

    const int pad = metrics_.shadowPadPx;
    const int winW = metrics_.widthPx + pad * 2;
    const int winH = metrics_.heightPx + pad * 2;

    if (winW != lastWinW_ || winH != lastWinH_) {
        gtk_window_resize(GTK_WINDOW(window_), winW, winH);
        lastWinW_ = winW;
        lastWinH_ = winH;
        needsRedraw = true;
    }

    // Update KDE/Picom behind-window blur hint when glass mode or size changes
    const int rad = std::min(settings_.cornerRadius, std::min(metrics_.widthPx, metrics_.heightPx) / 2);
    if (settings_.glassEnabled != blurHintActive_ || needsRedraw) {
        updateWindowBlurHint(settings_.glassEnabled, pad, pad, metrics_.widthPx, metrics_.heightPx, rad);
        blurHintActive_ = settings_.glassEnabled;
    }

    // Critically damped 2D spring positioning (uses verified text-field anchor above)
    if (anchor.valid) {
        double targetX = 0.0, targetY = 0.0;
        computeTargetTopLeft(anchor, targetX, targetY);

        if (!hasPos_ || settings_.followSmoothness <= 1) {
            springX_.pos = targetX;
            springY_.pos = targetY;
            springX_.vel = 0.0;
            springY_.vel = 0.0;
            hasPos_ = true;
        } else {
            const double dx = targetX - springX_.pos;
            const double dy = targetY - springY_.pos;
            if (dx * dx + dy * dy > 340.0 * 340.0) {
                springX_.pos = targetX;
                springY_.pos = targetY;
                springX_.vel = 0.0;
                springY_.vel = 0.0;
            } else {
                const double omega = 40.0 - (static_cast<double>(settings_.followSmoothness) / 100.0) * 26.0;
                springX_.step(targetX, omega, dt);
                springY_.step(targetY, omega, dt);
            }
        }
    }

    // High-speed overdrive shake (> threshold WPM)
    const double targetShake = PillRenderer::computeTargetShakeStrength(
        displayNum,
        tracker_.isActivelyTyping() && shouldShow,
        settings_
    );
    const double shakeRate = (targetShake > shakeEnvelope_) ? 15.0 : 10.0;
    shakeEnvelope_ += (targetShake - shakeEnvelope_) * (1.0 - std::exp(-dt * shakeRate));
    if (shakeEnvelope_ < 0.005 && targetShake == 0.0) shakeEnvelope_ = 0.0;

    if (shakeEnvelope_ > 0.005) {
        auto [sdx, sdy] = PillRenderer::computeShakeOffset(now, shakeEnvelope_, settings_.shakeIntensityPercent);
        shakeDx_ = sdx;
        shakeDy_ = sdy;
    } else {
        shakeDx_ = 0.0;
        shakeDy_ = 0.0;
    }

    if (hasPos_) {
        const int nx = static_cast<int>(std::lround(springX_.pos + shakeDx_)) - pad;
        const int ny = static_cast<int>(std::lround(springY_.pos + shakeDy_)) - pad;
        if (nx != lastWinX_ || ny != lastWinY_) {
            gtk_window_move(GTK_WINDOW(window_), nx, ny);
            lastWinX_ = nx;
            lastWinY_ = ny;
        }
    }

    gtk_widget_set_opacity(window_, std::clamp(opacity_, 0.0, 1.0));
    if (!visible_ && hasPos_) {
        gtk_widget_show_all(window_);
        // Re-apply move, raise, blur hint, and empty click-through input region AFTER mapping
        // (KWin on KDE Plasma ignores move/blur/shape calls issued while unmapped)
        gtk_window_move(GTK_WINDOW(window_), lastWinX_, lastWinY_);
        if (GdkWindow* gw = gtk_widget_get_window(window_)) {
            gdk_window_raise(gw);
        }
        if (settings_.glassEnabled) {
            updateWindowBlurHint(true, pad, pad, metrics_.widthPx, metrics_.heightPx, rad);
        }
        cairo_region_t* emptyRegion = cairo_region_create();
        gtk_widget_input_shape_combine_region(window_, emptyRegion);
        cairo_region_destroy(emptyRegion);
        visible_ = true;
        needsRedraw = true;
    }

    if (needsRedraw && visible_) {
        gtk_widget_queue_draw(window_);
    }

    return true;
}

void PillOverlay::onDraw(cairo_t* cr) {
    // Clear transparent RGBA background
    cairo_save(cr);
    cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
    cairo_set_source_rgba(cr, 0.0, 0.0, 0.0, 0.0);
    cairo_paint(cr);
    cairo_restore(cr);

    if (displayedWpm_ <= 0) return;
    const double pad = static_cast<double>(metrics_.shadowPadPx);
    PillRenderer::drawPill(cr, pad, pad, displayedWpm_, metrics_, settings_);
}

void PillOverlay::updateWindowBlurHint(bool enable, int x, int y, int w, int h, int) {
    GdkWindow* gdkWin = gtk_widget_get_window(window_);
    if (!gdkWin || !GDK_IS_X11_WINDOW(gdkWin)) return;

    Display* dpy = gdk_x11_display_get_xdisplay(gdk_window_get_display(gdkWin));
    Window xid = gdk_x11_window_get_xid(gdkWin);
    if (!dpy || !xid) return;

    Atom blurAtom = XInternAtom(dpy, "_KDE_NET_WM_BLUR_BEHIND_REGION", False);
    if (enable) {
        unsigned long region[4] = {
            static_cast<unsigned long>(std::max(0, x)),
            static_cast<unsigned long>(std::max(0, y)),
            static_cast<unsigned long>(std::max(1, w)),
            static_cast<unsigned long>(std::max(1, h))
        };
        XChangeProperty(
            dpy, xid, blurAtom, XA_CARDINAL, 32, PropModeReplace,
            reinterpret_cast<unsigned char*>(region), 4
        );
    } else {
        XDeleteProperty(dpy, xid, blurAtom);
    }
}

void PillOverlay::computeTargetTopLeft(const CaretRect& anchor, double& outX, double& outY) const {
    const double pw = static_cast<double>(metrics_.widthPx);
    const double ph = static_cast<double>(metrics_.heightPx);
    const double ox = static_cast<double>(settings_.offsetX);
    const double oy = static_cast<double>(settings_.offsetY);

    const double cx = anchor.x + anchor.width * 0.5;
    const double cy = anchor.y + anchor.height * 0.5;
    const double right = anchor.x + anchor.width;
    const double bottom = anchor.y + anchor.height;

    double x = right + ox;
    double y = cy - ph * 0.5 + oy;

    switch (settings_.position) {
        case PillPosition::Right:
            x = right + ox;
            y = cy - ph * 0.5 + oy;
            break;
        case PillPosition::AboveRight:
            x = right + ox;
            y = anchor.y - ph - 6.0 + oy;
            break;
        case PillPosition::BelowRight:
            x = right + ox;
            y = bottom + 6.0 + oy;
            break;
        case PillPosition::Left:
            x = anchor.x - pw - ox;
            y = cy - ph * 0.5 + oy;
            break;
        case PillPosition::Above:
            x = cx - pw * 0.5 + ox;
            y = anchor.y - ph - 6.0 + oy;
            break;
        case PillPosition::Below:
            x = cx - pw * 0.5 + ox;
            y = bottom + 6.0 + oy;
            break;
    }

    // Clamp cleanly inside active monitor workarea (multi-monitor safe)
    GdkDisplay* display = gdk_display_get_default();
    if (display) {
        GdkMonitor* mon = gdk_display_get_monitor_at_point(
            display,
            static_cast<int>(std::lround(anchor.x)),
            static_cast<int>(std::lround(anchor.y))
        );
        if (!mon) mon = gdk_display_get_primary_monitor(display);
        if (mon) {
            GdkRectangle work{};
            gdk_monitor_get_workarea(mon, &work);
            const double m = 6.0;
            x = std::clamp(x, work.x + m, std::max(work.x + m, work.x + work.width - pw - m));
            y = std::clamp(y, work.y + m, std::max(work.y + m, work.y + work.height - ph - m));
        }
    }

    outX = x;
    outY = y;
}

}  // namespace wpmpill
