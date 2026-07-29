#!/usr/bin/env swift
// Draws Resources/Ration.icns.
//
//   swift Scripts/make-icon.swift
//
// Every size is drawn from scratch rather than downscaled from one 1024px
// master. Small icons use fewer effects and pixel-aligned strokes so the two
// quota rings and the R monogram remain legible at 16px.
import AppKit

let sizes: [(pixels: Int, name: String)] = [
    (16, "icon_16x16"), (32, "icon_16x16@2x"),
    (32, "icon_32x32"), (64, "icon_32x32@2x"),
    (128, "icon_128x128"), (256, "icon_128x128@2x"),
    (256, "icon_256x256"), (512, "icon_256x256@2x"),
    (512, "icon_512x512"), (1024, "icon_512x512@2x"),
]

// Concrete sRGB colors are intentional. Dynamic catalog colors can resolve to
// transparent when AppKit renders into an offscreen bitmap.
let plateTop = NSColor(srgbRed: 0.995, green: 0.998, blue: 1.000, alpha: 1)
let plateBottom = NSColor(srgbRed: 0.885, green: 0.915, blue: 0.948, alpha: 1)
let plateEdge = NSColor(srgbRed: 0.380, green: 0.440, blue: 0.515, alpha: 1)
let trackColor = NSColor(srgbRed: 0.500, green: 0.555, blue: 0.625, alpha: 1)
let ink = NSColor(srgbRed: 0.060, green: 0.085, blue: 0.120, alpha: 1)
let pearlWash = NSColor(srgbRed: 0.425, green: 0.790, blue: 0.950, alpha: 1)
let emerald = NSColor(srgbRed: 0.055, green: 0.775, blue: 0.455, alpha: 1)
let emeraldBright = NSColor(srgbRed: 0.430, green: 1.000, blue: 0.700, alpha: 1)
let coral = NSColor(srgbRed: 0.985, green: 0.325, blue: 0.245, alpha: 1)
let coralBright = NSColor(srgbRed: 1.000, green: 0.690, blue: 0.560, alpha: 1)

private func progressPath(center: NSPoint,
                          radius: CGFloat,
                          startAngle: CGFloat,
                          progress: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.appendArc(withCenter: center,
                   radius: radius,
                   startAngle: startAngle,
                   endAngle: startAngle - progress * 360,
                   clockwise: true)
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    return path
}

private func point(center: NSPoint, radius: CGFloat, angle: CGFloat) -> NSPoint {
    let radians = angle * .pi / 180
    return NSPoint(x: center.x + cos(radians) * radius,
                   y: center.y + sin(radians) * radius)
}

private func drawMeter(center: NSPoint,
                       radius: CGFloat,
                       width: CGFloat,
                       startAngle: CGFloat,
                       progress: CGFloat,
                       color: NSColor,
                       brightColor: NSColor,
                       detailed: Bool) {
    let circle = NSBezierPath(ovalIn: NSRect(x: center.x - radius,
                                             y: center.y - radius,
                                             width: radius * 2,
                                             height: radius * 2))
    circle.lineWidth = width
    trackColor.withAlphaComponent(detailed ? 0.30 : 0.46).setStroke()
    circle.stroke()

    let path = progressPath(center: center,
                            radius: radius,
                            startAngle: startAngle,
                            progress: progress)

    if detailed {
        path.lineWidth = width * 1.75
        color.withAlphaComponent(0.07).setStroke()
        path.stroke()

        path.lineWidth = width * 1.30
        color.withAlphaComponent(0.12).setStroke()
        path.stroke()
    }

    path.lineWidth = width
    color.setStroke()
    path.stroke()

    // A narrow highlight gives the meters a polished enamel edge without
    // adding detail that disappears at Finder's small icon sizes.
    if detailed {
        path.lineWidth = max(1, width * 0.20)
        brightColor.withAlphaComponent(0.58).setStroke()
        path.stroke()

        let endAngle = startAngle - progress * 360
        let end = point(center: center, radius: radius, angle: endAngle)
        let dotRadius = width * 0.18
        let dot = NSBezierPath(ovalIn: NSRect(x: end.x - dotRadius,
                                              y: end.y - dotRadius,
                                              width: dotRadius * 2,
                                              height: dotRadius * 2))
        NSColor(white: 1, alpha: 0.94).setFill()
        dot.fill()
    }
}

