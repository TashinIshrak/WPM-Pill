import Cocoa
import CoreGraphics

/// Graphite neutral ramp with a single restrained warm brass/amber accent (#E2A44D).
/// Matches the Windows WPMPill unslopped design system 1:1.
enum UiPalette {
    static let sidebar = NSColor(srgbRed: 15/255, green: 15/255, blue: 16/255, alpha: 1)         // #0F0F10
    static let canvas = NSColor(srgbRed: 20/255, green: 20/255, blue: 21/255, alpha: 1)          // #141415
    static let surface = NSColor(srgbRed: 25/255, green: 25/255, blue: 27/255, alpha: 1)         // #19191B
    static let raised = NSColor(srgbRed: 35/255, green: 35/255, blue: 37/255, alpha: 1)          // #232325
    static let hover = NSColor(srgbRed: 43/255, green: 43/255, blue: 46/255, alpha: 1)           // #2B2B2E
    static let inputBg = NSColor(srgbRed: 17/255, green: 17/255, blue: 19/255, alpha: 1)         // #111113
    static let trackBg = NSColor(srgbRed: 46/255, green: 46/255, blue: 50/255, alpha: 1)         // #2E2E32

    static let hairline = NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 22/255)
    static let hairlineSoft = NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 14/255)
    static let topHighlight = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 28/255)

    static let textPrimary = NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 1)  // #EDEDED
    static let textSecondary = NSColor(srgbRed: 161/255, green: 161/255, blue: 166/255, alpha: 1)// #A1A1A6
    static let textMuted = NSColor(srgbRed: 142/255, green: 142/255, blue: 148/255, alpha: 1)    // #8E8E94

    static let accent = NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 1)        // #E2A44D
    static let accentHover = NSColor(srgbRed: 236/255, green: 178/255, blue: 96/255, alpha: 1)
    static let positive = NSColor(srgbRed: 76/255, green: 195/255, blue: 138/255, alpha: 1)      // #4CC38A
    static let negative = NSColor(srgbRed: 229/255, green: 72/255, blue: 77/255, alpha: 1)       // #E5484D
}

enum UiFonts {
    static func sans(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func mono(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }
}

enum NavIconKind: Int {
    case appearance = 0
    case glass = 1
    case shape = 2
    case timing = 3
    case stats = 4
    case position = 5
}

enum SocialIconKind: Int {
    case linktree = 0
    case youtube = 1
    case instagram = 2
    case facebook = 3
    case website = 4
}

enum UiDraw {
    static func fillAndStrokeRoundedRect(
        in ctx: CGContext,
        rect: CGRect,
        radius: CGFloat,
        fill: NSColor? = nil,
        stroke: NSColor? = nil,
        lineWidth: CGFloat = 1.0
    ) {
        let path = PillRenderer.roundedRectPath(in: rect, radius: radius)
        if let fill = fill {
            ctx.addPath(path)
            ctx.setFillColor(fill.cgColor)
            ctx.fillPath()
        }
        if let stroke = stroke {
            ctx.addPath(path)
            ctx.setStrokeColor(stroke.cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.strokePath()
        }
    }

    static func drawText(
        _ text: String,
        in rect: CGRect,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment = .left
    ) {
        let para = NSMutableParagraphStyle()
        para.alignment = alignment
        para.lineBreakMode = .byTruncatingTail

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: para
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let size = attrStr.size()
        let y = rect.origin.y + (rect.height - size.height) * 0.5
        attrStr.draw(in: CGRect(x: rect.origin.x, y: y, width: rect.width, height: ceil(size.height) + 1))
    }

    static func makeLabel(
        _ text: String,
        frame: NSRect,
        font: NSFont = UiFonts.sans(12),
        color: NSColor = UiPalette.textPrimary,
        alignment: NSTextAlignment = .left
    ) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.frame = frame
        lbl.font = font
        lbl.textColor = color
        lbl.alignment = alignment
        lbl.isBordered = false
        lbl.isBezeled = false
        lbl.drawsBackground = false
        lbl.isEditable = false
        lbl.isSelectable = false
        lbl.lineBreakMode = .byTruncatingTail
        return lbl
    }
}

/// Top-left-origin NSView matching Windows 4px coordinate grid cleanly.
class FlippedView: NSView {
    var bgColor: NSColor?
    var customDraw: ((CGContext, CGRect) -> Void)?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        if let bg = bgColor {
            ctx.setFillColor(bg.cgColor)
            ctx.fill(bounds)
        }
        customDraw?(ctx, bounds)
    }
}

/// Flipped interactive view with reliable hover tracking and pointing-hand cursor.
class InteractiveView: FlippedView {
    var isHovered = false
    var showHandCursor = true
    private var hoverTrackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if showHandCursor {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        needsDisplay = true
    }
}

/// Clickable hover-highlighted text label (used for top TashinsMotion Facebook link & Linktree URL).
final class ClickableLabel: InteractiveView {
    var text: String = "" { didSet { needsDisplay = true } }
    var font: NSFont = UiFonts.sans(11.5)
    var normalColor: NSColor = UiPalette.textMuted
    var hoverColor: NSColor = UiPalette.accent
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        UiDraw.drawText(
            text,
            in: bounds,
            font: font,
            color: isHovered ? hoverColor : normalColor,
            alignment: .left
        )
    }
}

/// Crisp two-tone compound wordmark ("WPM " in primary ivory + "Pill" in warm brass).
final class TwoToneWordmark: FlippedView {
    var partOne: String = "WPM "
    var partTwo: String = "Pill"
    var colorOne: NSColor = UiPalette.textPrimary
    var colorTwo: NSColor = UiPalette.accent
    var font: NSFont = UiFonts.sans(19.0, weight: .bold)

    override func draw(_ dirtyRect: NSRect) {
        let attr = NSMutableAttributedString(string: partOne, attributes: [
            .font: font,
            .foregroundColor: colorOne
        ])
        attr.append(NSAttributedString(string: partTwo, attributes: [
            .font: font,
            .foregroundColor: colorTwo
        ]))
        let size = attr.size()
        let y = (bounds.height - size.height) * 0.5
        attr.draw(at: NSPoint(x: 0, y: y))
    }
}

