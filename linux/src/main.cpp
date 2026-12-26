#include "auto_updater.hpp"
#include "daily_stats.hpp"
#include "font_library.hpp"
#include "input_caret_engine.hpp"
#include "pill_overlay.hpp"
#include "settings.hpp"
#include "settings_window.hpp"
#include "wpm_tracker.hpp"

#include <cstdlib>
#include <cstring>
#include <gtk/gtk.h>
#include <memory>

namespace wpmpill {

namespace {

struct AppRuntime {
    GtkApplication* app = nullptr;
    AppSettings settings;
    std::unique_ptr<DailyStats> stats;
    std::unique_ptr<AutoUpdater> updater;
    std::unique_ptr<WpmTracker> tracker;
    std::unique_ptr<InputCaretEngine> input;
    std::unique_ptr<PillOverlay> overlay;
    std::unique_ptr<SettingsWindow> settingsWin;
    GtkStatusIcon* trayIcon = nullptr;
    GtkWidget* trayMenu = nullptr;
    GtkWidget* restartUpdateItem = nullptr;
    GtkWidget* pauseItem = nullptr;
    bool initialized = false;

    void quitApp() {
        if (app) g_application_quit(G_APPLICATION(app));
    }

    void onUpdaterStateChanged() {
        const bool ready = updater && updater->status() == UpdateStatus::ReadyToRestart;
        if (restartUpdateItem) {
            if (ready) {
                std::string label = "Restart to apply " + updater->latestTag();
                gtk_menu_item_set_label(GTK_MENU_ITEM(restartUpdateItem), label.c_str());
                gtk_widget_show(restartUpdateItem);
            } else {
                gtk_widget_hide(restartUpdateItem);
            }
        }
        if (ready && trayIcon) {
            std::string tip = "WPMPill updated to " + updater->latestTag() + " — Click to restart";
            gtk_status_icon_set_tooltip_text(trayIcon, tip.c_str());
        }
        if (settingsWin) {
            settingsWin->syncUpdateUi();
        }
    }

    void setPaused(bool paused) {
        settings.paused = paused;
        if (paused) {
            tracker->reset();
            overlay->hideImmediately();
        }
        if (pauseItem) {
            gtk_menu_item_set_label(GTK_MENU_ITEM(pauseItem), paused ? "Resume WPMPill" : "Pause WPMPill");
        }
        if (settingsWin) {
            settingsWin->syncPauseLabel();
        }
    }

    void openSettings() {
        if (!settingsWin) {
            settingsWin = std::make_unique<SettingsWindow>(
                app,
                settings,
                *stats,
                *updater,
                *tracker,
                *input,
                [this]() {
                    // Defer destruction safely to idle so GTK finishes window destroy cleanly
                    g_idle_add(
                        [](gpointer data) -> gboolean {
                            auto* rt = static_cast<AppRuntime*>(data);
                            rt->settingsWin.reset();
                            return G_SOURCE_REMOVE;
                        },
                        this
                    );
                },
                [this](bool p) { setPaused(p); },
                [this]() { quitApp(); }
            );
        }
        settingsWin->present();
    }

    void setupTrayIcon() {
        // Draw a crisp 24x24 Amber WPM pill icon into a GdkPixbuf so tray works without external files
        const int sz = 24;
        cairo_surface_t* surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, sz, sz);
        cairo_t* cr = cairo_create(surf);
        const double pi = 3.14159265358979323846;
        const double x = 1.0, y = 5.0, w = 22.0, h = 14.0, r = 7.0;

        cairo_new_sub_path(cr);
        cairo_arc(cr, x + w - r, y + r, r, -pi * 0.5, 0);
        cairo_arc(cr, x + w - r, y + h - r, r, 0, pi * 0.5);
        cairo_arc(cr, x + r, y + h - r, r, pi * 0.5, pi);
        cairo_arc(cr, x + r, y + r, r, pi, pi * 1.5);
        cairo_close_path(cr);
        cairo_set_source_rgb(cr, 34 / 255.0, 27 / 255.0, 18 / 255.0);
        cairo_fill_preserve(cr);
        cairo_set_source_rgb(cr, 226 / 255.0, 164 / 255.0, 77 / 255.0);
        cairo_set_line_width(cr, 1.5);
        cairo_stroke(cr);

