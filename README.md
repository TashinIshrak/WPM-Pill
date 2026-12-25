# WPM-Pill

A lightweight native Windows app by **TashinsMotion** that shows your live typing speed (WPM) in a quiet floating pill of numbers right beside your typing cursor — with a graphite Settings UI, 120 Hz spring-smoothed motion, live frosted glassmorphism, embedded DM Sans typography, and full customization.

## Run

Double-click `LiveWPM.exe`.

- Opens the **LiveWPM** settings window with a live interactive typing stage (`Paper`, `Code`, and `Glass` backdrops) and inline typing test box.
- Closing the window frees the UI from memory and stays active quietly in the **system tray** (`0%` idle CPU).
- Click the tray icon (or launch `LiveWPM.exe` again) to reopen Settings; right-click the tray icon to Pause/Resume or Quit.

## Features

- **Appearance**: Separated **Solid** (`Amber`, `Graphite`, `Paper`, `Forest`) and **Glass** (`Smoke`, `Ice`, `Clear lens`, `Warm frost`) presets, custom Background / Number text / Border color pickers (`#RRGGBB`), Opacity, Border width, Drop shadow, and Speed colors (Slow / Normal / Fast thresholds targeting text or background).
- **Glassmorphism**: Live behind-the-pill desktop blur (`WDA_EXCLUDEFROMCAPTURE` + 3-pass separable Gaussian blur), Blur radius (`2–24 px`), Tint opacity (`5–85%`), Vibrancy (`100–180%`), and Specular edge highlight (`0–100%`).
- **Shape and type**: Corner radius slider (`0 px` square → full capsule pill), Horizontal & Vertical padding, Minimum width & height, pixel-exact optical glyph centering, **Default fonts** (bundled `DM Sans` first) + searchable **System fonts** menu, Font size, and Bold digits toggle.
- **WPM and timing**: Measure by **Characters**, **Words**, or **Sentence**; Bubble stay duration (`0.5–10.0 s`), Fade-out, Hold final speed while visible, optional High-speed shake animation, Characters per word, Minimum characters/words, Average window, Min/Max WPM, and Hide in password fields.
- **Position and app**: 6 cursor anchor positions (`Right`, `Above-right`, `Below-right`, `Left`, `Above`, `Below`), X/Y offsets, 120 Hz critically damped spring smoothness, Mouse fallback, Start with Windows (`--minimized`), and Start minimized to tray.

## Build from Source

Compiles natively using the built-in Windows .NET Framework C# compiler (no external SDKs required):

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

## Links

- Linktree: https://linktr.ee/tashinsmotion
- Website: https://tashinsmotion.framer.website/
- YouTube: https://www.youtube.com/@tashinsmotion
- Instagram: https://www.instagram.com/tashinsmotion
- Facebook: https://www.facebook.com/tashinishrak/