/// Quiet sidebar navigation row with 16x16 1.5px vector line icon, raised active state,
/// and a 2.5px warm amber indicator tick.
final class NavItem: InteractiveView {
    var iconKind: NavIconKind = .appearance
    var title: String = "" { didSet { needsDisplay = true } }
    var isActive: Bool = false {
        didSet {
            if isActive != oldValue { needsDisplay = true }
        }
    }
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        if isActive || isHovered {
            let fill = isActive ? UiPalette.raised : NSColor(srgbRed: 24/255, green: 24/255, blue: 26/255, alpha: 1)
            UiDraw.fillAndStrokeRoundedRect(
                in: ctx,
                rect: rect,
                radius: 8,
                fill: fill,
                stroke: isActive ? UiPalette.hairline : nil
            )
            if isActive {
                ctx.setStrokeColor(UiPalette.topHighlight.cgColor)
                ctx.setLineWidth(1.0)
                ctx.move(to: CGPoint(x: rect.minX + 8, y: rect.minY + 0.5))
                ctx.addLine(to: CGPoint(x: rect.maxX - 8, y: rect.minY + 0.5))
                ctx.strokePath()
            }
        }

        if isActive {
            let tickRect = CGRect(x: 2.0, y: (bounds.height - 14.0) * 0.5, width: 2.5, height: 14.0)
            UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: tickRect, radius: 1.25, fill: UiPalette.accent)
        }

        let iconCol = isActive ? UiPalette.textPrimary : (isHovered ? UiPalette.textSecondary : UiPalette.textMuted)
        drawVectorIcon(in: ctx, kind: iconKind, x: 14.0, y: (bounds.height - 16.0) * 0.5, color: iconCol)

        let textCol = (isActive || isHovered) ? UiPalette.textPrimary : UiPalette.textSecondary
        UiDraw.drawText(
            title,
            in: CGRect(x: 40, y: 0, width: bounds.width - 48, height: bounds.height),
            font: UiFonts.sans(12.5, weight: isActive ? .medium : .regular),
            color: textCol,
            alignment: .left
        )
    }

    private func drawVectorIcon(in ctx: CGContext, kind: NavIconKind, x: CGFloat, y: CGFloat, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch kind {
        case .appearance:
            ctx.strokeEllipse(in: CGRect(x: x + 2, y: y + 2, width: 12, height: 12))
            ctx.addArc(
                center: CGPoint(x: x + 8, y: y + 8),
                radius: 3.0,
                startAngle: -35.0 * .pi / 180.0,
                endAngle: 145.0 * .pi / 180.0,
                clockwise: false
            )
            ctx.strokePath()

        case .glass:
            ctx.addPath(PillRenderer.roundedRectPath(in: CGRect(x: x + 1.5, y: y + 1.5, width: 9, height: 9), radius: 2.5))
            ctx.strokePath()
            ctx.addPath(PillRenderer.roundedRectPath(in: CGRect(x: x + 5.5, y: y + 5.5, width: 9, height: 9), radius: 2.5))
            ctx.strokePath()

        case .shape:
            ctx.addPath(PillRenderer.roundedRectPath(in: CGRect(x: x + 1.5, y: y + 4, width: 13, height: 8), radius: 4.0))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: x + 5, y: y + 8))
            ctx.addLine(to: CGPoint(x: x + 11, y: y + 8))
            ctx.strokePath()

        case .timing:
            ctx.strokeEllipse(in: CGRect(x: x + 2, y: y + 3.5, width: 12, height: 11.5))
            ctx.move(to: CGPoint(x: x + 6, y: y + 1.5))
            ctx.addLine(to: CGPoint(x: x + 10, y: y + 1.5))
            ctx.move(to: CGPoint(x: x + 8, y: y + 9.2))
            ctx.addLine(to: CGPoint(x: x + 11, y: y + 6.8))
            ctx.strokePath()

        case .stats:
            ctx.move(to: CGPoint(x: x + 3.5, y: y + 13.5))
            ctx.addLine(to: CGPoint(x: x + 3.5, y: y + 9.0))
            ctx.move(to: CGPoint(x: x + 8.0, y: y + 13.5))
            ctx.addLine(to: CGPoint(x: x + 8.0, y: y + 4.0))
            ctx.move(to: CGPoint(x: x + 12.5, y: y + 13.5))
            ctx.addLine(to: CGPoint(x: x + 12.5, y: y + 6.5))
            ctx.strokePath()

        case .position:
            ctx.move(to: CGPoint(x: x + 3, y: y + 2.5))
            ctx.addLine(to: CGPoint(x: x + 6, y: y + 2.5))
            ctx.move(to: CGPoint(x: x + 4.5, y: y + 2.5))
            ctx.addLine(to: CGPoint(x: x + 4.5, y: y + 13.5))
            ctx.move(to: CGPoint(x: x + 3, y: y + 13.5))
            ctx.addLine(to: CGPoint(x: x + 6, y: y + 13.5))
            ctx.strokePath()
            ctx.addPath(PillRenderer.roundedRectPath(in: CGRect(x: x + 8.5, y: y + 5.5, width: 6.5, height: 5), radius: 2.5))
            ctx.strokePath()
        }

        ctx.restoreGState()
    }
}

/// Precision graphite slider with warm amber active track and subtle circular thumb.
final class ModernSlider: InteractiveView {
    var minimum: Double = 0 {
        didSet {
            if _value < minimum { _value = minimum }
            needsDisplay = true
        }
    }
    var maximum: Double = 100 {
        didSet {
            if _value > maximum { _value = maximum }
            needsDisplay = true
        }
    }
    var step: Double = 1
    var isEnabled: Bool = true {
        didSet {
            showHandCursor = isEnabled
            needsDisplay = true
        }
    }
    var onValueChanged: ((Double) -> Void)?

    private var _value: Double = 50
    private var isDragging = false

    var value: Double {
        get { _value }
        set {
            let v = snap(newValue)
            if abs(v - _value) > 1e-9 {
                _value = v
                needsDisplay = true
                onValueChanged?(v)
            }
        }
    }

    func setValueSilent(_ val: Double) {
        _value = snap(val)
        needsDisplay = true
    }

    private func snap(_ raw: Double) -> Double {
        let clamped = max(minimum, min(maximum, raw))
        let s = step > 0 ? step : 1.0
        let steps = round((clamped - minimum) / s)
        let snapped = max(minimum, min(maximum, minimum + steps * s))
        return (snapped * 10000.0).rounded() / 10000.0
    }