        cairo_set_source_rgb(cr, 244 / 255.0, 196 / 255.0, 114 / 255.0);
        cairo_arc(cr, 9.0, 12.0, 2.0, 0, 2 * pi);
        cairo_fill(cr);
        cairo_arc(cr, 15.0, 12.0, 2.0, 0, 2 * pi);
        cairo_fill(cr);

        cairo_destroy(cr);
        GdkPixbuf* pb = gdk_pixbuf_get_from_surface(surf, 0, 0, sz, sz);
        cairo_surface_destroy(surf);

        trayIcon = gtk_status_icon_new_from_pixbuf(pb);
        if (pb) g_object_unref(pb);
        gtk_status_icon_set_tooltip_text(trayIcon, "WPMPill — Live typing speed");

        trayMenu = gtk_menu_new();
        restartUpdateItem = gtk_menu_item_new_with_label("Restart to apply update");
        gtk_widget_set_no_show_all(restartUpdateItem, TRUE);
        GtkWidget* openItem = gtk_menu_item_new_with_label("Open Settings");
        pauseItem = gtk_menu_item_new_with_label("Pause WPMPill");
        GtkWidget* checkUpdateItem = gtk_menu_item_new_with_label("Check for update");
        GtkWidget* sep = gtk_separator_menu_item_new();
        GtkWidget* quitItem = gtk_menu_item_new_with_label("Quit WPMPill");

        g_signal_connect(
            restartUpdateItem, "activate",
            G_CALLBACK(+[](GtkMenuItem*, gpointer d) {
                auto* rt = static_cast<AppRuntime*>(d);
                if (rt->updater) rt->updater->applyUpdateAndRestart([rt]() { rt->quitApp(); });
            }),
            this
        );
        g_signal_connect(
            openItem, "activate",
            G_CALLBACK(+[](GtkMenuItem*, gpointer d) { static_cast<AppRuntime*>(d)->openSettings(); }),
            this
        );
        g_signal_connect(
            pauseItem, "activate",
            G_CALLBACK(+[](GtkMenuItem*, gpointer d) {
                auto* rt = static_cast<AppRuntime*>(d);
                rt->setPaused(!rt->settings.paused);
            }),
            this
        );
        g_signal_connect(
            checkUpdateItem, "activate",
            G_CALLBACK(+[](GtkMenuItem*, gpointer d) {
                auto* rt = static_cast<AppRuntime*>(d);
                if (rt->updater) rt->updater->checkInBackground(true);
            }),
            this
        );
        g_signal_connect(
            quitItem, "activate",
            G_CALLBACK(+[](GtkMenuItem*, gpointer d) {
                static_cast<AppRuntime*>(d)->quitApp();
            }),
            this
        );

        gtk_menu_shell_append(GTK_MENU_SHELL(trayMenu), restartUpdateItem);
        gtk_menu_shell_append(GTK_MENU_SHELL(trayMenu), openItem);
        gtk_menu_shell_append(GTK_MENU_SHELL(trayMenu), pauseItem);
        gtk_menu_shell_append(GTK_MENU_SHELL(trayMenu), checkUpdateItem);
        gtk_menu_shell_append(GTK_MENU_SHELL(trayMenu), sep);
        gtk_menu_shell_append(GTK_MENU_SHELL(trayMenu), quitItem);
        gtk_widget_show_all(trayMenu);

        g_signal_connect(
            trayIcon, "activate",
            G_CALLBACK(+[](GtkStatusIcon*, gpointer d) { static_cast<AppRuntime*>(d)->openSettings(); }),
            this
        );
        g_signal_connect(
            trayIcon, "popup-menu",
            G_CALLBACK(+[](GtkStatusIcon*, guint button, guint activateTime, gpointer d) {
                auto* rt = static_cast<AppRuntime*>(d);
                gtk_menu_popup(GTK_MENU(rt->trayMenu), nullptr, nullptr, nullptr, nullptr, button, activateTime);
            }),
            this
        );
    }

