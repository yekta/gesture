/// Keeps the scrolling that fingers doing a gesture would cause from the apps. What an app gets is
/// always whole: a scroll it saw begin also ends, and one let through late begins.
public struct ScrollGate: Sendable {
    /// The numbers scroll events carry. Mouse wheels have neither.
    public enum Phase: Int64, Sendable {
        case none = 0, began = 1, changed = 2, ended = 4, cancelled = 8, mayBegin = 128
    }

    public enum Momentum: Int64, Sendable {
        case none = 0, began = 1, changed = 2, ended = 3
    }

    public enum Verdict: Hashable, Sendable {
        case pass, drop
        /// The event goes on with this phase instead, and without moving anything if it ends.
        case become(Phase)
        case endMomentum
    }

    /// What the apps have seen begin and not end.
    private enum Open { case nothing, touch, scroll, momentum }
    private var open = Open.nothing
    private var gaveScroll = false

    public init() {}

    public mutating func judge(phase: Phase, momentum: Momentum, isHeld: Bool) -> Verdict {
        guard momentum == .none else { return judge(momentum, isHeld: isHeld) }
        guard phase != .none else { return .pass }
        if isHeld {
            defer { open = .nothing }
            gaveScroll = false
            switch open {
            case .nothing: return .drop
            case .touch: return .become(.cancelled)
            case .scroll: return .become(.ended)
            case .momentum: return .endMomentum
            }
        }
        switch phase {
        case .none: return .pass
        case .mayBegin:
            open = .touch
            return .pass
        case .began, .changed:
            let isOpen = open == .scroll
            open = .scroll
            gaveScroll = true
            return phase == .began || isOpen ? .pass : .become(.began)
        case .ended, .cancelled:
            defer { open = .nothing }
            return open == .nothing ? .drop : .pass
        }
    }

    private mutating func judge(_ momentum: Momentum, isHeld: Bool) -> Verdict {
        guard !isHeld else {
            defer { open = .nothing }
            return open == .momentum ? .endMomentum : .drop
        }
        guard gaveScroll else { return .drop }
        open = momentum == .ended ? .nothing : .momentum
        return .pass
    }
}
