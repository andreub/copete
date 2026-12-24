import AppKit

/// Copete's logo: an original silhouette of a crested bird, on a 100 × 100 canvas.
enum BirdShape {
    static func draw(in rect: NSRect, color: NSColor) {
        let bird = NSBezierPath()
        func p(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: x, y: y) }
        bird.move(to: p(98, 63)) // Beak
        bird.line(to: p(81, 72))
        bird.curve(to: p(40, 99), controlPoint1: p(78, 85), controlPoint2: p(62, 95)) // Crest
        bird.curve(to: p(53, 85), controlPoint1: p(47, 95), controlPoint2: p(51, 90))
        bird.curve(to: p(31, 86), controlPoint1: p(46, 88), controlPoint2: p(39, 88))
        bird.curve(to: p(48, 69), controlPoint1: p(40, 82), controlPoint2: p(46, 76))
        bird.curve(to: p(2, 21), controlPoint1: p(42, 54), controlPoint2: p(24, 42)) // Back
        bird.line(to: p(12, 12)) // Tail
        bird.line(to: p(36, 25))
        bird.curve(to: p(85, 44), controlPoint1: p(54, 8), controlPoint2: p(84, 18)) // Belly
        bird.curve(to: p(83, 58), controlPoint1: p(85, 50), controlPoint2: p(84, 54))
        bird.close()
        bird.appendOval(in: NSRect(x: 67, y: 64, width: 8.5, height: 8.5)) // Eye
        bird.windingRule = .evenOdd

        let legs = NSBezierPath()
        for x in [54.0, 66.0] {
            legs.move(to: p(x, 20))
            legs.line(to: p(x, 3))
        }

        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scaleX(by: rect.width / 100, yBy: rect.height / 100)
        color.set()
        let scaledLegs = transform.transform(legs)
        scaledLegs.lineWidth = 5 * rect.width / 100 // The transform does not scale widths.
        scaledLegs.lineCapStyle = .round
        scaledLegs.stroke()
        transform.transform(bird).fill()
    }
}
