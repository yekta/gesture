import Foundation

public enum Direction: String, CaseIterable, Sendable {
    case left, right, up, down
}

/// Where a finger taps beside the ones resting on the trackpad.
public enum Side: String, CaseIterable, Sendable {
    case left, right, middle
}

public enum Edge: String, CaseIterable, Sendable {
    case top, bottom, left, right
}

/// A part of the trackpad's edge, for one finger taps and clicks.
public enum Zone: String, CaseIterable, Sendable {
    case topLeft = "top-left", top, topRight = "top-right"
    case left, right
    case bottomLeft = "bottom-left", bottom, bottomRight = "bottom-right"

    public static let corners: [Zone] = [.topLeft, .topRight, .bottomLeft, .bottomRight]

    var title: String { rawValue.replacingOccurrences(of: "-", with: " ") }
}

/// Everything fingers can do on the trackpad that an action can be put on.
public enum Gesture: Hashable, Sendable {
    case swipe(Int, Direction)
    case tap(Int)
    case doubleTap(Int)
    case hold(Int)
    case click(Int)
    case clickSwipe(Int, Direction)
    /// Some fingers rest while one more taps beside or between them. BetterTouchTool's TipTap.
    case restTap(Int, Side)
    case edgeSwipe(Edge)
    /// One finger moving along an edge.
    case edgeSlide(Edge, Direction)
    case pinch(Int)
    case spread(Int)
    case rotate(Direction)
    case zoneTap(Zone)
    case cornerClick(Zone)

    /// How many fingers it takes in all.
    public var fingers: Int {
        switch self {
        case .swipe(let count, _), .tap(let count), .doubleTap(let count), .hold(let count),
             .click(let count), .clickSwipe(let count, _), .pinch(let count), .spread(let count):
            return count
        case .restTap(let resting, _): return resting + 1
        case .edgeSwipe, .rotate: return 2
        case .edgeSlide, .zoneTap, .cornerClick: return 1
        }
    }

    public static let all: [Gesture] = (1...5).flatMap(gestures(fingers:))

    public static func gestures(fingers: Int) -> [Gesture] {
        let swipes = Direction.allCases.map { Gesture.swipe(fingers, $0) }
        switch fingers {
        case 1:
            let slides = Edge.allCases.flatMap { edge in
                (edge == .left || edge == .right ? [Direction.up, .down] : [.left, .right]).map { Gesture.edgeSlide(edge, $0) }
            }
            return Zone.allCases.map(Gesture.zoneTap) + Zone.corners.map(Gesture.cornerClick) + slides
        case 2:
            return [.tap(2), .doubleTap(2), .click(2), .hold(2)] + Edge.allCases.map(Gesture.edgeSwipe) + swipes
                + [.restTap(1, .left), .restTap(1, .right), .pinch(2), .spread(2), .rotate(.left), .rotate(.right)]
        case 3:
            return swipes + [.tap(3), .doubleTap(3), .click(3), .hold(3)]
                + [.restTap(2, .left), .restTap(2, .right), .restTap(2, .middle), .pinch(3), .spread(3)]
                + Direction.allCases.map { Gesture.clickSwipe(3, $0) }
        case 4:
            return swipes + [.tap(4), .doubleTap(4), .click(4), .hold(4)]
                + [.restTap(3, .left), .restTap(3, .right), .pinch(4), .spread(4)]
        case 5:
            return swipes + [.tap(5), .doubleTap(5), .click(5), .hold(5), .pinch(5), .spread(5)]
        default:
            return []
        }
    }

