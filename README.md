<div align="center">
  <img src="assets/hero-banner.svg" alt="WPMPill — Live WPM Typing Speed Overlay for Windows and macOS by TashinsMotion" width="920" />
</div>

<h1 align="center">WPMPill — Live WPM Typing Speed Overlay for Windows &amp; macOS</h1>

<p align="center">
  <strong>A free, lightweight live WPM app that displays your real-time typing speed in a minimalist floating pill right beside your typing cursor — across every app on Windows &amp; macOS.</strong>
</p>

<p align="center">
  <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest"><img src="https://img.shields.io/github/v/release/TashinIshrak/WPM-Pill?style=flat-square&color=E2A44D&labelColor=19191B&label=Release" alt="Latest Release" /></a>
  <a href="#download"><img src="https://img.shields.io/badge/Platform-Windows%20%7C%20macOS-EDEDED?style=flat-square&labelColor=19191B" alt="Windows and macOS" /></a>
  <a href="#privacy--performance-engineering"><img src="https://img.shields.io/badge/Idle%20CPU-0%25-4CC38A?style=flat-square&labelColor=19191B" alt="0% Idle CPU" /></a>
  <a href="#privacy--performance-engineering"><img src="https://img.shields.io/badge/Privacy-Zero%20Keylogging-4CC38A?style=flat-square&labelColor=19191B" alt="Zero Keylogging" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-A1A1A6?style=flat-square&labelColor=19191B" alt="MIT License" /></a>
</p>

<br />

<h2 id="download" align="center">Download WPMPill</h2>

<p align="center">
  <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill.exe"><img src="assets/download-windows.svg" alt="Download WPMPill Live WPM Software for Windows" width="248" height="56" /></a>&nbsp;&nbsp;&nbsp;&nbsp;<a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-macOS.dmg"><img src="assets/download-mac.svg" alt="Download WPMPill Live WPM App for macOS (Apple Silicon and Intel)" width="248" height="56" /></a>
</p>

<p align="center">
  <sub>
    <strong>Windows:</strong> Portable 301 KB <code>.exe</code> (Windows 10/11, zero install) &nbsp;·&nbsp;
    <strong>macOS:</strong> Universal 769 KB <code>.dmg</code> (Apple Silicon M1–M4 &amp; Intel, macOS 12+)<br />
    <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest">All releases, ZIP archives &amp; SHA-256 checksums →</a>
  </sub>
</p>

<br />

<div align="center">
  <img src="assets/preview-modes.svg" alt="WPMPill Preview showing Amber Default, Speed Tint in Code Editors, and Live Frosted Glassmorphism" width="920" />
</div>

---

## Why WPMPill?

Most typing speed trackers force you into a browser test or clutter your screen with bulky dashboard widgets. **WPMPill** is a native desktop **live WPM counter** built for real work — writing, coding, chatting, and note-taking.

- **Cursor-Anchored Minimalism** — Shows *only* your live words-per-minute integer in a tiny pill gliding smoothly beside your text cursor at **120 Hz** using a critically damped spring — zero labels, zero clutter, never steals window focus.
- **Live Frosted Glassmorphism & Full Visual Control** — Choose from separated **Solid** and **Glass** presets with genuine behind-the-pill desktop blur, custom hex colors, dynamic Slow / Normal / Fast speed tinting, corner radius slider (square to full capsule), bundled **DM Sans**, and searchable system fonts.
- **Privacy-First by Design** — WPMPill **never logs, stores, or transmits what you type**. It reads only keystroke timing intervals and word/sentence boundaries in memory, and automatically hides inside password fields.
- **Engineered for `0%` Idle CPU** — Written in native C# (Win32/UIA3) on Windows and native Swift (AppKit/CoreText/AX) on macOS with O(1) ring buffers, zero per-frame allocations, and automatic idle timer shutdown.

---

## Platform Parity & Specifications

Both desktop apps share 100% identical defaults, presets, physics, measurement formulas, and Settings UI layout:

| Specification | Windows (`WPMPill.exe`) | macOS (`WPMPill.app` / `.dmg`) |
| :--- | :--- | :--- |
| **Supported OS** | Windows 10 & Windows 11 (x64 / x86) | macOS 12 Monterey or newer (Universal `arm64` + `x86_64`) |
| **Architecture & Stack** | Native C# / Win32 / GDI+ / UIA3 & MSAA | Native Swift 5 / AppKit / CoreText / Accessibility API |
| **Download Size** | ~301 KB standalone portable executable | ~769 KB compressed Universal DMG |
| **Live Glassmorphism** | `WDA_EXCLUDEFROMCAPTURE` + 3-pass separable blur | Native `NSVisualEffectView` behind-window blur |
| **Motion Engine** | 120 Hz analytical critically damped 2D spring | 120 Hz analytical critically damped 2D spring |
| **Idle Resource Usage** | `0.00%` CPU · ~2.4–3.8 MB RAM in system tray | `0.00%` CPU · UI & GPU preview freed in menu bar |
| **Bundled Typography** | Embedded **DM Sans** + all Windows system fonts | Bundled **DM Sans** + all macOS system fonts |
| **External Dependencies** | None (zero runtime installers) | None (zero frameworks or Electron bloat) |

---

## Features & Customization

Open Settings at any time to preview every change live on an interactive typing stage (**Paper**, **Code**, and luminous **Glass** backdrops) with a built-in typing test box:

