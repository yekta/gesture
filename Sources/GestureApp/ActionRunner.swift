import AppKit
import CMultitouch
import GestureCore

/// Does what a gesture's actions say.
@MainActor
final class ActionRunner {
    private let windows = WindowMover()

    func run(_ actions: [Action]) async throws {
        for (index, action) in actions.enumerated() {
            if index > 0 { try await Task.sleep(for: .milliseconds(60)) }
            try await run(action)
        }
    }

    private func run(_ action: Action) async throws {
        switch action {
        case .shortcut(let combo): press(combo)
        case .window(let move): try windows.perform(move)
        case .system(let action): try await run(action)
        case .click(let click): self.click(click)
        case .open(let target): try await open(target)
        case .type(let text): type(text)
        case .shell(let command): try await Self.execute("/bin/zsh", ["-lc", command])
        case .appleScript(let script): try await Self.execute("/usr/bin/osascript", ["-e", script])
        case .runShortcut(let name): try await Self.execute("/usr/bin/shortcuts", ["run", name])
        case .wait(let seconds): try await Task.sleep(for: .seconds(seconds))
        case .nothing: break
        }
    }

    // MARK: Keyboard and mouse

    /// The modifiers go down and up as keys too: some apps, like a browser switching tabs by last
    /// use, wait for them.
    private func press(_ combo: KeyCombo) {
        let source = CGEventSource(stateID: .hidSystemState)
        let modifiers = Modifier.sorted(combo.modifiers)
        var flags: CGEventFlags = []
        func post(_ code: UInt16, _ isDown: Bool, _ flags: CGEventFlags) {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown) else { return }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
        for modifier in modifiers {
            flags.insert(modifier.flag)
            post(modifier.keyCode, true, flags)
        }
        let keyFlags = flags.union(Self.flags(ofKey: combo.keyCode))
        post(combo.keyCode, true, keyFlags)
        post(combo.keyCode, false, keyFlags)
        for modifier in modifiers.reversed() {
            flags.remove(modifier.flag)
            post(modifier.keyCode, false, flags)
        }
    }

    /// The arrow and function keys carry flags of their own, which macOS's shortcuts look for.
    private static func flags(ofKey code: UInt16) -> CGEventFlags {
        switch code {
        case 123...126: return [.maskSecondaryFn, .maskNumericPad]
        case 96...101, 103, 105...107, 109, 111, 113...122: return .maskSecondaryFn
        default: return []
        }
    }

