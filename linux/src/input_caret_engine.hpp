#pragma once

#include "settings.hpp"
#include "wpm_tracker.hpp"

#include <atomic>
#include <mutex>
#include <thread>

namespace wpmpill {

struct CaretRect {
    double x = 0.0;
    double y = 0.0;
    double width = 2.0;
    double height = 20.0;
    bool valid = false;
    bool isExactCaret = false;
};

/**
 * Dual-engine Linux typing rhythm + live caret tracker (KDE Plasma 5/6 Wayland & X11, GNOME, Xfce):
 * - Silently enables org.a11y.Status.IsEnabled on Session D-Bus at startup (no screen reader) so
 *   KDE/Qt5/Qt6 (Kate, Konsole), Brave/Chromium, Firefox, VS Code, and GTK apps stream AT-SPI2 events.
 * - Engine 1: X11 XInput2 (XI_RawKeyPress/Release) on a poll() thread -> 0% idle CPU, zero keylogging.
 *   Inspects _NET_ACTIVE_WINDOW / _NET_WM_STATE_FULLSCREEN / WM_CLASS so non-AT-SPI editors & terminals
 *   (Alacritty, Kitty, Sublime, JetBrains) work seamlessly while games remain blocked.
 * - Engine 2: AT-SPI2 on GLib loop -> exact screen caret coordinates, password-field detection,
 *   and native Wayland typing rhythm when XInput2 cannot observe Wayland clients.
 * - Direct local test-box bridge so typing in WPMPill's preview sandbox always drives live WPM & overlay.
 */
class InputCaretEngine {
public:
    InputCaretEngine(AppSettings& settings, WpmTracker& tracker);
    ~InputCaretEngine();

    void start();
    void stop();

    /// Returns the best available caret, pointer, or Wayland HUD anchor (thread-safe).
    CaretRect resolveAnchor(bool allowMouseFallback);

    /// Direct local hook for WPMPill's own Live Preview test entry (zero IPC, exact caret anchor).
    void notifyLocalTestKey(KeyKind kind, bool isBackspace, const CaretRect& anchorRect);

    bool isFocusedTextInput() const { return focusedIsTextInput_.load(std::memory_order_relaxed); }
    bool isFocusedPassword() const { return focusedIsPassword_.load(std::memory_order_relaxed); }
    bool isXInputActive() const { return xinputActive_.load(std::memory_order_relaxed); }
    bool isAtSpiActive() const { return atspiActive_.load(std::memory_order_relaxed); }
    bool isWaylandSession() const { return waylandSession_; }

    /// Called by AT-SPI2 listener callbacks on GLib main thread.
    void handleAtSpiCaretEvent(void* accessibleSource, long caretOffset);
    void handleAtSpiTextEvent(void* accessibleSource, bool isInsert, long detailStart, long detailLen, const char* insertedText);
    void handleAtSpiFocusEvent(void* accessibleSource, bool focused);

private:
    void runXInputLoop();
    void startAtSpi();
    void stopAtSpi();
    void scheduleAtSpiCaretRefresh(void* accessibleSource, long caretHint);
    void performAtSpiCaretQuery();

    AppSettings& settings_;
    WpmTracker& tracker_;
    bool waylandSession_ = false;

    std::atomic<bool> running_{false};
    std::atomic<bool> xinputActive_{false};
    std::atomic<bool> atspiActive_{false};
    std::atomic<bool> focusedIsTextInput_{false};
    std::atomic<bool> focusedIsPassword_{false};
    std::atomic<bool> atspiConfirmedForWindow_{false};
    std::atomic<bool> x11WindowAllowsFallback_{false};

    std::thread xinputThread_;
    int wakePipe_[2]{-1, -1};

    mutable std::mutex caretMutex_;
    CaretRect latestCaret_{};
    double lastExactCaretTime_ = -100.0;
    double lastAnyCaretTime_ = -100.0;

    // Coalesced AT-SPI2 query state (GLib main thread only)
    void* atspiListeners_[4]{nullptr, nullptr, nullptr, nullptr};
    void* pendingAccessible_ = nullptr;
    long pendingCaretHint_ = -1;
    unsigned int pendingTimerId_ = 0;
};

}  // namespace wpmpill
