import Foundation

/// A finger on the trackpad, in millimeters from its bottom left.
public struct Touch: Hashable, Sendable {
    public var id: Int
    public var x: Double
    public var y: Double
    /// How long the spot it covers is. A fingertip's is about 9.
    public var size: Double

    public init(id: Int, x: Double, y: Double, size: Double = 9) {
        self.id = id
        self.x = x
        self.y = y
        self.size = size
    }
}

/// A trackpad's size in millimeters.
public struct Surface: Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// Turns one trackpad's touches into gestures. It is given every frame of touches and every press
/// of the trackpad, and looks only for the gestures in `interest`: one nobody uses never gets in
/// the way of, or holds up, another.
public struct Recognizer: Sendable {
    public var interest: Set<Gesture>
    public var settings: Settings
    public let surface: Surface

    /// How far a finger may move and still tap or rest.
    private static let tapSlop = 4.0
    private static let restSlop = 3.0
    /// How long fingers rest before another one's tap counts as beside them, and not as one of a
    /// tap's fingers landing late.
    private static let restTime = 0.1
    /// How long after the last finger landed a swipe waits for one more.
    private static let landingTime = 0.045
    /// A swipe's distance is measured over this much time, so that slow drifting isn't one.
    private static let swipeWindow = 0.4
    private static let edgeWidth = 7.0
    /// A palm covers more than this. Near an edge, so does less of a hand: one holding the Mac by
    /// its side reaches onto the trackpad for as long as it is there.
    private static let palmSize = 30.0
    private static let handWidth = 10.0
    private static let landingHandSize = 12.0
    private static let handSize = 14.0

    private struct Finger {
        let id: Int
        let start: Touch
        let startTime: Double
        var now: Touch
        /// The farthest it has been from where it landed.
        var drift = 0.0
        /// Where the fingers already down were when it landed.
        var others: [Int: Touch]
    }

    /// What the touch, from the first finger down to the last one up, has been used for.
    private enum Use { case nothing, restTap, other }

    private var fingers: [Int: Finger] = [:]
    private var lifted: [Finger] = []
    private var startTime = 0.0
    private var use = Use.nothing
    /// When the number of fingers last changed, and where they were then.
    private var countTime = 0.0
    private var origins: [Int: Touch] = [:]
    private var trail: [(time: Double, touches: [Int: Touch])] = []
    /// A click held back until it is known whether the fingers move.
    private var press: (count: Int, origins: [Int: Touch])?
    private var firstTap: (count: Int, deadline: Double)?
    /// Touches that aren't fingers, until they lift.
    private var hands: Set<Int> = []

    /// Whether what the fingers do scrolls the app under the pointer, as far as is known.
    private enum Scroll { case free, held, released }
    private var scroll = Scroll.free

    /// Whether the fingers are doing a gesture, or may be, so that apps must not scroll with them.
    /// It stays so after they lift, for the scroll's momentum, until the next touch.
    public var holdsScroll: Bool { scroll == .held }

    public init(surface: Surface, interest: Set<Gesture> = [], settings: Settings = Settings()) {
        self.surface = surface
        self.interest = interest
        self.settings = settings
    }

    /// How many fingers are down now.
    public var count: Int { fingers.count }

    // MARK: Touches

