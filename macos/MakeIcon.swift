import AppKit

@main
enum MakeIcon {
    static func main() throws {
        let canvas = 1024
        guard let logo = NSImage(contentsOfFile: CommandLine.arguments[1]),
              let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: canvas, pixelsHigh: canvas,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
              ),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let tileBounds = NSRect(x: 96, y: 96, width: 832, height: 832)
        let tile = NSBezierPath(roundedRect: tileBounds, xRadius: 180, yRadius: 180)
        let gradient = NSGradient(
            starting: NSColor(srgbRed: 0.30, green: 0.17, blue: 0.39, alpha: 1),
            ending: NSColor(srgbRed: 0.13, green: 0.08, blue: 0.20, alpha: 1)
        )
        gradient?.draw(in: tile, angle: -65)
        NSColor(srgbRed: 0.65, green: 0.41, blue: 0.70, alpha: 0.45).setStroke()
        tile.lineWidth = 9
        tile.stroke()

        let route = NSBezierPath()
        route.move(to: CGPoint(x: 206, y: 290))
        route.line(to: CGPoint(x: 312, y: 188))
        route.line(to: CGPoint(x: 674, y: 188))
        route.line(to: CGPoint(x: 821, y: 335))
        route.lineWidth = 11
        route.lineJoinStyle = .round
        route.lineCapStyle = .round
        NSColor(srgbRed: 0.76, green: 0.61, blue: 0.82, alpha: 0.28).setStroke()
        route.stroke()
        logo.draw(
            in: NSRect(x: 236, y: 236, width: 552, height: 552),
            from: .zero, operation: .sourceOver, fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    }
}
