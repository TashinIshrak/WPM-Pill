import Cocoa
import CoreGraphics
import CoreText
import CoreImage

struct PillMetrics {
    var logicalSize: CGSize
    var shadowPad: CGFloat
    var inkWidth: CGFloat
    var inkHeight: CGFloat
    var inkCenterOffsetX: CGFloat
    var inkCenterOffsetY: CGFloat
}

/// Single-source-of-truth renderer shared by both the live macOS floating pill
/// and the Settings Live Typing Stage preview.
/// Uses CoreText CTLineGetImageBounds with O(1) bounded memoization for pixel-exact optical centering.
final class PillRenderer {
    private struct RefYKey: Hashable {
        let family: String
        let sizeTenths: Int
        let bold: Bool
    }

    private struct InkKey: Hashable {
        let ref: RefYKey
        let text: String
    }

    private struct CachedRefY {
        let inkHeight: CGFloat
        let centerY: CGFloat
    }

    private struct CachedInk {
        let inkWidth: CGFloat
        let inkHeight: CGFloat
        let centerX: CGFloat
        let centerY: CGFloat
    }

    private static let cacheLock = NSLock()
    private static var refYCache: [RefYKey: CachedRefY] = [:]
    private static var inkCache: [InkKey: CachedInk] = [:]
    private static let deviceRGBSpace = CGColorSpaceCreateDeviceRGB()
    private static var _ciContext: CIContext?

    /// Releases GPU CoreImage preview resources when Settings window closes (saves ~15–30 MB idle RAM).
    static func releasePreviewResources() {
        cacheLock.lock()
        _ciContext = nil
        cacheLock.unlock()
    }

    private static func getPreviewCIContext() -> CIContext {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let ctx = _ciContext { return ctx }
        let created = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
        _ciContext = created
        return created
    }

    static func measureMetrics(wpm: Int, settings: AppSettings) -> PillMetrics {
        let text = String(wpm)
        let padX = CGFloat(settings.horizontalPadding)
        let padY = CGFloat(settings.verticalPadding)
        let minW = CGFloat(settings.minWidth)
        let minH = CGFloat(settings.pillHeight)
        let shadowPad: CGFloat = settings.showShadow ? 7.0 : 2.0

        let refKey = RefYKey(
            family: settings.fontFamily,
            sizeTenths: Int(round(settings.fontSize * 10.0)),
            bold: settings.fontBold
        )
        let inkKey = InkKey(ref: refKey, text: text)

        cacheLock.lock()
        let hit = inkCache[inkKey]
        cacheLock.unlock()

        let ink: CachedInk
        if let cached = hit {
            ink = cached
        } else {
            let font = FontLibrary.createFont(family: settings.fontFamily, size: CGFloat(settings.fontSize), bold: settings.fontBold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font]

            cacheLock.lock()
            let cachedRef = refYCache[refKey]
            cacheLock.unlock()

            let refY: CachedRefY
            if let existingRef = cachedRef {
                refY = existingRef
            } else {
                let refLine = CTLineCreateWithAttributedString(NSAttributedString(string: "08", attributes: attrs))
                let refBounds = CTLineGetImageBounds(refLine, nil)
                let computed = CachedRefY(
                    inkHeight: max(1.0, ceil(refBounds.height)),
                    centerY: refBounds.midY
                )
                cacheLock.lock()
                if refYCache.count >= 32 { refYCache.removeAll() }
                refYCache[refKey] = computed
                cacheLock.unlock()
                refY = computed
            }

            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            let bounds = CTLineGetImageBounds(line, nil)
            let computed = CachedInk(
                inkWidth: max(1.0, ceil(bounds.width)),
                inkHeight: refY.inkHeight,
                centerX: bounds.midX,
                centerY: refY.centerY
            )
            cacheLock.lock()
            if inkCache.count >= 256 { inkCache.removeAll() }
            inkCache[inkKey] = computed
            cacheLock.unlock()
            ink = computed
        }

        let pillW = max(minW, ink.inkWidth + padX * 2.0)
        let pillH = max(minH, ink.inkHeight + padY * 2.0)
        return PillMetrics(
            logicalSize: CGSize(width: ceil(pillW), height: ceil(pillH)),
            shadowPad: shadowPad,
            inkWidth: ink.inkWidth,
            inkHeight: ink.inkHeight,
            inkCenterOffsetX: ink.centerX,
            inkCenterOffsetY: ink.centerY
        )
    }

    static func roundedRectPath(in rect: CGRect, radius: CGFloat) -> CGPath {
        let clampedR = max(0.0, min(radius, min(rect.width, rect.height) * 0.5))
        if clampedR <= 0.5 {
            return CGPath(rect: rect, transform: nil)
        }
        return CGPath(roundedRect: rect, cornerWidth: clampedR, cornerHeight: clampedR, transform: nil)
    }