    public mutating func handle(_ touches: [Touch], at time: Double) -> [Gesture] {
        var found = advance(to: time)
        let touches = withoutHands(touches, at: time)
        let ids = Set(touches.map(\.id))
        let gone = fingers.values.filter { !ids.contains($0.id) }.sorted { $0.id < $1.id }
        let new = touches.filter { fingers[$0.id] == nil }

        if !gone.isEmpty {
            // A quick swipe can be over before it was allowed to count.
            if use == .nothing, press == nil, lifted.isEmpty, let swipe = swipe(at: time) {
                fire(swipe, &found)
            }
            for finger in gone {
                fingers[finger.id] = nil
                lifted.append(finger)
            }
            if gone.count == 1, new.isEmpty, let tap = restTap(gone[0], at: time) {
                use = .restTap
                found.append(tap)
            }
        }

        for touch in touches {
            guard var finger = fingers[touch.id] else { continue }
            finger.now = touch
            finger.drift = max(finger.drift, distance(finger.start, touch))
            fingers[touch.id] = finger
        }

        if !new.isEmpty {
            if fingers.isEmpty, lifted.isEmpty {
                startTime = time
                scroll = .free
            }
            let others = fingers.mapValues(\.now)
            for touch in new {
                fingers[touch.id] = Finger(id: touch.id, start: touch, startTime: time, now: touch, others: others)
            }
        }

        guard !fingers.isEmpty || !gone.isEmpty else { return found }
        if !new.isEmpty || !gone.isEmpty {
            countTime = time
            origins = fingers.mapValues(\.now)
            trail = []
        }
        trail.append((time, fingers.mapValues(\.now)))
        trail.removeAll { $0.time < time - Self.swipeWindow }
        updateScroll(hasLanded: !new.isEmpty, at: time)

        guard fingers.isEmpty else {
            if let press {
                if let direction = clickSwipe(press) {
                    self.press = nil
                    fire(.clickSwipe(press.count, direction), &found)
                }
            } else if use == .nothing, let gesture = movement(at: time) {
                fire(gesture, &found)
            }
            return found
        }
        finishTouch(at: time, &found)
        return found
    }

    /// When `advance` next has something to do without a touch.
    public var deadline: Double? {
        if fingers.isEmpty { return firstTap?.deadline }
        guard use == .nothing, press == nil, interest.contains(.hold(fingers.count)) else { return nil }
        return countTime + settings.holdTime
    }

    /// Finishes what only waits for time to pass.
    public mutating func advance(to time: Double) -> [Gesture] {
        var found: [Gesture] = []
        if let tap = firstTap, fingers.isEmpty, time >= tap.deadline {
            firstTap = nil
            if interest.contains(.tap(tap.count)) { found.append(.tap(tap.count)) }
        }
        if use == .nothing, press == nil, isHeld(at: time) {
            fire(.hold(fingers.count), &found)
        }
        return found
    }

    // MARK: Presses

    /// The trackpad was pressed down. Returns whether the click is ours, and nobody else's.
    public mutating func pressDown(at time: Double) -> (isTaken: Bool, gestures: [Gesture]) {
        var found: [Gesture] = []
        let count = fingers.count
        guard count > 0 else { return (false, []) }

        if count == 1, let finger = fingers.values.first {
            use = .other
            guard let zone = Zone.corners.first(where: { contains($0, finger.now) && interest.contains(.cornerClick($0)) }) else {
                return (false, [])
            }
            fire(.cornerClick(zone), &found)
            return (true, found)
        }

        use = .other
        if Direction.allCases.contains(where: { interest.contains(.clickSwipe(count, $0)) }) {
            press = (count, fingers.mapValues(\.now))
            return (true, [])
        }
        guard interest.contains(.click(count)) else { return (false, []) }
        fire(.click(count), &found)
        return (true, found)
    }

    public mutating func pressUp(at time: Double) -> [Gesture] {
        guard let press else { return [] }
        self.press = nil
        guard interest.contains(.click(press.count)) else { return [] }
        var found: [Gesture] = []
        fire(.click(press.count), &found)
        return found
    }

    // MARK: Hands and scrolling

    private mutating func withoutHands(_ touches: [Touch], at time: Double) -> [Touch] {
        hands.formIntersection(touches.map(\.id))
        for touch in touches where !hands.contains(touch.id) && isHand(touch) {
            hands.insert(touch.id)
            guard fingers.removeValue(forKey: touch.id) != nil else { continue }
            // It never was a finger, so nothing lifted either.
            countTime = time
            origins = fingers.mapValues(\.now)
            trail = []
            guard fingers.isEmpty else { continue }
            lifted = []
            use = .nothing
            press = nil
        }
        return touches.filter { !hands.contains($0.id) }
    }

