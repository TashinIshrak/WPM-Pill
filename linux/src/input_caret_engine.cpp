#include "input_caret_engine.hpp"

#include <algorithm>
#include <atspi/atspi.h>
#include <cctype>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <gdk/gdk.h>
#include <gio/gio.h>
#include <poll.h>
#include <string>
#include <unistd.h>

#include <X11/XKBlib.h>
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XInput2.h>
#include <X11/keysym.h>

// Avoid X11 macro pollution
#undef Above
#undef Below
#undef None
#undef Bool
#undef Status
#undef Success

namespace wpmpill {

namespace {

constexpr double kRepeatStaleSeconds = 1.05;
constexpr double kExactCaretLockSeconds = 1.2;
constexpr double kCaretFreshSeconds = 4.0;

int ignoreX11Errors(Display*, XErrorEvent*) {
    return 0;
}

std::string toLowerAscii(const char* s) {
    if (!s) return "";
    std::string out(s);
    std::transform(out.begin(), out.end(), out.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });
    return out;
}

bool containsAnyToken(const std::string& haystack, const char* const* tokens, size_t count) {
    for (size_t i = 0; i < count; ++i) {
        if (haystack.find(tokens[i]) != std::string::npos) return true;
    }
    return false;
}

bool detectWaylandSession() {
    const char* xdgType = std::getenv("XDG_SESSION_TYPE");
    if (xdgType && toLowerAscii(xdgType) == "wayland") return true;
    const char* wlDisp = std::getenv("WAYLAND_DISPLAY");
    return wlDisp && wlDisp[0] != '\0';
}

/**
 * Silently activates desktop AT-SPI2 (org.a11y.Status.IsEnabled = true) on Session D-Bus.
 * On KDE Plasma 5/6 (Wayland & X11), Qt accessibility is disabled by default until IsEnabled=true;
 * setting ONLY IsEnabled (never ScreenReaderEnabled) wakes Qt5/Qt6, Brave/Chromium, Firefox,
 * VS Code, and GTK accessibility trees with zero screen-reader speech.
 */
void enableDesktopAccessibilityBus() {
    GError* err = nullptr;
    GDBusConnection* bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &err);
    if (err) {
        g_clear_error(&err);
        return;
    }
    if (!bus) return;

    GVariant* res = g_dbus_connection_call_sync(
        bus,
        "org.a11y.Bus",
        "/org/a11y/bus",
        "org.freedesktop.DBus.Properties",
        "Set",
        g_variant_new("(ssv)", "org.a11y.Status", "IsEnabled", g_variant_new_boolean(TRUE)),
        nullptr,
        G_DBUS_CALL_FLAGS_NONE,
        400,
        nullptr,
        &err
    );
    if (res) g_variant_unref(res);
    if (err) g_clear_error(&err);
    g_object_unref(bus);
}

/**
 * Inspects the active X11 window to determine whether XInput2 fallback typing is safe when AT-SPI2
 * has not reported a focus event for this window (e.g. Alacritty, Kitty, Sublime, JetBrains, or
 * KDE apps before bridge attach). Blocks fullscreen windows (games/video players) and known games.
 */
