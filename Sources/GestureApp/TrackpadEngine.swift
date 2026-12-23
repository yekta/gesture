import AppKit
import CMultitouch
import GestureCore

/// Reads every trackpad's touches, on the thread macOS gives them on, and says on the main thread
/// what gestures they are. An event tap on a thread of its own gives the trackpad's clicks, and
/// keeps the clicks and the scrolling that are gestures from the apps.
final class TrackpadEngine: @unchecked Sendable {
    static let shared = TrackpadEngine()

    /// Marks the clicks Gesture makes itself.
    static let marker: Int64 = 0x6765_7374
    /// A trackpad with tap to click may click for the finger that tapped beside resting ones.
    private static let restTapClickTime = 0.25

    /// Called on the main thread with each gesture.
    var onGesture: ((Gesture) -> Void)?
    /// Called on the main thread once no finger is left, after a gesture.
    var onFingersUp: (() -> Void)?

    private let lock = NSLock()
    private var recognizers: [UInt: Recognizer] = [:]
    private var interest: Set<Gesture> = []
    private var settings = Settings()
    private var lastTouch: Double?
    private var fingersAreDown = false
    private var hasGesture = false
    private var restTapTime = -Double.infinity
    private var isTakingClick = false
    private var scrollGate = ScrollGate()
    private var plannedDeadline: Double?

    // Used on the main thread only.
    private var devices: CFArray?
    private var portNotifications: IONotificationPortRef?
    private var rescan: DispatchWorkItem?
    private var clickTap: CFMachPort?

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    // MARK: Trackpads

