import AppKit
import ApplicationServices
import GestureCore

/// Moves and resizes the frontmost app's focused window through Accessibility.
@MainActor
final class WindowMover {
    /// Where windows were before they were moved, to put them back.
    private var moved: [(window: AXUIElement, before: CGRect, after: CGRect)] = []

    func perform(_ move: WindowMove) throws {
        guard let app = NSWorkspace.shared.frontmostApplication else { throw GestureError("No app is in front.") }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 1)
        guard let window: AXUIElement = element.value(kAXFocusedWindowAttribute) ?? element.value(kAXMainWindowAttribute) else {
            throw GestureError("\(app.localizedName ?? "The app") has no window in front.")
        }

        switch move {
        case .fullscreen:
            let isFullScreen: Bool = window.value("AXFullScreen") ?? false
            window.set("AXFullScreen", (!isFullScreen) as CFBoolean)
        case .minimize:
            window.set(kAXMinimizedAttribute, kCFBooleanTrue)
        case .close:
            guard let button: AXUIElement = window.value(kAXCloseButtonAttribute) else { throw GestureError("This window can't be closed.") }
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        case .restore:
            guard let index = moved.firstIndex(where: { CFEqual($0.window, window) }) else { return }
            place(window, of: element, at: moved.remove(at: index).before)
        default:
            guard let frame = window.frame, let screen = screen(of: frame) else { throw GestureError("This window can't be moved.") }
            let target = target(for: move, frame: frame, on: screen)
            place(window, of: element, at: target)
            remember(window, before: frame, after: window.frame ?? target)
        }
    }

    private func target(for move: WindowMove, frame: CGRect, on screen: NSScreen) -> CGRect {
        let bounds = visibleFrame(of: screen)
        if let area = move.area {
            let left = (bounds.width * area.minX).rounded(), right = (bounds.width * area.maxX).rounded()
            let top = (bounds.height * area.minY).rounded(), bottom = (bounds.height * area.maxY).rounded()
            return CGRect(x: bounds.minX + left, y: bounds.minY + top, width: right - left, height: bottom - top)
        }
        guard move == .nextDisplay || move == .previousDisplay else {
            return CGRect(x: bounds.midX - frame.width / 2, y: max(bounds.minY, bounds.midY - frame.height / 2), width: frame.width, height: frame.height)
        }
        let screens = NSScreen.screens
        let index = screens.firstIndex(of: screen) ?? 0
        let other = visibleFrame(of: screens[(index + (move == .nextDisplay ? 1 : screens.count - 1)) % screens.count])
        // It keeps the part of the screen it had.
        let x = (frame.minX - bounds.minX) / bounds.width, y = (frame.minY - bounds.minY) / bounds.height
        let width = min(1, frame.width / bounds.width), height = min(1, frame.height / bounds.height)
        return CGRect(x: other.minX + x * other.width, y: other.minY + y * other.height, width: width * other.width, height: height * other.height).integral
    }

    private func place(_ window: AXUIElement, of app: AXUIElement, at frame: CGRect) {
        // Apps animate each step while this is on, and end up in between.
        let enhanced = "AXEnhancedUserInterface"
        let isEnhanced: Bool = app.value(enhanced) ?? false
        if isEnhanced { app.set(enhanced, kCFBooleanFalse) }
        // A window is kept on its screen as it is resized, so its size is set again after it moved.
        window.set(size: frame.size)
        window.set(position: frame.origin)
        window.set(size: frame.size)
        if isEnhanced { app.set(enhanced, kCFBooleanTrue) }
    }

    private func remember(_ window: AXUIElement, before: CGRect, after: CGRect) {
        if let index = moved.firstIndex(where: { CFEqual($0.window, window) }) {
            let known = moved.remove(at: index)
            // Moved again without a drag in between: it goes back to where it was at first.
            moved.append((window, known.after == before ? known.before : before, after))
        } else {
            moved.append((window, before, after))
        }
        if moved.count > 50 { moved.removeFirst() }
    }

    private func screen(of frame: CGRect) -> NSScreen? {
        func overlap(_ screen: NSScreen) -> CGFloat {
            let shared = flipped(screen.frame).intersection(frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return NSScreen.screens.max { overlap($0) < overlap($1) }
    }

    private func visibleFrame(of screen: NSScreen) -> CGRect { flipped(screen.visibleFrame) }

    /// AppKit measures from the main screen's bottom, Accessibility from its top.
    private func flipped(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }
}

extension AXUIElement {
    var children: [AXUIElement] { value(kAXChildrenAttribute) ?? [] }

    func value<Value>(_ attribute: String) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value as? Value
    }

    func set(_ attribute: String, _ value: CFTypeRef) {
        AXUIElementSetAttributeValue(self, attribute as CFString, value)
    }

    func set(position: CGPoint) {
        var position = position
        guard let value = AXValueCreate(.cgPoint, &position) else { return }
        set(kAXPositionAttribute, value)
    }

    func set(size: CGSize) {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        set(kAXSizeAttribute, value)
    }

    var frame: CGRect? {
        guard let position: AXValue = value(kAXPositionAttribute), let size: AXValue = value(kAXSizeAttribute) else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position, .cgPoint, &frame.origin), AXValueGetValue(size, .cgSize, &frame.size) else { return nil }
        return frame
    }
}