bool classifyActiveX11WindowForFallback(Display* dpy, Atom activeWinAtom, Atom wmStateAtom, Atom fullscreenAtom) {
    if (!dpy) return false;
    Window root = DefaultRootWindow(dpy);
    Atom actualType = 0;
    int actualFormat = 0;
    unsigned long nitems = 0, bytesAfter = 0;
    unsigned char* prop = nullptr;

    if (XGetWindowProperty(dpy, root, activeWinAtom, 0, 1, False, XA_WINDOW,
                           &actualType, &actualFormat, &nitems, &bytesAfter, &prop) != 0 || !prop || nitems == 0) {
        if (prop) XFree(prop);
        return false;
    }
    Window activeWin = *reinterpret_cast<Window*>(prop);
    XFree(prop);
    if (activeWin == 0 || activeWin == root) return false;

    // 1. Block any fullscreen window (Steam/Proton/Vulkan/OpenGL games & fullscreen video players)
    prop = nullptr;
    nitems = 0;
    if (XGetWindowProperty(dpy, activeWin, wmStateAtom, 0, 16, False, XA_ATOM,
                           &actualType, &actualFormat, &nitems, &bytesAfter, &prop) == 0 && prop) {
        auto* atoms = reinterpret_cast<Atom*>(prop);
        for (unsigned long i = 0; i < nitems; ++i) {
            if (atoms[i] == fullscreenAtom) {
                XFree(prop);
                return false;
            }
        }
        XFree(prop);
    }

    // 2. Inspect WM_CLASS to block games/players and allow known editors/terminals/browsers/chat apps
    XClassHint ch{};
    if (XGetClassHint(dpy, activeWin, &ch) == 0) {
        return false;
    }
    std::string combined = toLowerAscii(ch.res_name) + " " + toLowerAscii(ch.res_class);
    if (ch.res_name) XFree(ch.res_name);
    if (ch.res_class) XFree(ch.res_class);

    static const char* const kBlockedTokens[] = {
        "steam_app_", "gamescope", "wine", "proton", "lutris", "heroic",
        "minecraft", "retroarch", "sober", "roblox", "mpv", "vlc",
        "celluloid", "totem", "haruna", "kodi", "obs"
    };
    if (containsAnyToken(combined, kBlockedTokens, sizeof(kBlockedTokens) / sizeof(kBlockedTokens[0]))) {
        return false;
    }

    static const char* const kAllowedTextApps[] = {
        "wpmpill", "konsole", "kate", "kwrite", "yakuake", "kdevelop",
        "alacritty", "kitty", "wezterm", "foot", "ghostty", "gnome-terminal",
        "xfce4-terminal", "terminator", "tilix", "xterm", "urxvt", "st-256color",
        "code", "vscodium", "cursor", "zed", "sublime_text", "jetbrains",
        "idea", "pycharm", "clion", "webstorm", "neovide", "emacs", "gvim",
        "obsidian", "notion", "logseq", "firefox", "librewolf", "waterfox",
        "zen", "brave", "chromium", "google-chrome", "chrome", "vivaldi",
        "opera", "epiphany", "falkon", "discord", "vesktop", "armcord",
        "telegram", "slack", "element", "signal", "thunderbird", "libreoffice",
        "soffice", "abiword", "gedit", "mousepad", "featherpad", "leafpad"
    };
    return containsAnyToken(combined, kAllowedTextApps, sizeof(kAllowedTextApps) / sizeof(kAllowedTextApps[0]));
}

bool classifyKeySym(KeySym ks, KeyKind& outKind, bool& isBackspace) {
    isBackspace = false;
    outKind = KeyKind::WordChar;

    if (ks == NoSymbol) return false;
    if (ks == XK_BackSpace) {
        isBackspace = true;
        return false;
    }
    if (ks == XK_Return || ks == XK_KP_Enter) {
        outKind = KeyKind::SentenceEnd;
        return true;
    }
    if (ks == XK_period || ks == XK_exclam || ks == XK_question || ks == XK_KP_Decimal) {
        outKind = KeyKind::SentenceEnd;
        return true;
    }
    if (ks == XK_space || ks == XK_comma || ks == XK_semicolon || ks == XK_colon || ks == XK_Tab) {
        outKind = KeyKind::WordDelimiter;
        return true;
    }

    if ((ks >= 0x0021 && ks <= 0x007E) || (ks >= 0x00A0 && ks <= 0x00FF) || (ks >= 0x01000020 && ks <= 0x0110FFFF)) {
        outKind = KeyKind::WordChar;
        return true;
    }
    if (ks >= XK_KP_0 && ks <= XK_KP_9) {
        outKind = KeyKind::WordChar;
        return true;
    }
    return false;
}

