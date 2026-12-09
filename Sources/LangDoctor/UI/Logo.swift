import AppKit
import SwiftUI

/// The LangDoctor mark: a speech bubble with "• • ✦" cut out of it (three taps of the space bar,
/// the last one turning into a fix). Coordinates match scripts/make-icon.py, which draws the
/// app icon on a 1024×1024 canvas; the glyph itself spans x 262…762, y 304…744 there.
enum Logo {
    static let inkTop = Color(red: 0x26 / 255, green: 0x2B / 255, blue: 0x35 / 255)
    static let inkBottom = Color(red: 0x0C / 255, green: 0x0E / 255, blue: 0x12 / 255)
    static let mint = Color(red: 0x6E / 255, green: 0xE7 / 255, blue: 0xB7 / 255)
    static let emerald = Color(red: 0x05 / 255, green: 0x96 / 255, blue: 0x69 / 255)
    static let glow = Color(red: 0x10 / 255, green: 0xB9 / 255, blue: 0x81 / 255)

    private static let glyphBounds = CGRect(x: 262, y: 304, width: 500, height: 440)

    /// Bubble plus cutouts, fitted and centered in `rect` (y grows downward). Fill with the
    /// even-odd rule. `sparkle: false` draws three plain dots ("working…").
    /// `markScale` enlarges the cutouts, which helps legibility at menu-bar size.
    static func glyphPath(in rect: CGRect, sparkle: Bool = true, markScale: CGFloat = 1) -> CGPath {
        let path = CGMutablePath()
        let x0: CGFloat = 262, y0: CGFloat = 304, x1: CGFloat = 762, y1: CGFloat = 668
        let r: CGFloat = 172, tipY: CGFloat = 744

        // Rounded rect whose bottom-left corner sweeps down into a pointed tail.
        path.move(to: CGPoint(x: x0 + r, y: y0))
        path.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x1, y: y1), radius: r)
        path.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x0, y: y1), radius: r)
        path.addLine(to: CGPoint(x: x0 + r * 0.95, y: y1))
        path.addCurve(to: CGPoint(x: x0, y: tipY),
                      control1: CGPoint(x: x0 + r * 0.5, y: y1),
                      control2: CGPoint(x: x0 + 30, y: tipY - 18))
        path.addCurve(to: CGPoint(x: x0, y: y1 - r * 0.9),
                      control1: CGPoint(x: x0, y: tipY - 30),
                      control2: CGPoint(x: x0, y: y1 - r * 0.5))
        path.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x1, y: y0), radius: r)
        path.closeSubpath()

        let cy: CGFloat = 486
        let dotR = 37 * markScale
        let dots: [CGFloat] = sparkle ? [398, 510] : [398, 510, 622]
        for cx in dots {
            path.addEllipse(in: CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2))
        }
        if sparkle {
            let cx: CGFloat = 634, rx = 60 * markScale, ry = 84 * markScale, k = 8 * markScale
            path.move(to: CGPoint(x: cx, y: cy - ry))
            path.addQuadCurve(to: CGPoint(x: cx + rx, y: cy), control: CGPoint(x: cx + k, y: cy - k))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy + ry), control: CGPoint(x: cx + k, y: cy + k))
            path.addQuadCurve(to: CGPoint(x: cx - rx, y: cy), control: CGPoint(x: cx - k, y: cy + k))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy - ry), control: CGPoint(x: cx - k, y: cy - k))
            path.closeSubpath()
        }

        let scale = min(rect.width / glyphBounds.width, rect.height / glyphBounds.height)
        var transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -glyphBounds.midX, y: -glyphBounds.midY)
        return path.copy(using: &transform) ?? path
    }

    /// Monochrome template image for the menu bar.
    static func menuBarImage(busy: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(glyphPath(in: rect.insetBy(dx: 0.25, dy: 0.25), sparkle: !busy, markScale: 1.15))
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "LangDoctor"
        return image
    }
}

/// The glyph as a SwiftUI shape (fill with `FillStyle(eoFill: true)`).
struct LogoGlyph: Shape {
    var sparkle = true

    func path(in rect: CGRect) -> Path {
        Path(Logo.glyphPath(in: rect, sparkle: sparkle))
    }
}

/// The app icon, drawn natively so it's crisp at any size and shows even when run unbundled.
struct AppMark: View {
    var size: CGFloat = 32

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Logo.inkTop, Logo.inkBottom], startPoint: .top, endPoint: .bottom))
            RadialGradient(colors: [Logo.glow.opacity(0.42), Logo.glow.opacity(0.16), Logo.glow.opacity(0)],
                           center: .center, startRadius: 0, endRadius: size * 0.44)
            // Glyph is 500×440 on the icon's 824px body, centered 12px below the middle.
            LogoGlyph()
                .fill(LinearGradient(colors: [Logo.mint, Logo.emerald],
                                     startPoint: UnitPoint(x: 0.15, y: 0), endPoint: UnitPoint(x: 0.85, y: 1)),
                      style: FillStyle(eoFill: true))
                .frame(width: size * 500 / 824, height: size * 440 / 824)
                .offset(y: size * 12 / 824)
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(
            LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0)], startPoint: .top, endPoint: .center),
            lineWidth: max(0.5, size / 300)))
        .shadow(color: .black.opacity(0.2), radius: size * 0.02, y: size * 0.012)
    }
}