    private func updateFromEvent(_ event: NSEvent) {
        guard isEnabled else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let pad: CGFloat = 8.0
        let trackW = max(1.0, bounds.width - pad * 2.0)
        let t = max(0.0, min(1.0, Double((pt.x - pad) / trackW)))
        value = minimum + t * (maximum - minimum)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isDragging = true
        updateFromEvent(event)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if isDragging {
            updateFromEvent(event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            isDragging = false
            needsDisplay = true
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard isEnabled else { return }
        let dy = event.scrollingDeltaY
        if abs(dy) < 0.2 { return }
        value = _value + (dy > 0 ? step : -step)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let pad: CGFloat = 8.0
        let cy = bounds.height * 0.5
        let trackH: CGFloat = 3.5
        let trackW = max(1.0, bounds.width - pad * 2.0)
        let ratio = (maximum > minimum) ? max(0.0, min(1.0, (_value - minimum) / (maximum - minimum))) : 0.0
        let thumbX = pad + CGFloat(ratio) * trackW

        let trackRect = CGRect(x: pad, y: cy - trackH * 0.5, width: trackW, height: trackH)
        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: trackRect, radius: trackH * 0.5, fill: UiPalette.trackBg)

        if ratio > 0.002 {
            let activeW = max(trackH, min(trackW, thumbX - pad))
            let activeRect = CGRect(x: pad, y: cy - trackH * 0.5, width: activeW, height: trackH)
            UiDraw.fillAndStrokeRoundedRect(
                in: ctx,
                rect: activeRect,
                radius: trackH * 0.5,
                fill: isEnabled ? UiPalette.accent : UiPalette.textMuted
            )
        }

        let r: CGFloat = isDragging ? 6.5 : (isHovered && isEnabled ? 6.0 : 5.5)
        let thumbRect = CGRect(x: thumbX - r, y: cy - r, width: r * 2.0, height: r * 2.0)
        ctx.setFillColor((isEnabled ? UiPalette.textPrimary : UiPalette.textMuted).cgColor)
        ctx.fillEllipse(in: thumbRect)
        ctx.setStrokeColor(NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 140/255).cgColor)
        ctx.setLineWidth(1.0)
        ctx.strokeEllipse(in: thumbRect)
    }
}

/// Quiet graphite toggle switch with warm brass active state (36x20).
final class ModernToggle: InteractiveView {
    var onCheckedChanged: ((Bool) -> Void)?
    private var _checked = false

    var isOn: Bool {
        get { _checked }
        set {
            if _checked != newValue {
                _checked = newValue
                needsDisplay = true
                onCheckedChanged?(newValue)
            }
        }
    }

    func setCheckedSilent(_ val: Bool) {
        _checked = val
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        isOn = !_checked
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        let rad = rect.height * 0.5

        let bg: NSColor
        if _checked {
            bg = isHovered ? UiPalette.accentHover : UiPalette.accent
        } else {
            bg = isHovered ? NSColor(srgbRed: 56/255, green: 56/255, blue: 62/255, alpha: 1) : UiPalette.trackBg
        }

        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: rect, radius: rad, fill: bg)

        let knobSize = rect.height - 5.0
        let kx = _checked ? (rect.maxX - knobSize - 2.5) : (rect.minX + 2.5)
        let ky = rect.minY + 2.5
        let knobCol = _checked ? NSColor(srgbRed: 20/255, green: 18/255, blue: 15/255, alpha: 1) : UiPalette.textPrimary
        ctx.setFillColor(knobCol.cgColor)
        ctx.fillEllipse(in: CGRect(x: kx, y: ky, width: knobSize, height: knobSize))
    }
}

/// Quiet recessed segmented control (nested radius: outer 8px, inner 5.5px).
final class SegmentedControl: InteractiveView {
    var items: [String] = [] { didSet { needsDisplay = true } }
    var font: NSFont = UiFonts.sans(11.5)
    var onSelectedIndexChanged: ((Int) -> Void)?

    private var _selectedIndex: Int = 0
    private var hoverIndex: Int = -1

    var selectedIndex: Int {
        get { _selectedIndex }
        set {
            if newValue >= 0 && newValue < items.count && _selectedIndex != newValue {
                _selectedIndex = newValue
                needsDisplay = true
                onSelectedIndexChanged?(newValue)
            }
        }
    }

    func setSelectedSilent(_ idx: Int) {
        if idx >= 0 && idx < items.count {
            _selectedIndex = idx
            needsDisplay = true
        }
    }

    private func hitIndex(x: CGFloat) -> Int {
        guard !items.isEmpty else { return -1 }
        let idx = Int((x / max(1.0, bounds.width)) * CGFloat(items.count))
        return max(0, min(items.count - 1, idx))
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let h = hitIndex(x: pt.x)
        if h != hoverIndex {
            hoverIndex = h
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoverIndex = -1
        super.mouseExited(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let idx = hitIndex(x: pt.x)
        if idx >= 0 { selectedIndex = idx }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let outer = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: outer, radius: 8, fill: UiPalette.inputBg, stroke: UiPalette.hairline)

        guard !items.isEmpty else { return }

        let pad: CGFloat = 2.5
        let segW = (bounds.width - pad * 2.0) / CGFloat(items.count)
        for i in 0..<items.count {
            let seg = CGRect(x: pad + CGFloat(i) * segW, y: pad, width: segW, height: bounds.height - pad * 2.0)
            let sel = (i == _selectedIndex)
            let hov = (i == hoverIndex && !sel)

            if sel || hov {
                let pill = CGRect(x: seg.minX + 0.5, y: seg.minY, width: seg.width - 1.0, height: seg.height)
                let fill = sel ? UiPalette.raised : NSColor(srgbRed: 26/255, green: 26/255, blue: 29/255, alpha: 1)
                UiDraw.fillAndStrokeRoundedRect(
                    in: ctx,
                    rect: pill,
                    radius: 5.5,
                    fill: fill,
                    stroke: sel ? UiPalette.hairline : nil
                )
                if sel {
                    ctx.setStrokeColor(UiPalette.topHighlight.cgColor)
                    ctx.setLineWidth(1.0)
                    ctx.move(to: CGPoint(x: pill.minX + 6, y: pill.minY + 0.5))
                    ctx.addLine(to: CGPoint(x: pill.maxX - 6, y: pill.minY + 0.5))
                    ctx.strokePath()
                }
            }

            let tc = (sel || hov) ? UiPalette.textPrimary : UiPalette.textMuted
            UiDraw.drawText(items[i], in: seg, font: font, color: tc, alignment: .center)
        }
    }
}

/// Custom dark graphite dropdown selector for curated default fonts (DM Sans first).
final class ModernSelect: InteractiveView {
    var items: [String] = [] { didSet { needsDisplay = true } }
    var placeholder: String = "" { didSet { needsDisplay = true } }
    var font: NSFont = UiFonts.sans(12.0)
    var onSelectedChanged: ((String) -> Void)?

