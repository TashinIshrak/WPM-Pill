# WPMPill

A lightweight native **Windows** and **macOS** app by **TashinsMotion** that shows your live typing speed (WPM) in a quiet floating pill of numbers right beside your typing cursor — with a graphite Settings UI, 120 Hz spring-smoothed motion, live frosted glassmorphism, bundled DM Sans typography, `0%` idle CPU, and full customization.

## Download

<p>
  <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill.exe">
    <img src="assets/download-windows.svg" alt="Download WPMPill for Windows" width="272" height="72" />
  </a>
  &nbsp;&nbsp;
  <a href="https://github.com/TashinIshrak/WPM-Pill/releases/latest/download/WPMPill-macOS.dmg">
    <img src="assets/download-mac.svg" alt="Download WPMPill for macOS" width="272" height="72" />
  </a>
</p>

[Browse all releases, ZIP archives & SHA-256 checksums →](https://github.com/TashinIshrak/WPM-Pill/releases/latest)

## Run

### Windows
Double-click `WPMPill.exe`.
- Opens the **WPMPill** settings window with a live interactive typing stage (`Paper`, `Code`, and `Glass` backdrops) and inline typing test box.
- Closing the window frees the UI from memory and stays active quietly in the **system tray** (`0%` idle CPU).
- Click the tray icon (or launch `WPMPill.exe` again) to reopen Settings; right-click the tray icon to Pause/Resume or Quit.

### macOS (Apple Silicon & Intel Universal, macOS 12+)
Open `WPMPill-macOS.dmg` and drag `WPMPill.app` into **Applications**, then launch it.
- On first launch, macOS will ask for **Accessibility** permission (`System Settings → Privacy & Security → Accessibility`) so WPMPill can observe live keystroke rhythm (timestamps only — never logs characters) and track the active text cursor across apps.
- Closing the Settings window releases the UI, GPU preview context, and font caches to keep WPMPill quietly in the **menu bar** (`0%` idle CPU).
- Click the menu bar pill icon to open Settings, Pause/Resume, or Quit.

## Features (100% Parity on Windows & macOS)

- **Appearance**: Separated **Solid** (`Amber`, `Graphite`, `Paper`, `Forest`) and **Glass** (`Smoke`, `Ice`, `Clear lens`, `Warm frost`) presets, custom Background / Number text / Border color pickers (`#RRGGBB`), Opacity, Border width, Drop shadow, and Speed colors (Slow `< 40` / Normal / Fast `≥ 120` targeting text or background).
- **Glassmorphism**: Live behind-the-pill desktop blur (`WDA_EXCLUDEFROMCAPTURE` + separable Gaussian on Windows; native `NSVisualEffectView` + CoreImage preview on macOS), Blur radius (`2–24 px`), Tint opacity (`5–85%`), Vibrancy (`100–180%`), and Specular edge highlight (`0–100%`).
- **Shape and type**: Corner radius slider (`0 px` square → full capsule pill), Horizontal & Vertical padding, Minimum width & height, pixel-exact optical glyph centering, **Default fonts** (bundled `DM Sans` first) + searchable **System fonts** menu, Font size, and Bold digits toggle.
- **WPM and timing**: Measure by **Characters**, **Words**, or **Sentence**; Bubble stay duration (`0.5–10.0 s`), Fade-out, Hold final speed while visible, optional High-speed shake animation (`> 100 wpm`), Characters per word, Minimum characters/words, Average window, Min/Max WPM, and Hide in password fields.
- **Position and app**: 6 cursor anchor positions (`Right`, `Above-right`, `Below-right`, `Left`, `Above`, `Below`), X/Y offsets, 120 Hz critically damped spring smoothness, Mouse fallback, Start at login (`--minimized`), and Start minimized to tray / menu bar.

## Build from Source

### Windows
Compiles natively using the built-in Windows .NET Framework C# compiler (no external SDKs required):

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

### macOS
Compiles a Universal (`arm64` + `x86_64`) native Swift `WPMPill.app` using Apple's Command Line Tools (`swiftc`, no Xcode project or third-party packages required):

```bash
bash macos/build.sh
```

(Pass `--native` for a faster host-architecture-only build during local development.)

## Links

- Linktree: https://linktr.ee/tashinsmotion
- Website: https://tashinsmotion.framer.website/
- YouTube: https://www.youtube.com/@tashinsmotion
- Instagram: https://www.instagram.com/tashinsmotion
- Facebook: https://www.facebook.com/tashinishrak/