    func start() {
        connect()
        watchDevices()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.connectSoon()
        }
    }

    var trackpads: Int { lock.withLock { recognizers.count } }

    var secondsSinceLastTouch: Double? {
        lock.withLock { lastTouch.map { now - $0 } }
    }

    /// Looks for `gestures` from now on.
    func update(interest gestures: Set<Gesture>, settings: Settings) {
        lock.withLock {
            interest = gestures
            self.settings = settings
            for key in recognizers.keys {
                recognizers[key]?.interest = gestures
                recognizers[key]?.settings = settings
            }
        }
    }

    private func connect() {
        for device in connected() {
            MTDeviceIgnore(device, frameCallback)
        }
        devices = MTCopyDevices()?.takeRetainedValue()
        var found: [UInt: Recognizer] = [:]
        var trackpads: [MTDeviceRef] = []
        for device in connected() {
            var width: Int32 = 0, height: Int32 = 0
            MTDeviceSurfaceSize(device, &width, &height)
            // A Magic Mouse is taller than wide, and a Touch Bar far wider than tall.
            guard height > 0, (1.1...2.5).contains(Double(width) / Double(height)) else { continue }
            let surface = Surface(width: Double(width) / 100, height: Double(height) / 100)
            found[UInt(bitPattern: device)] = Recognizer(surface: surface, interest: interest, settings: settings)
            trackpads.append(device)
        }
        lock.withLock {
            recognizers = found
            fingersAreDown = false
        }
        for device in trackpads {
            MTDeviceListen(device, frameCallback)
        }
    }

    private func connected() -> [MTDeviceRef] {
        guard let devices else { return [] }
        return (0..<CFArrayGetCount(devices)).compactMap { UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(devices, $0)) }
    }

    /// Trackpads coming and going say so several times over.
    private func connectSoon() {
        rescan?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.connect() }
        rescan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func watchDevices() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        portNotifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let context = Unmanaged.passUnretained(self).toOpaque()
            let result = IOServiceAddMatchingNotification(port, notification, IOServiceMatching("AppleMultitouchDevice"), { context, iterator in
                guard TrackpadEngine.drain(iterator), let context else { return }
                Unmanaged<TrackpadEngine>.fromOpaque(context).takeUnretainedValue().connectSoon()
            }, context, &iterator)
            // Reading what is there already is what arms the notification.
            if result == KERN_SUCCESS { Self.drain(iterator) }
        }
    }

    @discardableResult
    private static func drain(_ iterator: io_iterator_t) -> Bool {
        var found = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
            found = true
        }
        return found
    }

    // MARK: Touches

    fileprivate func handle(device: MTDeviceRef, touches: UnsafeBufferPointer<MTTouch>) {
        lock.lock()
        defer { lock.unlock() }
        let key = UInt(bitPattern: device)
        guard let surface = recognizers[key]?.surface else { return }
        let time = now
        let fingers = touches.compactMap { touch -> Touch? in
            guard (MTTouchStateMaking...MTTouchStateTouching).contains(Int(touch.state)) else { return nil }
            return Touch(
                id: Int(touch.identifier),
                x: Double(touch.normalized.position.x) * surface.width,
                y: Double(touch.normalized.position.y) * surface.height,
                size: Double(touch.majorAxis)
            )
        }
        if !fingers.isEmpty { lastTouch = time }
        deliver(recognizers[key]?.handle(fingers, at: time) ?? [])
        let areDown = recognizers.values.contains { $0.count > 0 }
        if fingersAreDown, !areDown, hasGesture {
            hasGesture = false
            DispatchQueue.main.async { self.onFingersUp?() }
        }
        fingersAreDown = areDown
        planAdvance()
    }

    /// Called with the lock held.
    private func deliver(_ gestures: [Gesture]) {
        guard !gestures.isEmpty else { return }
        hasGesture = true
        for gesture in gestures {
            if case .restTap = gesture { restTapTime = now }
            DispatchQueue.main.async { self.onGesture?(gesture) }
        }
    }

    /// Wakes the recognizer for what waits on time alone. Called with the lock held.
    private func planAdvance() {
        guard let deadline = recognizers.values.compactMap(\.deadline).min() else {
            plannedDeadline = nil
            return
        }
        guard deadline != plannedDeadline else { return }
        plannedDeadline = deadline
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + max(0, deadline - now) + 0.001) { [weak self] in
            guard let self else { return }
            lock.lock()
            defer { lock.unlock() }
            guard plannedDeadline == deadline else { return }
            plannedDeadline = nil
            for key in recognizers.keys {
                deliver(recognizers[key]?.advance(to: now) ?? [])
            }
            planAdvance()
        }
    }

    // MARK: Clicks and scrolling

    var isReadingClicks: Bool { clickTap != nil }

    /// Needs Accessibility access.
    func startReadingClicks() {
        guard clickTap == nil else { return }
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, _ in
            TrackpadEngine.shared.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: nil),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        clickTap = tap
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CFRunLoopRun()
        }
        thread.name = "Clicks"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Returns whether the click is a gesture, which the apps then don't get.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let clickTap { CGEvent.tapEnable(tap: clickTap, enable: true) }
            return false
        }
        guard type != .scrollWheel else { return handleScroll(event) }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.marker else { return false }
        lock.lock()
        defer { lock.unlock() }
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            isTakingClick = false
            if now - restTapTime < Self.restTapClickTime {
                isTakingClick = true
                return true
            }
            guard let key = recognizers.max(by: { $0.value.count < $1.value.count })?.key,
                  let press = recognizers[key]?.pressDown(at: now) else { return false }
            isTakingClick = press.isTaken
            deliver(press.gestures)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard isTakingClick else { return false }
            isTakingClick = false
            for key in recognizers.keys {
                deliver(recognizers[key]?.pressUp(at: now) ?? [])
            }
            return true
        default:
            break
        }
        return isTakingClick
    }

    /// Returns whether the apps don't get this scroll. One they saw begin is made to end instead.
    private func handleScroll(_ event: CGEvent) -> Bool {
        // What other programs post, like a smoothed mouse wheel, isn't the trackpad's.
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0,
              let phase = ScrollGate.Phase(rawValue: event.getIntegerValueField(.scrollWheelEventScrollPhase)),
              let momentum = ScrollGate.Momentum(rawValue: event.getIntegerValueField(.scrollWheelEventMomentumPhase)) else { return false }
        let verdict = lock.withLock {
            scrollGate.judge(phase: phase, momentum: momentum, isHeld: recognizers.values.contains(where: \.holdsScroll))
        }
        switch verdict {
        case .pass:
            return false
        case .drop:
            return true
        case .become(let phase):
            if phase != .began { event.stopScrolling() }
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase.rawValue)
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        case .endMomentum:
            event.stopScrolling()
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: ScrollGate.Momentum.ended.rawValue)
        }
        return false
    }

    // MARK: Trying a gesture

    /// Does `gesture` as a hand would, and returns what it was recognized as.
    func perform(_ gesture: Gesture) -> [Gesture] {
        let (surface, interest, settings) = lock.withLock {
            (recognizers.values.first?.surface ?? Surface(width: 156, height: 96), self.interest, self.settings)
        }
        var recognizer = Recognizer(surface: surface, interest: interest, settings: settings)
        let steps = SimulatedTouches(gesture, surface: surface, settings: settings).steps
        var found: [Gesture] = []
        for (time, step) in steps {
            switch step {
            case .touches(let touches): found += recognizer.handle(touches, at: time)
            case .pressDown: found += recognizer.pressDown(at: time).gestures
            case .pressUp: found += recognizer.pressUp(at: time)
            }
        }
        return found + recognizer.advance(to: (steps.last?.time ?? 0) + 5)
    }
}

private extension CGEvent {
    func stopScrolling() {
        let distances: [CGEventField] = [
            .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis1,
            .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2,
        ]
        for field in distances { setIntegerValueField(field, value: 0) }
    }
}

private let frameCallback: MTFrameCallback = { device, touches, count, _, _ in
    guard let device else { return }
    TrackpadEngine.shared.handle(device: device, touches: UnsafeBufferPointer(start: touches, count: touches == nil ? 0 : Int(count)))
}
