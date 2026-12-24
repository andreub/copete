// Draws the app icon as an .iconset folder. Run it with scripts/make-icon.sh.
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let size = Double(pixels)
        let tile = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.098, dy: size * 0.098)
        let background = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
        NSGradient(starting: NSColor(srgbRed: 0.98, green: 0.60, blue: 0.27, alpha: 1),
                   ending: NSColor(srgbRed: 0.80, green: 0.25, blue: 0.20, alpha: 1))!.draw(in: background, angle: -90)
        BirdShape.draw(in: tile.insetBy(dx: tile.width * 0.17, dy: tile.width * 0.17), color: .white)
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
    }
}