    private func isHand(_ touch: Touch) -> Bool {
        guard touch.size <= Self.palmSize else { return true }
        let start = fingers[touch.id]?.start
        guard Edge.allCases.contains(where: { inset(from: $0, start ?? touch) <= Self.handWidth }) else { return false }
        return touch.size >= (start == nil ? Self.landingHandSize : Self.handSize)
    }

    private mutating func updateScroll(hasLanded: Bool, at time: Double) {
        guard !fingers.isEmpty else { return }
        if hasLanded, scroll != .held, mayBeGesture(at: time) { scroll = .held }
        guard scroll == .held, use != .other, isScroll(at: time) else { return }
        scroll = .released
    }

    private func mayBeGesture(at time: Double) -> Bool {
        let count = fingers.count
        guard count >= 3 else { return count == 2 && edgeOfBoth != nil }
        // A finger set down while others scroll doesn't stop them.
        let isScrolling = fingers.values.contains { time - $0.startTime > 0.15 && $0.drift > 5 }
        return !isScrolling && interest.contains { $0.fingers >= count }
    }

    /// Whether the fingers turn out to scroll after all.
    private func isScroll(at time: Double) -> Bool {
        if fingers.count >= 3 {
            // Two scroll beside a thumb that rests.
            let drifts = fingers.values.map(\.drift)
            return (drifts.max() ?? 0) >= 8 && (drifts.min() ?? 0) < 1.5
        }
        guard fingers.count == 2 else { return false }
        let start = lifted.isEmpty ? fingers.mapValues(\.start) : origins
        let moves = fingers.values.map { finger in
            (x: finger.now.x - (start[finger.id]?.x ?? finger.now.x), y: finger.now.y - (start[finger.id]?.y ?? finger.now.y))
        }
        let x = moves.map(\.x).reduce(0, +) / 2, y = moves.map(\.y).reduce(0, +) / 2
        // The others lifted, and these went on by themselves.
        guard lifted.isEmpty else { return time - countTime > 0.12 && hypot(x, y) >= 8 }
        guard hypot(x, y) >= 5 else { return false }
        let inward: Double
        switch edgeOfBoth {
        case .top: inward = -y
        case .bottom: inward = y
        case .left: inward = x
        case .right: inward = -x
        case nil: return true
        }
        return inward < 0.6 * hypot(x, y)
    }

    /// The edge two fingers landed at, if coming in from it is a gesture.
    private var edgeOfBoth: Edge? {
        Edge.allCases.first { edge in
            interest.contains(.edgeSwipe(edge)) && fingers.values.allSatisfy { inset(from: edge, $0.start) <= Self.edgeWidth }
        }
    }

    // MARK: Taps

    private mutating func finishTouch(at time: Double, _ found: inout [Gesture]) {
        let touched = lifted
        let wasUsed = use != .nothing
        let duration = time - startTime
        lifted = []
        use = .nothing
        origins = [:]
        trail = []

        let isTap = !wasUsed && duration <= settings.tapTime && touched.allSatisfy { $0.drift <= Self.tapSlop }
        guard isTap else {
            flushFirstTap(&found)
            return
        }
        let count = touched.count
        if count == 1 {
            flushFirstTap(&found)
            let start = touched[0].start
            // The corners are parts of the sides too, and come first.
            let zones = Zone.corners + Zone.allCases.filter { !Zone.corners.contains($0) }
            guard let zone = zones.first(where: { contains($0, start) }), interest.contains(.zoneTap(zone)) else { return }
            found.append(.zoneTap(zone))
            return
        }
        if let tap = firstTap, tap.count == count {
            firstTap = nil
            found.append(.doubleTap(count))
            return
        }
        flushFirstTap(&found)
        if interest.contains(.doubleTap(count)) {
            firstTap = (count, time + settings.doubleTapTime)
        } else if interest.contains(.tap(count)) {
            found.append(.tap(count))
        }
    }

