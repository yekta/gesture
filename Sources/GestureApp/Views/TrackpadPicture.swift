import GestureCore
import SwiftUI

/// A trackpad with the fingers of a gesture on it, moving when `isMoving`.
struct TrackpadPicture: View {
    let gesture: Gesture
    var isMoving = false

    var body: some View {
        if isMoving {
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                picture(at: time.truncatingRemainder(dividingBy: Self.length) / Self.length)
            }
        } else {
            picture(at: nil)
        }
    }

    private static let length = 1.9

    private func picture(at time: Double?) -> some View {
        Canvas { context, size in
            FingerDrawing(gesture: gesture, time: time).draw(in: &context, size: size)
        }
        .aspectRatio(1.55, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private struct FingerDrawing {
    let gesture: Gesture
    /// How far along the movement is, from 0 to 1. Without one it is drawn whole, with its trail.
    let time: Double?

    private struct Finger {
        var start: CGPoint
        var end: CGPoint
        /// A resting finger only holds the trackpad.
        var rests = false
    }

    private enum Touch { case move, tap, doubleTap, hold, press }

    func draw(in context: inout GraphicsContext, size: CGSize) {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
        let radius = size.height * 0.16
        let pad = Path(roundedRect: bounds, cornerRadius: radius, style: .continuous)
        let isPressed = touch == .press && (time.map { (0.3...0.7).contains($0) } ?? true)
        context.fill(pad, with: .color(.primary.opacity(isPressed ? 0.14 : 0.055)))
        context.stroke(pad, with: .color(.primary.opacity(isPressed ? 0.5 : 0.18)), lineWidth: isPressed ? 1.5 : 1)

        let dot = size.height * (gesture.fingers > 3 ? 0.15 : 0.17)
        for finger in fingers {
            draw(finger, dot: dot, in: &context, size: size)
        }
    }

    private func draw(_ finger: Finger, dot: CGFloat, in context: inout GraphicsContext, size: CGSize) {
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * size.width, y: point.y * size.height) }
        func circle(_ center: CGPoint, _ diameter: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter))
        }
        let start = place(finger.start), end = place(finger.end)

        if finger.rests {
            context.fill(circle(start, dot), with: .color(.secondary.opacity(0.7)))
            return
        }

        guard let time else {
            // Standing still: the way it goes is a trail behind it.
            if touch == .move || start != end {
                var trail = Path()
                trail.move(to: start)
                trail.addLine(to: end)
                let gradient = Gradient(colors: [.accentColor.opacity(0.05), .accentColor.opacity(0.55)])
                context.stroke(trail, with: .linearGradient(gradient, startPoint: start, endPoint: end), style: StrokeStyle(lineWidth: dot * 0.8, lineCap: .round))
            }
            switch touch {
            case .tap: context.stroke(circle(end, dot * 1.9), with: .color(.accentColor.opacity(0.45)), lineWidth: 1)
            case .doubleTap:
                context.stroke(circle(end, dot * 1.7), with: .color(.accentColor.opacity(0.55)), lineWidth: 1)
                context.stroke(circle(end, dot * 2.4), with: .color(.accentColor.opacity(0.3)), lineWidth: 1)
            case .hold: context.fill(circle(end, dot * 2.1), with: .color(.accentColor.opacity(0.22)))
            case .move, .press: break
            }
            context.fill(circle(end, dot), with: .color(.accentColor))
            return
        }

        switch touch {
        case .move, .press:
            let progress = smooth((time - 0.25) / 0.4)
            let opacity = min(smooth(time / 0.15), 1 - smooth((time - 0.75) / 0.15))
            let position = CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress)
            if start != end {
                var trail = Path()
                trail.move(to: start)
                trail.addLine(to: position)
                context.stroke(trail, with: .color(.accentColor.opacity(0.22 * opacity)), style: StrokeStyle(lineWidth: dot * 0.8, lineCap: .round))
            }
            context.fill(circle(position, dot), with: .color(.accentColor.opacity(opacity)))
        case .tap, .doubleTap:
            for beat in touch == .tap ? [0.35] : [0.25, 0.5] {
                let progress = (time - beat) / 0.3
                guard (0...1).contains(progress) else { continue }
                context.stroke(circle(end, dot * (1 + 1.4 * progress)), with: .color(.accentColor.opacity(0.6 * (1 - progress))), lineWidth: 1.5)
                context.fill(circle(end, dot), with: .color(.accentColor.opacity(1 - smooth((progress - 0.35) / 0.4))))
            }
        case .hold:
            let progress = smooth((time - 0.15) / 0.55)
            let opacity = min(smooth(time / 0.12), 1 - smooth((time - 0.8) / 0.12))
            context.fill(circle(end, dot * (1 + 1.3 * progress)), with: .color(.accentColor.opacity(0.25 * opacity)))
            context.fill(circle(end, dot), with: .color(.accentColor.opacity(opacity)))
        }
    }

    private func smooth(_ value: Double) -> Double {
        let value = min(max(value, 0), 1)
        return value * value * (3 - 2 * value)
    }

    private var touch: Touch {
        switch gesture {
        case .tap, .restTap, .zoneTap: return .tap
        case .doubleTap: return .doubleTap
        case .hold: return .hold
        case .click, .clickSwipe, .cornerClick: return .press
        default: return .move
        }
    }

    // MARK: Where the fingers are

    private static let hands: [Int: [CGPoint]] = [
        1: [CGPoint(x: 0.5, y: 0.5)],
        2: [CGPoint(x: 0.41, y: 0.53), CGPoint(x: 0.59, y: 0.47)],
        3: [CGPoint(x: 0.32, y: 0.56), CGPoint(x: 0.5, y: 0.45), CGPoint(x: 0.68, y: 0.5)],
        4: [CGPoint(x: 0.24, y: 0.6), CGPoint(x: 0.41, y: 0.46), CGPoint(x: 0.59, y: 0.43), CGPoint(x: 0.76, y: 0.52)],
        5: [CGPoint(x: 0.16, y: 0.7), CGPoint(x: 0.33, y: 0.51), CGPoint(x: 0.5, y: 0.42), CGPoint(x: 0.67, y: 0.44), CGPoint(x: 0.83, y: 0.55)],
    ]

    private var fingers: [Finger] {
        let hand = Self.hands[gesture.fingers] ?? []
        let center = CGPoint(x: 0.5, y: 0.5)
        switch gesture {
        case .swipe(_, let direction), .clickSwipe(_, let direction):
            let way = vector(direction, sideways: hand.count > 3 ? 0.13 : 0.2, upright: 0.25)
            return hand.map { Finger(start: $0.moved(way, -1), end: $0.moved(way, 1)) }
        case .tap, .doubleTap, .hold, .click:
            return hand.map { Finger(start: $0, end: $0) }
        case .restTap(let resting, let side):
            var spots = Self.hands[resting + 1] ?? []
            let tapping = side == .left ? 0 : side == .right ? spots.count - 1 : spots.count / 2
            let spot = spots.remove(at: tapping)
            return spots.map { Finger(start: $0, end: $0, rests: true) } + [Finger(start: spot, end: spot)]
        case .edgeSwipe(let edge):
            switch edge {
            case .top: return [0.41, 0.59].map { Finger(start: CGPoint(x: $0, y: 0.02), end: CGPoint(x: $0, y: 0.55)) }
            case .bottom: return [0.41, 0.59].map { Finger(start: CGPoint(x: $0, y: 0.98), end: CGPoint(x: $0, y: 0.45)) }
            case .left: return [0.36, 0.64].map { Finger(start: CGPoint(x: 0.02, y: $0), end: CGPoint(x: 0.42, y: $0)) }
            case .right: return [0.36, 0.64].map { Finger(start: CGPoint(x: 0.98, y: $0), end: CGPoint(x: 0.58, y: $0)) }
            }
        case .edgeSlide(let edge, let direction):
            let middle: CGPoint
            switch edge {
            case .top: middle = CGPoint(x: 0.5, y: 0.13)
            case .bottom: middle = CGPoint(x: 0.5, y: 0.87)
            case .left: middle = CGPoint(x: 0.08, y: 0.5)
            case .right: middle = CGPoint(x: 0.92, y: 0.5)
            }
            let way = vector(direction, sideways: 0.28, upright: 0.28)
            return [Finger(start: middle.moved(way, -1), end: middle.moved(way, 1))]
        case .pinch, .spread:
            return hand.indices.map { index in
                let angle = 2 * Double.pi * Double(index) / Double(hand.count) + (hand.count == 2 ? 2.6 : 0.5)
                let far = CGPoint(x: center.x + cos(angle) * 0.3, y: center.y - sin(angle) * 0.36)
                let near = CGPoint(x: center.x + cos(angle) * 0.1, y: center.y - sin(angle) * 0.15)
                return gesture == .pinch(hand.count) ? Finger(start: far, end: near) : Finger(start: near, end: far)
            }
        case .rotate(let direction):
            let turn = direction == .left ? 1.0 : -1.0
            return [0, Double.pi].map { side in
                func point(_ angle: Double) -> CGPoint {
                    CGPoint(x: center.x + cos(angle + side) * 0.2, y: center.y - sin(angle + side) * 0.31)
                }
                return Finger(start: point(-0.45 * turn), end: point(0.45 * turn))
            }
        case .zoneTap(let zone), .cornerClick(let zone):
            let name = zone.rawValue
            let spot = CGPoint(
                x: name.contains("left") ? 0.13 : name.contains("right") ? 0.87 : 0.5,
                y: name.contains("top") ? 0.2 : name.contains("bottom") ? 0.8 : 0.5
            )
            return [Finger(start: spot, end: spot)]
        }
    }

    private func vector(_ direction: Direction, sideways: Double, upright: Double) -> CGVector {
        switch direction {
        case .left: return CGVector(dx: -sideways, dy: 0)
        case .right: return CGVector(dx: sideways, dy: 0)
        case .up: return CGVector(dx: 0, dy: -upright)
        case .down: return CGVector(dx: 0, dy: upright)
        }
    }
}

private extension CGPoint {
    func moved(_ way: CGVector, _ amount: Double) -> CGPoint {
        CGPoint(x: x + way.dx * amount, y: y + way.dy * amount)
    }
}
