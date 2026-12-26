<div align="center">
  <img src="assets/launch-demo.webp" alt="WPM Pill — Autoplaying Launch Film showing live typing speed pill beside your cursor across Windows, macOS, Linux, and Android" width="920" />
</div>

<h1 align="center">WPM Pill — Live WPM Typing Speed Overlay for Windows, macOS, Linux &amp; Android</h1>

<p align="center">
  <strong>A free, lightweight native live WPM app that displays your real-time typing speed in a minimalist floating pill right beside your typing cursor — across every app on Windows, macOS, Linux &amp; Android.</strong>
</p>

<p align="center">
  <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest"><img src="https://img.shields.io/github/v/release/TashinIshrak/WPM-Pill?style=flat-square&color=E2A44D&labelColor=19191B&label=Release" alt="Latest Release" /></a>
  <a href="#download"><img src="https://img.shields.io/badge/Platform-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Android-EDEDED?style=flat-square&labelColor=19191B" alt="Windows, macOS, Linux, and Android" /></a>
  <a href="#privacy--performance-engineering"><img src="https://img.shields.io/badge/Idle%20CPU-0%25-4CC38A?style=flat-square&labelColor=19191B" alt="0% Idle CPU" /></a>
  <a href="#privacy--performance-engineering"><img src="https://img.shields.io/badge/Privacy-Zero%20Keylogging-4CC38A?style=flat-square&labelColor=19191B" alt="Zero Keylogging" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-A1A1A6?style=flat-square&labelColor=19191B" alt="MIT License" /></a>
</p>

<br />

<h2 id="download" align="center">Download WPMPill</h2>

<p align="center">
  <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill.exe"><img src="assets/download-windows.svg" alt="Download WPMPill Live WPM Software for Windows" width="248" height="56" /></a>&nbsp;&nbsp;<a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-macOS.dmg"><img src="assets/download-mac.svg" alt="Download WPMPill Live WPM App for macOS (Apple Silicon and Intel)" width="248" height="56" /></a><br />
  <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Linux.AppImage"><img src="assets/download-linux.svg" alt="Download WPMPill Live WPM App for Linux (Portable AppImage)" width="248" height="56" /></a>&nbsp;&nbsp;<a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Android.apk"><img src="assets/download-android.svg" alt="Download WPMPill Live WPM App for Android (Signed APK)" width="248" height="56" /></a>
</p>

<p align="center">
  <sub>
    <strong>Windows:</strong> Portable <code>.exe</code> (Win 10/11) &nbsp;·&nbsp;
    <strong>macOS:</strong> Universal <code>.dmg</code> (Apple Silicon &amp; Intel, macOS 12+)<br />
    <strong>Linux:</strong> Portable <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Linux.AppImage"><code>.AppImage</code></a> (secondary: <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Linux.deb"><code>.deb</code></a> &amp; <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Linux.tar.gz"><code>.tar.gz</code></a>) &nbsp;·&nbsp;
    <strong>Android:</strong> Native Kotlin <code>.apk</code> (Android 8+)<br />
    <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest">All releases, secondary packages &amp; SHA-256 checksums →</a>
  </sub>
</p>

<br />

<div align="center">
  <img src="assets/devices-showcase.svg" alt="WPMPill running natively on Windows PC, macOS MacBook, Linux workstation, and Android mobile" width="920" />
</div>

<br />

<div align="center">
  <img src="assets/preview-modes.svg" alt="WPMPill Preview showing Code Editor Speed Tinting, Solid Themes, and Live Frosted Glassmorphism" width="920" />
</div>

---

## Why WPMPill?

Most typing speed trackers force you into a browser test or clutter your screen with bulky dashboard widgets. **WPMPill** is a native **live WPM counter** built for real work across desktop and mobile — writing, coding, terminal sessions, chatting, and note-taking.

