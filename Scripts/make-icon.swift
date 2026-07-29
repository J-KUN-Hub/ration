#!/usr/bin/env swift
// Draws Resources/Ration.icns.
//
//   swift Scripts/make-icon.swift
//
// Every size is drawn from scratch rather than downscaled from one 1024px master.
// A 16pt icon that was resampled turns the battery into grey mush; drawn directly,
// the stroke stays one crisp pixel and the fill stays readable.
import AppKit

let sizes: [(pixels: Int, name: String)] = [
    (16, "icon_16x16"), (32, "icon_16x16@2x"),
    (32, "icon_32x32"), (64, "icon_32x32@2x"),
    (128, "icon_128x128"), (256, "icon_128x128@2x"),
    (256, "icon_256x256"), (512, "icon_256x256@2x"),
    (512, "icon_512x512"), (1024, "icon_512x512@2x"),
]

/// Quota green, matching `Pressure.plenty` in the app.
let fillTop = NSColor(srgbRed: 0.298, green: 0.851, blue: 0.416, alpha: 1)
let fillBottom = NSColor(srgbRed: 0.153, green: 0.706, blue: 0.302, alpha: 1)
let plateTop = NSColor(srgbRed: 0.169, green: 0.184, blue: 0.204, alpha: 1)
let plateBottom = NSColor(srgbRed: 0.075, green: 0.082, blue: 0.094, alpha: 1)

/// The gauge shows a little over half full. A full battery would say nothing about
/// what the app is for, and an empty one would look like an error.
let remaining: CGFloat = 0.58

func drawIcon(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!
    context.imageInterpolation = .high
    context.shouldAntialias = true

    let side = CGFloat(pixels)
    // macOS app icons leave a margin; the artwork does not run to the edge.
    let plateInset = side * 0.06
    let plate = NSRect(x: plateInset, y: plateInset,
                       width: side - plateInset * 2, height: side - plateInset * 2)
    let plateRadius = plate.width * 0.2237   // Big Sur squircle approximation
    let platePath = NSBezierPath(roundedRect: plate, xRadius: plateRadius, yRadius: plateRadius)

    NSGradient(starting: plateTop, ending: plateBottom)?.draw(in: platePath, angle: -90)

    // Hairline top highlight, the way system icons catch light.
    NSGraphicsContext.saveGraphicsState()
    platePath.setClip()
    let sheen = NSBezierPath(ovalIn: NSRect(x: plate.minX - plate.width * 0.2,
                                            y: plate.midY,
                                            width: plate.width * 1.4,
                                            height: plate.height * 0.9))
    NSColor(white: 1, alpha: 0.05).setFill()
    sheen.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Battery body, horizontally centred with room for the nub on the right.
    let bodyWidth = plate.width * 0.60
    let bodyHeight = bodyWidth * 0.50
    let nubWidth = bodyWidth * 0.075
    let groupWidth = bodyWidth + nubWidth * 1.9
    let body = NSRect(x: plate.midX - groupWidth / 2,
                      y: plate.midY - bodyHeight / 2,
                      width: bodyWidth, height: bodyHeight)
    // Strictly proportional. An earlier formula mixed a per-16px term with a
    // percentage and produced a 76px wall at 1024px, which swallowed the interior
    // and left the fill as a sliver.
    let stroke = max(1, (side * 0.022).rounded())
    let bodyRadius = bodyHeight * 0.28

    NSColor(white: 1, alpha: 0.92).setStroke()
    let bodyPath = NSBezierPath(roundedRect: body.insetBy(dx: stroke / 2, dy: stroke / 2),
                                xRadius: bodyRadius, yRadius: bodyRadius)
    bodyPath.lineWidth = stroke
    bodyPath.stroke()

    let nub = NSBezierPath(roundedRect: NSRect(x: body.maxX + nubWidth * 0.55,
                                               y: plate.midY - bodyHeight * 0.16,
                                               width: nubWidth * 1.3,
                                               height: bodyHeight * 0.32),
                           xRadius: nubWidth * 0.4, yRadius: nubWidth * 0.4)
    NSColor(white: 1, alpha: 0.92).setFill()
    nub.fill()

    // Fill pinned to the right: consumption opens empty space left to right, the
    // same reading as the menu bar gauge.
    let padding = stroke * 1.6
    let track = body.insetBy(dx: padding, dy: padding)
    let fillWidth = track.width * remaining
    let fillRect = NSRect(x: track.maxX - fillWidth, y: track.minY,
                          width: fillWidth, height: track.height)
    let fillRadius = min(fillRect.height * 0.3, fillRect.width / 2)
    let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: fillRadius, yRadius: fillRadius)
    NSGradient(starting: fillTop, ending: fillBottom)?.draw(in: fillPath, angle: -90)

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