    /// Its name where the number of fingers is already said, like "Swipe left".
    public var shortName: String {
        switch self {
        case .swipe(_, let direction): return "Swipe \(direction.rawValue)"
        case .tap: return "Tap"
        case .doubleTap: return "Double tap"
        case .hold: return "Touch and hold"
        case .click: return "Click"
        case .clickSwipe(_, let direction): return "Click and swipe \(direction.rawValue)"
        case .restTap(let resting, .middle): return "Rest \(resting), tap in the middle"
        case .restTap(let resting, let side): return "Rest \(resting), tap \(side.rawValue)"
        case .edgeSwipe(let edge): return "Swipe in from the \(edge.rawValue)"
        case .edgeSlide(let edge, let direction): return "Slide \(direction.rawValue) along the \(edge.rawValue)"
        case .pinch: return "Pinch"
        case .spread: return "Spread"
        case .rotate(let direction): return "Rotate \(direction.rawValue)"
        case .zoneTap(let zone): return "Tap the \(zone.title)"
        case .cornerClick(let zone): return "Click the \(zone.title)"
        }
    }

    /// Its whole name, like "Swipe left with 3 fingers".
    public var name: String {
        switch self {
        case .restTap(let resting, .middle): return "Rest \(resting) fingers, tap in the middle"
        case .restTap(let resting, let side): return "Rest \(resting) finger\(resting == 1 ? "" : "s"), tap \(side.rawValue)"
        default: return "\(shortName) with \(fingers) finger\(fingers == 1 ? "" : "s")"
        }
    }

    /// Whether the fingers can stay down after it, for repeating its action.
    public var canRepeat: Bool {
        switch self {
        case .tap, .doubleTap, .restTap, .zoneTap: return false
        default: return true
        }
    }
}

// MARK: Its name in the config and on the command line

extension Gesture: RawRepresentable, Codable {
    public var rawValue: String {
        switch self {
        case .swipe(let count, let direction): return "\(count)-finger-swipe-\(direction.rawValue)"
        case .tap(let count): return "\(count)-finger-tap"
        case .doubleTap(let count): return "\(count)-finger-double-tap"
        case .hold(let count): return "\(count)-finger-hold"
        case .click(let count): return "\(count)-finger-click"
        case .clickSwipe(let count, let direction): return "\(count)-finger-click-swipe-\(direction.rawValue)"
        case .restTap(let resting, let side): return "rest-\(resting)-tap-\(side.rawValue)"
        case .edgeSwipe(let edge): return "2-finger-swipe-from-\(edge.rawValue)"
        case .edgeSlide(let edge, let direction): return "1-finger-slide-\(direction.rawValue)-along-\(edge.rawValue)"
        case .pinch(let count): return "\(count)-finger-pinch"
        case .spread(let count): return "\(count)-finger-spread"
        case .rotate(let direction): return "2-finger-rotate-\(direction.rawValue)"
        case .zoneTap(let zone): return "1-finger-tap-\(zone.rawValue)"
        case .cornerClick(let zone): return "1-finger-click-\(zone.rawValue)"
        }
    }

    private static let byRawValue = Dictionary(uniqueKeysWithValues: all.map { ($0.rawValue, $0) })

    public init?(rawValue: String) {
        guard let gesture = Self.byRawValue[rawValue] else { return nil }
        self = gesture
    }

    /// Reads a gesture as people write it: "three finger swipe left", "3 fingers double-tap",
    /// "tiptap left 2".
    public init?(parsing text: String) {
        let numbers = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5"]
        var words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { numbers[$0] ?? $0 }
            .map { $0 == "fingers" ? "finger" : $0 }
        if let last = words.firstIndex(of: "doubletap") {
            words.replaceSubrange(last...last, with: ["double", "tap"])
        }
        if words.contains("tiptap"), let side = Side.allCases.first(where: { words.contains($0.rawValue) }) {
            let resting = words.compactMap(Int.init).first ?? 1
            words = ["rest", "\(resting)", "tap", side.rawValue]
        }
        if words.first == "rest" {
            words.removeAll { $0 == "finger" }
        }
        words.removeAll { ["the", "with", "a", "edge", "and", "in"].contains($0) }
        // "swipe left with 3 fingers" says the fingers last.
        if let finger = words.firstIndex(of: "finger"), finger > 1 {
            words = Array(words[(finger - 1)...finger]) + words[..<(finger - 1)] + words[(finger + 1)...]
        }
        self.init(rawValue: words.joined(separator: "-"))
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let gesture = Gesture(parsing: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "There is no gesture called \"\(text)\"."))
        }
        self = gesture
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
