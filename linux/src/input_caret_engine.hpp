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
 * Dual-engine Linux typing rhythm + live caret tracker:
 * - Engine 1: X11 XInput2 (XI_RawKeyPress/Release) on a dedicated poll() thread -> 0% idle CPU,
 *   zero root permissions, zero keylogging (classifies key categories only).
 * - Engine 2: AT-SPI2 (libatspi) on the GLib loop -> live screen caret coordinates across
 *   GTK, Firefox, Chrome/VS Code/Electron, LibreOffice & Qt, password-field detection,
 *   plus Wayland typing rhythm fallback when XInput2 isn't delivering native Wayland keystrokes.
 * - Fallback: live mouse cursor position via X11/GDK when enabled and caret is unavailable.
 */
class InputCaretEngine {
public:
    InputCaretEngine(AppSettings& settings, WpmTracker& tracker);
    ~InputCaretEngine();

    void start();
    void stop();

    /// Returns the best available caret or pointer anchor (thread-safe).
    CaretRect resolveAnchor(bool allowMouseFallback);

    bool isFocusedTextInput() const { return focusedIsTextInput_.load(std::memory_order_relaxed); }
    bool isFocusedPassword() const { return focusedIsPassword_.load(std::memory_order_relaxed); }
    bool isXInputActive() const { return xinputActive_.load(std::memory_order_relaxed); }
    bool isAtSpiActive() const { return atspiActive_.load(std::memory_order_relaxed); }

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

    std::atomic<bool> running_{false};
    std::atomic<bool> xinputActive_{false};
    std::atomic<bool> atspiActive_{false};
    std::atomic<bool> focusedIsTextInput_{false};
    std::atomic<bool> focusedIsPassword_{false};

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