    private var _selected: String = ""

    var selectedItem: String {
        get { _selected }
        set {
            if _selected != newValue {
                _selected = newValue
                needsDisplay = true
                onSelectedChanged?(newValue)
            }
        }
    }

    func setSelectedSilent(_ item: String) {
        _selected = item
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard !items.isEmpty else { return }
        let menu = NSMenu()
        menu.font = font
        for val in items {
            let mi = NSMenuItem(title: val, action: #selector(handleMenuSelect(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = val
            if val.caseInsensitiveCompare(_selected) == .orderedSame {
                mi.state = .on
            }
            menu.addItem(mi)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }

    @objc private func handleMenuSelect(_ sender: NSMenuItem) {
        if let val = sender.representedObject as? String {
            selectedItem = val
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        let borderCol = isHovered ? NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 44/255) : UiPalette.hairline
        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: rect, radius: 7, fill: isHovered ? UiPalette.hover : UiPalette.raised, stroke: borderCol)

        let hasVal = !_selected.isEmpty
        let display = hasVal ? _selected : placeholder
        UiDraw.drawText(
            display,
            in: CGRect(x: 10, y: 0, width: bounds.width - 30, height: bounds.height),
            font: font,
            color: hasVal ? UiPalette.textPrimary : UiPalette.textMuted,
            alignment: .left
        )

        let cx = bounds.width - 15.0
        let cy = bounds.height * 0.5 - 1.5
        ctx.setStrokeColor(UiPalette.textMuted.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: cx - 3.5, y: cy))
        ctx.addLine(to: CGPoint(x: cx, y: cy + 3.5))
        ctx.addLine(to: CGPoint(x: cx + 3.5, y: cy))
        ctx.strokePath()
    }
}

/// Searchable dark graphite popup selector for browsing all installed macOS system fonts.
final class SystemFontSelect: InteractiveView {
    var fontsProvider: (() -> [String])?
    var onFontSelected: ((String) -> Void)?

    private var cachedFonts: [String]?
    private var _selected: String = ""
    private var placeholder: String = "Browse system fonts"
    private var activePopup: SystemFontPopupController?

    var selectedFont: String {
        get { _selected }
        set {
            if _selected != newValue {
                _selected = newValue
                needsDisplay = true
                onFontSelected?(newValue)
            }
        }
    }

    func setSelectedSilent(_ fontName: String) {
        _selected = fontName
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if cachedFonts == nil, let prov = fontsProvider {
            let list = prov()
            cachedFonts = list
            if !list.isEmpty {
                placeholder = "Browse system fonts (\(list.count))"
                needsDisplay = true
            }
        }
        guard let fonts = cachedFonts, !fonts.isEmpty, let win = window else { return }

        activePopup?.close()
        let popup = SystemFontPopupController(
            allFonts: fonts,
            current: _selected,
            onChoose: { [weak self] chosen in
                self?.selectedFont = chosen
                self?.activePopup = nil
            },
            onClose: { [weak self] in
                self?.activePopup = nil
            }
        )
        activePopup = popup

        let localBottomLeft = NSPoint(x: 0, y: bounds.height + 4)
        let winPt = convert(localBottomLeft, to: nil)
        let screenPt = win.convertPoint(toScreen: winPt)
        let screenTop = win.convertPoint(toScreen: convert(NSPoint(x: 0, y: 0), to: nil))
        popup.show(below: screenPt, fallbackAbove: screenTop, parentWindow: win)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        let borderCol = isHovered ? NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 44/255) : UiPalette.hairline
        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: rect, radius: 7, fill: isHovered ? UiPalette.hover : UiPalette.raised, stroke: borderCol)

        let hasVal = !_selected.isEmpty
        let display = hasVal ? _selected : placeholder
        UiDraw.drawText(
            display,
            in: CGRect(x: 10, y: 0, width: bounds.width - 30, height: bounds.height),
            font: UiFonts.sans(12.0),
            color: hasVal ? UiPalette.textPrimary : UiPalette.textMuted,
            alignment: .left
        )

