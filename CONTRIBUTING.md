# Contributing to WPMPill

Thank you for your interest in improving **WPMPill**!

## Branch Workflow
- Active development happens on feature branches (such as `tashin`).
- `main` is the protected release branch — every push to `main` automatically bumps versions, compiles Windows, Universal macOS, Linux (`.deb` + `.tar.gz`), and signed Android APK installers, and publishes a unified GitHub Release.
- Please target Pull Requests against `tashin` (or open an issue first for larger changes).

## Building Locally

### Windows (No external SDKs required)
```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

### macOS (Requires Xcode Command Line Tools)
```bash
bash macos/build.sh --native   # Fast local host build
bash macos/build.sh            # Universal arm64 + x86_64 release bundle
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

## Guidelines
- **Privacy first**: Never log, store, or transmit typed characters — WPMPill only measures keystroke timestamps and delimiter boundaries, and auto-hides in password fields.
- **Zero idle overhead**: Keep idle CPU at `0.00%` (stop animation/polling timers completely when the pill is hidden) and avoid per-frame allocations on the 120 Hz hot path.
- **Cross-platform parity**: Keep defaults, presets, geometry, and Settings UI behavior consistent across `src/` (Windows C#), `macos/Sources/` (macOS Swift), `linux/src/` (Linux C++17), and `android/` (Android Kotlin).
