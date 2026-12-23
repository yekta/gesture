import Foundation
import SQLite3

/// Reads the trackpad gestures of BetterTouchTool: the ones it uses now, from its database, or
/// from a preset exported from it.
public struct BetterTouchToolImport: Sendable {
    public struct Skipped: Codable, Hashable, Sendable {
        public let gesture: String
        public let reason: String
    }

    public private(set) var rules: [Rule] = []
    public private(set) var skipped: [Skipped] = []
    /// How many triggers it has that aren't the trackpad's, like keyboard shortcuts.
    public private(set) var others = 0

    public static let bundleIDs = ["com.hegenberg.BetterTouchTool", "com.hegenberg.BetterTouchTool-setapp"]

    /// BetterTouchTool keeps a database for each of its versions; the last one changed is in use.
    public static var database: URL? {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BetterTouchTool", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func changed(_ file: URL) -> Date {
            [file.path, file.path + "-wal"]
                .compactMap { try? FileManager.default.attributesOfItem(atPath: $0)[.modificationDate] as? Date }
                .max() ?? .distantPast
        }
        return files
            .filter { file in
                let name = file.lastPathComponent
                return name.hasPrefix("btt_data_store.version_") && !["-wal", "-shm"].contains { name.hasSuffix($0) } && !name.contains("backup")
            }
            .max { changed($0) < changed($1) }
    }

    /// Reads a database, or a preset exported as JSON.
    public init(file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        let start = try handle.read(upToCount: 16) ?? Data()
        try handle.close()
        if start.starts(with: Data("SQLite format 3".utf8)) {
            try readDatabase(file)
        } else {
            try readPreset(Data(contentsOf: file))
        }
    }

    /// Adds what was read, replacing what is on the same gestures.
    public func add(to config: inout Config) {
        for rule in rules { config.set(rule) }
    }

    private mutating func add(type: Int, app: String?, modifiers: Set<Modifier>, isEnabled: Bool, actions: [Result<Action, GestureError>]) {
        guard let gesture = Self.gestures[type] else {
            if let name = Self.unsupported(type) {
                skipped.append(Skipped(gesture: name, reason: "Gesture doesn't have this one."))
            }
            return
        }
        let name = gesture.name + (app.map { " in \($0)" } ?? "")
        guard !actions.isEmpty else {
            skipped.append(Skipped(gesture: name, reason: "It has no action."))
            return
        }
        do {
            let rule = Rule(gesture, app: app, modifiers: modifiers, actions: try actions.map { try $0.get() }, enabled: isEnabled)
            rules.append(rule)
        } catch {
            skipped.append(Skipped(gesture: name, reason: error.localizedDescription))
        }
    }

    // MARK: The database

    private mutating func readDatabase(_ file: URL) throws {
        // Its latest changes are in files of their own next to it. Copies of all of them are read,
        // so that nothing of BetterTouchTool's is touched.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("btt")
        try FileManager.default.copyItem(at: file, to: copy)
        for suffix in ["-wal", "-shm"] where FileManager.default.fileExists(atPath: file.path + suffix) {
            try FileManager.default.copyItem(atPath: file.path + suffix, toPath: copy.path + suffix)
        }

        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(copy.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let database else {
            throw GestureError("BetterTouchTool's gestures can't be opened.")
        }

        var apps: [Int: Set<String>] = [:]
        // The table that joins apps to gestures has their entities' numbers in its columns' names.
        for join in try Self.rows(database, "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'Z\\_%APPS\\_GESTURES' ESCAPE '\\'") {
            guard let table = join["name"] else { continue }
            let columns = try Self.rows(database, "SELECT name FROM pragma_table_info('\(table)')").compactMap { $0["name"] }
            guard let app = columns.first(where: { $0.hasSuffix("GESTURES") && !$0.hasSuffix("APPS_GESTURES") }),
                  let gesture = columns.first(where: { $0.hasSuffix("APPS_GESTURES") }) else { continue }
            for row in try Self.rows(database, "SELECT j.\"\(gesture)\" AS gesture, a.ZBUNDLEIDENTIFIER AS app FROM \"\(table)\" j JOIN ZBTTBASEENTITY a ON a.Z_PK = j.\"\(app)\"") {
                guard let id = row["gesture"].flatMap(Int.init), let app = row["app"] else { continue }
                apps[id, default: []].insert(app)
            }
        }

        let gestures = try Self.rows(database, """
            SELECT g.Z_PK AS id, g.ZGESTURETYPE AS type, g.ZISTOUCHPAD AS device, g.ZACTION AS action, g.ZSHORTCUT AS shortcut, g.ZLAUNCHPATH AS path,
                   g.ZMODIFIERKEYS AS modifiers, g.ZISENABLED AS enabled, g.ZENABLEDNEW AS enabled2
            FROM ZBTTBASEENTITY g LEFT JOIN ZBTTBASEENTITY p ON p.Z_PK = g.ZBELONGSTOPRESET2
            WHERE g.ZPARENT IS NULL AND g.ZASSOCIATEDGESTURE IS NULL AND COALESCE(p.ZACTIVATED, 1) = 1
            ORDER BY g.ZORDER
            """)
        for row in gestures {
            guard let id = row["id"].flatMap(Int.init), let type = row["type"].flatMap(Int.init), type >= 0 else { continue }
            // 1 is the trackpad, 0 the Magic Mouse, and the rest are keyboards, remotes and so on.
            guard row["device"] == "1" else {
                others += 1
                continue
            }
            guard Self.isTrackpad(type) else { continue }
            let action = row["action"].flatMap(Int.init) ?? -1
            let actions = Self.action(action, shortcut: row["shortcut"], path: row["path"], fields: [:]).map { [$0] } ?? []
            for app in (apps[id] ?? ["BT.G"]).sorted() {
                add(
                    type: type, app: app.hasPrefix("BT.") ? nil : app,
                    modifiers: Self.modifiers(row["modifiers"].flatMap(Int.init) ?? 0),
                    isEnabled: row["enabled"] != "0" && row["enabled2"] != "0", actions: actions
                )
            }
        }
    }

    private static func rows(_ database: OpaquePointer, _ query: String) throws -> [[String: String]] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else {
            throw GestureError("This version of BetterTouchTool keeps its gestures in a way Gesture doesn't know. Export a preset from it and import that.")
        }
        var rows: [[String: String]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [String: String] = [:]
            for column in 0..<sqlite3_column_count(statement) {
                guard let text = sqlite3_column_text(statement, column) else { continue }
                row[String(cString: sqlite3_column_name(statement, column))] = String(cString: text)
            }
            rows.append(row)
        }
        return rows
    }

    // MARK: A preset

    private mutating func readPreset(_ data: Data) throws {
        let json = try? JSONSerialization.jsonObject(with: data)
        var found = false
        if let preset = json as? [String: Any], let apps = preset["BTTPresetContent"] as? [[String: Any]] {
            for app in apps {
                for trigger in app["BTTTriggers"] as? [[String: Any]] ?? [] {
                    found = true
                    readTrigger(trigger, app: app["BTTAppBundleIdentifier"] as? String)
                }
            }
        } else if let triggers = json as? [[String: Any]] ?? (json as? [String: Any]).map({ [$0] }) {
            for trigger in triggers where trigger["BTTTriggerType"] != nil {
                found = true
                readTrigger(trigger, app: trigger["BTTAppBundleIdentifier"] as? String)
            }
        }
        guard found else { throw GestureError("This isn't a BetterTouchTool preset.") }
    }

    private mutating func readTrigger(_ trigger: [String: Any], app: String?) {
        guard let type = trigger["BTTTriggerType"] as? Int, type >= 0 else { return }
        guard (trigger["BTTTriggerClass"] as? String)?.hasPrefix("BTTTriggerTypeTouchpad") == true else {
            others += 1
            return
        }
        guard Self.isTrackpad(type) else { return }
        let steps = (trigger["BTTActionsToExecute"] as? [[String: Any]]).flatMap { $0.isEmpty ? nil : $0 } ?? [trigger]
        let actions = steps.compactMap { step in
            Self.action(step["BTTPredefinedActionType"] as? Int ?? -1, shortcut: step["BTTShortcutToSend"] as? String, path: step["BTTLaunchPath"] as? String, fields: step)
        }
        let isOn = { (key: String) in trigger[key] as? Int != 0 }
        add(
            type: type, app: app.flatMap { $0.hasPrefix("BT.") || $0 == "Global" ? nil : $0 },
            modifiers: Self.modifiers(trigger["BTTRequiredModifierKeys"] as? Int ?? 0),
            isEnabled: isOn("BTTEnabled") && isOn("BTTEnabled2"), actions: actions
        )
    }

    // MARK: Its numbers

    private static func isTrackpad(_ type: Int) -> Bool { gestures[type] != nil || unsupported(type) != nil }

    /// Nil without an action, or why it can't be brought over.
    private static func action(_ number: Int, shortcut: String?, path: String?, fields: [String: Any]) -> Result<Action, GestureError>? {
        let extra = fields["BTTAdditionalActionData"] as? [String: Any] ?? [:]
        func text(_ value: Any?, _ make: (String) -> Action) -> Result<Action, GestureError> {
            guard let value = value as? String, !value.isEmpty else {
                return .failure(GestureError("What it does can't be read. Export a preset from BetterTouchTool and import that."))
            }
            return .success(make(value))
        }
        switch number {
        case -1, 264, 366:
            guard let shortcut, let combo = combo(shortcut) else { return nil }
            return .success(.shortcut(combo))
        case 49:
            return text(path) { .open($0.hasPrefix("file://") ? URL(string: $0)?.path(percentEncoded: false) ?? $0 : $0) }
        case 59: return text(fields["BTTOpenURL"], Action.open)
        case 118, 193: return text(fields["BTTStringToType"], Action.type)
        case 137, 246: return text(fields["BTTTerminalCommand"], Action.shell)
        case 206: return text(fields["BTTShellTaskActionScript"], Action.shell)
        case 172, 195: return text(extra["BTTAppleScriptString"] ?? fields["BTTInlineAppleScript"], Action.appleScript)
        case 295: return text(extra["BTTFormAppleShortcutName"], Action.runShortcut)
        default:
            guard let action = actions[number] else {
                return .failure(GestureError("Gesture doesn't have its action (BetterTouchTool's number \(number))."))
            }
            return .success(action)
        }
    }

    /// "59,56,48": the modifiers' key codes, then the key's.
    private static func combo(_ text: String) -> KeyCombo? {
        var codes = text.split(separator: ",").compactMap { UInt16($0.trimmingCharacters(in: .whitespaces)) }
        guard let key = codes.popLast() else { return KeyCombo(parsing: text) }
        return KeyCombo(keyCode: key, modifiers: Set(codes.compactMap(Modifier.init(keyCode:))))
    }

    private static func modifiers(_ flags: Int) -> Set<Modifier> {
        guard flags > 0 else { return [] }
        let masks: [(Int, Modifier)] = [(1 << 17, .shift), (1 << 18, .control), (1 << 19, .option), (1 << 20, .command), (1 << 23, .fn)]
        return Set(masks.filter { flags & $0.0 != 0 }.map(\.1))
    }

    private static let gestures: [Int: Gesture] = [
        100: .swipe(3, .left), 101: .swipe(3, .right), 102: .swipe(3, .up), 103: .swipe(3, .down),
        105: .swipe(4, .left), 106: .swipe(4, .right), 107: .swipe(4, .down), 108: .swipe(4, .up),
        128: .swipe(5, .left), 129: .swipe(5, .right), 130: .swipe(5, .down), 131: .swipe(5, .up),
        159: .swipe(2, .left), 160: .swipe(2, .right), 161: .swipe(2, .up), 162: .swipe(2, .down),
        173: .tap(2), 104: .tap(3), 110: .tap(4), 111: .tap(5),
        179: .doubleTap(2), 163: .doubleTap(3), 169: .doubleTap(4),
        222: .hold(2), 223: .hold(3), 224: .hold(4), 225: .hold(5),
        174: .click(2), 112: .click(3), 121: .click(4), 141: .click(5),
        153: .clickSwipe(3, .left), 154: .clickSwipe(3, .right), 155: .clickSwipe(3, .up), 156: .clickSwipe(3, .down),
        113: .restTap(1, .left), 114: .restTap(1, .right), 132: .restTap(2, .left), 133: .restTap(2, .right),
        138: .restTap(2, .middle), 136: .restTap(3, .left), 137: .restTap(3, .right),
        165: .edgeSwipe(.left), 166: .edgeSwipe(.right), 167: .edgeSwipe(.top), 168: .edgeSwipe(.bottom),
        228: .edgeSlide(.left, .up), 229: .edgeSlide(.left, .down), 230: .edgeSlide(.right, .up), 231: .edgeSlide(.right, .down),
        232: .edgeSlide(.top, .left), 233: .edgeSlide(.top, .right), 234: .edgeSlide(.bottom, .left), 235: .edgeSlide(.bottom, .right),
        115: .pinch(2), 116: .spread(2), 197: .pinch(3), 198: .spread(3), 194: .pinch(4), 195: .spread(4), 200: .pinch(5), 201: .spread(5),
        117: .rotate(.left), 118: .rotate(.right),
        122: .zoneTap(.topLeft), 123: .zoneTap(.topRight), 124: .zoneTap(.top), 125: .zoneTap(.bottomLeft),
        126: .zoneTap(.bottomRight), 127: .zoneTap(.bottom), 134: .zoneTap(.left), 135: .zoneTap(.right),
        157: .cornerClick(.bottomLeft), 158: .cornerClick(.bottomRight), 182: .cornerClick(.topLeft), 183: .cornerClick(.topRight),
    ]

    /// The names of its trackpad gestures that Gesture doesn't have. 202 is a line between others.
    private static func unsupported(_ type: Int) -> String? {
        switch type {
        case 119, 120: return "Scrolling with a key held"
        case 139, 140: return "Tap the \(type == 139 ? "bottom" : "top") with 3 fingers"
        case 142...146: return "TipSwipe"
        case 147...150: return "Triangle swipe"
        case 151, 215...219: return "Touching with \(type == 151 ? 5 : type - 214) finger\(type == 215 ? "" : "s")"
        case 152: return "Drag with 3 fingers"
        case 164: return "Custom tap sequence"
        case 170...172, 175, 180, 181, 184...187, 191...193, 203: return "Force click"
        case 176, 177, 188...190: return "Click with one finger harder"
        case 199: return "Whole hand tap"
        case 204...206: return "Drawing"
        case 207, 208, 221: return "Tap or hold with 1 finger"
        case 209...214, 220: return "Lifting fingers"
        case 226, 227: return "Circle with 1 finger"
        case 236...243: return "Slide along an edge with 2 fingers"
        case 244...256: return "Continuous gesture"
        default: return nil
        }
    }

    private static let actions: [Int: Action] = [
        1: .click(.middle), 3: .click(.left), 421: .click(.left), 4: .click(.right), 54: .click(.double),
        21: .window(.maximize), 19: .window(.leftHalf), 20: .window(.rightHalf), 96: .window(.topHalf), 95: .window(.bottomHalf),
        90: .window(.topLeft), 91: .window(.bottomLeft), 92: .window(.topRight), 93: .window(.bottomRight),
        108: .window(.leftThird), 109: .window(.middleThird), 110: .window(.rightThird),
        174: .window(.leftTwoThirds), 175: .window(.rightTwoThirds), 97: .window(.center), 47: .window(.nextDisplay),
        84: .window(.restore), 102: .window(.close), 106: .window(.minimize), 112: .window(.fullscreen),
        5: .system(.missionControl), 6: .system(.appWindows), 45: .system(.showDesktop), 115: .system(.launchpad),
        113: .system(.spaceLeft), 114: .system(.spaceRight), 527: .system(.spaceLeft), 528: .system(.spaceRight),
        122: .system(.notificationCenter), 290: .system(.controlCenter), 53: .system(.hideOthers),
        23: .system(.playPause), 27: .system(.nextTrack), 26: .system(.previousTrack),
        24: .system(.volumeUp), 25: .system(.volumeDown), 22: .system(.mute),
        28: .system(.brightnessUp), 29: .system(.brightnessDown), 156: .system(.emptyTrash), 197: .system(.darkMode),
        158: .system(.lockScreen), 13: .system(.sleepDisplay), 202: .system(.screenSaver),
    ]
}