### 1. Appearance & Speed Colors
- **Solid Presets**: `Amber` *(default)*, `Graphite`, `Paper`, `Forest`
- **Glass Presets**: `Smoke`, `Ice`, `Clear lens`, `Warm frost`
- Custom **Background**, **Number text**, and **Border** color pickers (`#RRGGBB`), Opacity (`25–100%`), Border width (`0.5–3.0 px`), Show border, and Drop shadow toggles.
- **Dynamic Speed Tinting** *(enabled by default)*: Color either the digits or pill background across customizable **Slow** (`< 40 WPM`), **Normal**, and **Fast** (`≥ 120 WPM`) thresholds.

### 2. Frosted Glassmorphism
- Real behind-the-pill desktop blur with tunable **Blur radius** (`2–24 px`), **Tint opacity** (`5–85%`), **Vibrancy** (`100–180%`), and **Specular top edge** (`0–100%`).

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

### 5. Cursor Placement & App Behavior
- **6 anchor positions** around your typing cursor: `Right`, `Above-right`, `Below-right`, `Left`, `Above`, and `Below` with pixel-level **Horizontal** & **Vertical** offsets.
- **Follow smoothness** slider (`0%` instant → `100%` silky critically damped spring glide) and automatic **Mouse cursor fallback** for apps that don't expose native caret bounds.
- **Launch at login** (`--minimized`) and **Start minimized to tray / menu bar**.

---

## Installation & Quick Start

### Windows
1. Download **[`WPMPill.exe`](https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill.exe)** and double-click to launch — no installer required.
2. Start typing in any app (VS Code, Chrome, Notion, Word, Slack, Discord, Notepad) to see your live WPM pill appear beside your cursor.
3. Close the Settings window anytime — WPMPill stays active silently in the **system tray** at `0%` idle CPU. Click the tray pill icon to reopen Settings, or right-click to Pause/Resume or Quit.

### macOS (Apple Silicon & Intel)
1. Download **[`WPMPill-macOS.dmg`](https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-macOS.dmg)**, open it, and drag **WPMPill.app** into **Applications**.
2. Launch **WPMPill** and grant **Accessibility** permission when prompted (`System Settings → Privacy & Security → Accessibility`) so macOS allows cursor tracking and keystroke timing across apps.
3. Close the Settings window anytime — WPMPill runs quietly from your **menu bar** at `0%` idle CPU. Click the menu bar pill icon to open Settings, Pause/Resume, or Quit.

> **macOS first-launch tip:** Because WPMPill is an open-source ad-hoc signed app (not Apple-notarized yet), if macOS Gatekeeper warns on first open, right-click `WPMPill.app` → **Open**, or allow it once under `System Settings → Privacy & Security → Open Anyway`.

---

## Privacy & Performance Engineering

- **Zero Keylogging**: Key events are converted immediately into monotonic timestamps inside fixed-size O(1) circular ring buffers (`512` characters / `128` words). No typed text is ever recorded, cached to disk, or sent over any network — WPMPill makes zero network requests.
- **Automatic Password Protection**: Detects secure input controls (`UIA IsPassword` on Windows, `AXSecureTextField` on macOS) and hides the pill automatically when typing passwords.
- **True `0.00%` Idle CPU**: Both the 120 Hz animation loop and background caret tracker shut down completely the instant the pill fades out, waking only on real keyboard activity.
- **Minimal RAM Footprint**: Closing the Settings window releases all UI controls, GPU blur preview contexts, and system font lists until reopened.

---

## Build from Source

### Windows
Compiles natively with the built-in Windows .NET Framework C# compiler (`csc.exe` — no Visual Studio or external SDKs required):

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

### macOS
Compiles a Universal (`arm64` + `x86_64`) native Swift `WPMPill.app` bundle using Apple Command Line Tools (`swiftc` — no Xcode project or third-party packages required):

```bash
bash macos/build.sh            # Universal Apple Silicon + Intel build
bash macos/build.sh --native   # Faster host-architecture build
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
├── assets/                     # Bundled DM Sans fonts, hero banner, preview & download button SVGs
├── .github/workflows/          # Automated Windows + macOS release pipeline & macOS CI verification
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
No. WPMPill is strictly offline and never logs, stores, or transmits any characters you type. It only tracks keystroke timestamps and word/sentence delimiters in memory to calculate live words per minute (WPM), and automatically hides in password fields.
</details>

<details>
<summary><strong>Which apps does the live WPM cursor overlay work in?</strong></summary>
<br />
WPMPill works system-wide across browsers (Chrome, Edge, Safari, Firefox, Arc), code editors (VS Code, Cursor, JetBrains, Xcode, Terminal), writing apps (Notion, Obsidian, Word, Google Docs, Apple Notes), and messaging apps (Discord, Slack, Teams). For custom canvas apps that do not expose a native OS text caret, WPMPill falls back smoothly to following your mouse cursor (configurable in Settings).
</details>

<details>
<summary><strong>How is live WPM calculated?</strong></summary>
<br />
By default, WPMPill measures rolling character speed over a 5-second window using the industry-standard 5 characters per word formula (`(characters / 5) / minutes`), smoothed cleanly so the number stays readable while typing. You can also switch to <strong>Words</strong> mode or <strong>Sentence</strong> mode and customize every threshold in <em>WPM and timing</em>.
</details>

<details>
<summary><strong>Does WPMPill impact gaming, battery life, or system performance?</strong></summary>
<br />
No. When you are not typing, WPMPill stops all animation and caret timers completely — using <code>0.00%</code> CPU and only a few megabytes of memory in the system tray or menu bar. You can also pause it anytime with one click.
</details>

<details>
<summary><strong>Why does macOS ask for Accessibility permission?</strong></summary>
<br />
macOS requires Accessibility permission for any desktop utility to observe global keystroke timing (via a listen-only <code>CGEventTap</code>) and read the screen position of the active text cursor across other applications (via <code>AXUIElement</code>).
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
