import AppKit

/// Gesture's mark: a trackpad with a finger sweeping over it. Drawn as a template for the menu bar.
enum GestureMark {
    static func image(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            let transform = NSAffineTransform()
            transform.scale(by: size / 24)
            transform.concat()

            NSColor.black.set()
            let pad = NSBezierPath(roundedRect: NSRect(x: 2, y: 4, width: 20, height: 16), xRadius: 4, yRadius: 4)
            pad.lineWidth = 2
            pad.stroke()
            NSBezierPath(ovalIn: NSRect(x: 12.50, y: 7.20, width: 5.4, height: 5.4)).fill()
            let trail = NSBezierPath()
            trail.move(to: NSPoint(x: 6.6, y: 15.6))
            trail.line(to: NSPoint(x: 13.17, y: 8.12))
            trail.line(to: NSPoint(x: 16.05, y: 12.46))
            trail.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Gesture"
        return image
    }
}
