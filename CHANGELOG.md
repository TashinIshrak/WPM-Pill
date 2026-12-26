# Changelog

All notable changes to **WPMPill** are documented in this file.

## [v1.9.1] — 2026-12-26
### Changed
- **Top Brand Wordmark (`WPM Pill`)**: Updated the top header wordmark and window title to **WPM Pill** (with clean spacing between `WPM` and `Pill`) across Windows, macOS, Linux, and Android.

### Fixed
- **Linux KDE Plasma 6 (Wayland & X11) Visibility & Tracking**:
  - Automatically selects XWayland (`GDK_BACKEND=x11` when `DISPLAY` is set) so the floating pill maps cleanly above Wayland windows (Brave, Kate, Konsole, etc.), glides smoothly at 120 Hz, enables real KDE Kawase blur (`_KDE_NET_WM_BLUR_BEHIND_REGION`), and shows the Plasma system tray icon.
  - Silently activates `org.a11y.Status.IsEnabled = true` over Session D-Bus on startup (no screen reader speech) so KDE/Qt5/Qt6, Brave/Chromium, Firefox, VS Code, and GTK apps stream live AT-SPI2 typing & caret events immediately.
  - Broadened Qt/KDE & Chromium editable role detection (`AUTOCOMPLETE`, `TEXT`, `SPIN_BOX`, `AtspiEditableText`) + added non-fullscreen editor/terminal/browser `WM_CLASS` fallback while keeping fullscreen/windowed games blocked.
  - Hooked WPMPill's Live Preview test box directly with exact GTK caret coordinates, added KWin post-show move/raise, added a Wayland fallback anchor when global screen coords are omitted, and switched Linux release builds to `ubuntu-22.04` (`GLIBC 2.35`) across `.AppImage`, `.deb`, and `.tar.gz`.