bool isPasswordAccessible(AtspiAccessible* acc) {
    if (!acc) return false;
    GError* err = nullptr;
    AtspiRole role = atspi_accessible_get_role(acc, &err);
    if (err) {
        g_clear_error(&err);
        return false;
    }
    return role == ATSPI_ROLE_PASSWORD_TEXT;
}

bool isEditableTextAccessible(AtspiAccessible* acc) {
    if (!acc) return false;
    GError* err = nullptr;
    AtspiRole role = atspi_accessible_get_role(acc, &err);
    if (err) g_clear_error(&err);

    if (role == ATSPI_ROLE_ENTRY ||
        role == ATSPI_ROLE_TERMINAL ||
        role == ATSPI_ROLE_PASSWORD_TEXT ||
        role == ATSPI_ROLE_AUTOCOMPLETE ||
        role == ATSPI_ROLE_SPIN_BUTTON) {
        return true;
    }

    AtspiStateSet* states = atspi_accessible_get_state_set(acc);
    bool editable = false;
    bool readOnly = false;
    if (states) {
        editable = atspi_state_set_contains(states, ATSPI_STATE_EDITABLE) != FALSE;
        readOnly = atspi_state_set_contains(states, ATSPI_STATE_READ_ONLY) != FALSE;
        g_object_unref(states);
    }
    if (readOnly) return false;
    if (editable) return true;

    // Qt/KDE (Kate, QPlainTextEdit, QTextEdit) and Chromium/Brave/Electron editable inputs
    if (role == ATSPI_ROLE_TEXT || role == ATSPI_ROLE_COMBO_BOX) {
        return true;
    }
    if (AtspiEditableText* et = atspi_accessible_get_editable_text_iface(acc)) {
        g_object_unref(et);
        return true;
    }
    return false;
}

void onAtSpiCaretMoved(AtspiEvent* event, void* userData) {
    auto* engine = static_cast<InputCaretEngine*>(userData);
    if (engine && event && event->source) {
        engine->handleAtSpiCaretEvent(event->source, static_cast<long>(event->detail1));
    }
    if (event) g_boxed_free(ATSPI_TYPE_EVENT, event);
}

void onAtSpiTextInsert(AtspiEvent* event, void* userData) {
    auto* engine = static_cast<InputCaretEngine*>(userData);
    if (engine && event && event->source) {
        const char* inserted = nullptr;
        if (G_VALUE_HOLDS_STRING(&event->any_data)) {
            inserted = g_value_get_string(&event->any_data);
        }
        engine->handleAtSpiTextEvent(
            event->source,
            true,
            static_cast<long>(event->detail1),
            static_cast<long>(event->detail2),
            inserted
        );
    }
    if (event) g_boxed_free(ATSPI_TYPE_EVENT, event);
}

void onAtSpiTextDelete(AtspiEvent* event, void* userData) {
    auto* engine = static_cast<InputCaretEngine*>(userData);
    if (engine && event && event->source) {
        engine->handleAtSpiTextEvent(
            event->source,
            false,
            static_cast<long>(event->detail1),
            static_cast<long>(event->detail2),
            nullptr
        );
    }
    if (event) g_boxed_free(ATSPI_TYPE_EVENT, event);
}

void onAtSpiFocusChanged(AtspiEvent* event, void* userData) {
    auto* engine = static_cast<InputCaretEngine*>(userData);
    if (engine && event && event->source) {
        engine->handleAtSpiFocusEvent(event->source, event->detail1 != 0);
    }
    if (event) g_boxed_free(ATSPI_TYPE_EVENT, event);
}

}  // namespace

InputCaretEngine::InputCaretEngine(AppSettings& settings, WpmTracker& tracker)
    : settings_(settings), tracker_(tracker), waylandSession_(detectWaylandSession()) {}

InputCaretEngine::~InputCaretEngine() {
    stop();
}

void InputCaretEngine::start() {
    if (running_.exchange(true)) return;

    if (::pipe(wakePipe_) == 0) {
        ::fcntl(wakePipe_[0], F_SETFL, O_NONBLOCK);
        ::fcntl(wakePipe_[1], F_SETFL, O_NONBLOCK);
    }

    xinputThread_ = std::thread(&InputCaretEngine::runXInputLoop, this);
    startAtSpi();
}

