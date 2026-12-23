import Foundation

/// The touches a hand would make for a gesture, to try the recognizer and the actions without one.
public struct SimulatedTouches: Sendable {
    public enum Step: Sendable {
        case touches([Touch])
        case pressDown, pressUp
    }

    public let steps: [(time: Double, step: Step)]

    private static let frame = 0.008

    public init(_ gesture: Gesture, surface: Surface, settings: Settings = Settings()) {
        var hand = Hand(surface: surface)
        let reach = settings.swipeDistance * 2.2
        let tap = min(0.1, settings.tapTime * 0.5)
        switch gesture {
        case .swipe(let count, let direction):
            hand.land(count)
            hand.move(direction, by: count == 2 ? reach * 2 : reach, for: 0.16)
        case .tap(let count):
            hand.land(count)
            hand.rest(tap)
        case .doubleTap(let count):
            hand.land(count)
            hand.rest(tap)
            hand.lift()
            hand.rest(min(0.1, settings.doubleTapTime * 0.5))
            hand.land(count)
            hand.rest(tap)
        case .hold(let count):
            hand.land(count)
            hand.rest(settings.holdTime + 0.1)
        case .click(let count):
            hand.land(count)
            hand.rest(0.1)
            hand.press { $0.rest(0.08) }
        case .clickSwipe(let count, let direction):
            hand.land(count)
            hand.rest(0.1)
            hand.press { $0.move(direction, by: reach, for: 0.16) }
        case .restTap(let count, let side):
            hand.land(count, apart: 30)
            hand.rest(0.3)
            hand.landBeside(side)
            hand.rest(tap)
            hand.liftLast()
            hand.rest(0.1)
        case .edgeSwipe(let edge):
            hand.land(at: Self.pair(on: edge, surface))
            let inward: [Edge: Direction] = [.top: .down, .bottom: .up, .left: .right, .right: .left]
            hand.move(inward[edge] ?? .down, by: reach, for: 0.16)
        case .edgeSlide(let edge, let direction):
            hand.land(at: [Self.middle(of: edge, surface)])
            hand.move(direction, by: reach * 1.3, for: 0.2)
        case .pinch(let count):
            hand.land(count)
            hand.scale(to: 0.4, for: 0.2)
        case .spread(let count):
            hand.land(count)
            hand.scale(to: 2, for: 0.2)
        case .rotate(let direction):
            hand.land(2)
            hand.turn(direction == .left ? 0.8 : -0.8, for: 0.2)
        case .zoneTap(let zone):
            hand.land(at: [Self.spot(zone, surface)])
            hand.rest(tap)
        case .cornerClick(let zone):
            hand.land(at: [Self.spot(zone, surface)])
            hand.press { $0.rest(0.08) }
        }
        hand.lift()
        steps = hand.steps
    }

    private static func pair(on edge: Edge, _ surface: Surface) -> [(Double, Double)] {
        let (x, y) = middle(of: edge, surface)
        return edge == .top || edge == .bottom ? [(x - 10, y), (x + 10, y)] : [(x, y - 10), (x, y + 10)]
    }

    private static func middle(of edge: Edge, _ surface: Surface) -> (Double, Double) {
        switch edge {
        case .top: return (surface.width / 2, surface.height - 2)
        case .bottom: return (surface.width / 2, 2)
        case .left: return (2, surface.height / 2)
        case .right: return (surface.width - 2, surface.height / 2)
        }
    }

    private static func spot(_ zone: Zone, _ surface: Surface) -> (Double, Double) {
        let name = zone.rawValue
        let x = name.contains("left") ? 5 : name.contains("right") ? surface.width - 5 : surface.width / 2
        let y = name.contains("bottom") ? 5 : name.contains("top") ? surface.height - 5 : surface.height / 2
        return (x, y)
    }

    private struct Hand {
        let surface: Surface
        var steps: [(time: Double, step: Step)] = []
        private var time = 0.0
        private var down: [Touch] = []
        private var nextID = 1

        init(surface: Surface) {
            self.surface = surface
        }

        private mutating func record() {
            steps.append((time, .touches(down)))
            time += SimulatedTouches.frame
        }

        /// Fingers side by side in the middle, each landing a moment after the last.
        mutating func land(_ count: Int, apart: Double = 18) {
            let left = surface.width / 2 - apart * Double(count - 1) / 2
            land(at: (0..<count).map { (left + Double($0) * apart, surface.height / 2 + ($0 % 2 == 0 ? 0 : 6)) })
        }

        mutating func land(at points: [(Double, Double)]) {
            for (x, y) in points {
                down.append(Touch(id: nextID, x: x, y: y))
                nextID += 1
                record()
            }
        }

        mutating func landBeside(_ side: Side) {
            let xs = down.map(\.x)
            guard let least = xs.min(), let most = xs.max() else { return }
            let x = side == .left ? least - 18 : side == .right ? most + 18 : (least + most) / 2
            land(at: [(x, surface.height / 2)])
        }

        mutating func rest(_ seconds: Double) {
            let end = time + seconds
            while time < end { record() }
        }

        mutating func move(_ direction: Direction, by distance: Double, for seconds: Double) {
            let x = direction == .left ? -distance : direction == .right ? distance : 0
            let y = direction == .down ? -distance : direction == .up ? distance : 0
            animate(seconds) { start, progress in
                Touch(id: start.id, x: start.x + x * progress, y: start.y + y * progress)
            }
        }

        mutating func scale(to factor: Double, for seconds: Double) {
            around(seconds) { x, y, progress in
                let scale = 1 + (factor - 1) * progress
                return (x * scale, y * scale)
            }
        }

        mutating func turn(_ angle: Double, for seconds: Double) {
            around(seconds) { x, y, progress in
                let turned = angle * progress
                return (x * cos(turned) - y * sin(turned), x * sin(turned) + y * cos(turned))
            }
        }

        private mutating func around(_ seconds: Double, _ change: (Double, Double, Double) -> (Double, Double)) {
            let x = down.map(\.x).reduce(0, +) / Double(down.count)
            let y = down.map(\.y).reduce(0, +) / Double(down.count)
            animate(seconds) { start, progress in
                let moved = change(start.x - x, start.y - y, progress)
                return Touch(id: start.id, x: x + moved.0, y: y + moved.1)
            }
        }

        private mutating func animate(_ seconds: Double, _ change: (Touch, Double) -> Touch) {
            let starts = down
            let count = max(1, Int(seconds / SimulatedTouches.frame))
            for index in 1...count {
                down = starts.map { change($0, Double(index) / Double(count)) }
                record()
            }
        }

        mutating func press(_ during: (inout Hand) -> Void) {
            steps.append((time, .pressDown))
            during(&self)
            steps.append((time, .pressUp))
        }

        mutating func liftLast() {
            down.removeLast()
            record()
        }

        mutating func lift() {
            down = []
            record()
        }
    }
}
