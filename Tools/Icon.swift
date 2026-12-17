import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let factor = CGFloat(pixels) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        let shape = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                                 xRadius: 185, yRadius: 185)
        NSGradient(starting: NSColor(srgbRed: 0.17, green: 0.58, blue: 1, alpha: 1),
                   ending: NSColor(srgbRed: 0.10, green: 0.23, blue: 0.83, alpha: 1))!.draw(in: shape, angle: -90)
        let center = NSPoint(x: 512, y: 328)
        NSColor.white.set()
        for radius: CGFloat in [193, 358] {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 45, endAngle: 135)
            arc.lineCapStyle = .round
            arc.lineWidth = 86
            arc.stroke()
        }
        NSBezierPath(ovalIn: NSRect(x: 453, y: 269, width: 118, height: 118)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(
            to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