void InputCaretEngine::stop() {
    if (!running_.exchange(false)) return;

    if (wakePipe_[1] >= 0) {
        char b = 1;
        ssize_t ignored = ::write(wakePipe_[1], &b, 1);
        (void)ignored;
    }
    if (xinputThread_.joinable()) {
        xinputThread_.join();
    }
    if (wakePipe_[0] >= 0) {
        ::close(wakePipe_[0]);
        wakePipe_[0] = -1;
    }
    if (wakePipe_[1] >= 0) {
        ::close(wakePipe_[1]);
        wakePipe_[1] = -1;
    }

    stopAtSpi();
}

void InputCaretEngine::notifyLocalTestKey(KeyKind kind, bool isBackspace, const CaretRect& anchorRect) {
    if (settings_.paused) return;
    focusedIsPassword_.store(false, std::memory_order_relaxed);
    focusedIsTextInput_.store(true, std::memory_order_relaxed);
    atspiConfirmedForWindow_.store(true, std::memory_order_relaxed);

    if (anchorRect.valid) {
        const double now = WpmTracker::nowSeconds();
        std::lock_guard<std::mutex> lock(caretMutex_);
        latestCaret_ = anchorRect;
        lastExactCaretTime_ = now;
        lastAnyCaretTime_ = now;
    }

    if (isBackspace) {
        tracker_.recordBackspace(EventSource::AtSpi);
    } else {
        tracker_.recordKeyEvent(kind, EventSource::AtSpi);
    }
}