        let cx = bounds.width - 15.0
        let cy = bounds.height * 0.5 - 1.5
        ctx.setStrokeColor(UiPalette.textMuted.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: cx - 3.5, y: cy))
        ctx.addLine(to: CGPoint(x: cx, y: cy + 3.5))
        ctx.addLine(to: CGPoint(x: cx + 3.5, y: cy))
        ctx.strokePath()
    }

    private final class KeyablePopupPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private final class SystemFontPopupController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
        private let allFonts: [String]
        private let current: String
        private let onChoose: (String) -> Void
        private let onClose: () -> Void
        private let panel: KeyablePopupPanel
        private let searchField: NSTextField
        private let listView: FontListView
        private var filtered: [String] = []
        private var closed = false

        init(allFonts: [String], current: String, onChoose: @escaping (String) -> Void, onClose: @escaping () -> Void) {
            self.allFonts = allFonts
            self.current = current
            self.onChoose = onChoose
            self.onClose = onClose

            panel = KeyablePopupPanel(
                contentRect: NSRect(x: 0, y: 0, width: 256, height: 296),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .popUpMenu
            panel.appearance = NSAppearance(named: .darkAqua)

            let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 256, height: 296))
            root.customDraw = { ctx, bounds in
                let r = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1, height: bounds.height - 1)
                UiDraw.fillAndStrokeRoundedRect(
                    in: ctx,
                    rect: r,
                    radius: 8,
                    fill: UiPalette.surface,
                    stroke: NSColor(srgbRed: 48/255, green: 48/255, blue: 54/255, alpha: 1)
                )
            }

            let searchHost = FlippedView(frame: NSRect(x: 8, y: 8, width: 240, height: 28))
            searchHost.customDraw = { ctx, b in
                let r = CGRect(x: 0.5, y: 0.5, width: b.width - 1, height: b.height - 1)
                UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: r, radius: 6, fill: UiPalette.inputBg, stroke: UiPalette.hairline)
            }

            searchField = NSTextField(frame: NSRect(x: 8, y: 5, width: 224, height: 18))
            searchField.isBezeled = false
            searchField.isBordered = false
            searchField.drawsBackground = false
            searchField.focusRingType = .none
            searchField.font = UiFonts.sans(12.0)
            searchField.textColor = UiPalette.textPrimary
            searchField.placeholderAttributedString = NSAttributedString(
                string: "Search fonts",
                attributes: [.font: UiFonts.sans(12.0), .foregroundColor: UiPalette.textMuted]
            )
            searchHost.addSubview(searchField)
            root.addSubview(searchHost)

            listView = FontListView(frame: NSRect(x: 4, y: 42, width: 248, height: 248))
            root.addSubview(listView)
            panel.contentView = root

            super.init()

            panel.delegate = self
            searchField.delegate = self
            listView.onItemClicked = { [weak self] chosen in
                guard let self = self else { return }
                self.onChoose(chosen)
                self.close()
            }
            applyFilter()
        }

        func show(below bottomLeftScreen: NSPoint, fallbackAbove topLeftScreen: NSPoint, parentWindow: NSWindow) {
            let w: CGFloat = 256
            let h: CGFloat = 296
            var x = bottomLeftScreen.x
            var y = bottomLeftScreen.y - h

            if let screen = parentWindow.screen ?? NSScreen.main {
                let vf = screen.visibleFrame
                if x + w > vf.maxX - 8 { x = vf.maxX - w - 8 }
                if x < vf.minX + 8 { x = vf.minX + 8 }
                if y < vf.minY + 8 { y = topLeftScreen.y + 4 }
                if y + h > vf.maxY - 8 { y = vf.maxY - h - 8 }
            }

            panel.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(searchField)
        }

        func close() {
            guard !closed else { return }
            closed = true
            panel.orderOut(nil)
            onClose()
        }

        func windowDidResignKey(_ notification: Notification) {
            close()
        }

        func controlTextDidChange(_ obj: Notification) {
            applyFilter()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                close()
                return true
            }
            if commandSelector == #selector(NSResponder.moveDown(_:)) {
                listView.moveSelection(1)
                return true
            }
            if commandSelector == #selector(NSResponder.moveUp(_:)) {
                listView.moveSelection(-1)
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if let picked = listView.getHighlightedOrFirst() {
                    onChoose(picked)
                }
                close()
                return true
            }
            return false
        }

        private func applyFilter() {
            let q = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty {
                filtered = allFonts
            } else {
                filtered = allFonts.filter { $0.range(of: q, options: .caseInsensitive) != nil }
            }
            listView.setItems(filtered, current: current)
        }
    }

    private final class FontListView: InteractiveView {
        private let rowH: CGFloat = 26.0
        private var items: [String] = []
        private var selectedName: String = ""
        private var scrollOffset: Int = 0
        private var hoverIdx: Int = -1
        var onItemClicked: ((String) -> Void)?

        func setItems(_ list: [String], current: String) {
            items = list
            selectedName = current
            scrollOffset = 0
            hoverIdx = items.isEmpty ? -1 : 0

            for (i, name) in items.enumerated() where name.caseInsensitiveCompare(selectedName) == .orderedSame {
                hoverIdx = i
                let vis = max(1, Int(bounds.height / rowH))
                scrollOffset = max(0, i - vis / 2)
                clampScroll()
                break
            }
            needsDisplay = true
        }

        func moveSelection(_ delta: Int) {
            guard !items.isEmpty else { return }
            hoverIdx = max(0, min(items.count - 1, hoverIdx + delta))
            let vis = max(1, Int(bounds.height / rowH))
            if hoverIdx < scrollOffset { scrollOffset = hoverIdx }
            if hoverIdx >= scrollOffset + vis { scrollOffset = hoverIdx - vis + 1 }
            clampScroll()
            needsDisplay = true
        }

        func getHighlightedOrFirst() -> String? {
            guard !items.isEmpty else { return nil }
            if hoverIdx >= 0 && hoverIdx < items.count { return items[hoverIdx] }
            return items[0]
        }

        private func clampScroll() {
            let vis = max(1, Int(bounds.height / rowH))
            let maxScroll = max(0, items.count - vis)
            scrollOffset = max(0, min(maxScroll, scrollOffset))
        }

        override func scrollWheel(with event: NSEvent) {
            let dy = event.scrollingDeltaY
            if abs(dy) < 0.2 { return }
            let step = event.hasPreciseScrollingDeltas ? max(1, Int(abs(dy) / 8.0)) : 3
            scrollOffset += (dy > 0 ? -step : step)
            clampScroll()
            needsDisplay = true
        }

        override func mouseMoved(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            let idx = scrollOffset + Int(pt.y / rowH)
            let clamped = (idx >= 0 && idx < items.count) ? idx : -1
            if clamped != hoverIdx {
                hoverIdx = clamped
                needsDisplay = true
            }
        }

        override func mouseDown(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            let idx = scrollOffset + Int(pt.y / rowH)
            if idx >= 0 && idx < items.count {
                onItemClicked?(items[idx])
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            ctx.setFillColor(UiPalette.surface.cgColor)
            ctx.fill(bounds)

            if items.isEmpty {
                UiDraw.drawText("No matching fonts", in: bounds, font: UiFonts.sans(11.5), color: UiPalette.textMuted, alignment: .center)
                return
            }

            let vis = Int(bounds.height / rowH) + 1
            let end = min(items.count, scrollOffset + vis)
            let contentW = bounds.width - 10.0

            for i in scrollOffset..<end {
                let y = CGFloat(i - scrollOffset) * rowH
                let name = items[i]
                let isSel = name.caseInsensitiveCompare(selectedName) == .orderedSame
                let isHov = (i == hoverIdx)

                if isHov || isSel {
                    let rr = CGRect(x: 4, y: y + 1, width: contentW - 6, height: rowH - 2)
                    let fill = isHov ? UiPalette.raised : NSColor(srgbRed: 30/255, green: 30/255, blue: 33/255, alpha: 1)
                    UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: rr, radius: 6, fill: fill)
                }

                let tc = isSel ? UiPalette.accent : (isHov ? UiPalette.textPrimary : UiPalette.textSecondary)
                UiDraw.drawText(
                    name,
                    in: CGRect(x: 12, y: y, width: contentW - 18, height: rowH),
                    font: UiFonts.sans(11.8),
                    color: tc,
                    alignment: .left
                )
            }

            let totalVis = max(1, Int(bounds.height / rowH))
            if items.count > totalVis {
                let thumbH = max(22.0, (CGFloat(totalVis) / CGFloat(items.count)) * (bounds.height - 8.0))
                let maxScroll = max(1.0, CGFloat(items.count - totalVis))
                let thumbY = 4.0 + (CGFloat(scrollOffset) / maxScroll) * (bounds.height - 8.0 - thumbH)
                let tr = CGRect(x: bounds.width - 6.0, y: thumbY, width: 3.5, height: thumbH)
                UiDraw.fillAndStrokeRoundedRect(
                    in: ctx,
                    rect: tr,
                    radius: 1.75,
                    fill: NSColor(srgbRed: 72/255, green: 72/255, blue: 78/255, alpha: 1)
                )
            }
        }
    }
}

