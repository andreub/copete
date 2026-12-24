import AppKit
import CopeteCore

@MainActor
enum StatusIcon {
    /// The same bird in both modes; private mode crosses it out.
    static func image(privateMode: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            BirdShape.draw(in: bounds.insetBy(dx: 0.5, dy: 0.5), color: .black)
            if privateMode {
                let slash = NSBezierPath()
                slash.lineCapStyle = .round
                slash.move(to: NSPoint(x: 1.5, y: bounds.height - 1.5))
                slash.line(to: NSPoint(x: bounds.width - 1.5, y: 1.5))
                // Clear a gap around the line so that it stands out from the bird.
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                slash.lineWidth = 4.5
                slash.stroke()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                slash.lineWidth = 1.7
                slash.stroke()
            }
            return true
        }
        image.isTemplate = true // Follows the light or dark menu bar.
        image.accessibilityDescription = privateMode ? tr("Copete, private mode", "Copete, modo privado") : "Copete"
        return image
    }
}
