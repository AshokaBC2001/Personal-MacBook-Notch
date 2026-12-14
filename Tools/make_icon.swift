// Draws the Personal Notch app icon ("Minimal notch") and writes
// Resources/AppIcon.icns plus a 1024 px preview, Resources/AppIcon.png.
//
// Run from the project folder:  swift Tools/make_icon.swift
//
// Layout follows Apple's macOS icon grid: a 1024 canvas with an 824 pt
// rounded-square body, so macOS shows it as a native icon (no grey frame).

import AppKit

let canvas: CGFloat = 1024
let bodySize: CGFloat = 824
let bodyRadius: CGFloat = 185

/// Continuous ("squircle") rounded rectangle, matching Apple's icon corners.
func squircle(_ r: CGRect, radius: CGFloat) -> CGPath {
    let k = min(radius * 1.3, r.width / 2, r.height / 2)
    let h: CGFloat = 0.33
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX + k, y: r.maxY))
    p.addLine(to: CGPoint(x: r.maxX - k, y: r.maxY))
    p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY - k),
               control1: CGPoint(x: r.maxX - k * h, y: r.maxY), control2: CGPoint(x: r.maxX, y: r.maxY - k * h))
    p.addLine(to: CGPoint(x: r.maxX, y: r.minY + k))
    p.addCurve(to: CGPoint(x: r.maxX - k, y: r.minY),
               control1: CGPoint(x: r.maxX, y: r.minY + k * h), control2: CGPoint(x: r.maxX - k * h, y: r.minY))
    p.addLine(to: CGPoint(x: r.minX + k, y: r.minY))
    p.addCurve(to: CGPoint(x: r.minX, y: r.minY + k),
               control1: CGPoint(x: r.minX + k * h, y: r.minY), control2: CGPoint(x: r.minX, y: r.minY + k * h))
    p.addLine(to: CGPoint(x: r.minX, y: r.maxY - k))
    p.addCurve(to: CGPoint(x: r.minX + k, y: r.maxY),
               control1: CGPoint(x: r.minX, y: r.maxY - k * h), control2: CGPoint(x: r.minX + k * h, y: r.maxY))
    p.closeSubpath()
    return p
}

/// The app's notch-panel silhouette, hanging from `top` (y grows upward here).
func notchPanel(centerX: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat,
                flare t: CGFloat, bottomRadius b: CGFloat) -> CGPath {
    let minX = centerX - width / 2, maxX = centerX + width / 2
    let left = minX + t, right = maxX - t, bottom = top - height
    let k = min(b * 1.3, height - t, (width - 2 * t) / 2)
    let h: CGFloat = 0.33
    let p = CGMutablePath()
    p.move(to: CGPoint(x: minX, y: top))
    p.addCurve(to: CGPoint(x: left, y: top - t),
               control1: CGPoint(x: minX + t * 0.62, y: top), control2: CGPoint(x: left, y: top - t * 0.38))
    p.addLine(to: CGPoint(x: left, y: bottom + k))
    p.addCurve(to: CGPoint(x: left + k, y: bottom),
               control1: CGPoint(x: left, y: bottom + k * h), control2: CGPoint(x: left + k * h, y: bottom))
    p.addLine(to: CGPoint(x: right - k, y: bottom))
    p.addCurve(to: CGPoint(x: right, y: bottom + k),
               control1: CGPoint(x: right - k * h, y: bottom), control2: CGPoint(x: right, y: bottom + k * h))
    p.addLine(to: CGPoint(x: right, y: top - t))
    p.addCurve(to: CGPoint(x: maxX, y: top),
               control1: CGPoint(x: right, y: top - t * 0.38), control2: CGPoint(x: maxX - t * 0.62, y: top))
    p.closeSubpath()
    return p
}

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func linearGradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations)!
}

func drawIcon(in ctx: CGContext) {
    let inset = (canvas - bodySize) / 2
    let body = CGRect(x: inset, y: inset, width: bodySize, height: bodySize)
    let bodyPath = squircle(body, radius: bodyRadius)

    // Soft drop shadow under the body.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.45))
    ctx.addPath(bodyPath)
    ctx.setFillColor(rgb(38, 38, 43))
    ctx.fillPath()
    ctx.restoreGState()

    // Body: graphite, a touch lighter at the top.
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    ctx.drawLinearGradient(
        linearGradient([rgb(84, 84, 92), rgb(58, 58, 65), rgb(38, 38, 43)], [0, 0.55, 1]),
        start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: []
    )

    // Faint glow below the panel, as if it has just opened.
    let glowCenter = CGPoint(x: canvas / 2, y: body.maxY - 330)
    ctx.drawRadialGradient(
        linearGradient([rgb(255, 255, 255, 0.10), rgb(255, 255, 255, 0)], [0, 1]),
        startCenter: glowCenter, startRadius: 0, endCenter: glowCenter, endRadius: 330, options: []
    )

    // The notch panel, hanging from the top edge.
    let panel = notchPanel(centerX: canvas / 2, top: body.maxY, width: 500, height: 250,
                           flare: 40, bottomRadius: 84)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0, 0, 0, 0.6))
    ctx.addPath(panel)
    ctx.setFillColor(rgb(0, 0, 0))
    ctx.fillPath()
    ctx.restoreGState()

    // Thin rim light along the panel's edge, brightest at the bottom.
    ctx.saveGState()
    ctx.addPath(panel)
    ctx.setLineWidth(5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(
        linearGradient([rgb(255, 255, 255, 0.0), rgb(255, 255, 255, 0.35)], [0, 1]),
        start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.maxY - 250), options: []
    )
    ctx.restoreGState()

    // Camera lens.
    let lens = CGPoint(x: canvas / 2, y: body.maxY - 62)
    ctx.addEllipse(in: CGRect(x: lens.x - 17, y: lens.y - 17, width: 34, height: 34))
    ctx.setFillColor(rgb(22, 24, 30))
    ctx.fillPath()
    ctx.addEllipse(in: CGRect(x: lens.x - 8, y: lens.y - 8, width: 16, height: 16))
    ctx.setFillColor(rgb(40, 52, 90))
    ctx.fillPath()
    ctx.addEllipse(in: CGRect(x: lens.x - 6, y: lens.y + 1, width: 6, height: 6))
    ctx.setFillColor(rgb(150, 170, 230, 0.7))
    ctx.fillPath()

    ctx.restoreGState()

    // Hairline highlight around the body's top edge.
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.setLineWidth(3)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(
        linearGradient([rgb(255, 255, 255, 0.28), rgb(255, 255, 255, 0.04)], [0, 1]),
        start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: []
    )
    ctx.restoreGState()
}

func renderPNG(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    let scale = CGFloat(pixels) / canvas
    ctx.scaleBy(x: scale, y: scale)
    drawIcon(in: ctx)
    return rep.representation(using: .png, properties: [:])!
}

// MARK: - Write the iconset and .icns

let fm = FileManager.default
let resources = URL(fileURLWithPath: "Resources", isDirectory: true)
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
try fm.createDirectory(at: resources, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    try renderPNG(pixels: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try renderPNG(pixels: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try renderPNG(pixels: 1024).write(to: resources.appendingPathComponent("AppIcon.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
try? fm.removeItem(at: iconset)

print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns and Resources/AppIcon.png" : "iconutil failed")