void InputCaretEngine::runXInputLoop() {
    Display* dpy = XOpenDisplay(nullptr);
    if (!dpy) {
        xinputActive_.store(false, std::memory_order_relaxed);
        return;
    }
    XSetErrorHandler(ignoreX11Errors);

    int xiOpcode = 0, eventBase = 0, errorBase = 0;
    if (!XQueryExtension(dpy, "XInputExtension", &xiOpcode, &eventBase, &errorBase)) {
        XCloseDisplay(dpy);
        xinputActive_.store(false, std::memory_order_relaxed);
        return;
    }

    int major = 2, minor = 0;
    if (XIQueryVersion(dpy, &major, &minor) != 0) {
        XCloseDisplay(dpy);
        xinputActive_.store(false, std::memory_order_relaxed);
        return;
    }

    unsigned char maskBytes[XIMaskLen(XI_LASTEVENT)]{};
    XIEventMask evMask{};
    evMask.deviceid = XIAllMasterDevices;
    evMask.mask_len = sizeof(maskBytes);
    evMask.mask = maskBytes;
    XISetMask(maskBytes, XI_RawKeyPress);
    XISetMask(maskBytes, XI_RawKeyRelease);

    XISelectEvents(dpy, DefaultRootWindow(dpy), &evMask, 1);
    XSelectInput(dpy, DefaultRootWindow(dpy), PropertyChangeMask);
    Atom activeWinAtom = XInternAtom(dpy, "_NET_ACTIVE_WINDOW", False);
    Atom wmStateAtom = XInternAtom(dpy, "_NET_WM_STATE", False);
    Atom fullscreenAtom = XInternAtom(dpy, "_NET_WM_STATE_FULLSCREEN", False);
    XFlush(dpy);

    // Classify whichever window is already active at startup
    x11WindowAllowsFallback_.store(
        classifyActiveX11WindowForFallback(dpy, activeWinAtom, wmStateAtom, fullscreenAtom),
        std::memory_order_relaxed
    );
    xinputActive_.store(true, std::memory_order_relaxed);

    double keyDownAt[256]{};
    const int xfd = ConnectionNumber(dpy);

    while (running_.load(std::memory_order_relaxed)) {
        while (XPending(dpy) > 0) {
            XEvent ev{};
            XNextEvent(dpy, &ev);

            // Real-time window switch detection (catches alt-tabbing into games immediately)
            if (ev.type == PropertyNotify && ev.xproperty.atom == activeWinAtom) {
                atspiConfirmedForWindow_.store(false, std::memory_order_relaxed);
                x11WindowAllowsFallback_.store(
                    classifyActiveX11WindowForFallback(dpy, activeWinAtom, wmStateAtom, fullscreenAtom),
                    std::memory_order_relaxed
                );
                if (focusedIsTextInput_.exchange(false, std::memory_order_relaxed)) {
                    tracker_.reset();
                    std::lock_guard<std::mutex> lock(caretMutex_);
                    latestCaret_.valid = false;
                }
                continue;
            }

            if (ev.xcookie.type != GenericEvent || ev.xcookie.extension != xiOpcode) {
                continue;
            }
            if (!XGetEventData(dpy, &ev.xcookie)) {
                continue;
            }

            const int evType = ev.xcookie.evtype;
            auto* raw = static_cast<XIRawEvent*>(ev.xcookie.data);
            const unsigned int kc = static_cast<unsigned int>(raw->detail);

            if (evType == XI_RawKeyRelease) {
                if (kc < 256) keyDownAt[kc] = 0.0;
            } else if (evType == XI_RawKeyPress && !settings_.paused) {
                bool allowed = focusedIsTextInput_.load(std::memory_order_relaxed);
                if (!allowed &&
                    !atspiConfirmedForWindow_.load(std::memory_order_relaxed) &&
                    x11WindowAllowsFallback_.load(std::memory_order_relaxed)) {
                    // Non-AT-SPI editor/terminal/browser (not fullscreen, not a game)
                    allowed = true;
                    focusedIsTextInput_.store(true, std::memory_order_relaxed);
                }

                if (!allowed) {
                    XFreeEventData(dpy, &ev.xcookie);
                    continue;
                }

                XkbStateRec xkbState{};
                XkbGetState(dpy, XkbUseCoreKbd, &xkbState);
                const unsigned int mods = xkbState.mods;
                const bool shortcutHeld = (mods & (ControlMask | Mod1Mask | Mod4Mask)) != 0;

                if (!shortcutHeld) {
                    const double now = WpmTracker::nowSeconds() + 1.0;
                    bool isFirstPress = true;
                    if (kc < 256) {
                        const double prev = keyDownAt[kc];
                        isFirstPress = (prev <= 0.0) || ((now - prev) > kRepeatStaleSeconds);
                        keyDownAt[kc] = now;
                    }

                    if (isFirstPress) {
                        const int shiftLevel = (mods & ShiftMask) ? 1 : 0;
                        KeySym ks = XkbKeycodeToKeysym(dpy, static_cast<KeyCode>(kc), 0, shiftLevel);
                        KeyKind kind = KeyKind::WordChar;
                        bool isBackspace = false;
                        if (classifyKeySym(ks, kind, isBackspace)) {
                            tracker_.recordKeyEvent(kind, EventSource::XInput);
                        } else if (isBackspace) {
                            tracker_.recordBackspace(EventSource::XInput);
                        }
                    }
                }
            }

            XFreeEventData(dpy, &ev.xcookie);
        }

        struct pollfd fds[2]{};
        fds[0].fd = xfd;
        fds[0].events = POLLIN;
        fds[1].fd = wakePipe_[0];
        fds[1].events = POLLIN;
        ::poll(fds, wakePipe_[0] >= 0 ? 2 : 1, -1);
    }

    xinputActive_.store(false, std::memory_order_relaxed);
    XCloseDisplay(dpy);
}

