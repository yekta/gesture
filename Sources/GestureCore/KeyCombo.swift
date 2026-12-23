import Foundation

public enum Modifier: String, CaseIterable, Codable, Sendable {
    // In the order macOS writes them.
    case fn, control = "ctrl", option = "opt", shift, command = "cmd"

    public var symbol: String {
        switch self {
        case .fn: return "fn"
        case .control: return "⌃"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .command: return "⌘"
        }
    }

    public var name: String {
        switch self {
        case .fn: return "Fn"
        case .control: return "Control"
        case .option: return "Option"
        case .shift: return "Shift"
        case .command: return "Command"
        }
    }

    /// The left key's code.
    public var keyCode: UInt16 {
        switch self {
        case .fn: return 63
        case .control: return 59
        case .option: return 58
        case .shift: return 56
        case .command: return 55
        }
    }

    public init?(keyCode: UInt16) {
        switch keyCode {
        case 63: self = .fn
        case 59, 62: self = .control
        case 58, 61: self = .option
        case 56, 60: self = .shift
        case 54, 55: self = .command
        default: return nil
        }
    }

    public init?(parsing text: String) {
        switch text.lowercased() {
        case "fn", "function", "globe": self = .fn
        case "ctrl", "control", "⌃", "^": self = .control
        case "opt", "option", "alt", "⌥": self = .option
        case "shift", "⇧": self = .shift
        case "cmd", "command", "meta", "super", "⌘": self = .command
        default: return nil
        }
    }

    public static func sorted(_ modifiers: Set<Modifier>) -> [Modifier] {
        allCases.filter(modifiers.contains)
    }
}

/// A key pressed with modifiers, written "cmd+shift+4".
public struct KeyCombo: Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: Set<Modifier>

    public init(keyCode: UInt16, modifiers: Set<Modifier> = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public init?(parsing text: String) {
        var text = text.trimmingCharacters(in: .whitespaces)
        var modifiers = Set<Modifier>()
        // "⇧⌘4" has no separators.
        while let first = text.first, let modifier = Modifier(parsing: String(first)), !first.isLetter, text.count > 1 {
            modifiers.insert(modifier)
            text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
            if text.count > 1, text.first == "+" { text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces) }
        }
        var parts = text.split(separator: "+", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
        if text.hasSuffix("+") { parts.append("=") }
        guard let key = parts.popLast() else { return nil }
        for part in parts {
            guard let modifier = Modifier(parsing: part) else { return nil }
            modifiers.insert(modifier)
        }
        guard let code = Self.code(for: key) else { return nil }
        self.init(keyCode: code, modifiers: modifiers)
    }

    public var text: String {
        (Modifier.sorted(modifiers).map(\.rawValue) + [Self.names[keyCode]?.name ?? "key\(keyCode)"]).joined(separator: "+")
    }

    /// Each key as a keyboard shows it: ["⇧", "⌘", "4"].
    public var symbols: [String] {
        Modifier.sorted(modifiers).map(\.symbol) + [Self.symbol(for: keyCode)]
    }

    public static func symbol(for keyCode: UInt16) -> String {
        guard let key = names[keyCode] else { return "Key \(keyCode)" }
        return key.symbol ?? key.name.uppercased()
    }

    private static func code(for key: String) -> UInt16? {
        let key = key.lowercased()
        if let code = codes[key] { return code }
        if key.hasPrefix("key"), let code = UInt16(key.dropFirst(3)) { return code }
        return nil
    }

    private static let names: [UInt16: (name: String, symbol: String?)] = [
        0: ("a", nil), 1: ("s", nil), 2: ("d", nil), 3: ("f", nil), 4: ("h", nil), 5: ("g", nil), 6: ("z", nil),
        7: ("x", nil), 8: ("c", nil), 9: ("v", nil), 10: ("section", "§"), 11: ("b", nil), 12: ("q", nil), 13: ("w", nil),
        14: ("e", nil), 15: ("r", nil), 16: ("y", nil), 17: ("t", nil), 18: ("1", nil), 19: ("2", nil), 20: ("3", nil),
        21: ("4", nil), 22: ("6", nil), 23: ("5", nil), 24: ("=", nil), 25: ("9", nil), 26: ("7", nil), 27: ("-", nil),
        28: ("8", nil), 29: ("0", nil), 30: ("]", nil), 31: ("o", nil), 32: ("u", nil), 33: ("[", nil), 34: ("i", nil),
        35: ("p", nil), 36: ("return", "↩"), 37: ("l", nil), 38: ("j", nil), 39: ("'", nil), 40: ("k", nil), 41: (";", nil),
        42: ("\\", nil), 43: (",", nil), 44: ("/", nil), 45: ("n", nil), 46: ("m", nil), 47: (".", nil), 48: ("tab", "⇥"),
        49: ("space", "Space"), 50: ("`", nil), 51: ("delete", "⌫"), 53: ("escape", "esc"), 65: ("keypad.", "."),
        67: ("keypad*", "*"), 69: ("keypad-plus", "+"), 71: ("clear", "⌧"), 75: ("keypad/", "/"), 76: ("enter", "⌅"),
        78: ("keypad-", "-"), 81: ("keypad=", "="), 82: ("keypad0", "0"), 83: ("keypad1", "1"), 84: ("keypad2", "2"),
        85: ("keypad3", "3"), 86: ("keypad4", "4"), 87: ("keypad5", "5"), 88: ("keypad6", "6"), 89: ("keypad7", "7"),
        91: ("keypad8", "8"), 92: ("keypad9", "9"), 96: ("f5", nil), 97: ("f6", nil), 98: ("f7", nil), 99: ("f3", nil),
        100: ("f8", nil), 101: ("f9", nil), 103: ("f11", nil), 105: ("f13", nil), 106: ("f16", nil), 107: ("f14", nil),
        109: ("f10", nil), 111: ("f12", nil), 113: ("f15", nil), 114: ("help", "Help"), 115: ("home", "↖"),
        116: ("pageup", "⇞"), 117: ("forward-delete", "⌦"), 118: ("f4", nil), 119: ("end", "↘"), 120: ("f2", nil),
        121: ("pagedown", "⇟"), 122: ("f1", nil), 123: ("left", "←"), 124: ("right", "→"), 125: ("down", "↓"), 126: ("up", "↑"),
        64: ("f17", nil), 79: ("f18", nil), 80: ("f19", nil), 90: ("f20", nil),
    ]

    private static let codes: [String: UInt16] = {
        var codes = Dictionary(uniqueKeysWithValues: names.map { ($0.value.name, $0.key) })
        for (code, key) in names {
            guard let symbol = key.symbol?.lowercased(), codes[symbol] == nil, !key.name.hasPrefix("keypad") else { continue }
            codes[symbol] = code
        }
        let aliases: [String: UInt16] = [
            "esc": 53, "backspace": 51, "del": 51, "fwd-delete": 117, "forwarddelete": 117, "page-up": 116, "page-down": 121,
            "arrow-left": 123, "arrow-right": 124, "arrow-down": 125, "arrow-up": 126, "comma": 43, "period": 47, "slash": 44,
            "minus": 27, "equal": 24, "equals": 24, "plus": 24, "grave": 50, "backtick": 50, "semicolon": 41, "quote": 39, "backslash": 42,
        ]
        return codes.merging(aliases) { current, _ in current }
    }()
}

extension KeyCombo: Codable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let combo = KeyCombo(parsing: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "\"\(text)\" isn't a shortcut. Write it like \"cmd+shift+4\"."))
        }
        self = combo
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