/// Quiet graphite flat button (supports optional swatch dot and right-aligned mono meta label).
final class FlatButton: InteractiveView {
    var title: String = "" { didSet { needsDisplay = true } }
    var swatchColor: NSColor? { didSet { needsDisplay = true } }
    var textColor: NSColor = UiPalette.textPrimary { didSet { needsDisplay = true } }
    var hoverTextColor: NSColor? { didSet { needsDisplay = true } }
    var rightMeta: String? { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 7
    var leftAlign: Bool = false
    var font: NSFont = UiFonts.sans(12.0)
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        let border = isHovered ? NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 40/255) : UiPalette.hairline
        UiDraw.fillAndStrokeRoundedRect(
            in: ctx,
            rect: rect,
            radius: cornerRadius,
            fill: isHovered ? UiPalette.hover : UiPalette.raised,
            stroke: border
        )

        var left: CGFloat = 10.0
        if let swCol = swatchColor {
            let sw: CGFloat = 8.0
            let swRect = CGRect(x: 10.0, y: (bounds.height - sw) * 0.5, width: sw, height: sw)
            ctx.setFillColor(swCol.cgColor)
            ctx.fillEllipse(in: swRect)
            ctx.setStrokeColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 70/255).cgColor)
            ctx.setLineWidth(1.0)
            ctx.strokeEllipse(in: swRect)
            left = 24.0
        }

        let tc = (isHovered && hoverTextColor != nil) ? hoverTextColor! : textColor
        if leftAlign || (rightMeta != nil && !rightMeta!.isEmpty) {
            UiDraw.drawText(
                title,
                in: CGRect(x: left, y: 0, width: bounds.width - left - 10, height: bounds.height),
                font: font,
                color: tc,
                alignment: .left
            )
        } else {
            let xOff: CGFloat = swatchColor != nil ? 18.0 : 0.0
            let rightPad: CGFloat = swatchColor != nil ? 4.0 : 0.0
            UiDraw.drawText(
                title,
                in: CGRect(x: xOff, y: 0, width: bounds.width - xOff - rightPad, height: bounds.height),
                font: font,
                color: tc,
                alignment: .center
            )
        }

        if let meta = rightMeta, !meta.isEmpty {
            UiDraw.drawText(
                meta,
                in: CGRect(x: 0, y: 0, width: bounds.width - 10, height: bounds.height),
                font: UiFonts.mono(10.5),
                color: UiPalette.textMuted,
                alignment: .right
            )
        }
    }
}

/// Hairline-ruled graphite settings group container with optional horizontal row dividers.
final class RuledGroup: FlippedView {
    var title: String = "" { didSet { needsDisplay = true } }
    var dividerYs: [CGFloat] = [] { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: rect, radius: 12, fill: UiPalette.surface, stroke: UiPalette.hairline)

        if !title.isEmpty {
            UiDraw.drawText(
                title,
                in: CGRect(x: 16, y: 8, width: bounds.width - 32, height: 18),
                font: UiFonts.sans(12.0, weight: .semibold),
                color: UiPalette.textSecondary,
                alignment: .left
            )
        }

        if !dividerYs.isEmpty {
            ctx.setStrokeColor(UiPalette.hairlineSoft.cgColor)
            ctx.setLineWidth(1.0)
            for y in dividerYs {
                ctx.move(to: CGPoint(x: 16, y: y + 0.5))
                ctx.addLine(to: CGPoint(x: bounds.width - 16, y: y + 0.5))
            }
            ctx.strokePath()
        }
    }
}

/// Compact color swatch chip with #RRGGBB readout opening native macOS NSColorPanel.
final class ColorPickerChip: InteractiveView {
    private static weak var activeChip: ColorPickerChip?

    var onColorChanged: ((RGBColor) -> Void)?
    private var _color = RGBColor(0, 0, 0)

    var selectedColor: RGBColor {
        get { _color }
        set {
            if _color != newValue {
                _color = newValue
                needsDisplay = true
                onColorChanged?(newValue)
            }
        }
    }

    func setColorSilent(_ c: RGBColor) {
        _color = c
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        ColorPickerChip.activeChip = self
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = _color.nsColor
        panel.setTarget(self)
        panel.setAction(#selector(handleColorPanelChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func handleColorPanelChanged(_ sender: NSColorPanel) {
        guard ColorPickerChip.activeChip === self else { return }
        selectedColor = RGBColor.from(sender.color)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        let border = isHovered ? NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 55/255) : UiPalette.hairline
        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: rect, radius: 7, fill: isHovered ? UiPalette.hover : UiPalette.inputBg, stroke: border)

        let swRect = CGRect(x: 6, y: 5, width: 16, height: bounds.height - 10)
        UiDraw.fillAndStrokeRoundedRect(
            in: ctx,
            rect: swRect,
            radius: 4,
            fill: _color.nsColor,
            stroke: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 70/255)
        )

        UiDraw.drawText(
            _color.hexString,
            in: CGRect(x: 28, y: 0, width: bounds.width - 32, height: bounds.height),
            font: UiFonts.mono(11.5),
            color: UiPalette.textPrimary,
            alignment: .left
        )
    }
}

/// Compact 1.5px vector social icon button matching the graphite + warm brass theme.
final class SocialIconButton: InteractiveView {
    var kind: SocialIconKind = .linktree
    var url: String = ""

    override func mouseDown(with event: NSEvent) {
        if let u = URL(string: url) {
            NSWorkspace.shared.open(u)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let rect = CGRect(x: 0.5, y: 0.5, width: bounds.width - 1.5, height: bounds.height - 1.5)
        let border = isHovered ? NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 46/255) : UiPalette.hairline
        UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: rect, radius: 7, fill: isHovered ? UiPalette.raised : UiPalette.surface, stroke: border)

        let col = isHovered ? UiPalette.accent : UiPalette.textSecondary
        let cx = bounds.width * 0.5
        let cy = bounds.height * 0.5