void InputCaretEngine::startAtSpi() {
    // Auto-enable desktop accessibility bus (essential on KDE Plasma 5/6 Wayland & X11!)
    enableDesktopAccessibilityBus();

    const int status = atspi_init();
    if (status == 2) {
        atspiActive_.store(false, std::memory_order_relaxed);
        return;
    }

    atspi_set_timeout(120, 120);

    const char* events[4] = {
        "object:text-caret-moved",
        "object:text-changed:insert",
        "object:text-changed:delete",
        "object:state-changed:focused"
    };
    AtspiEventListenerCB cbs[4] = {
        onAtSpiCaretMoved,
        onAtSpiTextInsert,
        onAtSpiTextDelete,
        onAtSpiFocusChanged
    };

    bool anyOk = false;
    for (int i = 0; i < 4; ++i) {
        AtspiEventListener* l = atspi_event_listener_new(cbs[i], this, nullptr);
        GError* err = nullptr;
        if (atspi_event_listener_register(l, events[i], &err)) {
            atspiListeners_[i] = l;
            anyOk = true;
        } else {
            if (err) g_clear_error(&err);
            g_object_unref(l);
        }
    }
    atspiActive_.store(anyOk, std::memory_order_relaxed);
}

void InputCaretEngine::stopAtSpi() {
    if (pendingTimerId_ != 0) {
        g_source_remove(pendingTimerId_);
        pendingTimerId_ = 0;
    }
    if (pendingAccessible_) {
        g_object_unref(static_cast<GObject*>(pendingAccessible_));
        pendingAccessible_ = nullptr;
    }

    const char* events[4] = {
        "object:text-caret-moved",
        "object:text-changed:insert",
        "object:text-changed:delete",
        "object:state-changed:focused"
    };
    for (int i = 0; i < 4; ++i) {
        if (atspiListeners_[i]) {
            auto* l = static_cast<AtspiEventListener*>(atspiListeners_[i]);
            GError* err = nullptr;
            atspi_event_listener_deregister(l, events[i], &err);
            if (err) g_clear_error(&err);
            g_object_unref(l);
            atspiListeners_[i] = nullptr;
        }
    }
    atspiActive_.store(false, std::memory_order_relaxed);
}

void InputCaretEngine::handleAtSpiFocusEvent(void* accessibleSource, bool focused) {
    if (!focused || !accessibleSource) return;
    auto* acc = static_cast<AtspiAccessible*>(accessibleSource);
    const bool isPwd = isPasswordAccessible(acc);
    const bool editable = isEditableTextAccessible(acc);
    atspiConfirmedForWindow_.store(true, std::memory_order_relaxed);
    focusedIsPassword_.store(isPwd, std::memory_order_relaxed);
    const bool wasText = focusedIsTextInput_.exchange(editable, std::memory_order_relaxed);
    if (!editable) {
        if (wasText) tracker_.reset();
        std::lock_guard<std::mutex> lock(caretMutex_);
        latestCaret_.valid = false;
        return;
    }
    if (!isPwd) {
        scheduleAtSpiCaretRefresh(accessibleSource, -1);
    }
}

void InputCaretEngine::handleAtSpiCaretEvent(void* accessibleSource, long caretOffset) {
    if (!accessibleSource) return;
    auto* acc = static_cast<AtspiAccessible*>(accessibleSource);
    const bool isPwd = isPasswordAccessible(acc);
    const bool editable = isEditableTextAccessible(acc);
    focusedIsPassword_.store(isPwd, std::memory_order_relaxed);
    if (!editable) return;
    atspiConfirmedForWindow_.store(true, std::memory_order_relaxed);
    focusedIsTextInput_.store(true, std::memory_order_relaxed);
    if (isPwd) return;
    scheduleAtSpiCaretRefresh(accessibleSource, caretOffset);
}