    /// A tap that waited to be a double one isn't one after all.
    private mutating func flushFirstTap(_ found: inout [Gesture]) {
        guard let tap = firstTap else { return }
        firstTap = nil
        if interest.contains(.tap(tap.count)) { found.append(.tap(tap.count)) }
    }

    private func restTap(_ finger: Finger, at time: Double) -> Gesture? {
        let resting = Array(fingers.values)
        guard use != .other, press == nil, (1...3).contains(resting.count), finger.others.count == resting.count,
              time - finger.startTime <= settings.tapTime, finger.drift <= Self.tapSlop else { return nil }
        for other in resting {
            guard let before = finger.others[other.id], finger.startTime - other.startTime >= Self.restTime,
                  distance(before, other.now) <= Self.restSlop else { return nil }
        }
        let positions = resting.map(\.now.x)
        guard let leftmost = positions.min(), let rightmost = positions.max() else { return nil }
        let side: Side = finger.start.x < leftmost ? .left : finger.start.x > rightmost ? .right : .middle
        let gesture = Gesture.restTap(resting.count, side)
        return interest.contains(gesture) ? gesture : nil
    }

    private func isHeld(at time: Double) -> Bool {
        let count = fingers.count
        guard interest.contains(.hold(count)), lifted.isEmpty, time - countTime >= settings.holdTime else { return false }
        return fingers.values.allSatisfy { $0.drift <= Self.tapSlop }
    }

    // MARK: Movement

    private func movement(at time: Double) -> Gesture? {
        // Fingers lifting after something else aren't a gesture with fewer fingers.
        guard lifted.isEmpty else { return nil }
        switch fingers.count {
        case 1: return edgeSlide()
        case 2: return edgeSwipe() ?? settledSwipe(at: time) ?? pinch() ?? rotation()
        default: return settledSwipe(at: time) ?? pinch()
        }
    }

    private func settledSwipe(at time: Double) -> Gesture? {
        time - countTime >= Self.landingTime ? swipe(at: time) : nil
    }

    private func swipe(at time: Double) -> Gesture? {
        let count = fingers.count
        guard count >= 2, Direction.allCases.contains(where: { interest.contains(.swipe(count, $0)) }),
              let start = trail.first?.touches else { return nil }
        // Two fingers scroll all the time, so theirs is a longer way.
        let needed = settings.swipeDistance * (count == 2 ? 2.5 : 1)
        guard let direction = commonDirection(from: start, needed: needed) else { return nil }
        let gesture = Gesture.swipe(count, direction)
        return interest.contains(gesture) ? gesture : nil
    }

    private func edgeSwipe() -> Gesture? {
        guard let edge = edgeOfBoth else { return nil }
        let inward: Direction
        switch edge {
        case .top: inward = .down
        case .bottom: inward = .up
        case .left: inward = .right
        case .right: inward = .left
        }
        guard commonDirection(from: fingers.mapValues(\.start), needed: settings.swipeDistance) == inward else { return nil }
        return .edgeSwipe(edge)
    }

    private func edgeSlide() -> Gesture? {
        guard let finger = fingers.values.first else { return nil }
        for edge in Edge.allCases where inset(from: edge, finger.start) <= Self.edgeWidth && inset(from: edge, finger.now) <= 2 * Self.edgeWidth {
            guard let direction = commonDirection(from: [finger.id: finger.start], needed: 1.5 * settings.swipeDistance) else { continue }
            let gesture = Gesture.edgeSlide(edge, direction)
            if interest.contains(gesture) { return gesture }
        }
        return nil
    }

    private func pinch() -> Gesture? {
        let count = fingers.count
        guard interest.contains(.pinch(count)) || interest.contains(.spread(count)) else { return nil }
        let before = size(origins), now = size(fingers.mapValues(\.now))
        guard before > 0, abs(now - before) >= 5 else { return nil }
        let gesture: Gesture
        switch now / before {
        case ...0.72: gesture = .pinch(count)
        case 1.35...: gesture = .spread(count)
        default: return nil
        }
        return interest.contains(gesture) ? gesture : nil
    }