- **Cursor-Anchored Minimalism** — Shows *only* your live words-per-minute integer in a tiny pill gliding smoothly beside your text cursor at **120 Hz** using a critically damped spring — zero labels, zero clutter, never steals focus.
- **Live Frosted Glassmorphism & Full Visual Control** — Separated **Solid** and **Glass** presets with genuine behind-the-pill blur, custom hex colors, dynamic Slow / Normal / Fast speed tinting, corner radius slider (square to full capsule), bundled **DM Sans**, and searchable system fonts.
- **Privacy-First by Design** — WPMPill **never logs, stores, or transmits what you type**. It reads only keystroke timing intervals and word/sentence boundaries in memory, and automatically hides inside password fields.
- **Engineered for `0%` Idle CPU** — Built natively in C# (Win32/UIA3) on Windows, Swift (AppKit/CoreText/AX) on macOS, C++17 (GTK3/Cairo/XInput2/AT-SPI2) on Linux, and Kotlin (Canvas/Choreographer/Accessibility) on Android with O(1) ring buffers, zero per-frame allocations, and automatic idle timer shutdown.

---

## Platform Parity & Specifications

All four native apps share identical defaults, presets, physics, measurement formulas, and Graphite + Warm Brass craft:

| Specification | Windows (`WPMPill.exe`) | macOS (`WPMPill-macOS.dmg`) | Linux (`WPMPill-Linux.AppImage`) | Android (`WPMPill-Android.apk`) |
| :--- | :--- | :--- | :--- | :--- |
| **Supported OS** | Windows 10 & 11 (x64 / x86) | macOS 12+ (`arm64` + `x86_64`) | Any x64 distro (AppImage, `.deb`, `.tar.gz`) | Android 8.0+ (API 26–35) |
| **Native Stack** | C# / Win32 / GDI+ / UIA3 | Swift 5 / AppKit / CoreText / AX | C++17 / GTK3 / Cairo / XInput2 / AT-SPI2 | Kotlin / Canvas / Choreographer |
| **Glassmorphism** | `WDA_EXCLUDEFROMCAPTURE` + 3-pass blur | Native `NSVisualEffectView` | Compositor blur hint + 3-pass stage blur | GPU translucent frost + specular rim |
| **Motion Engine** | 120 Hz critically damped spring | 120 Hz critically damped spring | 120 Hz critically damped spring | 120 Hz GPU-translated spring |
| **Auto-Update** | Automatic SHA-256 + click to restart | Automatic SHA-256 + click to restart | Automatic SHA-256 + atomic AppImage swap | Automatic SHA-256 + tap to restart |
| **Idle Resource Usage** | `0.00%` CPU · ~2.4–3.8 MB RAM | `0.00%` CPU · UI & GPU freed | `0.00%` CPU · event-driven `poll()` | `0.00%` CPU · Choreographer stops |
| **Typography** | Bundled **DM Sans** + system fonts | Bundled **DM Sans** + system fonts | Bundled **DM Sans** + Fontconfig fonts | Bundled **DM Sans** + `/system/fonts` |
| **External Bloat** | Zero (no Electron / runtime) | Zero (no third-party frameworks) | Zero (system GTK3 only) | Zero (no Flutter / React Native) |

---

## Features & Customization

Open Settings at any time to preview every change live on an interactive typing stage (**Paper**, **Code**, and luminous **Glass** backdrops) with a built-in typing test box:

### 1. Appearance & Speed Colors
- **Solid Presets**: `Amber` *(default)*, `Graphite`, `Paper`, `Forest`
- **Glass Presets**: `Smoke`, `Ice`, `Clear lens`, `Warm frost`
- Custom **Background**, **Number text**, and **Border** color pickers (`#RRGGBB`), Opacity (`25–100%`), Border width (`0.5–3.0 px`), Show border, and Drop shadow toggles.
- **Dynamic Speed Tinting** *(enabled by default)*: Color either the digits or pill background across customizable **Slow** (`< 40 WPM`), **Normal**, and **Fast** (`≥ 120 WPM`) thresholds.

### 2. Frosted Glassmorphism
- Behind-the-pill frosted blur with tunable **Blur radius** (`2–24 px`), **Tint opacity** (`5–85%`), **Vibrancy** (`100–180%`), and **Specular top edge** (`0–100%`).