func drawIcon(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: pixels,
                               pixelsHigh: pixels,
                               bitsPerSample: 8,
                               samplesPerPixel: 4,
                               hasAlpha: true,
                               isPlanar: false,
                               colorSpaceName: .deviceRGB,
                               bytesPerRow: 0,
                               bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!
    context.imageInterpolation = .high
    context.shouldAntialias = true

    let side = CGFloat(pixels)
    // NSBitmapImageRep does not promise zero-filled backing memory. Clear it so
    // transparent margins cannot inherit random RGB/alpha pixels at 16px.
    context.cgContext.clear(CGRect(x: 0, y: 0, width: side, height: side))
    let tiny = pixels <= 32
    let detailed = pixels >= 64
    let center = NSPoint(x: side / 2, y: side / 2)

    // White pearl macOS plate. Tiny plates are pixel-aligned so their pale edge
    // remains defined against both light and dark Finder backgrounds.
    let plateInset = tiny ? (side * 0.0625).rounded() : side * 0.055
    let plate = NSRect(x: plateInset,
                       y: plateInset,
                       width: side - plateInset * 2,
                       height: side - plateInset * 2)
    let plateRadius = tiny ? (plate.width * 0.2237).rounded() : plate.width * 0.2237
    let platePath = NSBezierPath(roundedRect: plate,
                                 xRadius: plateRadius,
                                 yRadius: plateRadius)

    NSGraphicsContext.saveGraphicsState()
    if detailed {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.27)
        shadow.shadowBlurRadius = side * 0.050
        shadow.shadowOffset = NSSize(width: 0, height: -side * 0.024)
        shadow.set()
    }
    if tiny {
        context.shouldAntialias = false
    }
    NSGradient(starting: plateTop, ending: plateBottom)?.draw(in: platePath, angle: -90)
    context.shouldAntialias = true
    NSGraphicsContext.restoreGraphicsState()

    // A cool-grey keyline keeps the white tile visible on a white desktop.
    if tiny {
        context.shouldAntialias = false
    }
    platePath.lineWidth = max(1, (side * 0.0035).rounded())
    plateEdge.withAlphaComponent(tiny ? 0.56 : 0.34).setStroke()
    platePath.stroke()
    context.shouldAntialias = true

    NSGraphicsContext.saveGraphicsState()
    platePath.setClip()

    // Restrained blue-white ambient light adds depth while keeping the plate
    // overwhelmingly white; provider colors stay confined to the two meters.
    if detailed {
        let haloRect = NSRect(x: side * 0.04,
                              y: side * 0.27,
                              width: side * 0.88,
                              height: side * 0.78)
        NSGradient(colors: [pearlWash.withAlphaComponent(0.12),
                            pearlWash.withAlphaComponent(0)])?
            .draw(in: haloRect,
                  relativeCenterPosition: NSPoint(x: -0.20, y: 0.14))

        let sheen = NSBezierPath(ovalIn: NSRect(x: plate.minX - plate.width * 0.16,
                                                y: plate.midY + plate.height * 0.03,
                                                width: plate.width * 1.20,
                                                height: plate.height * 0.70))
        NSColor(white: 1, alpha: 0.32).setFill()
        sheen.fill()
    }

    NSGraphicsContext.restoreGraphicsState()

    // Two independent quota windows: emerald for Codex, coral for Claude. Their
    // different start points create a subtle clockwise flow around the monogram.
    let outerWidth = max(1, (side * 0.056).rounded())
    let innerWidth = max(1, (side * 0.048).rounded())
    drawMeter(center: center,
              radius: side * 0.308,
              width: outerWidth,
              startAngle: 104,
              progress: 0.62,
              color: emerald,
              brightColor: emeraldBright,
              detailed: detailed)
    drawMeter(center: center,
              radius: side * 0.218,
              width: innerWidth,
              startAngle: 74,
              progress: 0.78,
              color: coral,
              brightColor: coralBright,
              detailed: detailed)

    // Raised pearl medallion and dark ink reverse the previous dark-centre mark.
    let medallionRadius = side * (tiny ? 0.148 : 0.142)
    let medallionRect = NSRect(x: center.x - medallionRadius,
                               y: center.y - medallionRadius,
                               width: medallionRadius * 2,
                               height: medallionRadius * 2)
    let medallion = NSBezierPath(ovalIn: medallionRect)

    NSGraphicsContext.saveGraphicsState()
    if detailed {
        let medallionShadow = NSShadow()
        medallionShadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
        medallionShadow.shadowBlurRadius = side * 0.018
        medallionShadow.shadowOffset = NSSize(width: 0, height: -side * 0.008)
        medallionShadow.set()
    }
    NSGradient(starting: NSColor(white: 1.000, alpha: 1),
               ending: NSColor(srgbRed: 0.900, green: 0.925, blue: 0.950, alpha: 1))?
        .draw(in: medallion, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    medallion.lineWidth = max(1, (side * 0.008).rounded())
    plateEdge.withAlphaComponent(detailed ? 0.36 : 0.58).setStroke()
    medallion.stroke()

    if pixels == 16 {
        // A hand-tuned 4×5 dark glyph survives at native size better than a
        // resampled font. Top-to-bottom: ###., #..#, ###., #.#., #..#.
        let rows = ["1110", "1001", "1110", "1010", "1001"]
        let originX = (center.x - 2).rounded()
        let originY = (center.y - 2.5).rounded()
        context.shouldAntialias = false
        ink.setFill()
        for (rowIndex, row) in rows.enumerated() {
            for (columnIndex, value) in row.enumerated() where value == "1" {
                NSRect(x: originX + CGFloat(columnIndex),
                       y: originY + CGFloat(rows.count - rowIndex - 1),
                       width: 1,
                       height: 1).fill()
            }
        }
        context.shouldAntialias = true
    } else {
        let fontSize = side * (tiny ? 0.300 : 0.245)
        let systemFont = NSFont.systemFont(ofSize: fontSize, weight: .black)
        let roundedDescriptor = systemFont.fontDescriptor.withDesign(.rounded)
            ?? systemFont.fontDescriptor
        let roundedFont = NSFont(descriptor: roundedDescriptor, size: fontSize) ?? systemFont

        let glyphShadow = NSShadow()
        glyphShadow.shadowColor = detailed ? NSColor.black.withAlphaComponent(0.16) : .clear
        glyphShadow.shadowBlurRadius = detailed ? side * 0.007 : 0
        glyphShadow.shadowOffset = NSSize(width: 0, height: -side * 0.003)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: roundedFont,
            .foregroundColor: ink,
            .shadow: glyphShadow,
            .kern: -side * 0.010,
        ]
        let glyph = NSAttributedString(string: "R", attributes: attributes)
        let glyphSize = glyph.size()
        glyph.draw(at: NSPoint(x: center.x - glyphSize.width / 2 - side * 0.003,
                               y: center.y - glyphSize.height / 2 + side * 0.009))
    }

    // Fine white inner rim creates a ceramic bevel at larger sizes.
    if detailed {
        let rim = NSBezierPath(roundedRect: plate.insetBy(dx: side * 0.010,
                                                          dy: side * 0.010),
                               xRadius: plateRadius * 0.96,
                               yRadius: plateRadius * 0.96)
        rim.lineWidth = max(1, side * 0.002)
        NSColor(white: 1, alpha: 0.82).setStroke()
        rim.stroke()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("Resources/Ration.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for size in sizes {
    let rep = drawIcon(pixels: size.pixels)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write(Data("failed at \(size.name)\n".utf8))
        exit(1)
    }
    try png.write(to: iconset.appendingPathComponent("\(size.name).png"))
}

let icns = root.appendingPathComponent("Resources/Ration.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write(Data("iconutil failed\n".utf8))
    exit(1)
}

// The iconset is an intermediate; only the .icns is needed by the bundle.
try? FileManager.default.removeItem(at: iconset)
print("wrote \(icns.path)")