        ctx.saveGState()
        ctx.setStrokeColor(col.cgColor)
        ctx.setFillColor(col.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch kind {
        case .linktree:
            ctx.move(to: CGPoint(x: cx, y: cy - 6))
            ctx.addLine(to: CGPoint(x: cx, y: cy + 1.5))
            ctx.move(to: CGPoint(x: cx, y: cy + 2.5))
            ctx.addLine(to: CGPoint(x: cx, y: cy + 6))
            ctx.move(to: CGPoint(x: cx - 5.2, y: cy - 1.2))
            ctx.addLine(to: CGPoint(x: cx + 5.2, y: cy - 1.2))
            ctx.move(to: CGPoint(x: cx - 3.8, y: cy - 4.8))
            ctx.addLine(to: CGPoint(x: cx + 3.8, y: cy + 2.4))
            ctx.move(to: CGPoint(x: cx + 3.8, y: cy - 4.8))
            ctx.addLine(to: CGPoint(x: cx - 3.8, y: cy + 2.4))
            ctx.strokePath()

        case .youtube:
            ctx.addPath(PillRenderer.roundedRectPath(in: CGRect(x: cx - 7.5, y: cy - 5.2, width: 15, height: 10.4), radius: 3.0))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: cx - 2, y: cy - 2.6))
            ctx.addLine(to: CGPoint(x: cx - 2, y: cy + 2.6))
            ctx.addLine(to: CGPoint(x: cx + 3, y: cy))
            ctx.closePath()
            ctx.fillPath()

        case .instagram:
            ctx.addPath(PillRenderer.roundedRectPath(in: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12), radius: 3.2))
            ctx.strokePath()
            ctx.strokeEllipse(in: CGRect(x: cx - 2.8, y: cy - 2.8, width: 5.6, height: 5.6))
            ctx.fillEllipse(in: CGRect(x: cx + 2.7, y: cy - 4.2, width: 1.8, height: 1.8))

        case .facebook:
            ctx.addArc(
                center: CGPoint(x: cx + 2.6, y: cy - 3.4),
                radius: 3.1,
                startAngle: .pi,
                endAngle: 1.53 * .pi,
                clockwise: false
            )
            ctx.move(to: CGPoint(x: cx - 0.5, y: cy - 3.4))
            ctx.addLine(to: CGPoint(x: cx - 0.5, y: cy + 6.2))
            ctx.move(to: CGPoint(x: cx - 3.2, y: cy - 0.4))
            ctx.addLine(to: CGPoint(x: cx + 2.4, y: cy - 0.4))
            ctx.strokePath()

        case .website:
            ctx.strokeEllipse(in: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12))
            ctx.strokeEllipse(in: CGRect(x: cx - 2.8, y: cy - 6, width: 5.6, height: 12))
            ctx.move(to: CGPoint(x: cx - 5.6, y: cy))
            ctx.addLine(to: CGPoint(x: cx + 5.6, y: cy))
            ctx.strokePath()
        }

        ctx.restoreGState()
    }
}

/// Smooth scrollable owner-drawn daily records table for the Daily stats page.
final class DailyRecordsListView: InteractiveView {
    private let rowH: CGFloat = 26.0
    private var entries: [DailyStatEntry] = []
    private var scrollOffset: CGFloat = 0.0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        showHandCursor = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        showHandCursor = false
    }

    func setEntries(_ list: [DailyStatEntry]) {
        entries = list
        clampScroll()
        needsDisplay = true
    }

    private func clampScroll() {
        let maxOffset = max(0.0, CGFloat(entries.count) * rowH - bounds.height)
        scrollOffset = max(0.0, min(maxOffset, scrollOffset))
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? -event.scrollingDeltaY : (-event.scrollingDeltaY * 14.0)
        scrollOffset += delta
        clampScroll()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setFillColor(UiPalette.surface.cgColor)
        ctx.fill(bounds)

        if entries.isEmpty {
            UiDraw.drawText(
                "Start typing to record daily stats",
                in: bounds,
                font: UiFonts.sans(11.8),
                color: UiPalette.textMuted,
                alignment: .center
            )
            return
        }

        let totalH = CGFloat(entries.count) * rowH
        let hasScroll = totalH > bounds.height + 1.0
        let rightPad: CGFloat = hasScroll ? 14.0 : 4.0

        ctx.saveGState()
        ctx.clip(to: bounds)

        let firstIdx = max(0, Int(floor(scrollOffset / rowH)))
        let lastIdx = min(entries.count - 1, Int(ceil((scrollOffset + bounds.height) / rowH)))

        if firstIdx <= lastIdx {
            for i in firstIdx...lastIdx {
                let rowTop = CGFloat(i) * rowH - scrollOffset
                if i > 0 {
                    ctx.setStrokeColor(UiPalette.hairlineSoft.cgColor)
                    ctx.setLineWidth(1.0)
                    ctx.move(to: CGPoint(x: 4, y: rowTop + 0.5))
                    ctx.addLine(to: CGPoint(x: bounds.width - rightPad, y: rowTop + 0.5))
                    ctx.strokePath()
                }
                let d = entries[i]
                let isToday = (i == 0)
                let dateStr = DailyStats.formatFriendlyDate(d.dateKey)
                let countStr = "\(DailyStats.formatCount(d.words)) words  ·  \(DailyStats.formatCount(d.chars)) chars"

                UiDraw.drawText(
                    dateStr,
                    in: CGRect(x: 4, y: rowTop, width: 210, height: rowH),
                    font: UiFonts.sans(11.8),
                    color: isToday ? UiPalette.textPrimary : UiPalette.textSecondary,
                    alignment: .left
                )
                UiDraw.drawText(
                    countStr,
                    in: CGRect(x: 214, y: rowTop, width: bounds.width - 214 - rightPad, height: rowH),
                    font: UiFonts.mono(11.6),
                    color: isToday ? UiPalette.accent : UiPalette.textSecondary,
                    alignment: .right
                )
            }
        }

        if hasScroll {
            let maxOff = max(1.0, totalH - bounds.height)
            let thumbH = max(20.0, (bounds.height / totalH) * (bounds.height - 6.0))
            let thumbY = 3.0 + (scrollOffset / maxOff) * (bounds.height - 6.0 - thumbH)
            let thumbRect = CGRect(x: bounds.width - 6.0, y: thumbY, width: 3.5, height: thumbH)
            UiDraw.fillAndStrokeRoundedRect(
                in: ctx,
                rect: thumbRect,
                radius: 1.75,
                fill: NSColor(srgbRed: 72/255, green: 72/255, blue: 78/255, alpha: 1)
            )
        }
        ctx.restoreGState()
    }
}

/// Precision Graphite + Warm Brass CoreGraphics bar chart for Daily (24h), Weekly (7d), and Monthly (30d).
final class StatsChartView: InteractiveView {
    private var points: [StatsBarPoint] = []
    private var range: StatsRange = .monthly
    private var showChars: Bool = false
    private var hoveredIndex: Int = -1

