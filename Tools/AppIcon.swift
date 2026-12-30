import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

func drawIcon(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    let factor = CGFloat(pixels) / 1024
    context.scaleBy(x: factor, y: factor)

    let tile = NSBezierPath(roundedRect: NSRect(x: 98, y: 98, width: 828, height: 828), xRadius: 192, yRadius: 192)
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -14 * factor), blur: 28 * factor,
        color: NSColor.black.withAlphaComponent(0.28).cgColor)
    NSColor.black.setFill()
    tile.fill()
    context.restoreGState()
    NSGradient(colors: [
        NSColor(srgbRed: 0.21, green: 0.28, blue: 0.38, alpha: 1),
        NSColor(srgbRed: 0.11, green: 0.14, blue: 0.20, alpha: 1),
        NSColor(srgbRed: 0.04, green: 0.06, blue: 0.10, alpha: 1),
    ])!.draw(in: tile, angle: -60)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    tile.lineWidth = 6
    tile.stroke()

    let colors = [
        NSColor(srgbRed: 0.36, green: 0.73, blue: 1, alpha: 1), NSColor.white,
        NSColor(srgbRed: 1, green: 0.58, blue: 0.40, alpha: 1),
    ]
    for (index, color) in colors.enumerated() {
        let x = CGFloat(290 + index * 173)
        let height = CGFloat(148 + index * 116)
        let line = NSBezierPath()
        line.move(to: NSPoint(x: x, y: 320))
        line.line(to: NSPoint(x: x + 0.23 * height, y: 320 + height))
        line.lineCapStyle = .round
        line.lineWidth = 112
        color.setStroke()
        line.stroke()
    }
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let filename = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try drawIcon(size * scale).write(to: directory.appendingPathComponent(filename))
    }
}