### 3. Shape & Typography
- **Corner radius** slider (`0 px` sharp square → full capsule pill), **Horizontal padding**, **Vertical padding**, **Minimum width**, and **Minimum height**.
- Pixel-exact **optical glyph centering** calculated from rendered digit ink bounds so numbers sit dead-center inside the pill across every font and size.
- **Default fonts** menu (`DM Sans` bundled and selected by default) plus a **searchable System Fonts** browser, Font size (`9–26 px`), and Bold digits toggle.

### 4. WPM Calculation & Timing
- **3 Measurement Modes**:
  - **Characters** *(default)* — Rolling time window using customizable characters per word (standard 5 chars/word).
  - **Words** — Completed word-boundary cadence with customizable minimum words.
  - **Sentence** — Continuous speed across the current line/sentence up to `.` `!` `?` or Enter.
- Tune **Bubble stay duration** (`0.5–10.0 s`), **Fade-out** (`0.10–1.50 s`), **Hold final speed** while lingering, **Min / Max WPM** bounds, and **Hide in password fields**.
- Optional **High-speed shake animation** when your live typing speed climbs above a configurable WPM threshold (e.g. `> 100 WPM`).

### 5. Daily Word & Character Stats & Activity Graph
- Top-level **Daily stats** panel (placed above **Configure**) across Windows, macOS, Linux, and Android showing dynamic **Words** & **Characters** summary cards, scrollable **Daily records** (retaining up to 365 days), and a native interactive **Activity graph** directly below the records.
- Switch the graph between **Daily** (today's 24-hour breakdown), **Weekly** (last 7 days), and **Monthly** (last 30 days), toggle between **Words** and **Chars**, and hover or tap any bar to inspect exact counts.
- Privacy-first by design: stores *only* anonymous integer totals per date/hour and flushes lazily on idle/exit with zero disk I/O during typing.

### 6. Cursor Placement, App Behavior & Automatic Updates
- **Windows, macOS & Linux**: 6 cursor anchor positions (`Right`, `Above-right`, `Below-right`, `Left`, `Above`, `Below`), X/Y offsets, 120 Hz follow smoothness, mouse cursor fallback, launch at login, and start minimized to tray / menu bar.
- **Android**: 3 smart mobile placement modes (**Follow caret** tracking your live typing cursor letter-by-letter via Android's `EXTRA_DATA_TEXT_CHARACTER_LOCATION_KEY` with smart edge-lift, **Above keyboard**, and **Free drag** with interactive screen positioning), X/Y offsets, 120 Hz GPU-accelerated spring motion, and a **Quick Settings Tile** for one-tap Pause/Resume.
- **Automatic GitHub Updates (All 4 Platforms)**: Checks GitHub Releases automatically in the background (with SHA-256 checksum verification), stages new releases silently, and displays a clean **"This app has been updated — Click to restart"** banner plus a manual **Check for update** section and toggle under *Position and app*.

---

## Installation & Quick Start

### Windows
1. Download **[`WPMPill.exe`](https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill.exe)** and double-click to launch — no installer required.
2. Start typing in any app (VS Code, Chrome, Notion, Word, Slack, Discord, Notepad) to see your live WPM pill appear beside your cursor.
3. Close the Settings window anytime — WPMPill stays active silently in the **system tray** at `0%` idle CPU.

### macOS (Apple Silicon & Intel)
1. Download **[`WPMPill-macOS.dmg`](https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-macOS.dmg)**, open it, and drag **WPMPill.app** into **Applications**.
2. Launch **WPMPill** and grant **Accessibility** permission when prompted (`System Settings → Privacy & Security → Accessibility`).
3. Close the Settings window anytime — WPMPill runs quietly from your **menu bar** at `0%` idle CPU.

> **macOS first-launch tip:** Because WPMPill is an open-source ad-hoc signed app (not Apple-notarized yet), if macOS Gatekeeper warns on first open, right-click `WPMPill.app` → **Open**, or allow it once under `System Settings → Privacy & Security → Open Anyway`.

### Linux (Portable AppImage — Works on Ubuntu, Debian, Fedora, Arch, Mint, Pop!_OS)
- **Portable AppImage (Recommended)**:
  ```bash
  chmod +x WPMPill-Linux.AppImage
  ./WPMPill-Linux.AppImage
  ```
  *(On Ubuntu 22.04/24.04 without FUSE 2 installed, either run `sudo apt install libfuse2` or launch with `./WPMPill-Linux.AppImage --appimage-extract-and-run`.)*
- **Secondary packages**:
  - **Ubuntu / Debian (`.deb`)**: Download **[`WPMPill-Linux.deb`](https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Linux.deb)** and run `sudo apt install ./WPMPill-Linux.deb`.
  - **Portable tarball (`.tar.gz`)**: Download **[`WPMPill-Linux.tar.gz`](https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Linux.tar.gz)**, extract, and run `./install.sh`.
- Close the Settings window anytime — WPMPill stays silently active in the background at `0%` idle CPU. Launching again brings Settings back immediately.

> **Linux caret tracking note:** WPMPill uses **XInput2** (no root required) + **AT-SPI2** for live caret coordinates and password-field detection across GTK, Firefox, Chrome/VS Code/Electron, LibreOffice, and Qt apps. On Wayland or Chromium-based apps, enabling desktop accessibility (`gsettings set org.gnome.desktop.interface toolkit-accessibility true`) gives exact character-level caret tracking.

### Android (Works with Gboard, Samsung Keyboard, SwiftKey & Any Keyboard)
1. Download **[`WPMPill-Android.apk`](https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-Android.apk)** on your phone and tap to install (enable *Install unknown apps* if prompted).
2. Open **WPMPill** and tap the guided setup rows:
   - **Display over other apps** — lets the click-through WPM pill float cleanly over WhatsApp, Instagram, Notes, Chrome, and every app.
   - **Accessibility typing rhythm** — enables timestamp-only WPM detection and live character-level caret tracking (auto-hides in password fields).
3. Close the app — the floating pill glides beside your typing cursor whenever you type and sleeps at `0%` idle CPU when hidden. Optionally add the **WPMPill** Quick Settings Tile to pause/resume anytime.

> **Android 13 / 14 / 15 "Restricted setting" tip:** For APKs installed outside Google Play, Android blocks Accessibility once until unlocked. Tap **Allow restricted settings (App info)** inside WPMPill's setup card (or long-press the WPMPill icon → **App info**), tap the **⋮ menu** in the top-right (or the bottom toggle on One UI 7 / Android 15) → **Allow restricted settings**, then turn Accessibility **ON**.

---

## Privacy & Performance Engineering

- **Zero Keylogging**: Key events are converted immediately into monotonic timestamps inside fixed-size O(1) circular ring buffers (`512` characters / `128` words). No typed text is ever recorded, cached to disk, or sent over any network — the only optional outbound request is a read-only check against `github.com/TashinIshrak/WPM-Pill/releases/latest` for SHA-256 verified updates (which can be toggled off anytime in *Position and app*).
- **Automatic Password Protection**: Detects secure input controls (`UIA IsPassword` on Windows, `AXSecureTextField` on macOS, `ATSPI_ROLE_PASSWORD_TEXT` on Linux, `AccessibilityNodeInfo.isPassword` + password `inputType` on Android) and hides the pill automatically when typing passwords.
- **True `0.00%` Idle CPU**: Animation loops (`Timer` / `Choreographer` / `g_timeout_add`) and caret trackers shut down completely the instant the pill fades out, waking only on real typing activity.

---

## Build from Source

### Windows
```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

### macOS
```bash
bash macos/build.sh            # Universal Apple Silicon + Intel build
bash macos/build.sh --native   # Faster host-architecture build
```

### Linux (Requires GTK3, X11/XI2, AT-SPI2 & Fontconfig dev headers)
```bash
sudo apt-get install build-essential pkg-config libgtk-3-dev libx11-dev libxi-dev libatspi2.0-dev libfontconfig1-dev
bash linux/build.sh
```

### Android (Requires JDK 17, Android SDK 35 & Gradle 8.11+)
```bash
bash android/build.sh
```

---

## Repository Structure

```text
WPM-Pill/
├── src/                        # Windows native C# source (Win32, UIA3/MSAA, GDI+, 120 Hz spring)
├── macos/
│   ├── Sources/                # macOS native Swift 5 source (AppKit, CoreText, AXUIElement, Glass)
│   ├── Info.plist              # macOS app bundle metadata
│   ├── build.sh                # Universal arm64 + x86_64 WPMPill.app compiler & icon generator
│   └── deploy.sh               # main-only macOS .dmg / .zip / SHA-256 packager
├── linux/
│   ├── src/                    # Linux native C++17 source (GTK3, Cairo, Pango, XInput2, AT-SPI2)
│   ├── build.sh                # Native Linux ELF binary compiler & DM Sans bundler
│   ├── deploy.sh               # main-only Linux .deb / .tar.gz / SHA-256 packager
│   └── install.sh              # Portable user-space installer for Fedora / Arch / any distro
├── android/
│   ├── app/src/main/java/.../  # Android native Kotlin source (GPU Overlay, Choreographer, Accessibility)
│   ├── build.sh                # Signed Android release APK compiler
│   └── deploy.sh               # main-only Android APK / SHA-256 packager
├── assets/                     # Bundled DM Sans fonts, hero, 4-device showcase, preview & download SVGs
├── .github/workflows/          # Automated Windows + macOS + Linux + Android release & CI workflows
├── build.ps1                   # Windows zero-dependency native compiler script
├── deploy.ps1                  # main-only Windows release packager
├── CHANGELOG.md                # Release history
├── CONTRIBUTING.md             # Contribution & build guide
└── LICENSE                     # MIT License
```

---

## Frequently Asked Questions (FAQ)

<details>
<summary><strong>Does WPMPill log or save what I type?</strong></summary>
<br />
No. WPMPill never logs, stores, or transmits any characters you type. It only tracks keystroke timestamps and word/sentence delimiters in memory to calculate live words per minute (WPM), and automatically hides in password fields. The only optional network call is a read-only GitHub Releases check for automatic updates (with SHA-256 verification), which you can disable anytime in Settings.
</details>

<details>
<summary><strong>Which apps does the live WPM overlay work in?</strong></summary>
<br />
WPMPill works system-wide across browsers, code editors, terminals, writing apps, and messaging apps on Windows, macOS, Linux, and Android (including WhatsApp, Instagram, Discord, Chrome, Firefox, Notes, VS Code, Notion, Vim, and Word) — with any Android keyboard such as Gboard, Samsung Keyboard, or SwiftKey.
</details>

<details>
<summary><strong>How is live WPM calculated?</strong></summary>
<br />
By default, WPMPill measures rolling character speed over a 5-second window using the industry-standard 5 characters per word formula (<code>(characters / 5) / minutes</code>), smoothed cleanly so the number stays readable while typing. You can also switch to <strong>Words</strong> mode or <strong>Sentence</strong> mode and customize every threshold in <em>WPM and timing</em>.
</details>

<details>
<summary><strong>Does WPMPill drain battery or slow down my PC, Mac, Linux machine, or phone?</strong></summary>
<br />
No. When you stop typing and the pill fades out, WPMPill shuts down its 120 Hz animation loop and background caret tracking completely — using <code>0.00%</code> idle CPU until your next keystroke.
</details>

<details>
<summary><strong>Why is there no iOS floating overlay version?</strong></summary>
<br />
Apple's iOS sandbox strictly prevents third-party apps from drawing floating overlays over other apps or reading keystrokes globally across apps. WPMPill focuses on platforms that allow genuine system-wide floating pills without forcing you to abandon your favorite keyboard: Windows, macOS, Linux, and Android.
</details>

---

## Made by TashinsMotion

Created and designed by **Tashin Ishrak** ([TashinsMotion](https://tashinsmotion.framer.website/)).

- **Website**: https://tashinsmotion.framer.website/
- **Linktree**: https://linktr.ee/tashinsmotion
- **YouTube**: https://www.youtube.com/@tashinsmotion
- **Instagram**: https://www.instagram.com/tashinsmotion
- **Facebook**: https://www.facebook.com/tashinishrak/

Released under the [MIT License](LICENSE). If WPMPill helps your workflow, consider starring the repository!
