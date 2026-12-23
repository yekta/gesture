import XCTest
@testable import GestureCore

final class RecognizerTests: XCTestCase {
    private let surface = Surface(width: 156, height: 96)

    /// What is recognized from `steps`, and then once enough time has passed.
    private func play(_ steps: [(time: Double, step: SimulatedTouches.Step)], interest: Set<Gesture>, settings: Settings = Settings()) -> [Gesture] {
        var recognizer = Recognizer(surface: surface, interest: interest, settings: settings)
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

    private func frames(_ frames: [(Double, [Touch])]) -> [(time: Double, step: SimulatedTouches.Step)] {
        frames.map { ($0.0, .touches($0.1)) }
    }

    func testEachGestureIsRecognizedAsItselfAmongAllOthers() {
        for gesture in Gesture.all {
            let steps = SimulatedTouches(gesture, surface: surface).steps
            XCTAssertEqual(play(steps, interest: Set(Gesture.all)), [gesture], gesture.rawValue)
        }
    }

    func testEachGestureIsRecognizedOnASmallTrackpad() {
        let small = Surface(width: 105, height: 76)
        for gesture in Gesture.all {
            var recognizer = Recognizer(surface: small, interest: [gesture])
            var found: [Gesture] = []
            for (time, step) in SimulatedTouches(gesture, surface: small).steps {
                switch step {
                case .touches(let touches): found += recognizer.handle(touches, at: time)
                case .pressDown: found += recognizer.pressDown(at: time).gestures
                case .pressUp: found += recognizer.pressUp(at: time)
                }
            }
            XCTAssertEqual(found + recognizer.advance(to: 10), [gesture], gesture.rawValue)
        }
    }

    func testNothingIsRecognizedWithoutInterest() {
        for gesture in Gesture.all {
            XCTAssertEqual(play(SimulatedTouches(gesture, surface: surface).steps, interest: []), [])
        }
    }

    func testATapComesAtOnceUnlessADoubleTapIsUsed() {
        let steps = SimulatedTouches(.tap(3), surface: surface).steps
        var alone = Recognizer(surface: surface, interest: [.tap(3)])
        var both = Recognizer(surface: surface, interest: [.tap(3), .doubleTap(3)])
        var foundAlone: [Gesture] = [], foundBoth: [Gesture] = []
        for case (let time, .touches(let touches)) in steps {
            foundAlone += alone.handle(touches, at: time)
            foundBoth += both.handle(touches, at: time)
        }
        XCTAssertEqual(foundAlone, [.tap(3)])
        XCTAssertEqual(foundBoth, [])
        let deadline = both.deadline ?? 0
        XCTAssertEqual(both.advance(to: deadline), [.tap(3)])
    }

    func testAFourthFingerLandingLateIsStillAFourFingerSwipe() {
        let steps = (0...24).map { index -> (Double, [Touch]) in
            let time = Double(index) * 0.008
            let x = Double(index) * 2
            let hand = (1...4).map { Touch(id: $0, x: 20 + Double($0) * 18 + x, y: 50) }
            return (time, index < 4 ? Array(hand.prefix(3)) : hand)
        }
        XCTAssertEqual(play(frames(steps + [(0.3, [])]), interest: [.swipe(3, .right), .swipe(4, .right)]), [.swipe(4, .right)])
    }

    func testFingersLiftingUnevenlyAfterASwipeDoNothingMore() {
        var steps = SimulatedTouches(.swipe(4, .left), surface: surface).steps
        let end = steps.removeLast().time
        guard case .touches(let last)? = steps.last?.step else { return XCTFail("The swipe has no touches") }
        for index in 0..<10 {
            let moved = last.prefix(3).map { Touch(id: $0.id, x: $0.x - Double(index) * 3, y: $0.y) }
            steps.append((end + Double(index) * 0.008, .touches(moved)))
        }
        steps.append((end + 0.1, .touches([])))
        XCTAssertEqual(play(steps, interest: Set(Gesture.all)), [.swipe(4, .left)])
    }

    func testAQuickFlickCounts() {
        let steps = (0...4).map { index in
            (Double(index) * 0.008, (1...3).map { Touch(id: $0, x: 40 + Double($0) * 18, y: 70 - Double(index) * 6) })
        }
        XCTAssertEqual(play(frames(steps + [(0.04, [])]), interest: [.swipe(3, .down)]), [.swipe(3, .down)])
    }

    func testRestingFingersKeepTapping() {
        let rest = Touch(id: 1, x: 60, y: 50)
        var steps: [(Double, [Touch])] = (0...20).map { (Double($0) * 0.01, [rest]) }
        for tap in 0..<3 {
            let start = 0.25 + Double(tap) * 0.2
            steps.append((start, [rest, Touch(id: 10 + tap, x: 85, y: 52)]))
            steps.append((start + 0.08, [rest]))
        }
        steps.append((1.2, []))
        XCTAssertEqual(play(frames(steps), interest: [.restTap(1, .right), .restTap(1, .left)]), Array(repeating: .restTap(1, .right), count: 3))
    }

    func testAnUnevenThreeFingerTapIsNotARestTap() {
        let hand = (1...3).map { Touch(id: $0, x: 40 + Double($0) * 18, y: 50) }
        let steps: [(Double, [Touch])] = [
            (0, Array(hand.prefix(1))), (0.02, Array(hand.prefix(2))), (0.05, hand),
            (0.12, Array(hand.prefix(2))), (0.14, Array(hand.prefix(1))), (0.15, []),
        ]
        XCTAssertEqual(play(frames(steps), interest: [.tap(3), .restTap(2, .right), .restTap(1, .right)]), [.tap(3)])
    }

    func testScrollingIsNothing() {
        let steps = (0...100).map { index in
            (Double(index) * 0.008, (1...2).map { Touch(id: $0, x: 50 + Double($0) * 18, y: 20 + Double(index) * 0.6) })
        }
        let used: Set<Gesture> = [.restTap(1, .right), .restTap(1, .left), .edgeSwipe(.bottom), .edgeSwipe(.top), .swipe(3, .up), .tap(3)]
        XCTAssertEqual(play(frames(steps + [(0.9, [])]), interest: used), [])
    }

    func testRestingThreeFingersAndDriftingSlowlyIsNothing() {
        let steps = (0...400).map { index in
            (Double(index) * 0.01, (1...3).map { Touch(id: $0, x: 40 + Double($0) * 18, y: 30 + Double(index) * 0.08) })
        }
        XCTAssertEqual(play(frames(steps + [(4.1, [])]), interest: [.swipe(3, .up), .tap(3)]), [])
    }

    func testClicksAreTakenOnlyWhenUsed() {
        var recognizer = Recognizer(surface: surface, interest: [.click(3)])
        _ = recognizer.handle((1...2).map { Touch(id: $0, x: Double($0) * 20, y: 50) }, at: 0)
        XCTAssertFalse(recognizer.pressDown(at: 0.1).isTaken)
        _ = recognizer.handle([], at: 0.2)
        _ = recognizer.handle((1...3).map { Touch(id: $0, x: Double($0) * 20, y: 50) }, at: 1)
        let press = recognizer.pressDown(at: 1.1)
        XCTAssertTrue(press.isTaken)
        XCTAssertEqual(press.gestures, [.click(3)])
        XCTAssertEqual(recognizer.handle([], at: 1.2), [])
    }

    func testALongerSwipeDistanceNeedsALongerSwipe() {
        var settings = Settings()
        settings.swipeDistance = 40
        let steps = SimulatedTouches(.swipe(3, .left), surface: surface).steps
        XCTAssertEqual(play(steps, interest: [.swipe(3, .left)]), [.swipe(3, .left)])
        XCTAssertEqual(play(steps, interest: [.swipe(3, .left)], settings: settings), [])
    }

    /// A hand holding the Mac by its sides reaches onto the trackpad's edges.
    func testHandsAtTheEdgesAreNotFingers() {
        let hands = [Touch(id: 90, x: 0.5, y: 63, size: 13), Touch(id: 91, x: 153, y: 42, size: 21)]
        for gesture in Gesture.all where gesture.fingers >= 2 {
            let steps = SimulatedTouches(gesture, surface: surface).steps.map { time, step -> (time: Double, step: SimulatedTouches.Step) in
                guard case .touches(let touches) = step else { return (time, step) }
                return (time, .touches(touches + hands))
            }
            XCTAssertEqual(play([(-1, .touches(hands))] + steps, interest: Set(Gesture.all)), [gesture], gesture.rawValue)
        }
        let finger = Touch(id: 1, x: 75, y: 60)
        XCTAssertEqual(play(frames([
            (0, [hands[0]]), (1, [hands[0], finger]), (1.1, [hands[0]]), (1.5, [hands[0], finger]), (1.55, [finger]), (1.6, []),
        ]), interest: [.restTap(1, .right), .restTap(1, .left), .tap(2)]), [])
    }

    // MARK: Scrolling

    /// Whether scrolling is held after each frame.
    private func holds(_ steps: [(time: Double, step: SimulatedTouches.Step)], interest: Set<Gesture>) -> [Bool] {
        var recognizer = Recognizer(surface: surface, interest: interest)
        return steps.compactMap { time, step in
            guard case .touches(let touches) = step else { return nil }
            _ = recognizer.handle(touches, at: time)
            return recognizer.holdsScroll
        }
    }

    func testAGestureHoldsScrollingFromItsFirstFingersToAfterItsLast() {
        for gesture in [Gesture.swipe(3, .up), .swipe(4, .left), .edgeSwipe(.top), .edgeSwipe(.bottom)] {
            let steps = SimulatedTouches(gesture, surface: surface).steps
            let landed = steps.firstIndex { step in
                guard case .touches(let touches) = step.step else { return false }
                return touches.count >= min(3, gesture.fingers)
            }
            XCTAssertFalse(holds(steps, interest: [gesture])[landed!...].contains(false), gesture.rawValue)
            XCTAssertFalse(holds(steps, interest: []).contains(true), gesture.rawValue)
        }
    }

    func testScrollingIsLeftAlone() {
        let mine: Set<Gesture> = [.swipe(3, .up), .tap(3), .restTap(1, .right), .edgeSwipe(.bottom)]
        func scroll(from y: Double, by step: Double, beside others: [Touch] = []) -> [(time: Double, step: SimulatedTouches.Step)] {
            frames((0..<40).map { frame in
                (Double(frame) * 0.008, [1, 2].map { Touch(id: $0, x: 50 + 20 * Double($0), y: y + step * Double(frame)) } + others)
            })
        }
        XCTAssertFalse(holds(scroll(from: 30, by: 0.8), interest: mine).contains(true))
        // Beside a resting thumb, and downward from the bottom edge, once that is clear.
        XCTAssertEqual(holds(scroll(from: 30, by: 0.8, beside: [Touch(id: 3, x: 60, y: 20)]), interest: mine).last, false)
        XCTAssertEqual(holds(frames((0..<40).map { frame in
            (Double(frame) * 0.008, [1, 2].map { Touch(id: $0, x: 40 + 20 * Double($0) + Double(frame), y: 5) })
        }), interest: mine).last, false)
        // A third finger that joins a scroll under way.
        let joined = scroll(from: 30, by: 0.8).enumerated().map { index, step -> (time: Double, step: SimulatedTouches.Step) in
            guard index >= 25, case .touches(let touches) = step.step else { return step }
            return (step.time, .touches(touches + [Touch(id: 3, x: 110, y: 40)]))
        }
        XCTAssertFalse(holds(joined, interest: mine).contains(true))
    }

    func testAppsGetWholeScrolls() {
        typealias Event = (phase: ScrollGate.Phase, momentum: ScrollGate.Momentum, isHeld: Bool)
        func judge(_ events: [Event]) -> [ScrollGate.Verdict] {
            var gate = ScrollGate()
            return events.map { gate.judge(phase: $0.phase, momentum: $0.momentum, isHeld: $0.isHeld) }
        }
        XCTAssertEqual(judge([(.began, .none, false), (.changed, .none, false), (.ended, .none, false), (.none, .began, false), (.none, .ended, false)]),
                       [.pass, .pass, .pass, .pass, .pass])
        XCTAssertEqual(judge([(.mayBegin, .none, true), (.began, .none, true), (.changed, .none, true), (.ended, .none, true), (.none, .began, true)]),
                       [.drop, .drop, .drop, .drop, .drop])
        XCTAssertEqual(judge([(.began, .none, false), (.changed, .none, true), (.changed, .none, true), (.ended, .none, true)]),
                       [.pass, .become(.ended), .drop, .drop])
        XCTAssertEqual(judge([(.mayBegin, .none, false), (.began, .none, true)]), [.pass, .become(.cancelled)])
        XCTAssertEqual(judge([(.began, .none, true), (.changed, .none, false), (.changed, .none, false), (.ended, .none, false)]),
                       [.drop, .become(.began), .pass, .pass])
        XCTAssertEqual(judge([(.none, .none, true)]), [.pass])
    }
}
