# Changelog

All notable changes to **WPMPill** are documented in this file.

## [v1.4.1] — 2026-12-25
### Added
- Native **macOS** Universal (`arm64` + `x86_64`) Swift / AppKit application (`WPMPill.app` & `WPMPill-macOS.dmg`) with 100% visual, preset, animation, and default-setting parity with Windows.
- Direct one-click **Download for Windows** and **Download for macOS** SVG buttons embedded in the repository README.
- Automated unified GitHub Release pipeline building both Windows (`WPMPill.exe`, `.zip`) and macOS (`WPMPill-macOS.dmg`, `.zip`) installers on `main` pushes with automatic version bumping.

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