    private func type(_ text: String) {
        let source = CGEventSource(stateID: .hidSystemState)
        // An event takes only so many characters.
        let characters = Array(text.utf16)
        for start in stride(from: 0, to: characters.count, by: 20) {
            let part = Array(characters[start..<min(start + 20, characters.count)])
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown) else { continue }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                event.post(tap: .cghidEventTap)
            }
        }
    }

    private func click(_ click: MouseClick) {
        guard let position = CGEvent(source: nil)?.location else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        let button: CGMouseButton = click == .right ? .right : click == .middle ? .center : .left
        let types: (down: CGEventType, up: CGEventType)
        switch click {
        case .right: types = (.rightMouseDown, .rightMouseUp)
        case .middle: types = (.otherMouseDown, .otherMouseUp)
        case .left, .double: types = (.leftMouseDown, .leftMouseUp)
        }
        for count in 1...(click == .double ? 2 : 1) {
            for type in [types.down, types.up] {
                guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: position, mouseButton: button) else { continue }
                event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
                event.setIntegerValueField(.eventSourceUserData, value: TrackpadEngine.marker)
                event.post(tap: .cghidEventTap)
            }
        }
    }

    // MARK: Opening

    private func open(_ target: String) async throws {
        let options = NSWorkspace.OpenConfiguration()
        if let app = AppFinder.app(target) {
            try await NSWorkspace.shared.openApplication(at: app, configuration: options)
            return
        }
        if let url = URL(string: target), let scheme = url.scheme, scheme.count > 1 {
            try await NSWorkspace.shared.open(url, configuration: options)
            return
        }
        let path = (target as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: path) else {
            throw GestureError("\(target) isn't on this Mac.")
        }
        try await NSWorkspace.shared.open(URL(fileURLWithPath: path), configuration: options)
    }

    // MARK: The Mac

    private func run(_ action: SystemAction) async throws {
        let front = NSWorkspace.shared.frontmostApplication
        switch action {
        case .missionControl: try notifyDock("com.apple.expose.awake")
        case .appWindows: try notifyDock("com.apple.expose.front.awake")
        case .showDesktop: try notifyDock("com.apple.showdesktop.awake")
        case .launchpad:
            // macOS 26 made Launchpad an app called Apps.
            let apps = URL(fileURLWithPath: "/System/Applications/Apps.app")
            guard FileManager.default.fileExists(atPath: apps.path) else { return try notifyDock("com.apple.launchpad.toggle") }
            try await NSWorkspace.shared.openApplication(at: apps, configuration: NSWorkspace.OpenConfiguration())
        case .spaceLeft: press(KeyCombo(keyCode: 123, modifiers: [.control]))
        case .spaceRight: press(KeyCombo(keyCode: 124, modifiers: [.control]))
        case .notificationCenter: press(KeyCombo(keyCode: 45, modifiers: [.fn]))
        case .controlCenter: press(KeyCombo(keyCode: 8, modifiers: [.fn]))
        case .hideApp: front?.hide()
        case .hideOthers:
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app != front {
                app.hide()
            }
        case .quitApp: front?.terminate()
        case .volumeUp: pressMediaKey(0)
        case .volumeDown: pressMediaKey(1)
        case .brightnessUp: pressMediaKey(2)
        case .brightnessDown: pressMediaKey(3)
        case .mute: pressMediaKey(7)
        case .playPause: pressMediaKey(16)
        case .nextTrack: pressMediaKey(17)
        case .previousTrack: pressMediaKey(18)
        case .emptyTrash: try emptyTrash()
        case .darkMode:
            guard GSToggleDarkMode() else { throw GestureError("This macOS doesn't let Gesture switch dark mode.") }
        case .lockScreen: press(KeyCombo(keyCode: 12, modifiers: [.control, .command]))
        case .sleepDisplay: try await Self.execute("/usr/bin/pmset", ["displaysleepnow"])
        case .screenSaver:
            try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app"), configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Chooses Finder's own menu item, so that Finder asks first, unless its settings say not to.
    private func emptyTrash() throws {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            throw GestureError("Finder isn't running.")
        }
        let element = AXUIElementCreateApplication(finder.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 1)
        guard let bar: AXUIElement = element.value(kAXMenuBarAttribute) else {
            throw GestureError("Finder's menu can't be reached.")
        }
        // Its name is in the user's language, its shortcut always ⇧⌘⌫. The Apple menu is the first.
        let items = bar.children.dropFirst().prefix(1).flatMap { $0.children.flatMap(\.children) }
        let item = items.first { item in
            let key: Int? = item.value(kAXMenuItemCmdVirtualKeyAttribute), modifiers: Int? = item.value(kAXMenuItemCmdModifiersAttribute)
            return key == 51 && modifiers == Int(AXMenuItemModifiers.shift.rawValue)
        }
        guard let item else { throw GestureError("Finder's Empty Trash can't be found in its menu.") }
        // It is off when there is nothing in the Trash.
        guard item.value(kAXEnabledAttribute) == true else { return }
        AXUIElementPerformAction(item, kAXPressAction as CFString)
    }

    private func notifyDock(_ name: String) throws {
        guard GSDockNotify(name as CFString) else { throw GestureError("This macOS doesn't let Gesture do this.") }
    }

    private func pressMediaKey(_ key: Int) {
        for state in [0xA, 0xB] {
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | state << 8, data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Runs a tool and waits for it, without holding anything else up.
    private static func execute(_ tool: String, _ arguments: [String]) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        // A file, since a program left running would keep a pipe open.
        let log = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        FileManager.default.createFile(atPath: log.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: log) }
        process.standardError = try FileHandle(forWritingTo: log)
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
        guard status != 0 else { return }
        let message = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        throw GestureError(message.isEmpty ? "It ended with status \(status)." : message)
    }
}

extension Modifier {
    var flag: CGEventFlags {
        switch self {
        case .fn: return .maskSecondaryFn
        case .control: return .maskControl
        case .option: return .maskAlternate
        case .shift: return .maskShift
        case .command: return .maskCommand
        }
    }

    static func held(in flags: CGEventFlags) -> Set<Modifier> {
        Set(allCases.filter { flags.contains($0.flag) })
    }
}