## [v1.9.0] — 2026-12-26
### Added
- **Interactive Daily / Weekly / Monthly Activity Graph & 365-Day Records (All 4 Platforms)**:
  - Placed **Daily stats** cleanly at the top of the navigation menu with a dedicated gap and divider above **Configure** across Windows, macOS, Linux, and Android.
  - Added scrollable **Daily records** (up to 365 days retained locally, backwards-compatible with `v1.8.0`, zero keylogging) paired with an interactive Graphite + Warm Brass **Activity graph** directly below the records.
  - Switch the graph between **Daily** (today's 24-hour breakdown), **Weekly** (last 7 days), and **Monthly** (last 30 days, default), toggle between **Words** and **Chars**, and hover/tap any bar to inspect exact counts.
- **Clearer Android 13–15 Restricted Settings Guide**: Updated the setup hint to remind users to tap WPMPill in Accessibility first so Android reveals the "Allow restricted settings" switch in App info.

## [v1.8.0] — 2026-12-26
### Added
- **Daily Word & Character Count (All 4 Platforms)**: New **Daily stats** tab across Windows, macOS, Linux, and Android displaying live **Words today** (with comparison to yesterday), **Characters today** (with average characters per word), a 7-day **Daily history** ledger, and a **Reset today** button.
  - **Privacy-first & `0%` overhead**: Stores *only* anonymous integer counts per calendar day (`YYYY-MM-DD`, never any typed text), counts only confirmed text-field typing, and flushes lazily on idle/exit with zero disk writes during active typing.
- **Repository Social Preview Banner**: Added crisp Graphite + Warm Brass `assets/social-preview.svg` and 2×-supersampled `1280×640` `assets/social-preview.png`.

### Fixed
- **Android Pill Glitching / Not Showing While Typing**: Fixed a feedback loop where attaching `PillOverlay` or popping up the soft keyboard / autocomplete dropdown fired `TYPE_WINDOW_STATE_CHANGED` and immediately hid/reset the pill; removed synchronous main-thread `event.source` Binder IPC and marked `PillOverlay` invisible to accessibility traversal so typing in WhatsApp, Discord, Chrome, and Compose fields tracks smoothly again.

## [v1.7.4] — 2026-12-26
### Added
- **Live Version Tag Inside App (All 4 Platforms)**: Displays the exact build version (`v1.7.4`, etc.) cleanly inside the sidebar/header on Windows, macOS, Linux, and Android.

## [v1.7.3] — 2026-12-26
### Fixed
- **Strict Text-Field Focus Gating (All 4 Platforms)**: WPMPill now measures and displays WPM **only** when keyboard focus is inside a genuine editable text field, editor, or terminal — pressing WASD in games, playback keys in video players, or random desktop keys no longer measures WPM or pops up the pill.
  - **Windows**: Added `EVENT_SYSTEM_FOREGROUND` & `EVENT_OBJECT_FOCUS` WinEvent hooks, UIA3 `ControlType` + `ValuePattern.IsReadOnly` + active `TextPattern2` verification, terminal window detection, and gated `WpmTracker` + mouse fallback strictly to confirmed editable text fields.
  - **macOS**: Added `AXRole`/`AXEditable`/`AXValue`/`AXSelectedText` settability verification + click/app-switch focus refresh, gating `WpmTracker` and mouse fallback strictly to editable text inputs.
  - **Linux**: Added real-time X11 `_NET_ACTIVE_WINDOW` `PropertyNotify` window-switch clearing + AT-SPI2 `ATSPI_STATE_EDITABLE`/`ENTRY`/`TERMINAL` gating across `WpmTracker` and `PillOverlay`.
  - **Android**: Added editable view verification on `TYPE_VIEW_TEXT_CHANGED` and instant reset/hide on window switch so non-editable game HUD counters or timers never trigger the pill.

## [v1.7.0] — 2026-12-25
### Added
- **Automatic GitHub Updates (All 4 Platforms)**: Zero-rate-limit background update checks with SHA-256 checksum verification across Windows, macOS, Linux (atomic AppImage swap), and Android (`FileProvider` PackageInstaller handoff) — displays a clean *"This app has been updated — Click to restart"* banner plus a dedicated *Check for update* section and toggle in *Position and app*.
- **Portable Linux AppImage (`WPMPill-Linux.AppImage`)**: Primary portable Linux download with regenerated **Download for Linux** button SVG (`AppImage · Portable`), keeping `.deb` and `.tar.gz` as secondary release assets.

## [v1.6.0] — 2026-12-25
### Added
- Native **Linux** application (`WPMPill-Linux.deb` & portable `WPMPill-Linux.tar.gz`) written in C++17 + GTK3 + Cairo + Pango + XInput2 + AT-SPI2 with 100% feature parity (bundled **DM Sans** via Fontconfig, searchable system fonts, 120 Hz critically damped spring, separated Solid & Glass presets, live frosted preview stage, autostart `.desktop`, tray icon, `0%` idle CPU, zero keylogging).
- Unslopped **Download for Linux** button SVG (`assets/download-linux.svg`) and 4-device hardware showcase SVG (`assets/devices-showcase.svg`) showing Windows, macOS, Linux, and Android side by side.
- Automated 4-platform GitHub Actions release pipeline (`deploy.yml`) + Linux build verification workflow (`ci-linux.yml`), plus persistent Android release keystore support via GitHub Secrets.

### Fixed
- **Android**: Replaced per-frame `WindowManager.updateViewLayout()` IPC with a hardware-layered GPU `translationX`/`translationY`/`alpha` overlay and off-main-thread `HandlerThread` caret worker for silky 120 Hz tracking without jitter.
- **macOS**: Added `AXEnhancedUserInterface`/`AXManualAccessibility` activation for Chrome/VS Code/Electron, previous-character-first `AXBoundsForRange`, `AXSelectedTextMarkerRange` for Safari/Notes/Mail/WebAreas, element-frame validation, and primary-screen Cocoa Y-flip.

## [v1.5.0] — 2026-12-25
### Added
- Native **Android** app (`WPMPill-Android.apk`, pure Kotlin + Canvas + `Choreographer` VSync 60/90/120 Hz, zero framework bloat) with system-wide floating click-through pill (`SYSTEM_ALERT_WINDOW`) and listen-only `AccessibilityService` typing-rhythm tracking across every app and keyboard (Gboard, Samsung Keyboard, SwiftKey, etc.).
- Mobile smart placement modes: **Beside input** (auto-clamped above soft keyboard), **Above keyboard**, and **Free drag** with interactive screen positioning, plus an Android **Quick Settings Tile** for one-tap Pause/Resume.
- Responsive Graphite + Warm Brass mobile Settings UI with sticky Live Typing Stage (`Paper` / `Code` / `Glass`), custom HSV/Hex color picker, bundled **DM Sans**, searchable `/system/fonts` picker, separated Solid & Glass presets, and Android 12+ live `blurBehindRadius` glassmorphism.
- Unslopped **Download for Android** SVG button and automated signed APK builds integrated into the unified GitHub Release workflow.

## [v1.4.1] — 2026-12-25
### Added
- Native **macOS** Universal (`arm64` + `x86_64`) Swift / AppKit application (`WPMPill.app` & `WPMPill-macOS.dmg`) with 100% visual, preset, animation, and default-setting parity with Windows.
- Direct one-click **Download for Windows** and **Download for macOS** SVG buttons embedded in the repository README.
- Automated unified GitHub Release pipeline building Windows and macOS installers on `main` pushes with automatic version bumping.

### Performance
- Applied Windows-grade DSA & memory optimizations to macOS: O(1) WindowServer dirty-diff elision, fast `setFrameOrigin` gliding path, cached glass mask & screen frames, event-driven app-switch observer, lazy/releasable GPU `CIContext`, cached Live Stage backdrop, and `0%` idle CPU.

## [v1.3.0] — 2026-12-25
### Changed
- Rebranded application to **WPMPill** with two-tone **`WPM`** + **`Pill`** wordmark and **TashinsMotion** creator links.
- Added automated GitHub Actions release pipeline (`deploy.yml`) restricted strictly to `main`.

## [v1.2.0] — 2026-12-25
### Added
- Bundled `DM Sans` default typography + searchable System Fonts browser.
- Separated **Solid** (`Amber`, `Graphite`, `Paper`, `Forest`) and **Glass** (`Smoke`, `Ice`, `Clear lens`, `Warm frost`) presets.
- Vertical padding slider and pixel-exact optical ink-bounds vertical centering.
- **Characters**, **Words**, and **Sentence** measurement modes.
- Optional high-speed overdrive shake animation (`> 100 WPM`).

### Performance
- Engineered Windows version to `0.00%` idle CPU and ~2.4–3.8 MB idle working set using O(1) circular ring buffers, direct-indexed key-repeat tables, zero-allocation fixed-point 3-pass separable blur, and event-driven 120 Hz timers.

## [v1.0.0] — 2026-12-25
### Added
- Initial Windows floating live WPM pill with critically damped 120 Hz spring caret tracking, live frosted glassmorphism, and Graphite + Warm Brass Settings UI.