void InputCaretEngine::handleAtSpiTextEvent(
    void* accessibleSource,
    bool isInsert,
    long detailStart,
    long detailLen,
    const char* insertedText
) {
    if (!accessibleSource) return;
    auto* acc = static_cast<AtspiAccessible*>(accessibleSource);
    const bool isPwd = isPasswordAccessible(acc);
    const bool editable = isEditableTextAccessible(acc);
    focusedIsPassword_.store(isPwd, std::memory_order_relaxed);
    if (!editable) return;
    atspiConfirmedForWindow_.store(true, std::memory_order_relaxed);
    focusedIsTextInput_.store(true, std::memory_order_relaxed);
    if (isPwd) return;

    // Feed anonymous rhythm into WpmTracker (powers native Wayland apps like Brave/Kate/Konsole
    // where XInput2 doesn't fire; WpmTracker deduplicates within 32ms when XInput2 already fired).
    if (!settings_.paused) {
        if (isInsert && detailLen > 0 && detailLen <= 4) {
            KeyKind kind = KeyKind::WordChar;
            if (insertedText && insertedText[0] != '\0') {
                const size_t len = std::strlen(insertedText);
                const char last = insertedText[len - 1];
                if (last == '\n' || last == '\r' || last == '.' || last == '!' || last == '?') {
                    kind = KeyKind::SentenceEnd;
                } else if (last == ' ' || last == '\t' || last == ',' || last == ';' || last == ':') {
                    kind = KeyKind::WordDelimiter;
                }
            }
            tracker_.recordKeyEvent(kind, EventSource::AtSpi);
        } else if (!isInsert && detailLen > 0 && detailLen <= 2) {
            tracker_.recordBackspace(EventSource::AtSpi);
        }
    }

    const long hint = isInsert ? (detailStart + detailLen) : detailStart;
    scheduleAtSpiCaretRefresh(accessibleSource, hint);
}

void InputCaretEngine::scheduleAtSpiCaretRefresh(void* accessibleSource, long caretHint) {
    if (!accessibleSource) return;
    if (pendingAccessible_) {
        g_object_unref(static_cast<GObject*>(pendingAccessible_));
    }
    pendingAccessible_ = g_object_ref(static_cast<GObject*>(accessibleSource));
    pendingCaretHint_ = caretHint;

    if (pendingTimerId_ == 0) {
        pendingTimerId_ = g_timeout_add(
            10,
            [](gpointer data) -> gboolean {
                auto* self = static_cast<InputCaretEngine*>(data);
                self->pendingTimerId_ = 0;
                self->performAtSpiCaretQuery();
                return G_SOURCE_REMOVE;
            },
            this
        );
    }
}

