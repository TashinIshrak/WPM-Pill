#include "settings_window.hpp"
#include "font_library.hpp"
#include "pill_renderer.hpp"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <iomanip>
#include <pango/pangocairo.h>
#include <sstream>

namespace wpmpill {

namespace {

std::string toLowerStr(const std::string& s) {
    std::string out = s;
    std::transform(out.begin(), out.end(), out.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return out;
}

std::string fmtInt(double v, const char* suffix) {
    return std::to_string(static_cast<int>(std::lround(v))) + suffix;
}

std::string fmtDec(double v, int digits, const char* suffix) {
    std::ostringstream os;
    os << std::fixed << std::setprecision(digits) << v << suffix;
    return os.str();
}

GdkRGBA toGdkRgba(const RgbColor& c) {
    return GdkRGBA{c.r / 255.0, c.g / 255.0, c.b / 255.0, 1.0};
}

RgbColor fromGdkRgba(const GdkRGBA& g) {
    return RgbColor(
        static_cast<uint8_t>(std::clamp(std::lround(g.red * 255.0), 0L, 255L)),
        static_cast<uint8_t>(std::clamp(std::lround(g.green * 255.0), 0L, 255L)),
        static_cast<uint8_t>(std::clamp(std::lround(g.blue * 255.0), 0L, 255L))
    );
}

const char* kThemeCss = R"CSS(
window.wpm-root {
    background-color: #141415;
    color: #EDEDED;
    font-family: "DM Sans", "Inter", "Ubuntu", "Cantarell", sans-serif;
    font-size: 13px;
}
.wpm-sidebar {
    background-color: #111112;
    border-right: 1px solid rgba(237, 237, 237, 0.08);
    padding: 18px 14px 16px 14px;
}
.wpm-brand-link {
    background: transparent;
    border: none;
    box-shadow: none;
    color: #A1A1A6;
    font-size: 12px;
    padding: 2px 0px;
}
.wpm-brand-link:hover {
    color: #E2A44D;
}
.wpm-nav-btn {
    background: transparent;
    border: 1px solid transparent;
    border-radius: 8px;
    color: #A1A1A6;
    padding: 8px 12px;
    font-size: 13px;
    font-weight: 500;
    box-shadow: none;
}
.wpm-nav-btn:hover {
    background-color: rgba(237, 237, 237, 0.05);
    color: #EDEDED;
}
.wpm-nav-btn.active {
    background-color: #1F1F22;
    border-color: rgba(226, 164, 77, 0.35);
    color: #EDEDED;
}
.wpm-action-btn {
    background-color: #1B1B1E;
    border: 1px solid rgba(237, 237, 237, 0.10);
    border-radius: 8px;
    color: #EDEDED;
    padding: 7px 10px;
    font-size: 12px;
    font-weight: 500;
    box-shadow: none;
}
.wpm-action-btn:hover {
    background-color: #242428;
    border-color: rgba(226, 164, 77, 0.40);
}
.wpm-update-btn {
    background-color: #251F16;
    border: 1px solid rgba(226, 164, 77, 0.58);
    border-radius: 8px;
    color: #F4C472;
    padding: 8px 10px;
    font-size: 12px;
    font-weight: 600;
    box-shadow: none;
}
.wpm-update-btn:hover {
    background-color: #30271B;
    border-color: #E2A44D;
    color: #FCE2AC;
}
.wpm-creator-card {
    background-color: #161618;
    border: 1px solid rgba(237, 237, 237, 0.08);
    border-radius: 10px;
    padding: 10px 10px;
}
.wpm-creator-title {
    color: #EDEDED;
    font-size: 11.5px;
    font-weight: 600;
}
.wpm-creator-sub {
    color: #85858B;
    font-size: 10.5px;
}
.wpm-social-btn {
    background-color: #1D1D20;
    border: 1px solid rgba(237, 237, 237, 0.08);
    border-radius: 6px;
    color: #C4C4CA;
    padding: 3px 7px;
    font-size: 10.5px;
    box-shadow: none;
}
.wpm-social-btn:hover {
    border-color: rgba(226, 164, 77, 0.55);
    color: #E2A44D;
}
.wpm-stage-wrap {
    background-color: #18181A;
    border-bottom: 1px solid rgba(237, 237, 237, 0.08);
    padding: 14px 20px 12px 20px;
}
.wpm-seg-btn {
    background-color: #1E1E21;
    border: 1px solid rgba(237, 237, 237, 0.09);
    border-radius: 7px;
    color: #A1A1A6;
    padding: 4px 11px;
    font-size: 12px;
    box-shadow: none;
}
.wpm-seg-btn.active {
    background-color: #27221B;
    border-color: rgba(226, 164, 77, 0.60);
    color: #F4C472;
}
.wpm-card {
    background-color: #19191B;
    border: 1px solid rgba(237, 237, 237, 0.08);
    border-radius: 12px;
    padding: 14px 16px;
}
.wpm-card-title {
    color: #EDEDED;
    font-size: 13.5px;
    font-weight: 600;
    margin-bottom: 6px;
}
.wpm-row-label {
    color: #D8D8DE;
    font-size: 12.5px;
}
.wpm-row-sub {
    color: #85858B;
    font-size: 11px;
}
.wpm-row-val {
    color: #A1A1A6;
    font-family: monospace;
    font-size: 11.5px;
}
.wpm-stat-val-accent {
    color: #E2A44D;
    font-family: monospace;
    font-size: 28px;
    font-weight: 700;
}
.wpm-stat-val-primary {
    color: #EDEDED;
    font-family: monospace;
    font-size: 28px;
    font-weight: 700;
}
.wpm-hist-row {
    border-top: 1px solid rgba(237, 237, 237, 0.06);
    padding-top: 8px;
    padding-bottom: 4px;
}
.wpm-hist-val-today {
    color: #E2A44D;
    font-family: monospace;
    font-size: 12px;
}
.wpm-hist-val {
    color: #A1A1A6;
    font-family: monospace;
    font-size: 12px;
}
.wpm-sidebar-sep {
    background-color: rgba(237, 237, 237, 0.08);
    min-height: 1px;
    margin: 8px 4px 6px 4px;
}
.wpm-sidebar-section {
    color: #85858B;
    font-size: 11px;
    padding: 2px 10px 2px 10px;
}
.wpm-preset-btn {
    background-color: #202023;
    border: 1px solid rgba(237, 237, 237, 0.12);
    border-radius: 999px;
    color: #EDEDED;
    padding: 5px 13px;
    font-size: 12px;
    font-weight: 500;
    box-shadow: none;
}
.wpm-preset-btn:hover {
    border-color: #E2A44D;
    color: #F4C472;
}
entry.wpm-entry {
    background-color: #131315;
    color: #EDEDED;
    border: 1px solid rgba(237, 237, 237, 0.11);
    border-radius: 8px;
    padding: 6px 10px;
    caret-color: #E2A44D;
}
entry.wpm-entry:focus {
    border-color: rgba(226, 164, 77, 0.65);
}
scale.wpm-scale trough {
    background-color: #2A2A2E;
    min-height: 4px;
    border-radius: 999px;
}
scale.wpm-scale highlight {
    background-color: #E2A44D;
    border-radius: 999px;
}
scale.wpm-scale slider {
    background-color: #EDEDED;
    border: none;
    border-radius: 999px;
    min-width: 14px;
    min-height: 14px;
    margin: -5px 0px;
    box-shadow: none;
}
switch.wpm-switch {
    background-color: #2A2A2E;
    border-radius: 999px;
    border: 1px solid rgba(237, 237, 237, 0.10);
}
switch.wpm-switch:checked {
    background-color: #E2A44D;
    border-color: #E2A44D;
}
switch.wpm-switch slider {
    background-color: #EDEDED;
    border-radius: 999px;
    min-width: 16px;
    min-height: 16px;
}
combobox button {
    background-color: #141416;
    color: #EDEDED;
    border: 1px solid rgba(237, 237, 237, 0.12);
    border-radius: 8px;
    padding: 4px 10px;
    box-shadow: none;
}
list.wpm-font-list {
    background-color: #131315;
    color: #EDEDED;
}
list.wpm-font-list row {
    padding: 5px 10px;
}
list.wpm-font-list row:selected {
    background-color: #2A2319;
    color: #F4C472;
}
)CSS";

}  // namespace

SettingsWindow::SettingsWindow(
    GtkApplication* app,
    AppSettings& settings,
    DailyStats& stats,
    AutoUpdater& updater,
    WpmTracker& tracker,
    InputCaretEngine& input,
    std::function<void()> onClosed,
    std::function<void(bool)> onPauseToggled,
    std::function<void()> onExitRequested
)
    : app_(app),
      settings_(settings),
      stats_(stats),
      updater_(updater),
      tracker_(tracker),
      input_(input),
      onClosed_(std::move(onClosed)),
      onPauseToggled_(std::move(onPauseToggled)),
      onExitRequested_(std::move(onExitRequested)) {
    installThemeCss();
    buildUi();
}

SettingsWindow::~SettingsWindow() {
    if (stageTimerId_ != 0) {
        g_source_remove(stageTimerId_);
        stageTimerId_ = 0;
    }
    if (window_) {
        GtkWidget* w = window_;
        window_ = nullptr;
        gtk_widget_destroy(w);
    }
    for (auto* cb : callbacks_) {
        delete cb;
    }
    callbacks_.clear();
    FontLibrary::releaseSystemFontCache();
}

void SettingsWindow::installThemeCss() {
    static bool installed = false;
    if (installed) return;
    installed = true;

    GtkCssProvider* provider = gtk_css_provider_new();
    gtk_css_provider_load_from_data(provider, kThemeCss, -1, nullptr);
    GdkScreen* screen = gdk_screen_get_default();
    if (screen) {
        gtk_style_context_add_provider_for_screen(
            screen,
            GTK_STYLE_PROVIDER(provider),
            GTK_STYLE_PROVIDER_PRIORITY_APPLICATION
        );
    }
    g_object_unref(provider);
}

void SettingsWindow::present() {
    if (!window_) return;
    syncPauseLabel();
    gtk_widget_show_all(window_);
    syncUpdateUi();
    refreshStatsUi(true);
    gtk_window_present(GTK_WINDOW(window_));
}

void SettingsWindow::close() {
    if (window_) {
        gtk_widget_destroy(window_);
    }
}

void SettingsWindow::syncPauseLabel() {
    if (pauseBtn_) {
        gtk_button_set_label(GTK_BUTTON(pauseBtn_), settings_.paused ? "Resume pill" : "Pause pill");
    }
}

void SettingsWindow::syncUpdateUi() {
    const UpdateStatus st = updater_.status();
    const bool ready = (st == UpdateStatus::ReadyToRestart);
    const bool busy = (st == UpdateStatus::Checking || st == UpdateStatus::Downloading);
    const std::string tag = updater_.latestTag();
    const std::string msg = updater_.statusMessage();

    if (sidebarUpdateBtn_) {
        if (ready) {
            std::string label = "Updated · Click to restart";
            if (!tag.empty()) label = "Updated " + tag + " · Restart";
            gtk_button_set_label(GTK_BUTTON(sidebarUpdateBtn_), label.c_str());
            gtk_widget_set_tooltip_text(sidebarUpdateBtn_, "This app has been updated. Click to restart.");
            gtk_widget_show(sidebarUpdateBtn_);
        } else {
            gtk_widget_hide(sidebarUpdateBtn_);
        }
    }

    if (updateStatusLbl_) {
        gtk_label_set_text(GTK_LABEL(updateStatusLbl_), msg.c_str());
    }

    if (checkUpdateBtn_) {
        gtk_widget_set_sensitive(checkUpdateBtn_, !busy);
        GtkStyleContext* sc = gtk_widget_get_style_context(checkUpdateBtn_);
        if (ready) {
            gtk_button_set_label(GTK_BUTTON(checkUpdateBtn_), "Click to restart");
            gtk_style_context_remove_class(sc, "wpm-action-btn");
            gtk_style_context_add_class(sc, "wpm-update-btn");
        } else {
            gtk_button_set_label(GTK_BUTTON(checkUpdateBtn_), busy ? "Checking..." : "Check for update");
            gtk_style_context_remove_class(sc, "wpm-update-btn");
            gtk_style_context_add_class(sc, "wpm-action-btn");
        }
    }
}

void SettingsWindow::openUrl(const char* url) {
    if (!url) return;
    GError* err = nullptr;
    g_app_info_launch_default_for_uri(url, nullptr, &err);
    if (err) g_clear_error(&err);
}

void SettingsWindow::buildUi() {
    window_ = gtk_application_window_new(app_);
    gtk_window_set_title(GTK_WINDOW(window_), "WPM Pill");
    gtk_window_set_default_size(GTK_WINDOW(window_), 860, 650);
    gtk_window_set_position(GTK_WINDOW(window_), GTK_WIN_POS_CENTER);
    gtk_style_context_add_class(gtk_widget_get_style_context(window_), "wpm-root");

    g_signal_connect(
        window_,
        "destroy",
        G_CALLBACK(+[](GtkWidget*, gpointer data) {
            auto* self = static_cast<SettingsWindow*>(data);
            self->window_ = nullptr;
            if (self->stageTimerId_ != 0) {
                g_source_remove(self->stageTimerId_);
                self->stageTimerId_ = 0;
            }
            if (self->onClosed_) {
                auto cb = self->onClosed_;
                cb();
            }
        }),
        this
    );

    GtkWidget* rootHbox = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
    gtk_container_add(GTK_CONTAINER(window_), rootHbox);

    GtkWidget* sidebar = buildSidebar();
    gtk_widget_set_size_request(sidebar, 224, -1);
    gtk_box_pack_start(GTK_BOX(rootHbox), sidebar, FALSE, FALSE, 0);

    GtkWidget* rightVbox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_box_pack_start(GTK_BOX(rootHbox), rightVbox, TRUE, TRUE, 0);

    gtk_box_pack_start(GTK_BOX(rightVbox), buildStageArea(), FALSE, FALSE, 0);

    stack_ = gtk_stack_new();
    gtk_stack_set_transition_type(GTK_STACK(stack_), GTK_STACK_TRANSITION_TYPE_CROSSFADE);
    gtk_stack_set_transition_duration(GTK_STACK(stack_), 120);

    auto wrapScroll = [](GtkWidget* page) -> GtkWidget* {
        GtkWidget* sw = gtk_scrolled_window_new(nullptr, nullptr);
        gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(sw), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
        gtk_container_add(GTK_CONTAINER(sw), page);
        return sw;
    };

    gtk_stack_add_named(GTK_STACK(stack_), wrapScroll(buildStatsPage()), "stats");
    gtk_stack_add_named(GTK_STACK(stack_), wrapScroll(buildAppearancePage()), "appearance");
    gtk_stack_add_named(GTK_STACK(stack_), wrapScroll(buildShapeTypePage()), "shape");
    gtk_stack_add_named(GTK_STACK(stack_), wrapScroll(buildWpmTimingPage()), "wpm");
    gtk_stack_add_named(GTK_STACK(stack_), wrapScroll(buildPositionAppPage()), "position");
    gtk_stack_set_visible_child_name(GTK_STACK(stack_), "stats");

    gtk_box_pack_start(GTK_BOX(rightVbox), stack_, TRUE, TRUE, 0);

    // Light 30Hz preview stage refresh while Settings is open (stopped on close)
    lastStageTick_ = WpmTracker::nowSeconds();
    stageTimerId_ = g_timeout_add(
        33,
        [](gpointer data) -> gboolean {
            auto* self = static_cast<SettingsWindow*>(data);
            return self->tickStage() ? G_SOURCE_CONTINUE : G_SOURCE_REMOVE;
        },
        this
    );
}

GtkWidget* SettingsWindow::buildSidebar() {
    GtkWidget* box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
    gtk_style_context_add_class(gtk_widget_get_style_context(box), "wpm-sidebar");

    // Two-tone WPM Pill wordmark: WPM (#EDEDED) + Pill (#E2A44D)
    GtkWidget* titleLbl = gtk_label_new(nullptr);
    gtk_label_set_markup(
        GTK_LABEL(titleLbl),
        "<span size='18000' weight='600' foreground='#EDEDED'>WPM</span> "
        "<span size='18000' weight='600' foreground='#E2A44D'>Pill</span>"
    );
    gtk_widget_set_halign(titleLbl, GTK_ALIGN_START);
    gtk_box_pack_start(GTK_BOX(box), titleLbl, FALSE, FALSE, 0);

    // Top subtitle: TashinsMotion -> Facebook profile
    GtkWidget* brandBtn = gtk_button_new_with_label("TashinsMotion");
    gtk_widget_set_halign(brandBtn, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(brandBtn), "wpm-brand-link");
    g_signal_connect(
        brandBtn,
        "clicked",
        G_CALLBACK(+[](GtkButton*, gpointer data) {
            static_cast<SettingsWindow*>(data)->openUrl("https://www.facebook.com/tashinishrak/");
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(box), brandBtn, FALSE, FALSE, 0);

    GtkWidget* spacerTop = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_widget_set_size_request(spacerTop, -1, 10);
    gtk_box_pack_start(GTK_BOX(box), spacerTop, FALSE, FALSE, 0);

    const char* labels[5] = {"Daily stats", "Appearance", "Shape and type", "WPM and timing", "Position and app"};
    const char* ids[5] = {"stats", "appearance", "shape", "wpm", "position"};

    for (int i = 0; i < 5; ++i) {
        if (i == 1) {
            GtkWidget* sepLine = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
            gtk_style_context_add_class(gtk_widget_get_style_context(sepLine), "wpm-sidebar-sep");
            gtk_box_pack_start(GTK_BOX(box), sepLine, FALSE, FALSE, 0);

            GtkWidget* cfgLbl = gtk_label_new("Configure");
            gtk_widget_set_halign(cfgLbl, GTK_ALIGN_START);
            gtk_style_context_add_class(gtk_widget_get_style_context(cfgLbl), "wpm-sidebar-section");
            gtk_box_pack_start(GTK_BOX(box), cfgLbl, FALSE, FALSE, 0);
        }

        GtkWidget* btn = gtk_button_new_with_label(labels[i]);
        gtk_button_set_relief(GTK_BUTTON(btn), GTK_RELIEF_NONE);
        GtkWidget* lbl = gtk_bin_get_child(GTK_BIN(btn));
        if (lbl) gtk_widget_set_halign(lbl, GTK_ALIGN_START);
        gtk_style_context_add_class(gtk_widget_get_style_context(btn), "wpm-nav-btn");
        if (i == 0) gtk_style_context_add_class(gtk_widget_get_style_context(btn), "active");
        navButtons_[i] = btn;

        auto* cb = ownCallback([this, idx = i, pageId = std::string(ids[i])]() {
            for (int j = 0; j < 5; ++j) {
                GtkStyleContext* sc = gtk_widget_get_style_context(navButtons_[j]);
                if (j == idx) gtk_style_context_add_class(sc, "active");
                else gtk_style_context_remove_class(sc, "active");
            }
            gtk_stack_set_visible_child_name(GTK_STACK(stack_), pageId.c_str());
            if (idx == 0) refreshStatsUi(true);
        });
        g_signal_connect(
            btn,
            "clicked",
            G_CALLBACK(+[](GtkButton*, gpointer d) {
                static_cast<TypedCallback<std::function<void()>>*>(d)->fn();
            }),
            ownCallback(std::function<void()>([cb]() { cb->fn(); }))
        );
        gtk_box_pack_start(GTK_BOX(box), btn, FALSE, FALSE, 0);
    }

    // Flexible spacer pushing controls & creator card cleanly to bottom
    GtkWidget* flex = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_box_pack_start(GTK_BOX(box), flex, TRUE, TRUE, 0);

    // Clickable sidebar update banner (shown automatically once update is downloaded & verified)
    sidebarUpdateBtn_ = gtk_button_new_with_label("Updated · Click to restart");
    gtk_style_context_add_class(gtk_widget_get_style_context(sidebarUpdateBtn_), "wpm-update-btn");
    gtk_widget_set_no_show_all(sidebarUpdateBtn_, TRUE);
    g_signal_connect(
        sidebarUpdateBtn_,
        "clicked",
        G_CALLBACK(+[](GtkButton*, gpointer data) {
            auto* self = static_cast<SettingsWindow*>(data);
            self->updater_.applyUpdateAndRestart(self->onExitRequested_);
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(box), sidebarUpdateBtn_, FALSE, FALSE, 4);

    // Pause + Reset row
    GtkWidget* actRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
    pauseBtn_ = gtk_button_new_with_label(settings_.paused ? "Resume pill" : "Pause pill");
    gtk_style_context_add_class(gtk_widget_get_style_context(pauseBtn_), "wpm-action-btn");
    g_signal_connect(
        pauseBtn_,
        "clicked",
        G_CALLBACK(+[](GtkButton*, gpointer data) {
            auto* self = static_cast<SettingsWindow*>(data);
            const bool next = !self->settings_.paused;
            if (self->onPauseToggled_) self->onPauseToggled_(next);
            self->syncPauseLabel();
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(actRow), pauseBtn_, TRUE, TRUE, 0);

    GtkWidget* resetBtn = gtk_button_new_with_label("Reset");
    gtk_style_context_add_class(gtk_widget_get_style_context(resetBtn), "wpm-action-btn");
    g_signal_connect(
        resetBtn,
        "clicked",
        G_CALLBACK(+[](GtkButton*, gpointer data) {
            auto* self = static_cast<SettingsWindow*>(data);
            self->settings_.resetToDefaults();
            self->refreshAllControlsFromSettings();
            if (self->stageArea_) gtk_widget_queue_draw(self->stageArea_);
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(actRow), resetBtn, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(box), actRow, FALSE, FALSE, 4);

    // Creator card: Made by TashinsMotion + live version tag + all 5 social links
    GtkWidget* card = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
    gtk_style_context_add_class(gtk_widget_get_style_context(card), "wpm-creator-card");

    GtkWidget* cHead = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
    GtkWidget* cTitle = gtk_label_new("TashinsMotion");
    gtk_widget_set_halign(cTitle, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(cTitle), "wpm-creator-title");
    gtk_box_pack_start(GTK_BOX(cHead), cTitle, TRUE, TRUE, 0);

    GtkWidget* cVer = gtk_label_new(AutoUpdater::currentVersionTag().c_str());
    gtk_widget_set_halign(cVer, GTK_ALIGN_END);
    gtk_style_context_add_class(gtk_widget_get_style_context(cVer), "wpm-row-val");
    gtk_box_pack_start(GTK_BOX(cHead), cVer, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(card), cHead, FALSE, FALSE, 0);

    GtkWidget* cSub = gtk_label_new("linktr.ee/tashinsmotion");
    gtk_widget_set_halign(cSub, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(cSub), "wpm-creator-sub");
    gtk_box_pack_start(GTK_BOX(card), cSub, FALSE, FALSE, 0);

    GtkWidget* socialGrid = gtk_flow_box_new();
    gtk_flow_box_set_selection_mode(GTK_FLOW_BOX(socialGrid), GTK_SELECTION_NONE);
    gtk_flow_box_set_row_spacing(GTK_FLOW_BOX(socialGrid), 4);
    gtk_flow_box_set_column_spacing(GTK_FLOW_BOX(socialGrid), 4);
    gtk_flow_box_set_max_children_per_line(GTK_FLOW_BOX(socialGrid), 3);

    struct Social { const char* name; const char* url; };
    const Social socials[5] = {
        {"Linktree", "https://linktr.ee/tashinsmotion"},
        {"YouTube", "https://www.youtube.com/@tashinsmotion"},
        {"Instagram", "https://www.instagram.com/tashinsmotion"},
        {"Facebook", "https://www.facebook.com/tashinishrak/"},
        {"Website", "https://tashinsmotion.framer.website/"}
    };
    for (const auto& s : socials) {
        GtkWidget* sb = gtk_button_new_with_label(s.name);
        gtk_style_context_add_class(gtk_widget_get_style_context(sb), "wpm-social-btn");
        auto* cb = ownCallback(std::function<void()>([this, u = s.url]() { openUrl(u); }));
        g_signal_connect(
            sb,
            "clicked",
            G_CALLBACK(+[](GtkButton*, gpointer d) {
                static_cast<TypedCallback<std::function<void()>>*>(d)->fn();
            }),
            cb
        );
        gtk_flow_box_insert(GTK_FLOW_BOX(socialGrid), sb, -1);
    }
    gtk_box_pack_start(GTK_BOX(card), socialGrid, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(box), card, FALSE, FALSE, 0);

    return box;
}

GtkWidget* SettingsWindow::buildStageArea() {
    GtkWidget* wrap = gtk_box_new(GTK_ORIENTATION_VERTICAL, 10);
    gtk_style_context_add_class(gtk_widget_get_style_context(wrap), "wpm-stage-wrap");

    GtkWidget* topBar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    GtkWidget* lbl = gtk_label_new("Live preview stage");
    gtk_style_context_add_class(gtk_widget_get_style_context(lbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(topBar), lbl, FALSE, FALSE, 0);

    GtkWidget* sp = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
    gtk_box_pack_start(GTK_BOX(topBar), sp, TRUE, TRUE, 0);

    const char* modes[3] = {"Paper", "Code", "Glass"};
    for (int i = 0; i < 3; ++i) {
        GtkWidget* b = gtk_button_new_with_label(modes[i]);
        gtk_style_context_add_class(gtk_widget_get_style_context(b), "wpm-seg-btn");
        if (i == 0) gtk_style_context_add_class(gtk_widget_get_style_context(b), "active");
        stageModeBtns_[i] = b;

        auto* cb = ownCallback(std::function<void()>([this, idx = i]() {
            stageMode_ = static_cast<StageMode>(idx);
            for (int j = 0; j < 3; ++j) {
                GtkStyleContext* sc = gtk_widget_get_style_context(stageModeBtns_[j]);
                if (j == idx) gtk_style_context_add_class(sc, "active");
                else gtk_style_context_remove_class(sc, "active");
            }
            if (stageArea_) gtk_widget_queue_draw(stageArea_);
        }));
        g_signal_connect(
            b,
            "clicked",
            G_CALLBACK(+[](GtkButton*, gpointer d) {
                static_cast<TypedCallback<std::function<void()>>*>(d)->fn();
            }),
            cb
        );
        gtk_box_pack_start(GTK_BOX(topBar), b, FALSE, FALSE, 0);
    }
    gtk_box_pack_start(GTK_BOX(wrap), topBar, FALSE, FALSE, 0);

    stageArea_ = gtk_drawing_area_new();
    gtk_widget_set_size_request(stageArea_, -1, 108);
    g_signal_connect(
        stageArea_,
        "draw",
        G_CALLBACK(+[](GtkWidget* w, cairo_t* cr, gpointer data) -> gboolean {
            auto* self = static_cast<SettingsWindow*>(data);
            self->drawStage(cr, gtk_widget_get_allocated_width(w), gtk_widget_get_allocated_height(w));
            return TRUE;
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(wrap), stageArea_, FALSE, FALSE, 0);

    testEntry_ = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(testEntry_), "Type here to test live WPM, speed colors, glassmorphism, and shake...");
    gtk_style_context_add_class(gtk_widget_get_style_context(testEntry_), "wpm-entry");

    auto computeEntryCaretRect = [](GtkWidget* entry) -> CaretRect {
        CaretRect rect{};
        if (!entry || !gtk_widget_get_realized(entry)) return rect;
        GdkWindow* win = gtk_widget_get_window(entry);
        if (!win) return rect;
        gint ox = 0, oy = 0;
        gdk_window_get_origin(win, &ox, &oy);
        if (!gtk_widget_get_has_window(entry)) {
            GtkAllocation alloc{};
            gtk_widget_get_allocation(entry, &alloc);
            ox += alloc.x;
            oy += alloc.y;
        }

        gint lx = 0, ly = 0;
        gtk_entry_get_layout_offsets(GTK_ENTRY(entry), &lx, &ly);
        PangoLayout* lay = gtk_entry_get_layout(GTK_ENTRY(entry));
        int pos = gtk_editable_get_position(GTK_EDITABLE(entry));
        const char* txt = gtk_entry_get_text(GTK_ENTRY(entry));
        int byteIdx = 0;
        if (txt && pos > 0) {
            const char* p = g_utf8_offset_to_pointer(txt, pos);
            byteIdx = static_cast<int>(p - txt);
        }
        PangoRectangle strong{};
        if (lay) {
            pango_layout_get_cursor_pos(lay, byteIdx, &strong, nullptr);
        }
        double cx = static_cast<double>(ox + lx) + (strong.x / static_cast<double>(PANGO_SCALE));
        double cy = static_cast<double>(oy + ly) + (strong.y / static_cast<double>(PANGO_SCALE));
        double ch = std::clamp(strong.height / static_cast<double>(PANGO_SCALE), 16.0, 28.0);
        rect = {cx, cy, 2.0, ch, true, true};
        return rect;
    };

    auto* insCb = ownCallback(std::function<void(const char*, int)>([this, computeEntryCaretRect](const char* text, int len) {
        if (!text || len <= 0 || len > 8) return;
        KeyKind kind = KeyKind::WordChar;
        char last = text[len - 1];
        if (last == '\n' || last == '\r' || last == '.' || last == '!' || last == '?') {
            kind = KeyKind::SentenceEnd;
        } else if (last == ' ' || last == '\t' || last == ',' || last == ';' || last == ':') {
            kind = KeyKind::WordDelimiter;
        }
        input_.notifyLocalTestKey(kind, false, computeEntryCaretRect(testEntry_));
    }));
    g_signal_connect_after(
        testEntry_,
        "insert-text",
        G_CALLBACK(+[](GtkEditable*, gchar* newText, gint newLen, gpointer, gpointer d) {
            static_cast<TypedCallback<std::function<void(const char*, int)>>*>(d)->fn(newText, newLen);
        }),
        insCb
    );

    auto* delCb = ownCallback(std::function<void()>([this, computeEntryCaretRect]() {
        input_.notifyLocalTestKey(KeyKind::WordChar, true, computeEntryCaretRect(testEntry_));
    }));
    g_signal_connect_after(
        testEntry_,
        "delete-text",
        G_CALLBACK(+[](GtkEditable*, gint, gint, gpointer d) {
            static_cast<TypedCallback<std::function<void()>>*>(d)->fn();
        }),
        delCb
    );

    gtk_box_pack_start(GTK_BOX(wrap), testEntry_, FALSE, FALSE, 0);

    return wrap;
}

void SettingsWindow::drawStage(cairo_t* cr, int width, int height) {
    if (width <= 4 || height <= 4) return;
    const double w = static_cast<double>(width);
    const double h = static_cast<double>(height);

    // Draw stage backdrop into an offscreen surface so Glass mode can apply real 3-pass Gaussian blur!
    cairo_surface_t* bgSurf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    cairo_t* bcr = cairo_create(bgSurf);

    const double r = 10.0;
    const double pi = 3.14159265358979323846;
    auto clipRounded = [&](cairo_t* c) {
        cairo_new_sub_path(c);
        cairo_arc(c, w - r, r, r, -pi * 0.5, 0);
        cairo_arc(c, w - r, h - r, r, 0, pi * 0.5);
        cairo_arc(c, r, h - r, r, pi * 0.5, pi);
        cairo_arc(c, r, r, r, pi, pi * 1.5);
        cairo_close_path(c);
    };

    const char* sampleText = "The rhythm of keys finds its pace";
    RgbColor textCol{31, 27, 22};
    RgbColor caretCol{31, 27, 22};

    if (stageMode_ == StageMode::Paper) {
        cairo_set_source_rgb(bcr, 246 / 255.0, 243 / 255.0, 236 / 255.0);
        cairo_paint(bcr);
        cairo_set_source_rgba(bcr, 31 / 255.0, 27 / 255.0, 22 / 255.0, 0.06);
        cairo_move_to(bcr, 0, 26);
        cairo_line_to(bcr, w, 26);
        cairo_stroke(bcr);
        sampleText = "Good tools stay out of the way";
        textCol = {31, 27, 22};
        caretCol = {31, 27, 22};
    } else if (stageMode_ == StageMode::Code) {
        cairo_set_source_rgb(bcr, 25 / 255.0, 25 / 255.0, 27 / 255.0);
        cairo_paint(bcr);
        cairo_set_source_rgb(bcr, 19 / 255.0, 19 / 255.0, 21 / 255.0);
        cairo_rectangle(bcr, 0, 0, 38, h);
        cairo_fill(bcr);
        cairo_set_source_rgba(bcr, 237 / 255.0, 237 / 255.0, 237 / 255.0, 0.04);
        cairo_rectangle(bcr, 38, h * 0.5 - 16, w - 38, 32);
        cairo_fill(bcr);
        sampleText = "const wpm = Math.round((chars / 5) / mins);";
        textCol = {237, 237, 237};
        caretCol = {226, 164, 77};
    } else {
        // Glass backdrop: luminous warm-brass + slate-blue diagonal gradient so glassmorphism shines clearly
        cairo_pattern_t* grad = cairo_pattern_create_linear(0, 0, w, h);
        cairo_pattern_add_color_stop_rgb(grad, 0.0, 26 / 255.0, 32 / 255.0, 44 / 255.0);
        cairo_pattern_add_color_stop_rgb(grad, 0.52, 42 / 255.0, 56 / 255.0, 74 / 255.0);
        cairo_pattern_add_color_stop_rgb(grad, 1.0, 34 / 255.0, 30 / 255.0, 26 / 255.0);
        cairo_set_source(bcr, grad);
        cairo_paint(bcr);
        cairo_pattern_destroy(grad);

        // Diagonal warm brass & cool slate bands directly behind the pill
        cairo_set_source_rgba(bcr, 226 / 255.0, 164 / 255.0, 77 / 255.0, 0.52);
        cairo_move_to(bcr, w * 0.52, 0);
        cairo_line_to(bcr, w * 0.72, 0);
        cairo_line_to(bcr, w * 0.54, h);
        cairo_line_to(bcr, w * 0.34, h);
        cairo_close_path(bcr);
        cairo_fill(bcr);

        cairo_set_source_rgba(bcr, 110 / 255.0, 152 / 255.0, 198 / 255.0, 0.36);
        cairo_move_to(bcr, w * 0.72, 0);
        cairo_line_to(bcr, w * 0.92, 0);
        cairo_line_to(bcr, w * 0.74, h);
        cairo_line_to(bcr, w * 0.54, h);
        cairo_close_path(bcr);
        cairo_fill(bcr);

        sampleText = "Frosted glass beside";
        textCol = {242, 242, 246};
        caretCol = {242, 242, 246};
    }

    // Draw sample prose + caret onto backdrop
    PangoLayout* lay = pango_cairo_create_layout(bcr);
    PangoFontDescription* fd = pango_font_description_from_string(
        stageMode_ == StageMode::Code ? "Monospace 11" : "DM Sans 12"
    );
    pango_layout_set_font_description(lay, fd);
    pango_layout_set_text(lay, sampleText, -1);
    int tw = 0, th = 0;
    pango_layout_get_pixel_size(lay, &tw, &th);

    const double textX = (stageMode_ == StageMode::Code) ? 54.0 : 28.0;
    const double textY = (h - th) * 0.5;
    cairo_set_source_rgb(bcr, textCol.r / 255.0, textCol.g / 255.0, textCol.b / 255.0);
    cairo_move_to(bcr, textX, textY);
    pango_cairo_show_layout(bcr, lay);

    const double caretX = textX + tw + 5.0;
    const double caretY = (h - 20.0) * 0.5;
    cairo_set_source_rgb(bcr, caretCol.r / 255.0, caretCol.g / 255.0, caretCol.b / 255.0);
    cairo_rectangle(bcr, caretX, caretY, 2.0, 20.0);
    cairo_fill(bcr);

    pango_font_description_free(fd);
    g_object_unref(lay);
    cairo_destroy(bcr);

    // Paint stage clipped to rounded frame
    cairo_save(cr);
    clipRounded(cr);
    cairo_clip(cr);
    cairo_set_source_surface(cr, bgSurf, 0, 0);
    cairo_paint(cr);

    // Position preview pill beside caret
    PillMetrics pm = PillRenderer::measureMetrics(previewWpm_, settings_);
    double px = caretX + std::max(8, settings_.offsetX);
    double py = (h - pm.heightPx) * 0.5 + std::clamp(settings_.offsetY, -24, 24);
    px = std::clamp(px, 16.0, std::max(16.0, w - pm.widthPx - 18.0));
    py = std::clamp(py, 10.0, std::max(10.0, h - pm.heightPx - 10.0));

    if (stageShakeEnv_ > 0.005) {
        auto [sdx, sdy] = PillRenderer::computeShakeOffset(
            WpmTracker::nowSeconds(), stageShakeEnv_, settings_.shakeIntensityPercent
        );
        px += sdx;
        py += sdy;
    }

    cairo_surface_t* frostCrop = nullptr;
    if (settings_.glassEnabled) {
        const int cx = std::clamp(static_cast<int>(std::floor(px)), 0, std::max(0, width - 1));
        const int cy = std::clamp(static_cast<int>(std::floor(py)), 0, std::max(0, height - 1));
        const int cw = std::clamp(pm.widthPx + 2, 2, width - cx);
        const int ch = std::clamp(pm.heightPx + 2, 2, height - cy);
        frostCrop = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, cw, ch);
        cairo_t* fcr = cairo_create(frostCrop);
        cairo_set_source_surface(fcr, bgSurf, -cx, -cy);
        cairo_paint(fcr);
        cairo_destroy(fcr);
        PillRenderer::blurAndBloomSurface(frostCrop, settings_.glassBlurRadius, settings_.glassVibrancyPercent);
        PillRenderer::drawPill(cr, px, py, previewWpm_, pm, settings_, frostCrop, px - cx, py - cy);
        cairo_surface_destroy(frostCrop);
    } else {
        PillRenderer::drawPill(cr, px, py, previewWpm_, pm, settings_);
    }

    cairo_restore(cr);

    // Quiet outer hairline around stage
    clipRounded(cr);
    cairo_set_source_rgba(cr, 237 / 255.0, 237 / 255.0, 237 / 255.0, 0.10);
    cairo_set_line_width(cr, 1.0);
    cairo_stroke(cr);

    cairo_surface_destroy(bgSurf);
}

bool SettingsWindow::tickStage() {
    if (!stageArea_) return false;
    const double now = WpmTracker::nowSeconds();
    const double dt = std::clamp(now - lastStageTick_, 0.005, 0.10);
    lastStageTick_ = now;

    WpmSample sample = tracker_.sample(dt);
    const int targetWpm = (sample.shouldShow && sample.displayWpm > 0) ? sample.displayWpm : 94;
    const bool active = sample.shouldShow && tracker_.isActivelyTyping();

    const double targetShake = PillRenderer::computeTargetShakeStrength(targetWpm, active, settings_);
    const double rate = (targetShake > stageShakeEnv_) ? 15.0 : 10.0;
    stageShakeEnv_ += (targetShake - stageShakeEnv_) * (1.0 - std::exp(-dt * rate));
    if (stageShakeEnv_ < 0.005 && targetShake == 0.0) stageShakeEnv_ = 0.0;

    if (targetWpm != previewWpm_ || stageShakeEnv_ > 0.005) {
        previewWpm_ = targetWpm;
        gtk_widget_queue_draw(stageArea_);
    }
    refreshStatsUi(false);
    return true;
}

GtkWidget* SettingsWindow::makeCard(const char* title, GtkWidget*& outBody) {
    GtkWidget* card = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8);
    gtk_style_context_add_class(gtk_widget_get_style_context(card), "wpm-card");

    GtkWidget* lbl = gtk_label_new(title);
    gtk_widget_set_halign(lbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(lbl), "wpm-card-title");
    gtk_box_pack_start(GTK_BOX(card), lbl, FALSE, FALSE, 0);

    outBody = gtk_box_new(GTK_ORIENTATION_VERTICAL, 10);
    gtk_box_pack_start(GTK_BOX(card), outBody, FALSE, FALSE, 0);
    return card;
}

GtkWidget* SettingsWindow::makeSliderRow(
    const char* label,
    double minVal,
    double maxVal,
    double step,
    double initialVal,
    std::function<std::string(double)> formatFn,
    std::function<void(double)> onChange,
    GtkWidget** outScale,
    GtkWidget** outValLabel
) {
    GtkWidget* row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    GtkWidget* lbl = gtk_label_new(label);
    gtk_widget_set_halign(lbl, GTK_ALIGN_START);
    gtk_widget_set_size_request(lbl, 164, -1);
    gtk_style_context_add_class(gtk_widget_get_style_context(lbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(row), lbl, FALSE, FALSE, 0);

    GtkWidget* scale = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, minVal, maxVal, step);
    gtk_scale_set_draw_value(GTK_SCALE(scale), FALSE);
    gtk_range_set_value(GTK_RANGE(scale), initialVal);
    gtk_style_context_add_class(gtk_widget_get_style_context(scale), "wpm-scale");
    gtk_box_pack_start(GTK_BOX(row), scale, TRUE, TRUE, 0);

    GtkWidget* valLbl = gtk_label_new(formatFn(initialVal).c_str());
    gtk_widget_set_halign(valLbl, GTK_ALIGN_END);
    gtk_widget_set_size_request(valLbl, 76, -1);
    gtk_style_context_add_class(gtk_widget_get_style_context(valLbl), "wpm-row-val");
    gtk_box_pack_start(GTK_BOX(row), valLbl, FALSE, FALSE, 0);

    auto* cb = ownCallback(std::function<void(double)>([this, valLbl, formatFn = std::move(formatFn), onChange = std::move(onChange)](double v) {
        gtk_label_set_text(GTK_LABEL(valLbl), formatFn(v).c_str());
        if (suppressSignals_) return;
        onChange(v);
        settings_.notifyChanged();
        settings_.save();
        if (stageArea_) gtk_widget_queue_draw(stageArea_);
    }));

    g_signal_connect(
        scale,
        "value-changed",
        G_CALLBACK(+[](GtkRange* r, gpointer d) {
            static_cast<TypedCallback<std::function<void(double)>>*>(d)->fn(gtk_range_get_value(r));
        }),
        cb
    );

    if (outScale) *outScale = scale;
    if (outValLabel) *outValLabel = valLbl;
    return row;
}

GtkWidget* SettingsWindow::makeToggleRow(
    const char* label,
    const char* subtitle,
    bool initialVal,
    std::function<void(bool)> onToggle,
    GtkWidget** outSwitch
) {
    GtkWidget* row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    GtkWidget* textBox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);

    GtkWidget* lbl = gtk_label_new(label);
    gtk_widget_set_halign(lbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(lbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(textBox), lbl, FALSE, FALSE, 0);

    if (subtitle && subtitle[0] != '\0') {
        GtkWidget* sub = gtk_label_new(subtitle);
        gtk_widget_set_halign(sub, GTK_ALIGN_START);
        gtk_style_context_add_class(gtk_widget_get_style_context(sub), "wpm-row-sub");
        gtk_box_pack_start(GTK_BOX(textBox), sub, FALSE, FALSE, 0);
    }
    gtk_box_pack_start(GTK_BOX(row), textBox, TRUE, TRUE, 0);

    GtkWidget* sw = gtk_switch_new();
    gtk_widget_set_valign(sw, GTK_ALIGN_CENTER);
    gtk_switch_set_active(GTK_SWITCH(sw), initialVal ? TRUE : FALSE);
    gtk_style_context_add_class(gtk_widget_get_style_context(sw), "wpm-switch");
    gtk_box_pack_start(GTK_BOX(row), sw, FALSE, FALSE, 0);

    auto* cb = ownCallback(std::function<void(bool)>([this, onToggle = std::move(onToggle)](bool v) {
        if (suppressSignals_) return;
        onToggle(v);
        settings_.notifyChanged();
        settings_.save();
        if (stageArea_) gtk_widget_queue_draw(stageArea_);
    }));

    g_signal_connect(
        sw,
        "notify::active",
        G_CALLBACK(+[](GObject* obj, GParamSpec*, gpointer d) {
            bool active = gtk_switch_get_active(GTK_SWITCH(obj)) != FALSE;
            static_cast<TypedCallback<std::function<void(bool)>>*>(d)->fn(active);
        }),
        cb
    );

    if (outSwitch) *outSwitch = sw;
    return row;
}

GtkWidget* SettingsWindow::makeColorRow(
    const char* label,
    const RgbColor& initialCol,
    std::function<void(const RgbColor&)> onColor,
    GtkWidget** outBtn,
    GtkWidget** outHex
) {
    GtkWidget* row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10);
    GtkWidget* lbl = gtk_label_new(label);
    gtk_widget_set_halign(lbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(lbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(row), lbl, TRUE, TRUE, 0);

    GtkWidget* hex = gtk_label_new(initialCol.toHex().c_str());
    gtk_style_context_add_class(gtk_widget_get_style_context(hex), "wpm-row-val");
    gtk_box_pack_start(GTK_BOX(row), hex, FALSE, FALSE, 0);

    GdkRGBA rgba = toGdkRgba(initialCol);
    GtkWidget* btn = gtk_color_button_new_with_rgba(&rgba);
    gtk_color_button_set_title(GTK_COLOR_BUTTON(btn), label);
    gtk_box_pack_start(GTK_BOX(row), btn, FALSE, FALSE, 0);

    auto* cb = ownCallback(std::function<void(const RgbColor&)>([this, hex, onColor = std::move(onColor)](const RgbColor& c) {
        gtk_label_set_text(GTK_LABEL(hex), c.toHex().c_str());
        if (suppressSignals_) return;
        onColor(c);
        settings_.notifyChanged();
        settings_.save();
        if (stageArea_) gtk_widget_queue_draw(stageArea_);
    }));

    g_signal_connect(
        btn,
        "color-set",
        G_CALLBACK(+[](GtkColorButton* b, gpointer d) {
            GdkRGBA out{};
            gtk_color_chooser_get_rgba(GTK_COLOR_CHOOSER(b), &out);
            static_cast<TypedCallback<std::function<void(const RgbColor&)>>*>(d)->fn(fromGdkRgba(out));
        }),
        cb
    );

    if (outBtn) *outBtn = btn;
    if (outHex) *outHex = hex;
    return row;
}

GtkWidget* SettingsWindow::buildAppearancePage() {
    GtkWidget* page = gtk_box_new(GTK_ORIENTATION_VERTICAL, 14);
    gtk_container_set_border_width(GTK_CONTAINER(page), 18);

    // Card 1: Separated Solid & Glass presets
    GtkWidget* presetBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Presets", presetBody), FALSE, FALSE, 0);

    auto addPresetRow = [&](const char* groupLbl, const std::vector<const char*>& names) {
        GtkWidget* sub = gtk_label_new(groupLbl);
        gtk_widget_set_halign(sub, GTK_ALIGN_START);
        gtk_style_context_add_class(gtk_widget_get_style_context(sub), "wpm-row-sub");
        gtk_box_pack_start(GTK_BOX(presetBody), sub, FALSE, FALSE, 0);

        GtkWidget* row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
        for (const char* name : names) {
            GtkWidget* b = gtk_button_new_with_label(name);
            gtk_style_context_add_class(gtk_widget_get_style_context(b), "wpm-preset-btn");
            auto* cb = ownCallback(std::function<void()>([this, n = std::string(name)]() {
                settings_.applyPreset(n);
                refreshAllControlsFromSettings();
                if (stageArea_) gtk_widget_queue_draw(stageArea_);
            }));
            g_signal_connect(
                b,
                "clicked",
                G_CALLBACK(+[](GtkButton*, gpointer d) {
                    static_cast<TypedCallback<std::function<void()>>*>(d)->fn();
                }),
                cb
            );
            gtk_box_pack_start(GTK_BOX(row), b, FALSE, FALSE, 0);
        }
        gtk_box_pack_start(GTK_BOX(presetBody), row, FALSE, FALSE, 0);
    };

    addPresetRow("Solid themes", {"Amber", "Graphite", "Paper", "Forest"});
    addPresetRow("Glassmorphism presets", {"Smoke", "Ice", "Clear lens", "Warm frost"});

    // Card 2: Frosted glassmorphism
    GtkWidget* glassBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Frosted glassmorphism", glassBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(glassBody), makeToggleRow(
        "Enable frosted glass",
        "Compositor behind-window blur + translucent specular edge",
        settings_.glassEnabled,
        [this](bool v) { settings_.glassEnabled = v; },
        &glassSwitch_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(glassBody), makeSliderRow(
        "Blur radius", 2, 24, 1, settings_.glassBlurRadius,
        [](double v) { return fmtInt(v, " px"); },
        [this](double v) { settings_.glassBlurRadius = static_cast<int>(std::lround(v)); },
        &glassBlurScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(glassBody), makeSliderRow(
        "Tint opacity", 5, 85, 1, settings_.glassTintPercent,
        [](double v) { return fmtInt(v, "%"); },
        [this](double v) { settings_.glassTintPercent = static_cast<int>(std::lround(v)); },
        &glassTintScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(glassBody), makeSliderRow(
        "Vibrancy", 100, 180, 1, settings_.glassVibrancyPercent,
        [](double v) { return fmtInt(v, "%"); },
        [this](double v) { settings_.glassVibrancyPercent = static_cast<int>(std::lround(v)); },
        &glassVibScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(glassBody), makeSliderRow(
        "Edge highlight", 0, 100, 1, settings_.glassHighlightPercent,
        [](double v) { return fmtInt(v, "%"); },
        [this](double v) { settings_.glassHighlightPercent = static_cast<int>(std::lround(v)); },
        &glassHiScale_
    ), FALSE, FALSE, 0);

    // Card 3: Custom colors & border
    GtkWidget* colBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Colors and surface", colBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(colBody), makeColorRow(
        "Background color", settings_.backgroundColor,
        [this](const RgbColor& c) { settings_.backgroundColor = c; },
        &bgColorBtn_, &bgHexLbl_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(colBody), makeColorRow(
        "Number text color", settings_.textColor,
        [this](const RgbColor& c) { settings_.textColor = c; },
        &textColorBtn_, &textHexLbl_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(colBody), makeColorRow(
        "Border color", settings_.borderColor,
        [this](const RgbColor& c) { settings_.borderColor = c; },
        &borderColorBtn_, &borderHexLbl_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(colBody), makeSliderRow(
        "Opacity", 25, 100, 1, settings_.opacityPercent,
        [](double v) { return fmtInt(v, "%"); },
        [this](double v) { settings_.opacityPercent = static_cast<int>(std::lround(v)); },
        &opacityScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(colBody), makeSliderRow(
        "Border width", 0.5, 3.0, 0.1, settings_.borderWidth,
        [](double v) { return fmtDec(v, 1, " px"); },
        [this](double v) { settings_.borderWidth = v; },
        &borderWidthScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(colBody), makeToggleRow(
        "Show border", "", settings_.showBorder,
        [this](bool v) { settings_.showBorder = v; },
        &showBorderSwitch_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(colBody), makeToggleRow(
        "Drop shadow", "", settings_.showShadow,
        [this](bool v) { settings_.showShadow = v; },
        &showShadowSwitch_
    ), FALSE, FALSE, 0);

    // Card 4: Dynamic Speed Tinting
    GtkWidget* spdBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Tint by speed", spdBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(spdBody), makeToggleRow(
        "Enable speed colors",
        "Shift color smoothly across Slow, Normal, and Fast typing speeds",
        settings_.useSpeedColors,
        [this](bool v) { settings_.useSpeedColors = v; },
        &speedColorsSwitch_
    ), FALSE, FALSE, 0);

    GtkWidget* tgtRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    GtkWidget* tgtLbl = gtk_label_new("Apply tint to");
    gtk_widget_set_halign(tgtLbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(tgtLbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(tgtRow), tgtLbl, TRUE, TRUE, 0);
    speedTargetCombo_ = gtk_combo_box_text_new();
    gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(speedTargetCombo_), "Digits");
    gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(speedTargetCombo_), "Background");
    gtk_combo_box_set_active(GTK_COMBO_BOX(speedTargetCombo_), static_cast<int>(settings_.speedColorTarget));
    g_signal_connect(
        speedTargetCombo_,
        "changed",
        G_CALLBACK(+[](GtkComboBox* cb, gpointer d) {
            auto* self = static_cast<SettingsWindow*>(d);
            if (self->suppressSignals_) return;
            int idx = gtk_combo_box_get_active(cb);
            if (idx == 0 || idx == 1) {
                self->settings_.speedColorTarget = static_cast<SpeedColorTarget>(idx);
                self->settings_.notifyChanged();
                self->settings_.save();
                if (self->stageArea_) gtk_widget_queue_draw(self->stageArea_);
            }
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(tgtRow), speedTargetCombo_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(spdBody), tgtRow, FALSE, FALSE, 0);

    gtk_box_pack_start(GTK_BOX(spdBody), makeSliderRow(
        "Slow below", 10, 200, 5, settings_.slowWpmThreshold,
        [](double v) { return fmtInt(v, " wpm"); },
        [this](double v) {
            settings_.slowWpmThreshold = static_cast<int>(std::lround(v));
            if (settings_.fastWpmThreshold < settings_.slowWpmThreshold + 5) {
                settings_.fastWpmThreshold = std::min(300, settings_.slowWpmThreshold + 5);
            }
        },
        &slowThreshScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(spdBody), makeSliderRow(
        "Fast above", 20, 300, 5, settings_.fastWpmThreshold,
        [](double v) { return fmtInt(v, " wpm"); },
        [this](double v) { settings_.fastWpmThreshold = static_cast<int>(std::lround(v)); },
        &fastThreshScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(spdBody), makeColorRow(
        "Slow speed color", settings_.slowColor,
        [this](const RgbColor& c) { settings_.slowColor = c; },
        &slowColorBtn_, &slowHexLbl_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(spdBody), makeColorRow(
        "Normal speed color", settings_.normalColor,
        [this](const RgbColor& c) { settings_.normalColor = c; },
        &normalColorBtn_, &normalHexLbl_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(spdBody), makeColorRow(
        "Fast speed color", settings_.fastColor,
        [this](const RgbColor& c) { settings_.fastColor = c; },
        &fastColorBtn_, &fastHexLbl_
    ), FALSE, FALSE, 0);

    return page;
}

GtkWidget* SettingsWindow::buildShapeTypePage() {
    GtkWidget* page = gtk_box_new(GTK_ORIENTATION_VERTICAL, 14);
    gtk_container_set_border_width(GTK_CONTAINER(page), 18);

    // Card 1: Geometry
    GtkWidget* geomBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Geometry", geomBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(geomBody), makeSliderRow(
        "Corner radius", 0, 24, 1, settings_.cornerRadius,
        [](double v) {
            int iv = static_cast<int>(std::lround(v));
            return iv >= 22 ? std::to_string(iv) + " px (Pill)" : std::to_string(iv) + " px";
        },
        [this](double v) { settings_.cornerRadius = static_cast<int>(std::lround(v)); },
        &radiusScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(geomBody), makeSliderRow(
        "Horizontal padding", 4, 24, 1, settings_.horizontalPadding,
        [](double v) { return fmtInt(v, " px"); },
        [this](double v) { settings_.horizontalPadding = static_cast<int>(std::lround(v)); },
        &padXScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(geomBody), makeSliderRow(
        "Vertical padding", 1, 20, 1, settings_.verticalPadding,
        [](double v) { return fmtInt(v, " px"); },
        [this](double v) { settings_.verticalPadding = static_cast<int>(std::lround(v)); },
        &padYScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(geomBody), makeSliderRow(
        "Minimum width", 20, 72, 1, settings_.minWidth,
        [](double v) { return fmtInt(v, " px"); },
        [this](double v) { settings_.minWidth = static_cast<int>(std::lround(v)); },
        &minWScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(geomBody), makeSliderRow(
        "Minimum height", 14, 44, 1, settings_.pillHeight,
        [](double v) { return fmtInt(v, " px"); },
        [this](double v) { settings_.pillHeight = static_cast<int>(std::lround(v)); },
        &minHScale_
    ), FALSE, FALSE, 0);

    // Card 2: Typography (Default fonts with DM Sans first + Searchable System fonts)
    GtkWidget* typeBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Typography", typeBody), FALSE, FALSE, 0);

    GtkWidget* activeRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10);
    GtkWidget* activeCap = gtk_label_new("Active font");
    gtk_style_context_add_class(gtk_widget_get_style_context(activeCap), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(activeRow), activeCap, TRUE, TRUE, 0);
    activeFontLbl_ = gtk_label_new(settings_.fontFamily.c_str());
    gtk_style_context_add_class(gtk_widget_get_style_context(activeFontLbl_), "wpm-row-val");
    gtk_box_pack_start(GTK_BOX(activeRow), activeFontLbl_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(typeBody), activeRow, FALSE, FALSE, 0);

    GtkWidget* defRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10);
    GtkWidget* defLbl = gtk_label_new("Default fonts");
    gtk_widget_set_halign(defLbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(defLbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(defRow), defLbl, TRUE, TRUE, 0);

    defaultFontCombo_ = gtk_combo_box_text_new();
    const auto& defs = FontLibrary::defaultFonts();
    int activeIdx = -1;
    for (size_t i = 0; i < defs.size(); ++i) {
        gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(defaultFontCombo_), defs[i].c_str());
        if (defs[i] == settings_.fontFamily) activeIdx = static_cast<int>(i);
    }
    if (activeIdx >= 0) gtk_combo_box_set_active(GTK_COMBO_BOX(defaultFontCombo_), activeIdx);
    g_signal_connect(
        defaultFontCombo_,
        "changed",
        G_CALLBACK(+[](GtkComboBox* cb, gpointer d) {
            auto* self = static_cast<SettingsWindow*>(d);
            if (self->suppressSignals_) return;
            gchar* chosen = gtk_combo_box_text_get_active_text(GTK_COMBO_BOX_TEXT(cb));
            if (chosen) {
                self->settings_.fontFamily = chosen;
                gtk_label_set_text(GTK_LABEL(self->activeFontLbl_), chosen);
                g_free(chosen);
                self->settings_.notifyChanged();
                self->settings_.save();
                if (self->stageArea_) gtk_widget_queue_draw(self->stageArea_);
            }
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(defRow), defaultFontCombo_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(typeBody), defRow, FALSE, FALSE, 0);

    GtkWidget* sysLbl = gtk_label_new("System fonts");
    gtk_widget_set_halign(sysLbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(sysLbl), "wpm-row-sub");
    gtk_box_pack_start(GTK_BOX(typeBody), sysLbl, FALSE, FALSE, 0);

    sysFontSearch_ = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(sysFontSearch_), "Search installed system fonts...");
    gtk_style_context_add_class(gtk_widget_get_style_context(sysFontSearch_), "wpm-entry");
    g_signal_connect(
        sysFontSearch_,
        "changed",
        G_CALLBACK(+[](GtkEditable* ed, gpointer d) {
            auto* self = static_cast<SettingsWindow*>(d);
            const char* q = gtk_entry_get_text(GTK_ENTRY(ed));
            self->populateSystemFontList(q ? q : "");
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(typeBody), sysFontSearch_, FALSE, FALSE, 0);

    GtkWidget* sw = gtk_scrolled_window_new(nullptr, nullptr);
    gtk_widget_set_size_request(sw, -1, 130);
    gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(sw), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
    sysFontList_ = gtk_list_box_new();
    gtk_style_context_add_class(gtk_widget_get_style_context(sysFontList_), "wpm-font-list");
    g_signal_connect(
        sysFontList_,
        "row-activated",
        G_CALLBACK(+[](GtkListBox*, GtkListBoxRow* row, gpointer d) {
            auto* self = static_cast<SettingsWindow*>(d);
            if (!row || self->suppressSignals_) return;
            GtkWidget* child = gtk_bin_get_child(GTK_BIN(row));
            if (child && GTK_IS_LABEL(child)) {
                const char* fam = gtk_label_get_text(GTK_LABEL(child));
                if (fam && fam[0] != '\0') {
                    self->settings_.fontFamily = fam;
                    gtk_label_set_text(GTK_LABEL(self->activeFontLbl_), fam);
                    self->settings_.notifyChanged();
                    self->settings_.save();
                    if (self->stageArea_) gtk_widget_queue_draw(self->stageArea_);
                }
            }
        }),
        this
    );
    gtk_container_add(GTK_CONTAINER(sw), sysFontList_);
    gtk_box_pack_start(GTK_BOX(typeBody), sw, FALSE, FALSE, 0);
    populateSystemFontList("");

    gtk_box_pack_start(GTK_BOX(typeBody), makeSliderRow(
        "Font size", 9.0, 26.0, 0.5, settings_.fontSize,
        [](double v) { return fmtDec(v, 1, " px"); },
        [this](double v) { settings_.fontSize = v; },
        &fontSizeScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(typeBody), makeToggleRow(
        "Bold digits", "", settings_.fontBold,
        [this](bool v) { settings_.fontBold = v; },
        &fontBoldSwitch_
    ), FALSE, FALSE, 0);

    return page;
}

void SettingsWindow::populateSystemFontList(const std::string& filter) {
    if (!sysFontList_) return;
    GList* children = gtk_container_get_children(GTK_CONTAINER(sysFontList_));
    for (GList* it = children; it != nullptr; it = it->next) {
        gtk_widget_destroy(GTK_WIDGET(it->data));
    }
    g_list_free(children);

    const std::string q = toLowerStr(filter);
    const auto& fonts = FontLibrary::systemFonts();
    int added = 0;
    for (const auto& f : fonts) {
        if (!q.empty() && toLowerStr(f).find(q) == std::string::npos) continue;
        GtkWidget* lbl = gtk_label_new(f.c_str());
        gtk_widget_set_halign(lbl, GTK_ALIGN_START);
        gtk_list_box_insert(GTK_LIST_BOX(sysFontList_), lbl, -1);
        if (++added >= 120) break;
    }
    gtk_widget_show_all(sysFontList_);
}

GtkWidget* SettingsWindow::buildWpmTimingPage() {
    GtkWidget* page = gtk_box_new(GTK_ORIENTATION_VERTICAL, 14);
    gtk_container_set_border_width(GTK_CONTAINER(page), 18);

    // Card 1: Measurement & limits
    GtkWidget* limBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Word limits and speed", limBody), FALSE, FALSE, 0);

    GtkWidget* modeRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    GtkWidget* modeLbl = gtk_label_new("Measure speed by");
    gtk_widget_set_halign(modeLbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(modeLbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(modeRow), modeLbl, TRUE, TRUE, 0);
    measureCombo_ = gtk_combo_box_text_new();
    gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(measureCombo_), "Characters");
    gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(measureCombo_), "Words");
    gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(measureCombo_), "Sentence");
    gtk_combo_box_set_active(GTK_COMBO_BOX(measureCombo_), static_cast<int>(settings_.measureBy));
    g_signal_connect(
        measureCombo_,
        "changed",
        G_CALLBACK(+[](GtkComboBox* cb, gpointer d) {
            auto* self = static_cast<SettingsWindow*>(d);
            if (self->suppressSignals_) return;
            int idx = gtk_combo_box_get_active(cb);
            if (idx >= 0 && idx <= 2) {
                self->settings_.measureBy = static_cast<MeasureMode>(idx);
                self->settings_.notifyChanged();
                self->settings_.save();
            }
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(modeRow), measureCombo_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(limBody), modeRow, FALSE, FALSE, 0);

    gtk_box_pack_start(GTK_BOX(limBody), makeSliderRow(
        "Characters per word", 3, 8, 1, settings_.charsPerWord,
        [](double v) { return fmtInt(v, " ch"); },
        [this](double v) { settings_.charsPerWord = static_cast<int>(std::lround(v)); },
        &charsPerWordScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(limBody), makeSliderRow(
        "Minimum characters", 2, 50, 1, settings_.minCharsToShow,
        [](double v) { return fmtInt(v, " ch"); },
        [this](double v) { settings_.minCharsToShow = static_cast<int>(std::lround(v)); },
        &minCharsScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(limBody), makeSliderRow(
        "Minimum words", 1, 15, 1, settings_.minWordsToShow,
        [](double v) { return fmtInt(v, " w"); },
        [this](double v) { settings_.minWordsToShow = static_cast<int>(std::lround(v)); },
        &minWordsScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(limBody), makeSliderRow(
        "Average window", 2.0, 15.0, 0.5, settings_.windowSeconds,
        [](double v) { return fmtDec(v, 1, " s"); },
        [this](double v) { settings_.windowSeconds = v; },
        &windowSecScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(limBody), makeSliderRow(
        "Minimum WPM", 0, 150, 1, settings_.minWpmToShow,
        [](double v) { return v <= 1.0 ? "Any" : fmtInt(v, " wpm"); },
        [this](double v) { settings_.minWpmToShow = static_cast<int>(std::lround(v)); },
        &minWpmScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(limBody), makeSliderRow(
        "Maximum WPM", 80, 500, 10, settings_.maxWpmCap,
        [](double v) { return fmtInt(v, " wpm"); },
        [this](double v) { settings_.maxWpmCap = static_cast<int>(std::lround(v)); },
        &maxWpmScale_
    ), FALSE, FALSE, 0);

    // Card 2: Bubble timing & privacy
    GtkWidget* timeBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Bubble timing and privacy", timeBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(timeBody), makeSliderRow(
        "Bubble stay duration", 0.5, 10.0, 0.1, settings_.bubbleDurationSeconds,
        [](double v) { return fmtDec(v, 1, " s"); },
        [this](double v) { settings_.bubbleDurationSeconds = v; },
        &bubbleDurScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(timeBody), makeSliderRow(
        "Fade-out duration", 0.10, 1.50, 0.05, settings_.fadeOutSeconds,
        [](double v) { return fmtDec(v, 2, " s"); },
        [this](double v) { settings_.fadeOutSeconds = v; },
        &fadeOutScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(timeBody), makeToggleRow(
        "Hold final speed while visible",
        "Freeze the last WPM figure while the pill lingers after stopping",
        settings_.holdWpmWhileLingering,
        [this](bool v) { settings_.holdWpmWhileLingering = v; },
        &holdLingerSwitch_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(timeBody), makeToggleRow(
        "Hide in password fields",
        "Automatically hides when a secure password input has focus",
        settings_.hideInPasswordFields,
        [this](bool v) { settings_.hideInPasswordFields = v; },
        &hidePwdSwitch_
    ), FALSE, FALSE, 0);

    // Card 3: High-speed shake animation
    GtkWidget* shakeBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("High-speed shake", shakeBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(shakeBody), makeToggleRow(
        "Enable high-speed shake",
        "Subtle multi-harmonic vibration when typing faster than threshold",
        settings_.shakeEnabled,
        [this](bool v) { settings_.shakeEnabled = v; },
        &shakeSwitch_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(shakeBody), makeSliderRow(
        "Shake above", 60, 200, 5, settings_.shakeWpmThreshold,
        [](double v) { return fmtInt(v, " wpm"); },
        [this](double v) { settings_.shakeWpmThreshold = static_cast<int>(std::lround(v)); },
        &shakeThreshScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(shakeBody), makeSliderRow(
        "Shake intensity", 25, 200, 5, settings_.shakeIntensityPercent,
        [](double v) { return fmtInt(v, "%"); },
        [this](double v) { settings_.shakeIntensityPercent = static_cast<int>(std::lround(v)); },
        &shakeIntScale_
    ), FALSE, FALSE, 0);

    return page;
}

GtkWidget* SettingsWindow::buildStatsPage() {
    GtkWidget* page = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12);
    gtk_container_set_border_width(GTK_CONTAINER(page), 18);

    // Row 1: Words & Characters summary cards
    GtkWidget* topRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    gtk_box_set_homogeneous(GTK_BOX(topRow), TRUE);

    GtkWidget* wordsCard = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4);
    gtk_style_context_add_class(gtk_widget_get_style_context(wordsCard), "wpm-card");
    wordsCardTitleLbl_ = gtk_label_new("Words · 30 days");
    gtk_widget_set_halign(wordsCardTitleLbl_, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(wordsCardTitleLbl_), "wpm-card-title");
    gtk_box_pack_start(GTK_BOX(wordsCard), wordsCardTitleLbl_, FALSE, FALSE, 0);

    todayWordsValLbl_ = gtk_label_new("0");
    gtk_widget_set_halign(todayWordsValLbl_, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(todayWordsValLbl_), "wpm-stat-val-accent");
    gtk_box_pack_start(GTK_BOX(wordsCard), todayWordsValLbl_, FALSE, FALSE, 0);

    todayWordsSubLbl_ = gtk_label_new("Last 30 calendar days");
    gtk_widget_set_halign(todayWordsSubLbl_, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(todayWordsSubLbl_), "wpm-row-sub");
    gtk_box_pack_start(GTK_BOX(wordsCard), todayWordsSubLbl_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(topRow), wordsCard, TRUE, TRUE, 0);

    GtkWidget* charsCard = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4);
    gtk_style_context_add_class(gtk_widget_get_style_context(charsCard), "wpm-card");
    charsCardTitleLbl_ = gtk_label_new("Characters · 30 days");
    gtk_widget_set_halign(charsCardTitleLbl_, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(charsCardTitleLbl_), "wpm-card-title");
    gtk_box_pack_start(GTK_BOX(charsCard), charsCardTitleLbl_, FALSE, FALSE, 0);

    todayCharsValLbl_ = gtk_label_new("0");
    gtk_widget_set_halign(todayCharsValLbl_, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(todayCharsValLbl_), "wpm-stat-val-primary");
    gtk_box_pack_start(GTK_BOX(charsCard), todayCharsValLbl_, FALSE, FALSE, 0);

    todayCharsSubLbl_ = gtk_label_new("Text fields only · zero logging");
    gtk_widget_set_halign(todayCharsSubLbl_, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(todayCharsSubLbl_), "wpm-row-sub");
    gtk_box_pack_start(GTK_BOX(charsCard), todayCharsSubLbl_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(topRow), charsCard, TRUE, TRUE, 0);

    gtk_box_pack_start(GTK_BOX(page), topRow, FALSE, FALSE, 0);

    // Row 2: Scrollable Daily records (above graph)
    GtkWidget* recCard = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8);
    gtk_style_context_add_class(gtk_widget_get_style_context(recCard), "wpm-card");

    GtkWidget* recHead = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    GtkWidget* recTitle = gtk_label_new("Daily records");
    gtk_widget_set_halign(recTitle, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(recTitle), "wpm-card-title");
    gtk_box_pack_start(GTK_BOX(recHead), recTitle, TRUE, TRUE, 0);

    GtkWidget* resetTodayBtn = gtk_button_new_with_label("Reset today");
    gtk_style_context_add_class(gtk_widget_get_style_context(resetTodayBtn), "wpm-social-btn");
    g_signal_connect(
        resetTodayBtn,
        "clicked",
        G_CALLBACK(+[](GtkButton*, gpointer data) {
            auto* self = static_cast<SettingsWindow*>(data);
            self->stats_.resetToday();
            self->refreshStatsUi(true);
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(recHead), resetTodayBtn, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(recCard), recHead, FALSE, FALSE, 0);

    GtkWidget* recScroll = gtk_scrolled_window_new(nullptr, nullptr);
    gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(recScroll), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
    gtk_widget_set_size_request(recScroll, -1, 132);
    recordsBox_ = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
    gtk_container_add(GTK_CONTAINER(recScroll), recordsBox_);
    gtk_box_pack_start(GTK_BOX(recCard), recScroll, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(page), recCard, FALSE, FALSE, 0);

    // Row 3: Activity Graph BELOW daily records (selectable Daily / Weekly / Monthly + Words / Chars)
    GtkWidget* chartCard = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8);
    gtk_style_context_add_class(gtk_widget_get_style_context(chartCard), "wpm-card");

    GtkWidget* chartHead = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    GtkWidget* chartTitle = gtk_label_new("Activity");
    gtk_widget_set_halign(chartTitle, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(chartTitle), "wpm-card-title");
    gtk_box_pack_start(GTK_BOX(chartHead), chartTitle, FALSE, FALSE, 0);

    chartReadoutLbl_ = gtk_label_new("Last 30 days");
    gtk_widget_set_halign(chartReadoutLbl_, GTK_ALIGN_START);
    gtk_label_set_ellipsize(GTK_LABEL(chartReadoutLbl_), PANGO_ELLIPSIZE_END);
    gtk_style_context_add_class(gtk_widget_get_style_context(chartReadoutLbl_), "wpm-row-val");
    gtk_box_pack_start(GTK_BOX(chartHead), chartReadoutLbl_, TRUE, TRUE, 4);

    // Metric buttons: Words | Chars
    const char* metricLabels[2] = {"Words", "Chars"};
    for (int i = 0; i < 2; ++i) {
        GtkWidget* b = gtk_button_new_with_label(metricLabels[i]);
        gtk_style_context_add_class(gtk_widget_get_style_context(b), "wpm-seg-btn");
        if (i == 0) gtk_style_context_add_class(gtk_widget_get_style_context(b), "active");
        statsMetricBtns_[i] = b;
        auto* cb = ownCallback(std::function<void()>([this, idx = i]() {
            statsChartShowChars_ = (idx == 1);
            for (int j = 0; j < 2; ++j) {
                GtkStyleContext* sc = gtk_widget_get_style_context(statsMetricBtns_[j]);
                if (j == idx) gtk_style_context_add_class(sc, "active");
                else gtk_style_context_remove_class(sc, "active");
            }
            refreshStatsUi(true);
        }));
        g_signal_connect(
            b, "clicked",
            G_CALLBACK(+[](GtkButton*, gpointer d) {
                static_cast<TypedCallback<std::function<void()>>*>(d)->fn();
            }),
            cb
        );
        gtk_box_pack_start(GTK_BOX(chartHead), b, FALSE, FALSE, 0);
    }

    // Range buttons: Daily | Weekly | Monthly (default Monthly)
    const char* rangeLabels[3] = {"Daily", "Weekly", "Monthly"};
    for (int i = 0; i < 3; ++i) {
        GtkWidget* b = gtk_button_new_with_label(rangeLabels[i]);
        gtk_style_context_add_class(gtk_widget_get_style_context(b), "wpm-seg-btn");
        if (i == static_cast<int>(statsRange_)) gtk_style_context_add_class(gtk_widget_get_style_context(b), "active");
        statsRangeBtns_[i] = b;
        auto* cb = ownCallback(std::function<void()>([this, idx = i]() {
            statsRange_ = static_cast<StatsRange>(idx);
            chartHoverIdx_ = -1;
            for (int j = 0; j < 3; ++j) {
                GtkStyleContext* sc = gtk_widget_get_style_context(statsRangeBtns_[j]);
                if (j == idx) gtk_style_context_add_class(sc, "active");
                else gtk_style_context_remove_class(sc, "active");
            }
            refreshStatsUi(true);
        }));
        g_signal_connect(
            b, "clicked",
            G_CALLBACK(+[](GtkButton*, gpointer d) {
                static_cast<TypedCallback<std::function<void()>>*>(d)->fn();
            }),
            cb
        );
        gtk_box_pack_start(GTK_BOX(chartHead), b, FALSE, FALSE, 0);
    }
    gtk_box_pack_start(GTK_BOX(chartCard), chartHead, FALSE, FALSE, 0);

    statsChartArea_ = gtk_drawing_area_new();
    gtk_widget_set_size_request(statsChartArea_, -1, 168);
    gtk_widget_add_events(statsChartArea_, GDK_POINTER_MOTION_MASK | GDK_LEAVE_NOTIFY_MASK);
    g_signal_connect(
        statsChartArea_,
        "draw",
        G_CALLBACK(+[](GtkWidget* w, cairo_t* cr, gpointer data) -> gboolean {
            auto* self = static_cast<SettingsWindow*>(data);
            self->drawStatsChart(cr, gtk_widget_get_allocated_width(w), gtk_widget_get_allocated_height(w));
            return TRUE;
        }),
        this
    );
    g_signal_connect(
        statsChartArea_,
        "motion-notify-event",
        G_CALLBACK(+[](GtkWidget*, GdkEventMotion* ev, gpointer data) -> gboolean {
            static_cast<SettingsWindow*>(data)->updateStatsChartHover(ev->x, ev->y);
            return FALSE;
        }),
        this
    );
    g_signal_connect(
        statsChartArea_,
        "leave-notify-event",
        G_CALLBACK(+[](GtkWidget*, GdkEventCrossing*, gpointer data) -> gboolean {
            static_cast<SettingsWindow*>(data)->updateStatsChartHover(-1.0, -1.0);
            return FALSE;
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(chartCard), statsChartArea_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(page), chartCard, FALSE, FALSE, 0);

    return page;
}

void SettingsWindow::updateStatsChartHover(double mx, double my) {
    if (!statsChartArea_) return;
    const int width = gtk_widget_get_allocated_width(statsChartArea_);
    const int height = gtk_widget_get_allocated_height(statsChartArea_);
    const double pLeft = 6.0;
    const double pRight = std::max(20.0, static_cast<double>(width) - 44.0);
    const double pBottom = std::max(20.0, static_cast<double>(height) - 22.0);
    int idx = -1;
    if (!chartPoints_.empty() && mx >= pLeft && mx <= pRight && my >= 0.0 && my <= pBottom + 4.0) {
        double slotW = (pRight - pLeft) / static_cast<double>(chartPoints_.size());
        int cand = static_cast<int>(std::floor((mx - pLeft) / slotW));
        if (cand >= 0 && cand < static_cast<int>(chartPoints_.size())) idx = cand;
    }
    if (idx != chartHoverIdx_) {
        chartHoverIdx_ = idx;
        gtk_widget_queue_draw(statsChartArea_);
        if (chartReadoutLbl_) {
            if (idx >= 0) {
                const auto& p = chartPoints_[static_cast<size_t>(idx)];
                std::string txt = p.detailLabel + " · " + DailyStats::formatCount(p.words) + " w · " + DailyStats::formatCount(p.chars) + " ch";
                gtk_label_set_text(GTK_LABEL(chartReadoutLbl_), txt.c_str());
            } else {
                const char* sub = (statsRange_ == StatsRange::Daily)
                    ? "Today by hour"
                    : (statsRange_ == StatsRange::Weekly ? "Last 7 days" : "Last 30 days");
                gtk_label_set_text(GTK_LABEL(chartReadoutLbl_), sub);
            }
        }
    }
}

void SettingsWindow::drawStatsChart(cairo_t* cr, int width, int height) {
    const double w = static_cast<double>(width);
    const double h = static_cast<double>(height);
    const double pLeft = 6.0;
    const double pRight = std::max(24.0, w - 44.0);
    const double pTop = 10.0;
    const double pBottom = std::max(24.0, h - 22.0);
    const double pW = std::max(10.0, pRight - pLeft);
    const double pH = std::max(10.0, pBottom - pTop);

    cairo_set_source_rgb(cr, 25 / 255.0, 25 / 255.0, 27 / 255.0);
    cairo_rectangle(cr, 0, 0, w, h);
    cairo_fill(cr);

    int64_t rawMax = 0;
    for (const auto& p : chartPoints_) {
        int64_t v = statsChartShowChars_ ? p.chars : p.words;
        if (v > rawMax) rawMax = v;
    }
    int64_t ceilVal = 10;
    if (rawMax > 10) {
        double exp10 = std::pow(10.0, std::floor(std::log10(static_cast<double>(rawMax))));
        double frac = static_cast<double>(rawMax) / exp10;
        double nice = (frac <= 1.0) ? 1.0 : (frac <= 2.0 ? 2.0 : (frac <= 5.0 ? 5.0 : 10.0));
        ceilVal = std::max<int64_t>(10, static_cast<int64_t>(std::ceil(nice * exp10)));
    }

    const double midY = pTop + pH * 0.5;
    cairo_set_line_width(cr, 1.0);
    cairo_set_source_rgba(cr, 237 / 255.0, 237 / 255.0, 237 / 255.0, 0.06);
    cairo_move_to(cr, pLeft, pTop + 0.5);
    cairo_line_to(cr, pRight, pTop + 0.5);
    cairo_move_to(cr, pLeft, midY + 0.5);
    cairo_line_to(cr, pRight, midY + 0.5);
    cairo_stroke(cr);

    cairo_set_source_rgba(cr, 237 / 255.0, 237 / 255.0, 237 / 255.0, 0.10);
    cairo_move_to(cr, pLeft, pBottom + 0.5);
    cairo_line_to(cr, pRight, pBottom + 0.5);
    cairo_stroke(cr);

    PangoLayout* lay = pango_cairo_create_layout(cr);
    PangoFontDescription* fd = pango_font_description_from_string("Monospace 8");
    pango_layout_set_font_description(lay, fd);

    auto drawAxisText = [&](const std::string& txt, double x, double y, double boxW, bool alignRight, bool bright) {
        pango_layout_set_text(lay, txt.c_str(), -1);
        int tw = 0, th = 0;
        pango_layout_get_pixel_size(lay, &tw, &th);
        double dx = alignRight ? (x + boxW - tw) : (x + (boxW - tw) * 0.5);
        double dy = y - th * 0.5;
        if (bright) cairo_set_source_rgb(cr, 161 / 255.0, 161 / 255.0, 166 / 255.0);
        else cairo_set_source_rgb(cr, 133 / 255.0, 133 / 255.0, 139 / 255.0);
        cairo_move_to(cr, dx, dy);
        pango_cairo_show_layout(cr, lay);
    };

    drawAxisText(DailyStats::formatCompact(ceilVal), pRight + 2.0, pTop, 40.0, true, false);
    drawAxisText(DailyStats::formatCompact(ceilVal / 2), pRight + 2.0, midY, 40.0, true, false);
    drawAxisText("0", pRight + 2.0, pBottom, 40.0, true, false);

    const int n = static_cast<int>(chartPoints_.size());
    if (n > 0) {
        const double slotW = pW / static_cast<double>(n);
        const double gap = (n <= 7) ? 14.0 : (n <= 24 ? 4.0 : 3.0);
        const double barW = std::clamp(slotW - gap, 3.0, 34.0);
        const double pi = 3.14159265358979323846;

        for (int i = 0; i < n; ++i) {
            const auto& pt = chartPoints_[static_cast<size_t>(i)];
            const double slotX = pLeft + i * slotW;
            const double bx = slotX + (slotW - barW) * 0.5;

            if (i == chartHoverIdx_) {
                cairo_set_source_rgba(cr, 226 / 255.0, 164 / 255.0, 77 / 255.0, 0.08);
                cairo_rectangle(cr, slotX + 1.0, pTop, std::max(2.0, slotW - 2.0), pH);
                cairo_fill(cr);
            }

            const int64_t v = statsChartShowChars_ ? pt.chars : pt.words;
            if (v <= 0) {
                cairo_set_source_rgba(cr, 237 / 255.0, 237 / 255.0, 237 / 255.0, 0.10);
                cairo_rectangle(cr, bx, pBottom - 2.0, barW, 2.0);
                cairo_fill(cr);
            } else {
                const double bh = std::max(3.0, (static_cast<double>(v) / static_cast<double>(ceilVal)) * (pH - 2.0));
                const double by = pBottom - bh;
                const double r = std::min({3.5, barW * 0.4, bh * 0.4});
                cairo_new_sub_path(cr);
                cairo_arc(cr, bx + barW - r, by + r, r, -pi * 0.5, 0.0);
                cairo_arc(cr, bx + barW - r, by + bh - r, r, 0.0, pi * 0.5);
                cairo_arc(cr, bx + r, by + bh - r, r, pi * 0.5, pi);
                cairo_arc(cr, bx + r, by + r, r, pi, pi * 1.5);
                cairo_close_path(cr);
                if (i == chartHoverIdx_) cairo_set_source_rgb(cr, 244 / 255.0, 196 / 255.0, 114 / 255.0);
                else if (pt.isCurrent) cairo_set_source_rgb(cr, 226 / 255.0, 164 / 255.0, 77 / 255.0);
                else cairo_set_source_rgba(cr, 226 / 255.0, 164 / 255.0, 77 / 255.0, 0.58);
                cairo_fill(cr);
            }

            bool drawTick = false;
            if (statsRange_ == StatsRange::Weekly) drawTick = true;
            else if (statsRange_ == StatsRange::Daily) drawTick = (i == 0 || i == 6 || i == 12 || i == 18 || i == 23);
            else drawTick = (i == 0 || i == 9 || i == 19 || i == n - 1);

            if (drawTick) {
                const double cx = pLeft + (i + 0.5) * slotW;
                const double lw = (statsRange_ == StatsRange::Monthly) ? 46.0 : 38.0;
                const double lx = std::clamp(cx - lw * 0.5, pLeft, std::max(pLeft, pRight - lw));
                drawAxisText(pt.label, lx, pBottom + 12.0, lw, false, pt.isCurrent);
            }
        }
    }

    pango_font_description_free(fd);
    g_object_unref(lay);
}

void SettingsWindow::refreshStatsUi(bool force) {
    if (!todayWordsValLbl_) return;
    DailyStatEntry t = stats_.today();
    if (!force && t.chars == lastRenderedStatsChars_ && t.words == lastRenderedStatsWords_) {
        return;
    }
    lastRenderedStatsChars_ = t.chars;
    lastRenderedStatsWords_ = t.words;

    int64_t totWords = 0, totChars = 0;
    int activeDays = 0;
    stats_.rangeTotals(statsRange_, totWords, totChars, activeDays);

    if (statsRange_ == StatsRange::Daily) {
        if (wordsCardTitleLbl_) gtk_label_set_text(GTK_LABEL(wordsCardTitleLbl_), "Words today");
        if (charsCardTitleLbl_) gtk_label_set_text(GTK_LABEL(charsCardTitleLbl_), "Characters today");
        DailyStatEntry y = stats_.yesterday();
        std::string wSub = (y.words > 0)
            ? ("vs " + DailyStats::formatCount(y.words) + " yesterday")
            : DailyStats::formatFriendlyDate(t.dateKey);
        gtk_label_set_text(GTK_LABEL(todayWordsSubLbl_), wSub.c_str());
    } else if (statsRange_ == StatsRange::Weekly) {
        if (wordsCardTitleLbl_) gtk_label_set_text(GTK_LABEL(wordsCardTitleLbl_), "Words · 7 days");
        if (charsCardTitleLbl_) gtk_label_set_text(GTK_LABEL(charsCardTitleLbl_), "Characters · 7 days");
        int64_t avgDay = activeDays > 0 ? (totWords / activeDays) : 0;
        std::string wSub = activeDays > 0
            ? (DailyStats::formatCount(avgDay) + "/day across " + std::to_string(activeDays) + (activeDays == 1 ? " active day" : " active days"))
            : "Last 7 calendar days";
        gtk_label_set_text(GTK_LABEL(todayWordsSubLbl_), wSub.c_str());
    } else {
        if (wordsCardTitleLbl_) gtk_label_set_text(GTK_LABEL(wordsCardTitleLbl_), "Words · 30 days");
        if (charsCardTitleLbl_) gtk_label_set_text(GTK_LABEL(charsCardTitleLbl_), "Characters · 30 days");
        int64_t avgDay = activeDays > 0 ? (totWords / activeDays) : 0;
        std::string wSub = activeDays > 0
            ? (DailyStats::formatCount(avgDay) + "/day across " + std::to_string(activeDays) + (activeDays == 1 ? " active day" : " active days"))
            : "Last 30 calendar days";
        gtk_label_set_text(GTK_LABEL(todayWordsSubLbl_), wSub.c_str());
    }

    gtk_label_set_text(GTK_LABEL(todayWordsValLbl_), DailyStats::formatCount(totWords).c_str());
    gtk_label_set_text(GTK_LABEL(todayCharsValLbl_), DailyStats::formatCount(totChars).c_str());
    if (totWords > 0) {
        double avg = static_cast<double>(totChars) / static_cast<double>(totWords);
        gtk_label_set_text(GTK_LABEL(todayCharsSubLbl_), fmtDec(avg, 1, " chars per word").c_str());
    } else {
        gtk_label_set_text(GTK_LABEL(todayCharsSubLbl_), "Text fields only · zero logging");
    }

    // Rebuild scrollable daily records list cleanly
    if (recordsBox_) {
        GList* children = gtk_container_get_children(GTK_CONTAINER(recordsBox_));
        for (GList* it = children; it != nullptr; it = it->next) {
            gtk_widget_destroy(GTK_WIDGET(it->data));
        }
        g_list_free(children);

        auto records = stats_.recordsForRange(statsRange_);
        for (size_t i = 0; i < records.size(); ++i) {
            const auto& d = records[i];
            GtkWidget* row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
            if (i > 0) {
                gtk_style_context_add_class(gtk_widget_get_style_context(row), "wpm-hist-row");
            }
            GtkWidget* dLbl = gtk_label_new(DailyStats::formatFriendlyDate(d.dateKey).c_str());
            gtk_widget_set_halign(dLbl, GTK_ALIGN_START);
            gtk_style_context_add_class(gtk_widget_get_style_context(dLbl), "wpm-row-label");
            gtk_box_pack_start(GTK_BOX(row), dLbl, TRUE, TRUE, 0);

            std::string counts = DailyStats::formatCount(d.words) + " words  ·  " + DailyStats::formatCount(d.chars) + " chars";
            GtkWidget* cLbl = gtk_label_new(counts.c_str());
            gtk_widget_set_halign(cLbl, GTK_ALIGN_END);
            gtk_style_context_add_class(
                gtk_widget_get_style_context(cLbl),
                i == 0 ? "wpm-hist-val-today" : "wpm-hist-val"
            );
            gtk_box_pack_start(GTK_BOX(row), cLbl, FALSE, FALSE, 0);
            gtk_box_pack_start(GTK_BOX(recordsBox_), row, FALSE, FALSE, 0);
        }
        gtk_widget_show_all(recordsBox_);
    }

    chartPoints_ = stats_.series(statsRange_);
    if (chartHoverIdx_ >= static_cast<int>(chartPoints_.size())) chartHoverIdx_ = -1;
    if (statsChartArea_) gtk_widget_queue_draw(statsChartArea_);
    if (chartReadoutLbl_ && force && chartHoverIdx_ < 0) {
        const char* sub = (statsRange_ == StatsRange::Daily)
            ? "Today by hour"
            : (statsRange_ == StatsRange::Weekly ? "Last 7 days" : "Last 30 days");
        gtk_label_set_text(GTK_LABEL(chartReadoutLbl_), sub);
    }
}

GtkWidget* SettingsWindow::buildPositionAppPage() {
    GtkWidget* page = gtk_box_new(GTK_ORIENTATION_VERTICAL, 14);
    gtk_container_set_border_width(GTK_CONTAINER(page), 18);

    // Card 1: Cursor anchor & spring motion
    GtkWidget* posBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Cursor placement and motion", posBody), FALSE, FALSE, 0);

    GtkWidget* posRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    GtkWidget* posLbl = gtk_label_new("Cursor anchor");
    gtk_widget_set_halign(posLbl, GTK_ALIGN_START);
    gtk_style_context_add_class(gtk_widget_get_style_context(posLbl), "wpm-row-label");
    gtk_box_pack_start(GTK_BOX(posRow), posLbl, TRUE, TRUE, 0);

    posCombo_ = gtk_combo_box_text_new();
    const char* anchors[6] = {"Right", "Above-right", "Below-right", "Left", "Above", "Below"};
    for (const char* a : anchors) gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(posCombo_), a);
    gtk_combo_box_set_active(GTK_COMBO_BOX(posCombo_), static_cast<int>(settings_.position));
    g_signal_connect(
        posCombo_,
        "changed",
        G_CALLBACK(+[](GtkComboBox* cb, gpointer d) {
            auto* self = static_cast<SettingsWindow*>(d);
            if (self->suppressSignals_) return;
            int idx = gtk_combo_box_get_active(cb);
            if (idx >= 0 && idx <= 5) {
                self->settings_.position = static_cast<PillPosition>(idx);
                self->settings_.notifyChanged();
                self->settings_.save();
            }
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(posRow), posCombo_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(posBody), posRow, FALSE, FALSE, 0);

    gtk_box_pack_start(GTK_BOX(posBody), makeSliderRow(
        "Horizontal offset", -20, 48, 1, settings_.offsetX,
        [](double v) { return fmtInt(v, " px"); },
        [this](double v) { settings_.offsetX = static_cast<int>(std::lround(v)); },
        &offsetXScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(posBody), makeSliderRow(
        "Vertical offset", -32, 32, 1, settings_.offsetY,
        [](double v) { return fmtInt(v, " px"); },
        [this](double v) { settings_.offsetY = static_cast<int>(std::lround(v)); },
        &offsetYScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(posBody), makeSliderRow(
        "Follow smoothness", 0, 100, 1, settings_.followSmoothness,
        [](double v) { return fmtInt(v, "%"); },
        [this](double v) { settings_.followSmoothness = static_cast<int>(std::lround(v)); },
        &smoothScale_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(posBody), makeToggleRow(
        "Fallback to mouse cursor",
        "Use pointer position in apps that don't expose AT-SPI2 caret coordinates",
        settings_.fallbackToMouse,
        [this](bool v) { settings_.fallbackToMouse = v; },
        &mouseFallbackSwitch_
    ), FALSE, FALSE, 0);

    // Card 2: App & Linux startup
    GtkWidget* appBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Application", appBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(appBody), makeToggleRow(
        "Launch at login",
        "Creates ~/.config/autostart/wpmpill.desktop (--minimized)",
        AppSettings::isLaunchAtLoginEnabled(),
        [](bool v) { AppSettings::setLaunchAtLogin(v); },
        &autostartSwitch_
    ), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(appBody), makeToggleRow(
        "Start minimized to tray",
        "Keep running silently in the background when launched",
        settings_.startMinimized,
        [this](bool v) { settings_.startMinimized = v; },
        &startMinSwitch_
    ), FALSE, FALSE, 0);

    if (input_.isWaylandSession()) {
        std::string tipText = input_.isAtSpiActive()
            ? "Wayland session detected · AT-SPI2 bridge active. On KDE Plasma 6, enabling Legacy X11 App Support (All keys) adds global tracking for non-AT-SPI terminals too."
            : "Wayland session detected · Enable Desktop Accessibility or KDE Legacy X11 App Support (All keys) for system-wide tracking.";
        GtkWidget* wlTip = gtk_label_new(tipText.c_str());
        gtk_widget_set_halign(wlTip, GTK_ALIGN_START);
        gtk_label_set_line_wrap(GTK_LABEL(wlTip), TRUE);
        gtk_style_context_add_class(gtk_widget_get_style_context(wlTip), "wpm-row-sub");
        gtk_box_pack_start(GTK_BOX(appBody), wlTip, FALSE, FALSE, 2);
    }

    // Card 3: Updates (Automatic background check + SHA-256 verified download + Click to restart)
    GtkWidget* updBody = nullptr;
    gtk_box_pack_start(GTK_BOX(page), makeCard("Updates", updBody), FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(updBody), makeToggleRow(
        "Automatic updates",
        "Checks GitHub Releases and downloads verified updates in the background",
        settings_.autoUpdateEnabled,
        [this](bool v) {
            settings_.autoUpdateEnabled = v;
            if (v) updater_.checkInBackground(true);
        },
        &autoUpdateSwitch_
    ), FALSE, FALSE, 0);

    GtkWidget* updRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    updateStatusLbl_ = gtk_label_new(updater_.statusMessage().c_str());
    gtk_widget_set_halign(updateStatusLbl_, GTK_ALIGN_START);
    gtk_label_set_ellipsize(GTK_LABEL(updateStatusLbl_), PANGO_ELLIPSIZE_END);
    gtk_style_context_add_class(gtk_widget_get_style_context(updateStatusLbl_), "wpm-row-sub");
    gtk_box_pack_start(GTK_BOX(updRow), updateStatusLbl_, TRUE, TRUE, 0);

    checkUpdateBtn_ = gtk_button_new_with_label("Check for update");
    gtk_style_context_add_class(gtk_widget_get_style_context(checkUpdateBtn_), "wpm-action-btn");
    g_signal_connect(
        checkUpdateBtn_,
        "clicked",
        G_CALLBACK(+[](GtkButton*, gpointer data) {
            auto* self = static_cast<SettingsWindow*>(data);
            if (self->updater_.status() == UpdateStatus::ReadyToRestart) {
                self->updater_.applyUpdateAndRestart(self->onExitRequested_);
            } else {
                self->updater_.checkInBackground(true);
            }
        }),
        this
    );
    gtk_box_pack_start(GTK_BOX(updRow), checkUpdateBtn_, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(updBody), updRow, FALSE, FALSE, 0);

    return page;
}

void SettingsWindow::refreshAllControlsFromSettings() {
    suppressSignals_ = true;

    auto setColor = [](GtkWidget* btn, GtkWidget* hex, const RgbColor& c) {
        if (btn) {
            GdkRGBA g = toGdkRgba(c);
            gtk_color_chooser_set_rgba(GTK_COLOR_CHOOSER(btn), &g);
        }
        if (hex) gtk_label_set_text(GTK_LABEL(hex), c.toHex().c_str());
    };
    auto setScale = [](GtkWidget* s, double v) { if (s) gtk_range_set_value(GTK_RANGE(s), v); };
    auto setSw = [](GtkWidget* s, bool v) { if (s) gtk_switch_set_active(GTK_SWITCH(s), v ? TRUE : FALSE); };

    setColor(bgColorBtn_, bgHexLbl_, settings_.backgroundColor);
    setColor(textColorBtn_, textHexLbl_, settings_.textColor);
    setColor(borderColorBtn_, borderHexLbl_, settings_.borderColor);
    setColor(slowColorBtn_, slowHexLbl_, settings_.slowColor);
    setColor(normalColorBtn_, normalHexLbl_, settings_.normalColor);
    setColor(fastColorBtn_, fastHexLbl_, settings_.fastColor);

    setSw(glassSwitch_, settings_.glassEnabled);
    setScale(glassBlurScale_, settings_.glassBlurRadius);
    setScale(glassTintScale_, settings_.glassTintPercent);
    setScale(glassVibScale_, settings_.glassVibrancyPercent);
    setScale(glassHiScale_, settings_.glassHighlightPercent);
    setScale(opacityScale_, settings_.opacityPercent);
    setScale(borderWidthScale_, settings_.borderWidth);
    setSw(showBorderSwitch_, settings_.showBorder);
    setSw(showShadowSwitch_, settings_.showShadow);
    setSw(speedColorsSwitch_, settings_.useSpeedColors);
    if (speedTargetCombo_) gtk_combo_box_set_active(GTK_COMBO_BOX(speedTargetCombo_), static_cast<int>(settings_.speedColorTarget));
    setScale(slowThreshScale_, settings_.slowWpmThreshold);
    setScale(fastThreshScale_, settings_.fastWpmThreshold);

    setScale(radiusScale_, settings_.cornerRadius);
    setScale(padXScale_, settings_.horizontalPadding);
    setScale(padYScale_, settings_.verticalPadding);
    setScale(minWScale_, settings_.minWidth);
    setScale(minHScale_, settings_.pillHeight);
    if (activeFontLbl_) gtk_label_set_text(GTK_LABEL(activeFontLbl_), settings_.fontFamily.c_str());
    setScale(fontSizeScale_, settings_.fontSize);
    setSw(fontBoldSwitch_, settings_.fontBold);

    if (measureCombo_) gtk_combo_box_set_active(GTK_COMBO_BOX(measureCombo_), static_cast<int>(settings_.measureBy));
    setScale(charsPerWordScale_, settings_.charsPerWord);
    setScale(minCharsScale_, settings_.minCharsToShow);
    setScale(minWordsScale_, settings_.minWordsToShow);
    setScale(windowSecScale_, settings_.windowSeconds);
    setScale(minWpmScale_, settings_.minWpmToShow);
    setScale(maxWpmScale_, settings_.maxWpmCap);
    setScale(bubbleDurScale_, settings_.bubbleDurationSeconds);
    setScale(fadeOutScale_, settings_.fadeOutSeconds);
    setSw(holdLingerSwitch_, settings_.holdWpmWhileLingering);
    setSw(hidePwdSwitch_, settings_.hideInPasswordFields);
    setSw(shakeSwitch_, settings_.shakeEnabled);
    setScale(shakeThreshScale_, settings_.shakeWpmThreshold);
    setScale(shakeIntScale_, settings_.shakeIntensityPercent);

    if (posCombo_) gtk_combo_box_set_active(GTK_COMBO_BOX(posCombo_), static_cast<int>(settings_.position));
    setScale(offsetXScale_, settings_.offsetX);
    setScale(offsetYScale_, settings_.offsetY);
    setScale(smoothScale_, settings_.followSmoothness);
    setSw(mouseFallbackSwitch_, settings_.fallbackToMouse);
    setSw(startMinSwitch_, settings_.startMinimized);
    setSw(autoUpdateSwitch_, settings_.autoUpdateEnabled);

    suppressSignals_ = false;
}

}  // namespace wpmpill
