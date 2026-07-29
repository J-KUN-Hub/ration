import AppKit

/// Resolves per light/dark appearance, so one colour serves both modes.
public func dynamicColor(_ resolve: @escaping @Sendable (Bool) -> NSColor) -> NSColor {
    NSColor(name: nil) { appearance in
        resolve(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }
}

/// How close a window is to biting. Drives colour *and* a text word, so the
/// state survives colour-blindness and greyscale.
public enum Pressure: Sendable, CaseIterable {
    case plenty, caution, low

    public init(remaining: Double) {
        if remaining < 15 { self = .low }
        else if remaining < 40 { self = .caution }
        else { self = .plenty }
    }

    /// Fixed sRGB anchors matching Apple's system accents. Deliberately NOT the
    /// dynamic NSColor.systemX: those resolve against whatever appearance is
    /// current mid-draw, which makes the contrast blends below unpredictable.
    public var baseColor: NSColor {
        switch self {
        case .plenty:  return NSColor(srgbRed: 0.204, green: 0.780, blue: 0.349, alpha: 1)
        case .caution: return NSColor(srgbRed: 1.000, green: 0.624, blue: 0.039, alpha: 1)
        case .low:     return NSColor(srgbRed: 1.000, green: 0.271, blue: 0.227, alpha: 1)
        }
    }

    /// Bar fill. Apple's accents are tuned for dark UI and wash out on a light
    /// menu (systemGreen measures 2.0:1 there), so darken them in light mode to
    /// clear 3:1.
    public var fillColor: NSColor {
        let base = baseColor
        return dynamicColor { dark in
            dark ? base : base.blended(withFraction: 0.28, of: .black) ?? base
        }
    }

    /// Concrete fill for a known appearance.
    ///
    /// Required for manual drawing: a `dynamicProvider` colour is an NSColor
    /// *catalog* entry, and setting one as the stroke or fill of an offscreen
    /// context draws nothing at all — silently. Callers that own their drawing
    /// resolve the appearance themselves and ask for a real colour.
    public func fillColor(dark: Bool) -> NSColor {
        dark ? baseColor : baseColor.blended(withFraction: 0.28, of: .black) ?? baseColor
    }

    /// Small-text version of the accent. The state word is caption-sized —
    /// normal text by WCAG — so it needs 4.5:1, which the raw accents miss in
    /// light mode.
    public var textColor: NSColor {
        let base = baseColor
        return dynamicColor { dark in
            dark ? base.blended(withFraction: 0.15, of: .white) ?? base
                 : base.blended(withFraction: 0.50, of: .black) ?? base
        }
    }

    public var word: String {
        switch self {
        case .plenty:  return "여유"
        case .caution: return "주의"
        case .low:     return "부족"
        }
    }
}

/// Battery-style gauge for the status bar. `fraction` is how much is LEFT,
/// matching the metaphor: a full bar means plenty of quota, and it drains as you
/// spend.
///
/// Drawn through `NSImage(size:flipped:drawingHandler:)` rather than
/// lockFocus/unlockFocus. The old rasterise-once version baked whatever
/// appearance happened to be current at creation time into the outline colour,
/// so switching light/dark left a stale-coloured outline until some unrelated
/// state change rebuilt the image. A drawing handler re-runs per draw, under the
/// appearance actually in effect.
/// Battery shell colour for a known appearance. Concrete on purpose — see
/// `Pressure.fillColor(dark:)`.
func gaugeShellColor(dark: Bool) -> NSColor {
    dark ? NSColor(white: 1, alpha: 0.62) : NSColor(white: 0, alpha: 0.58)
}

public func gaugeImage(remainingFraction fraction: Double?) -> NSImage {
    let size = NSSize(width: 24, height: 13)
    let image = NSImage(size: size, flipped: false) { _ in
        // The handler runs on every draw, so reading the appearance here is what
        // keeps the gauge correct across a light/dark switch. It also has to be
        // read explicitly: dynamic NSColors draw nothing in this context, which
        // is how the outline and nub disappeared entirely while the fill stayed.
        let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let shell = gaugeShellColor(dark: dark)

        let bodyRect = NSRect(x: 0.5, y: 2, width: 19, height: 9.5)
        let outline = NSBezierPath(roundedRect: bodyRect, xRadius: 2.5, yRadius: 2.5)
        shell.setStroke()
        outline.lineWidth = 1
        outline.stroke()

        let nub = NSBezierPath(roundedRect: NSRect(x: 20, y: 4.75, width: 2.2, height: 4),
                              xRadius: 1, yRadius: 1)
        shell.setFill()
        nub.fill()

        guard let fraction else {
            // No data: a dash inside the gauge. Never an empty gauge, which
            // would read as "quota exhausted".
            shell.setFill()
            NSBezierPath(rect: NSRect(x: bodyRect.midX - 3.5, y: bodyRect.midY - 0.6,
                                      width: 7, height: 1.2)).fill()
            return true
        }

        let clamped = min(max(fraction, 0), 1)
        let inset = bodyRect.insetBy(dx: 1.5, dy: 1.5)
        // Keep a sliver visible while any quota remains, so "almost out" still reads.
        let fillWidth = clamped > 0 ? max(inset.width * clamped, 2) : 0
        guard fillWidth > 0 else { return true }

        NSGraphicsContext.saveGraphicsState()
        // Right-anchor the remaining quota: spending opens empty space from left
        // to right, in both the small battery and every menu meter.
        let fillRect = NSRect(x: inset.maxX - fillWidth, y: inset.minY,
                              width: fillWidth, height: inset.height)
        NSBezierPath(roundedRect: fillRect, xRadius: 1.5, yRadius: 1.5).setClip()
        Pressure(remaining: clamped * 100).fillColor(dark: dark).setFill()
        NSBezierPath(rect: fillRect).fill()
        NSGraphicsContext.restoreGraphicsState()
        return true
    }
    image.isTemplate = false
    return image
}