    void ensureInitialized() {
        if (initialized) return;
        initialized = true;

        // Keep app alive silently in background when Settings window closes
        g_application_hold(G_APPLICATION(app));

        FontLibrary::registerBundledFonts();
        settings = AppSettings::load();
        stats = std::make_unique<DailyStats>();
        stats->load();
        updater = std::make_unique<AutoUpdater>();
        tracker = std::make_unique<WpmTracker>(settings);
        tracker->stats = stats.get();
        input = std::make_unique<InputCaretEngine>(settings, *tracker);
        overlay = std::make_unique<PillOverlay>(settings, *tracker, *input);
        overlay->onIdle = [this]() {
            if (stats) stats->saveIfDirty();
        };

        updater->onStateChanged = [this]() { onUpdaterStateChanged(); };

        // Marshal wake() from XInput2 worker thread onto GLib main loop safely
        tracker->onTypingActivity = [this]() {
            g_idle_add(
                [](gpointer data) -> gboolean {
                    auto* rt = static_cast<AppRuntime*>(data);
                    if (rt->overlay) rt->overlay->wake();
                    return G_SOURCE_REMOVE;
                },
                this
            );
        };

        setupTrayIcon();
        input->start();

        if (settings.autoUpdateEnabled) {
            updater->checkInBackground(true);
        }
    }

    void shutdown() {
        settingsWin.reset();
        if (input) input->stop();
        if (tracker) tracker->reset();
        if (stats) stats->saveIfDirty();
        overlay.reset();
        input.reset();
        tracker.reset();
        stats.reset();
        updater.reset();
        if (trayMenu) {
            gtk_widget_destroy(trayMenu);
            trayMenu = nullptr;
        }
        if (trayIcon) {
            g_object_unref(trayIcon);
            trayIcon = nullptr;
        }
    }
};

}  // namespace

}  // namespace wpmpill

int main(int argc, char** argv) {
    // On KDE Plasma 6 Wayland (and GNOME Wayland), GTK3 cannot map unparented GTK_WINDOW_POPUP
    // overlays or position them via gtk_window_move on native Wayland. Using XWayland whenever
    // DISPLAY is present makes the floating pill map cleanly above every Wayland window, glide
    // at 120 Hz, support KDE Kawase glass blur, and display the Plasma system tray icon.
    const char* displayEnv = std::getenv("DISPLAY");
    if (displayEnv && displayEnv[0] != '\0' && !std::getenv("WPMPILL_NATIVE_WAYLAND")) {
        setenv("GDK_BACKEND", "x11", 1);
    }

    GtkApplication* app = gtk_application_new(
        "com.tashinsmotion.wpmpill",
        G_APPLICATION_HANDLES_COMMAND_LINE
    );

    wpmpill::AppRuntime runtime;
    runtime.app = app;

    g_signal_connect(
        app,
        "command-line",
        G_CALLBACK(+[](GApplication*, GApplicationCommandLine* cmdline, gpointer data) -> gint {
            auto* rt = static_cast<wpmpill::AppRuntime*>(data);
            const bool firstLaunch = !rt->initialized;
            rt->ensureInitialized();

            gint cargc = 0;
            gchar** cargv = g_application_command_line_get_arguments(cmdline, &cargc);
            bool minimizedArg = false;
            for (gint i = 1; i < cargc; ++i) {
                if (cargv[i] && std::strcmp(cargv[i], "--minimized") == 0) {
                    minimizedArg = true;
                }
            }
            g_strfreev(cargv);

            // Re-launching `wpmpill` without --minimized always brings Settings to front
            if (!minimizedArg && (!firstLaunch || !rt->settings.startMinimized)) {
                rt->openSettings();
            }
            return 0;
        }),
        &runtime
    );

    g_signal_connect(
        app,
        "shutdown",
        G_CALLBACK(+[](GApplication*, gpointer data) {
            static_cast<wpmpill::AppRuntime*>(data)->shutdown();
        }),
        &runtime
    );

    int status = g_application_run(G_APPLICATION(app), argc, argv);
    g_object_unref(app);
    return status;
}