    private func rotation() -> Gesture? {
        guard interest.contains(.rotate(.left)) || interest.contains(.rotate(.right)) else { return nil }
        let pair = fingers.values.sorted { $0.id < $1.id }
        guard pair.count == 2, let first = origins[pair[0].id], let second = origins[pair[1].id] else { return nil }
        let before = atan2(second.y - first.y, second.x - first.x)
        let now = atan2(pair[1].now.y - pair[0].now.y, pair[1].now.x - pair[0].now.x)
        let turn = remainder(now - before, 2 * .pi)
        guard abs(turn) >= .pi / 8 else { return nil }
        let gesture = Gesture.rotate(turn > 0 ? .left : .right)
        return interest.contains(gesture) ? gesture : nil
    }

    private func clickSwipe(_ press: (count: Int, origins: [Int: Touch])) -> Direction? {
        guard fingers.count == press.count,
              let direction = commonDirection(from: press.origins, needed: settings.swipeDistance) else { return nil }
        return interest.contains(.clickSwipe(press.count, direction)) ? direction : nil
    }

    /// The way all fingers went from `start`, if they went the same one and far enough.
    private func commonDirection(from start: [Int: Touch], needed: Double) -> Direction? {
        var moves: [(x: Double, y: Double)] = []
        for finger in fingers.values {
            guard let origin = start[finger.id] else { return nil }
            moves.append((finger.now.x - origin.x, finger.now.y - origin.y))
        }
        guard !moves.isEmpty else { return nil }
        let x = moves.map(\.x).reduce(0, +) / Double(moves.count)
        let y = moves.map(\.y).reduce(0, +) / Double(moves.count)
        let length = max(abs(x), abs(y))
        guard length >= needed, length >= 1.7 * min(abs(x), abs(y)) else { return nil }
        let isSideways = abs(x) > abs(y)
        let sign = (isSideways ? x : y) > 0 ? 1.0 : -1.0
        guard moves.allSatisfy({ sign * (isSideways ? $0.x : $0.y) >= 0.4 * length }) else { return nil }
        if isSideways { return x > 0 ? .right : .left }
        return y > 0 ? .up : .down
    }

    // MARK: Helpers

    private mutating func fire(_ gesture: Gesture, _ found: inout [Gesture]) {
        flushFirstTap(&found)
        use = .other
        if gesture.fingers >= 2 { scroll = .held }
        found.append(gesture)
    }

    private func distance(_ a: Touch, _ b: Touch) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    /// How far the touches are from their middle, on average.
    private func size(_ touches: [Int: Touch]) -> Double {
        guard !touches.isEmpty else { return 0 }
        let count = Double(touches.count)
        let x = touches.values.map(\.x).reduce(0, +) / count
        let y = touches.values.map(\.y).reduce(0, +) / count
        return touches.values.map { hypot($0.x - x, $0.y - y) }.reduce(0, +) / count
    }

    private func inset(from edge: Edge, _ touch: Touch) -> Double {
        switch edge {
        case .top: return surface.height - touch.y
        case .bottom: return touch.y
        case .left: return touch.x
        case .right: return surface.width - touch.x
        }
    }

    private func contains(_ zone: Zone, _ touch: Touch) -> Bool {
        let isCorner = Zone.corners.contains(zone)
        let width = isCorner ? 0.18 * surface.width : 0.12 * surface.width
        let height = isCorner ? 0.25 * surface.height : 0.18 * surface.height
        let left = touch.x <= width, right = touch.x >= surface.width - width
        let bottom = touch.y <= height, top = touch.y >= surface.height - height
        switch zone {
        case .topLeft: return top && left
        case .topRight: return top && right
        case .bottomLeft: return bottom && left
        case .bottomRight: return bottom && right
        case .top: return top
        case .bottom: return bottom
        case .left: return left
        case .right: return right
        }
    }
}