    var onHoverChanged: ((StatsBarPoint?) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        showHandCursor = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        showHandCursor = false
    }

    func setData(points: [StatsBarPoint], range: StatsRange, showChars: Bool) {
        self.points = points
        self.range = range
        self.showChars = showChars
        if hoveredIndex >= points.count { hoveredIndex = -1 }
        needsDisplay = true
    }

    private var plotLeft: CGFloat { 8.0 }
    private var plotRight: CGFloat { bounds.width - 42.0 }
    private var plotTop: CGFloat { 10.0 }
    private var plotBottom: CGFloat { bounds.height - 22.0 }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let loc = convert(event.locationInWindow, from: nil)
        let pW = plotRight - plotLeft
        var idx = -1
        if !points.isEmpty && pW > 8 && loc.x >= plotLeft && loc.x <= plotRight && loc.y >= 0 && loc.y <= plotBottom + 4 {
            let slotW = pW / CGFloat(points.count)
            let candidate = Int(floor((loc.x - plotLeft) / slotW))
            if candidate >= 0 && candidate < points.count { idx = candidate }
        }
        if idx != hoveredIndex {
            hoveredIndex = idx
            needsDisplay = true
            onHoverChanged?(idx >= 0 ? points[idx] : nil)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if hoveredIndex != -1 {
            hoveredIndex = -1
            needsDisplay = true
            onHoverChanged?(nil)
        }
    }

    private static func niceCeiling(_ maxVal: Int64) -> Int64 {
        if maxVal <= 10 { return 10 }
        let exp = pow(10.0, floor(log10(Double(maxVal))))
        let frac = Double(maxVal) / exp
        let nice: Double = frac <= 1.0 ? 1.0 : (frac <= 2.0 ? 2.0 : (frac <= 5.0 ? 5.0 : 10.0))
        return max(10, Int64(ceil(nice * exp)))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setFillColor(UiPalette.surface.cgColor)
        ctx.fill(bounds)

        let pLeft = plotLeft
        let pRight = plotRight
        let pTop = plotTop
        let pBottom = plotBottom
        let pW = max(10.0, pRight - pLeft)
        let pH = max(10.0, pBottom - pTop)

        var rawMax: Int64 = 0
        for p in points {
            let v = showChars ? p.chars : p.words
            if v > rawMax { rawMax = v }
        }
        let ceilVal = Self.niceCeiling(rawMax)
        let midY = pTop + pH * 0.5

        // Gridlines & right Y-axis labels
        ctx.setStrokeColor(UiPalette.hairlineSoft.cgColor)
        ctx.setLineWidth(1.0)
        ctx.move(to: CGPoint(x: pLeft, y: pTop + 0.5))
        ctx.addLine(to: CGPoint(x: pRight, y: pTop + 0.5))
        ctx.move(to: CGPoint(x: pLeft, y: midY + 0.5))
        ctx.addLine(to: CGPoint(x: pRight, y: midY + 0.5))
        ctx.strokePath()

        ctx.setStrokeColor(UiPalette.hairline.cgColor)
        ctx.move(to: CGPoint(x: pLeft, y: pBottom + 0.5))
        ctx.addLine(to: CGPoint(x: pRight, y: pBottom + 0.5))
        ctx.strokePath()

        let axisFont = UiFonts.mono(9.5)
        UiDraw.drawText(DailyStats.formatCompact(ceilVal), in: CGRect(x: pRight + 2, y: pTop - 7, width: 38, height: 14), font: axisFont, color: UiPalette.textMuted, alignment: .right)
        UiDraw.drawText(DailyStats.formatCompact(ceilVal / 2), in: CGRect(x: pRight + 2, y: midY - 7, width: 38, height: 14), font: axisFont, color: UiPalette.textMuted, alignment: .right)
        UiDraw.drawText("0", in: CGRect(x: pRight + 2, y: pBottom - 7, width: 38, height: 14), font: axisFont, color: UiPalette.textMuted, alignment: .right)

        guard !points.isEmpty else { return }

        let n = points.count
        let slotW = pW / CGFloat(n)
        let gap: CGFloat = (n <= 7) ? 14.0 : (n <= 24 ? 4.0 : 3.0)
        let barW = max(3.0, min(34.0, slotW - gap))

        let barNormal = NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 150/255)
        let barEmpty = NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 24/255)
        let hoverBg = NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 16/255)

        for i in 0..<n {
            let slotX = pLeft + CGFloat(i) * slotW
            let bx = slotX + (slotW - barW) * 0.5

            if i == hoveredIndex {
                ctx.setFillColor(hoverBg.cgColor)
                ctx.fill(CGRect(x: slotX + 1, y: pTop, width: max(2, slotW - 2), height: pH))
            }

            let v = showChars ? points[i].chars : points[i].words
            if v <= 0 {
                ctx.setFillColor(barEmpty.cgColor)
                ctx.fill(CGRect(x: bx, y: pBottom - 2, width: barW, height: 2))
            } else {
                let bh = max(3.0, CGFloat(Double(v) / Double(ceilVal)) * (pH - 2.0))
                let by = pBottom - bh
                let br = CGRect(x: bx, y: by, width: barW, height: bh)
                let rad = min(3.5, min(barW * 0.4, bh * 0.4))
                let col = (i == hoveredIndex) ? UiPalette.accentHover : (points[i].isCurrent ? UiPalette.accent : barNormal)
                UiDraw.fillAndStrokeRoundedRect(in: ctx, rect: br, radius: rad, fill: col)
            }
        }

        for i in 0..<n {
            let drawTick: Bool
            switch range {
            case .weekly: drawTick = true
            case .daily: drawTick = (i == 0 || i == 6 || i == 12 || i == 18 || i == 23)
            case .monthly: drawTick = (i == 0 || i == 9 || i == 19 || i == n - 1)
            }
            if !drawTick { continue }
            let cx = pLeft + (CGFloat(i) + 0.5) * slotW
            let lw: CGFloat = (range == .monthly) ? 46.0 : 38.0
            let lx = max(pLeft, min(pRight - lw, cx - lw * 0.5))
            UiDraw.drawText(
                points[i].label,
                in: CGRect(x: lx, y: pBottom + 4, width: lw, height: 16),
                font: axisFont,
                color: points[i].isCurrent ? UiPalette.textSecondary : UiPalette.textMuted,
                alignment: .center
            )
        }
    }
}
