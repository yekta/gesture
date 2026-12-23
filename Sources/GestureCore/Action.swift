import CoreGraphics
import Foundation

public enum WindowMove: String, CaseIterable, Codable, Sendable {
    case maximize
    case leftHalf = "left-half", rightHalf = "right-half", topHalf = "top-half", bottomHalf = "bottom-half"
    case topLeft = "top-left", topRight = "top-right", bottomLeft = "bottom-left", bottomRight = "bottom-right"
    case leftThird = "left-third", middleThird = "middle-third", rightThird = "right-third"
    case leftTwoThirds = "left-two-thirds", rightTwoThirds = "right-two-thirds"
    case center, restore
    case fullscreen, minimize, close
    case nextDisplay = "next-display", previousDisplay = "previous-display"

    public var title: String {
        switch self {
        case .maximize: return "Maximize"
        case .leftHalf: return "Left half"
        case .rightHalf: return "Right half"
        case .topHalf: return "Top half"
        case .bottomHalf: return "Bottom half"
        case .topLeft: return "Top left quarter"
        case .topRight: return "Top right quarter"
        case .bottomLeft: return "Bottom left quarter"
        case .bottomRight: return "Bottom right quarter"
        case .leftThird: return "Left third"
        case .middleThird: return "Middle third"
        case .rightThird: return "Right third"
        case .leftTwoThirds: return "Left two thirds"
        case .rightTwoThirds: return "Right two thirds"
        case .center: return "Center"
        case .restore: return "Put back"
        case .fullscreen: return "Full screen"
        case .minimize: return "Minimize"
        case .close: return "Close window"
        case .nextDisplay: return "To the next display"
        case .previousDisplay: return "To the previous display"
        }
    }

    /// The part of the screen it fills, as fractions from the top left.
    public var area: CGRect? {
        let third = 1.0 / 3
        switch self {
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return CGRect(x: 0, y: 0, width: third, height: 1)
        case .middleThird: return CGRect(x: third, y: 0, width: third, height: 1)
        case .rightThird: return CGRect(x: 2 * third, y: 0, width: third, height: 1)
        case .leftTwoThirds: return CGRect(x: 0, y: 0, width: 2 * third, height: 1)
        case .rightTwoThirds: return CGRect(x: third, y: 0, width: 2 * third, height: 1)
        default: return nil
        }
    }
}

public enum SystemAction: String, CaseIterable, Codable, Sendable {
    case missionControl = "mission-control", appWindows = "app-windows", showDesktop = "show-desktop", launchpad
    case spaceLeft = "space-left", spaceRight = "space-right"
    case notificationCenter = "notification-center", controlCenter = "control-center"
    case hideApp = "hide-app", hideOthers = "hide-others", quitApp = "quit-app"
    case playPause = "play-pause", nextTrack = "next-track", previousTrack = "previous-track"
    case volumeUp = "volume-up", volumeDown = "volume-down", mute
    case brightnessUp = "brightness-up", brightnessDown = "brightness-down"
    case emptyTrash = "empty-trash", darkMode = "dark-mode"
    case lockScreen = "lock-screen", sleepDisplay = "sleep-display", screenSaver = "screen-saver"

    public var title: String {
        switch self {
        case .missionControl: return "Mission Control"
        case .appWindows: return "App Exposé"
        case .showDesktop: return "Show desktop"
        case .launchpad: return "Apps"
        case .spaceLeft: return "Space to the left"
        case .spaceRight: return "Space to the right"
        case .notificationCenter: return "Notification Center"
        case .controlCenter: return "Control Center"
        case .hideApp: return "Hide app"
        case .hideOthers: return "Hide other apps"
        case .quitApp: return "Quit app"
        case .playPause: return "Play or pause"
        case .nextTrack: return "Next track"
        case .previousTrack: return "Previous track"
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .mute: return "Mute"
        case .brightnessUp: return "Brightness up"
        case .brightnessDown: return "Brightness down"
        case .emptyTrash: return "Empty Trash"
        case .darkMode: return "Switch dark mode"
        case .lockScreen: return "Lock screen"
        case .sleepDisplay: return "Turn the display off"
        case .screenSaver: return "Screen saver"
        }
    }

    public var symbol: String {
        switch self {
        case .missionControl: return "rectangle.3.group"
        case .appWindows: return "macwindow.on.rectangle"
        case .showDesktop: return "menubar.dock.rectangle"
        case .launchpad: return "square.grid.3x3"
        case .spaceLeft: return "arrow.left.square"
        case .spaceRight: return "arrow.right.square"
        case .notificationCenter: return "bell"
        case .controlCenter: return "switch.2"
        case .hideApp, .hideOthers: return "eye.slash"
        case .quitApp: return "xmark.app"
        case .playPause: return "playpause"
        case .nextTrack: return "forward.end"
        case .previousTrack: return "backward.end"
        case .volumeUp: return "speaker.wave.3"
        case .volumeDown: return "speaker.wave.1"
        case .mute: return "speaker.slash"
        case .brightnessUp: return "sun.max"
        case .brightnessDown: return "sun.min"
        case .emptyTrash: return "trash"
        case .darkMode: return "circle.lefthalf.filled"
        case .lockScreen: return "lock"
        case .sleepDisplay: return "display"
        case .screenSaver: return "sparkles.tv"
        }
    }
}