void InputCaretEngine::performAtSpiCaretQuery() {
    if (!pendingAccessible_) return;
    auto* acc = static_cast<AtspiAccessible*>(pendingAccessible_);
    const long hint = pendingCaretHint_;
    pendingAccessible_ = nullptr;
    pendingCaretHint_ = -1;

    GError* err = nullptr;
    CaretRect compBox{};
    if (AtspiComponent* comp = atspi_accessible_get_component_iface(acc)) {
        AtspiRect* r = atspi_component_get_extents(comp, ATSPI_COORD_TYPE_SCREEN, &err);
        if (err) g_clear_error(&err);
        if (r) {
            // Reject (0, 0) dummy coordinates returned by native Wayland clients that hide global window origins
            const bool nonOrigin = !(r->x == 0 && r->y == 0);
            if (nonOrigin && r->width >= 16 && r->height >= 12 && r->x > -4000 && r->y > -4000) {
                compBox = {
                    static_cast<double>(r->x),
                    static_cast<double>(r->y),
                    static_cast<double>(r->width),
                    static_cast<double>(r->height),
                    true,
                    false
                };
            }
            g_free(r);
        }
        g_object_unref(comp);
    }

    CaretRect exact{};
    if (AtspiText* txt = atspi_accessible_get_text_iface(acc)) {
        long caret = hint;
        gint queried = atspi_text_get_caret_offset(txt, &err);
        if (err) {
            g_clear_error(&err);
        } else if (queried >= 0) {
            caret = queried;
        }

        auto tryCharRect = [&](long idx, bool useRightEdge) -> bool {
            if (idx < 0) return false;
            GError* e2 = nullptr;
            AtspiRect* cr = atspi_text_get_character_extents(txt, static_cast<gint>(idx), ATSPI_COORD_TYPE_SCREEN, &e2);
            if (e2) g_clear_error(&e2);
            if (!cr) return false;

            const bool sane = cr->height >= 6 && cr->height <= 260 &&
                !(cr->x == 0 && cr->y == 0) &&
                cr->x > -4000 && cr->y > -4000 && cr->x < 16000 && cr->y < 16000;

            bool withinComp = true;
            if (sane && compBox.valid) {
                const double margin = 64.0;
                withinComp = (cr->x >= compBox.x - margin) &&
                    (cr->x <= compBox.x + compBox.width + margin) &&
                    (cr->y >= compBox.y - margin) &&
                    (cr->y <= compBox.y + compBox.height + margin);
            }

            bool ok = false;
            if (sane && withinComp) {
                const double cx = useRightEdge
                    ? static_cast<double>(cr->x + std::max(0, cr->width))
                    : static_cast<double>(cr->x);
                exact = {cx, static_cast<double>(cr->y), 2.0, static_cast<double>(cr->height), true, true};
                ok = true;
            }
            g_free(cr);
            return ok;
        };

        if (caret > 0) {
            if (!tryCharRect(caret - 1, true)) {
                tryCharRect(caret, false);
            }
        } else if (caret == 0) {
            tryCharRect(0, false);
        }
        g_object_unref(txt);
    }

    g_object_unref(acc);

    const double now = WpmTracker::nowSeconds();
    std::lock_guard<std::mutex> lock(caretMutex_);
    if (exact.valid) {
        latestCaret_ = exact;
        lastExactCaretTime_ = now;
        lastAnyCaretTime_ = now;
    } else if (compBox.valid) {
        if ((now - lastExactCaretTime_) < kExactCaretLockSeconds && latestCaret_.valid && latestCaret_.isExactCaret) {
            return;
        }
        const double estX = std::clamp(compBox.x + 18.0, compBox.x + 8.0, compBox.x + std::max(8.0, compBox.width - 18.0));
        const double estY = compBox.height <= 56.0
            ? compBox.y + (compBox.height - 20.0) * 0.5
            : compBox.y + 12.0;
        latestCaret_ = {estX, estY, 2.0, 20.0, true, false};
        lastAnyCaretTime_ = now;
    }
}

CaretRect InputCaretEngine::resolveAnchor(bool allowMouseFallback) {
    if (!focusedIsTextInput_.load(std::memory_order_relaxed)) {
        return {};
    }

    const double now = WpmTracker::nowSeconds();
    {
        std::lock_guard<std::mutex> lock(caretMutex_);
        if (latestCaret_.valid && (now - lastAnyCaretTime_) < kCaretFreshSeconds) {
            return latestCaret_;
        }
    }

    // Mouse fallback ONLY when confirmed inside an editable text field and pointer coordinates are non-zero
    GdkDisplay* display = gdk_display_get_default();
    if (allowMouseFallback && display) {
        GdkSeat* seat = gdk_display_get_default_seat(display);
        GdkDevice* pointer = seat ? gdk_seat_get_pointer(seat) : nullptr;
        if (pointer) {
            gint px = 0, py = 0;
            gdk_device_get_position(pointer, nullptr, &px, &py);
            if (!(px == 0 && py == 0)) {
                return {static_cast<double>(px), static_cast<double>(py), 2.0, 20.0, true, false};
            }
        }
    }

    // Wayland safety net: when user IS confirmed typing in a real text field (AT-SPI2 text event)
    // but Wayland omits global window/caret/pointer coordinates, float cleanly near bottom-center
    // of the primary monitor so the pill stays visible instead of vanishing silently.
    if (display) {
        GdkMonitor* mon = gdk_display_get_primary_monitor(display);
        if (!mon) mon = gdk_display_get_monitor(display, 0);
        if (mon) {
            GdkRectangle work{};
            gdk_monitor_get_workarea(mon, &work);
            return {
                static_cast<double>(work.x + work.width / 2),
                static_cast<double>(work.y + std::max(48, work.height - 96)),
                2.0,
                20.0,
                true,
                false
            };
        }
    }
    return {};
}

}  // namespace wpmpill
