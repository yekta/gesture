import Foundation

/// A trackpad gesture macOS itself acts on, which would run along with ours.
public struct SystemGesture: Hashable, Codable, Sendable {
    /// What macOS calls it.
    public let name: String
    /// The ones of ours it runs along with.
    public let gestures: [Gesture]

    /// The gestures of macOS that clash with the ones in use.
    public static func conflicts(with used: Set<Gesture>) -> [SystemGesture] {
        let domains = ["com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad"]
        func isOn(_ key: String) -> Bool {
            domains.contains { domain in
                CFPreferencesAppSynchronize(domain as CFString)
                let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber
                return (value?.intValue ?? 0) != 0
            }
        }
        return all.compactMap { gesture in
            let clashing = gesture.gestures.filter(used.contains)
            guard !clashing.isEmpty, isOn(gesture.key) else { return nil }
            return SystemGesture(name: gesture.name, gestures: clashing)
        }
    }

    private static let all: [(key: String, name: String, gestures: [Gesture])] = {
        let sideways: [Direction] = [.left, .right], upright: [Direction] = [.up, .down]
        return [
            ("TrackpadThreeFingerHorizSwipeGesture", "Swipe between pages or full-screen apps", sideways.map { .swipe(3, $0) }),
            ("TrackpadThreeFingerVertSwipeGesture", "Mission Control and App Exposé", upright.map { .swipe(3, $0) }),
            ("TrackpadFourFingerHorizSwipeGesture", "Swipe between full-screen apps", sideways.map { .swipe(4, $0) }),
            ("TrackpadFourFingerVertSwipeGesture", "Mission Control and App Exposé", upright.map { .swipe(4, $0) }),
            ("TrackpadThreeFingerDrag", "Three finger drag", Direction.allCases.map { .swipe(3, $0) }),
            ("TrackpadThreeFingerTapGesture", "Look up & data detectors", [.tap(3), .doubleTap(3)]),
            ("TrackpadFourFingerPinchGesture", "Show Desktop and Apps", [.pinch(4), .spread(4)]),
            ("TrackpadFiveFingerPinchGesture", "Show Desktop and Apps", [.pinch(5), .spread(5)]),
            ("TrackpadTwoFingerDoubleTapGesture", "Smart zoom", [.doubleTap(2)]),
            ("TrackpadTwoFingerFromRightEdgeSwipeGesture", "Notification Center", [.edgeSwipe(.right)]),
            ("TrackpadRightClick", "Secondary click", [.tap(2), .click(2)]),
            ("TrackpadPinch", "Zoom in or out", [.pinch(2), .spread(2)]),
            ("TrackpadRotate", "Rotate", [.rotate(.left), .rotate(.right)]),
        ]
    }()
}
