import Foundation

/// One gesture and what it does. The gesture, the app and the held keys together are what tells
/// two of them apart.
public struct Rule: Hashable, Identifiable, Sendable {
    public struct Key: Hashable, Sendable {
        public let gesture: Gesture
        public let app: String?
        public let modifiers: Set<Modifier>
    }

    public var gesture: Gesture
    /// The bundle identifier of the only app it works in. Everywhere without one.
    public var app: String?
    /// The keys to hold with it.
    public var modifiers: Set<Modifier>
    /// What it does, one after the other.
    public var actions: [Action]
    public var enabled: Bool
    /// How many seconds apart it runs again while the fingers stay down. Once without it.
    public var repeatEvery: Double?

    public init(_ gesture: Gesture, app: String? = nil, modifiers: Set<Modifier> = [], actions: [Action], enabled: Bool = true, repeatEvery: Double? = nil) {
        self.gesture = gesture
        self.app = app
        self.modifiers = modifiers
        self.actions = actions
        self.enabled = enabled
        self.repeatEvery = repeatEvery
    }

    public var id: Key { Key(gesture: gesture, app: app, modifiers: modifiers) }

    public var title: String { actions.map(\.title).joined(separator: ", then ") }

    public static let repeatRange = 0.03...5.0
}

extension Rule: Codable {
    private enum CodingKeys: String, CodingKey {
        case gesture, app, modifiers = "holding", actions, enabled, repeatEvery
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            try container.decode(Gesture.self, forKey: .gesture),
            app: try container.decodeIfPresent(String.self, forKey: .app),
            modifiers: Set(try container.decodeIfPresent([Modifier].self, forKey: .modifiers) ?? []),
            actions: try container.decode([Action].self, forKey: .actions),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            repeatEvery: try container.decodeIfPresent(Double.self, forKey: .repeatEvery).map(Self.repeatRange.clamp)
        )
    }

    /// Leaves out what is as usual, so that the file stays easy to read.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(gesture, forKey: .gesture)
        try container.encodeIfPresent(app, forKey: .app)
        if !modifiers.isEmpty { try container.encode(Modifier.sorted(modifiers), forKey: .modifiers) }
        try container.encode(actions, forKey: .actions)
        if !enabled { try container.encode(false, forKey: .enabled) }
        try container.encodeIfPresent(repeatEvery, forKey: .repeatEvery)
    }
}

/// How the gestures feel.
public struct Settings: Hashable, Codable, Sendable {
    /// How far fingers move for a swipe, in millimeters.
    public var swipeDistance = 14.0
    /// The longest a tap lasts, in seconds.
    public var tapTime = 0.3
    /// The longest between a double tap's taps, in seconds.
    public var doubleTapTime = 0.3
    /// How long a touch is held, in seconds.
    public var holdTime = 0.5
    /// Shows on screen what each gesture did.
    public var showsGestures = false
    /// Works while BetterTouchTool runs too. Otherwise Gesture waits, since both would act.
    public var runsWithBetterTouchTool = false

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case swipeDistance, tapTime, doubleTapTime, holdTime, showsGestures, runsWithBetterTouchTool
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys, _ range: ClosedRange<Double>, _ usual: Double) throws -> Double {
            try container.decodeIfPresent(Double.self, forKey: key).map(range.clamp) ?? usual
        }
        swipeDistance = try number(.swipeDistance, Self.ranges.swipeDistance, swipeDistance)
        tapTime = try number(.tapTime, Self.ranges.tapTime, tapTime)
        doubleTapTime = try number(.doubleTapTime, Self.ranges.doubleTapTime, doubleTapTime)
        holdTime = try number(.holdTime, Self.ranges.holdTime, holdTime)
        showsGestures = try container.decodeIfPresent(Bool.self, forKey: .showsGestures) ?? showsGestures
        runsWithBetterTouchTool = try container.decodeIfPresent(Bool.self, forKey: .runsWithBetterTouchTool) ?? runsWithBetterTouchTool
    }

    public static let ranges = (
        swipeDistance: 5.0...50.0,
        tapTime: 0.1...0.8,
        doubleTapTime: 0.15...0.8,
        holdTime: 0.2...3.0
    )
}

public struct Config: Hashable, Codable, Sendable {
    /// The switch for all gestures.
    public var enabled = true
    public var settings = Settings()
    public var gestures: [Rule] = []

    public init(gestures: [Rule] = []) {
        self.gestures = gestures
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, settings, gestures
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        settings = try container.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
        for rule in try container.decodeIfPresent([Rule].self, forKey: .gestures) ?? [] {
            set(rule)
        }
    }

    /// Adds a gesture, in place of the one with the same gesture, app and held keys.
    public mutating func set(_ rule: Rule) {
        guard let index = gestures.firstIndex(where: { $0.id == rule.id }) else {
            gestures.append(rule)
            return
        }
        gestures[index] = rule
    }

    /// Replaces the gesture that was `key`, whatever it is now.
    public mutating func replace(_ key: Rule.Key, with rule: Rule) {
        if key != rule.id {
            gestures.removeAll { $0.id == rule.id }
        }
        guard let index = gestures.firstIndex(where: { $0.id == key }) else {
            set(rule)
            return
        }
        gestures[index] = rule
    }

    public mutating func remove(_ key: Rule.Key) {
        gestures.removeAll { $0.id == key }
    }

    /// The gestures that do something in some app.
    public var active: Set<Gesture> {
        Set(gestures.filter(\.enabled).map(\.gesture))
    }

    /// What `gesture` does in `app` with `held` down: the app's own before every app's, and the one
    /// for exactly those keys before the one that needs none.
    public func rule(for gesture: Gesture, app: String?, held: Set<Modifier>) -> Rule? {
        let matches = gestures.filter {
            $0.enabled && $0.gesture == gesture && ($0.app == nil || $0.app == app) && ($0.modifiers.isEmpty || $0.modifiers == held)
        }
        return matches.max { rank($0) < rank($1) }
    }

    private func rank(_ rule: Rule) -> Int {
        (rule.app == nil ? 0 : 2) + (rule.modifiers.isEmpty ? 0 : 1)
    }

    /// Where someone without gestures of their own starts.
    public static let suggested: [Rule] = [
        Rule(.tap(3), actions: [.click(.middle)]),
        Rule(.swipe(3, .left), actions: [.shortcut(KeyCombo(keyCode: 48, modifiers: [.control, .shift]))]),
        Rule(.swipe(3, .right), actions: [.shortcut(KeyCombo(keyCode: 48, modifiers: [.control]))]),
        Rule(.swipe(3, .up), actions: [.shortcut(KeyCombo(keyCode: 17, modifiers: [.command]))]),
        Rule(.swipe(3, .down), actions: [.shortcut(KeyCombo(keyCode: 13, modifiers: [.command]))]),
        Rule(.swipe(4, .left), actions: [.window(.leftHalf)]),
        Rule(.swipe(4, .right), actions: [.window(.rightHalf)]),
        Rule(.swipe(4, .up), actions: [.window(.maximize)]),
        Rule(.swipe(4, .down), actions: [.window(.minimize)]),
    ]
}

extension ClosedRange where Bound == Double {
    public func clamp(_ value: Double) -> Double {
        Swift.min(Swift.max(value, lowerBound), upperBound)
    }
}