    /// Creates an anti-aliased pill mask image for macOS NSVisualEffectView behind-window live glass blur.
    static func createGlassMaskImage(size: CGSize, radius: CGFloat) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.setAllowsAntialiasing(true)
                ctx.setShouldAntialias(true)
                let path = roundedRectPath(in: rect, radius: radius)
                ctx.addPath(path)
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.fillPath()
            }
            return true
        }
    }

    /// Draws the complete WPM pill into a non-flipped CoreGraphics context (bottom-left origin)
    /// centered at `pillRect` inside the context.
    /// - Parameter stageBackdrop: Optional CGImage behind the pill for real CoreImage Gaussian blur in the Settings Live Stage.
    /// - Parameter drawWindowBackdropGlass: When true, leaves glass base translucent so macOS NSVisualEffectView shines through live!
    static func drawPill(
        in ctx: CGContext,
        pillRect: CGRect,
        wpm: Int,
        metrics: PillMetrics,
        settings: AppSettings,
        stageBackdrop: CGImage? = nil,
        useLiveVisualEffectBehind: Bool = false
    ) {
        ctx.saveGState()
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let maxR = min(pillRect.width, pillRect.height) * 0.5
        let radius = max(0.0, min(CGFloat(settings.cornerRadius), maxR))
        let pillPath = roundedRectPath(in: pillRect, radius: radius)

        // 1. Soft multi-pass neutral drop shadow (drawn outside pill body)
        if settings.showShadow {
            for s in stride(from: 3, through: 1, by: -1) {
                let sf = CGFloat(s)
                let expand = sf * 1.15
                let dy = sf * 0.70 // downward in bottom-left CG coordinates is -dy
                let shadowRect = CGRect(
                    x: pillRect.minX - expand * 0.45,
                    y: pillRect.minY - dy - expand * 0.2,
                    width: pillRect.width + expand * 0.9,
                    height: pillRect.height + expand * 0.4
                )
                let sr = radius > 0.5 ? min(radius + expand * 0.35, min(shadowRect.width, shadowRect.height) * 0.5) : 1.0
                let alpha = CGFloat((settings.glassEnabled ? 12 : 15) * (4 - s)) / 255.0
                ctx.saveGState()
                ctx.addPath(roundedRectPath(in: shadowRect, radius: sr))
                ctx.setFillColor(NSColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha).cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        // Resolve effective colors (including dynamic speed colors)
        var baseBg = settings.backgroundColor
        var baseText = settings.textColor
        if settings.useSpeedColors {
            let speedCol: RGBColor
            if wpm < settings.slowWpmThreshold {
                speedCol = settings.slowColor
            } else if wpm >= settings.fastWpmThreshold {
                speedCol = settings.fastColor
            } else {
                speedCol = settings.normalColor
            }
            if settings.speedColorTarget == .text {
                baseText = speedCol
            } else {
                baseBg = speedCol
            }
        }

        // 2. Pill fill (Glassmorphism or Matte)
        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.clip()

        if settings.glassEnabled {
            // In Live Stage preview, blur the real stage backdrop CGImage using CoreImage Gaussian + Vibrancy
            if let backdrop = stageBackdrop, !useLiveVisualEffectBehind {
                let backingScale = max(1.0, CGFloat(backdrop.width) / max(1.0, pillRect.width))
                if let frosted = createFrostedCGImage(
                    from: backdrop,
                    blurRadius: CGFloat(settings.glassBlurRadius) * backingScale,
                    saturation: CGFloat(settings.glassVibrancyPercent) / 100.0
                ) {
                    ctx.draw(frosted, in: pillRect)
                }
            }

            // Frosted translucent tint gradient
            let tintAlpha = max(0.05, min(0.90, CGFloat(settings.glassTintPercent) / 100.0))
            let topCol = baseBg.adjusted(brightness: 1.10, alpha: tintAlpha).cgColor
            let botCol = baseBg.adjusted(brightness: 0.90, alpha: min(0.92, tintAlpha + 0.05)).cgColor
            let tintLocs: [CGFloat] = [0.0, 1.0]
            if let grad = CGGradient(colorsSpace: deviceRGBSpace, colors: [topCol, botCol] as CFArray, locations: tintLocs) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: pillRect.midX, y: pillRect.maxY),
                    end: CGPoint(x: pillRect.midX, y: pillRect.minY),
                    options: []
                )
            }

            // Top optical specular sheen + inner 1px frosted edge
            if settings.glassHighlightPercent > 0 {
                let hf = CGFloat(settings.glassHighlightPercent) / 100.0
                let sheenH = max(2.0, pillRect.height * 0.52)
                let sheenTop = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: (62.0 / 255.0) * hf).cgColor
                let sheenBot = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0).cgColor
                let sheenLocs: [CGFloat] = [0.0, 1.0]
                if let sheenGrad = CGGradient(colorsSpace: deviceRGBSpace, colors: [sheenTop, sheenBot] as CFArray, locations: sheenLocs) {
                    ctx.drawLinearGradient(
                        sheenGrad,
                        start: CGPoint(x: pillRect.midX, y: pillRect.maxY),
                        end: CGPoint(x: pillRect.midX, y: pillRect.maxY - sheenH),
                        options: []
                    )
                }

                let innerRect = pillRect.insetBy(dx: 0.9, dy: 0.9)
                let innerR = max(0.0, radius - 0.9)
                ctx.addPath(roundedRectPath(in: innerRect, radius: innerR))
                ctx.setStrokeColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: (115.0 / 255.0) * hf).cgColor)
                ctx.setLineWidth(0.9)
                ctx.strokePath()
            }
        } else {
            // Crisp matte single-neutral tone sheen
            let topCol = baseBg.adjusted(brightness: 1.06, alpha: 0.98).cgColor
            let botCol = baseBg.adjusted(brightness: 0.94, alpha: 0.98).cgColor
            let matteLocs: [CGFloat] = [0.0, 1.0]
            if let grad = CGGradient(colorsSpace: deviceRGBSpace, colors: [topCol, botCol] as CFArray, locations: matteLocs) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: pillRect.midX, y: pillRect.maxY),
                    end: CGPoint(x: pillRect.midX, y: pillRect.minY),
                    options: []
                )
            }
        }
        ctx.restoreGState()

        // 3. Outer border hairline
        if settings.showBorder && settings.borderAlpha > 0 && settings.borderWidth >= 0.4 {
            let effAlpha: CGFloat
            if settings.glassEnabled {
                effAlpha = min(220.0, max(CGFloat(settings.borderAlpha), 40.0 + CGFloat(settings.glassHighlightPercent) * 0.7)) / 255.0
            } else {
                effAlpha = min(220.0, CGFloat(settings.borderAlpha)) / 255.0
            }
            let insetRect = pillRect.insetBy(dx: 0.5, dy: 0.5)
            let borderPath = roundedRectPath(in: insetRect, radius: max(0.0, radius - 0.5))
            ctx.addPath(borderPath)
            ctx.setStrokeColor(settings.borderColor.nsColor(alpha: effAlpha).cgColor)
            ctx.setLineWidth(max(0.5, CGFloat(settings.borderWidth)))
            ctx.strokePath()
        }

        // 4. Pixel-exact optically centered WPM digits ONLY (using CoreText baseline origin)
        let font = FontLibrary.createFont(family: settings.fontFamily, size: CGFloat(settings.fontSize), bold: settings.fontBold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: baseText.nsColor
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(wpm), attributes: attrs))
        let drawX = pillRect.midX - metrics.inkCenterOffsetX
        let drawY = pillRect.midY - metrics.inkCenterOffsetY

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: drawX, y: drawY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        ctx.restoreGState()
    }

    private static func createFrostedCGImage(from source: CGImage, blurRadius: CGFloat, saturation: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: source)
        let extent = input.extent
        let clamped = input.clampedToExtent()

        guard let blur = CIFilter(name: "CIGaussianBlur") else { return source }
        blur.setValue(clamped, forKey: kCIInputImageKey)
        blur.setValue(max(1.0, blurRadius * 0.65), forKey: kCIInputRadiusKey)
        var current = blur.outputImage?.cropped(to: extent) ?? input

        if saturation > 1.01, let sat = CIFilter(name: "CIColorControls") {
            sat.setValue(current, forKey: kCIInputImageKey)
            sat.setValue(saturation, forKey: kCIInputSaturationKey)
            current = sat.outputImage?.cropped(to: extent) ?? current
        }

        return getPreviewCIContext().createCGImage(current, from: extent)
    }

    // --- Shared Physics: Closed-form Critically Damped 2D Spring ---
    static func stepCriticallyDampedSpring(pos: inout Double, vel: inout Double, target: Double, omega: Double, dt: Double) {
        let d = pos - target
        let e = exp(-omega * dt)
        let vPlusWd = vel + omega * d
        pos = target + (d + vPlusWd * dt) * e
        vel = (vel - omega * vPlusWd * dt) * e
        if abs(pos - target) < 0.04 && abs(vel) < 0.5 {
            pos = target
            vel = 0.0
        }
    }

    // --- Shared Physics: High-Speed (> threshold WPM) Multi-Harmonic Shake ---
    static func computeTargetShakeStrength(wpm: Int, active: Bool, settings: AppSettings) -> Double {
        guard active, settings.shakeEnabled, wpm > settings.shakeWpmThreshold else { return 0.0 }
        let excess = Double(wpm - settings.shakeWpmThreshold)
        return 0.42 + min(1.03, (excess / 45.0) * 0.78)
    }

    static func computeShakeOffset(timeSec: Double, envelope: Double, intensityPercent: Int) -> (dx: Double, dy: Double) {
        let amp = 1.65 * (Double(intensityPercent) / 100.0) * envelope
        let nx = sin(timeSec * 58.0) * 0.65 + cos(timeSec * 97.0) * 0.35
        let ny = cos(timeSec * 69.0) * 0.62 + sin(timeSec * 113.0) * 0.38
        return (nx * amp, ny * amp * 0.72)
    }
}