public enum MouseClick: String, CaseIterable, Codable, Sendable {
    case left, right, middle, double

    public var title: String {
        switch self {
        case .left: return "Click"
        case .right: return "Right click"
        case .middle: return "Middle click"
        case .double: return "Double click"
        }
    }
}

/// What a gesture does. In the config each is an object with one key: {"shortcut": "cmd+w"}.
public enum Action: Hashable, Sendable {
    case shortcut(KeyCombo)
    case window(WindowMove)
    case system(SystemAction)
    case click(MouseClick)
    /// An app's bundle identifier or name, a file's or folder's path, or a web address.
    case open(String)
    case type(String)
    case shell(String)
    case appleScript(String)
    /// A shortcut of the Shortcuts app, by name.
    case runShortcut(String)
    case wait(Double)
    /// Takes the gesture and does nothing, to turn off one app's gesture that every app has.
    case nothing

    public enum Kind: String, CaseIterable, CodingKey, Sendable {
        case shortcut, window, system, click, open, type, shell
        case appleScript = "applescript", runShortcut = "run-shortcut", wait, nothing
    }

    public var kind: Kind {
        switch self {
        case .shortcut: return .shortcut
        case .window: return .window
        case .system: return .system
        case .click: return .click
        case .open: return .open
        case .type: return .type
        case .shell: return .shell
        case .appleScript: return .appleScript
        case .runShortcut: return .runShortcut
        case .wait: return .wait
        case .nothing: return .nothing
        }
    }

    /// Its value as the config and the command line write it.
    public var value: String {
        switch self {
        case .shortcut(let combo): return combo.text
        case .window(let move): return move.rawValue
        case .system(let action): return action.rawValue
        case .click(let click): return click.rawValue
        case .open(let text), .type(let text), .shell(let text), .appleScript(let text), .runShortcut(let text): return text
        case .wait(let seconds): return seconds.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never))
        case .nothing: return "true"
        }
    }

    public init(kind: Kind, value: String) throws {
        func pick<Choice: RawRepresentable & CaseIterable>(_: Choice.Type) throws -> Choice where Choice.RawValue == String {
            let name = value.lowercased().replacingOccurrences(of: " ", with: "-")
            guard let choice = Choice(rawValue: name) else {
                throw GestureError("\"\(value)\" isn't a \(kind.rawValue) action. Use one of: \(Choice.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            return choice
        }
        func text() throws -> String {
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw GestureError("\(kind.rawValue) needs a value.")
            }
            return value
        }
        switch kind {
        case .shortcut:
            guard let combo = KeyCombo(parsing: value) else {
                throw GestureError("\"\(value)\" isn't a shortcut. Write it like \"cmd+shift+4\".")
            }
            self = .shortcut(combo)
        case .window: self = .window(try pick(WindowMove.self))
        case .system: self = .system(try pick(SystemAction.self))
        case .click: self = .click(try pick(MouseClick.self))
        case .open: self = .open(try text())
        case .type: self = .type(try text())
        case .shell: self = .shell(try text())
        case .appleScript: self = .appleScript(try text())
        case .runShortcut: self = .runShortcut(try text())
        case .wait:
            guard let seconds = Double(value), (0...60).contains(seconds) else {
                throw GestureError("wait takes a number of seconds, up to 60.")
            }
            self = .wait(seconds)
        case .nothing: self = .nothing
        }
    }

    /// Says what it does, like "⇧⌘4" or "Maximize".
    public var title: String {
        switch self {
        case .shortcut(let combo): return combo.symbols.joined()
        case .window(let move): return move.title
        case .system(let action): return action.title
        case .click(let click): return click.title
        case .open(let target): return "Open \(Self.openName(target))"
        case .type(let text): return "Type “\(Self.firstLine(text))”"
        case .shell(let command): return Self.firstLine(command)
        case .appleScript(let script): return Self.firstLine(script)
        case .runShortcut(let name): return name
        case .wait: return "Wait \(value) s"
        case .nothing: return "Nothing"
        }
    }

    private static func openName(_ target: String) -> String {
        guard !target.contains("://") else {
            return URL(string: target)?.host() ?? target
        }
        guard target.contains("/") else { return target }
        let name = (target as NSString).lastPathComponent
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private static func firstLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.count > 40 ? line.prefix(39) + "…" : line
    }
}

extension Action: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Kind.self)
        guard let kind = container.allKeys.first, container.allKeys.count == 1 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "An action is an object with one of these keys: \(Kind.allCases.map(\.rawValue).joined(separator: ", "))."))
        }
        let value: String
        switch kind {
        case .wait: value = String(try container.decode(Double.self, forKey: kind))
        case .nothing: value = ""
        default: value = try container.decode(String.self, forKey: kind)
        }
        do {
            try self.init(kind: kind, value: value)
        } catch {
            throw DecodingError.dataCorruptedError(forKey: kind, in: container, debugDescription: error.localizedDescription)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Kind.self)
        switch self {
        case .wait(let seconds): try container.encode(seconds, forKey: kind)
        case .nothing: try container.encode(true, forKey: kind)
        default: try container.encode(value, forKey: kind)
        }
    }
}

public struct GestureError: LocalizedError {
    public let errorDescription: String?

    public init(_ description: String) {
        errorDescription = description
    }
}
