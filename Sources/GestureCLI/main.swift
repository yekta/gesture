import AppKit
import GestureCore

setvbuf(stdout, nil, _IOLBF, 0)

do {
    var words = Array(CommandLine.arguments.dropFirst())
    let command = words.isEmpty ? "help" : words.removeFirst()
    var cli = CLI(arguments: Arguments(words))
    try cli.run(command)
} catch {
    FileHandle.standardError.write(Data("gesture: \(error.localizedDescription)\n".utf8))
    exit(1)
}

struct CLI {
    var arguments: Arguments
    private let store = ConfigStore.shared

    init(arguments: Arguments) {
        self.arguments = arguments
    }

    mutating func run(_ command: String) throws {
        switch command {
        case "help", "--help", "-h": print(Help.text)
        case "version", "--version": print(AppConnection.version)
        case "list", "ls": try list()
        case "set", "add": try set()
        case "remove", "rm", "delete": try remove()
        case "on", "enable": try turn(on: true)
        case "off", "disable": try turn(on: false)
        case "pause": try pause(true)
        case "resume": try pause(false)
        case "gestures": try listGestures()
        case "actions": try listActions()
        case "perform": try perform()
        case "run": try runActions()
        case "watch": try watch()
        case "import": try importGestures()
        case "export": try export()
        case "config": print(store.file.path)
        case "status": try status()
        case "permissions": try permissions()
        case "settings": try settings()
        case "open": try open()
        case "update": try update()
        case "quit-bettertouchtool":
            try arguments.finish()
            _ = try AppConnection.ask(ControlRequest(.quitBetterTouchTool))
        case "quit":
            try arguments.finish()
            _ = try AppConnection.ask(ControlRequest(.quit), opensApp: false)
        default:
            throw GestureError("There is no command \"\(command)\". See: gesture help")
        }
    }

    // MARK: Gestures

    private mutating func list() throws {
        let json = arguments.flag("json")
        let app = try takeApp()
        try arguments.finish()
        let config = try store.load()
        let rules = config.gestures.filter { app == nil || $0.app == app }
        guard !json else { return try printJSON(rules) }
        guard !rules.isEmpty else {
            print("No gestures\(app.map { " in \($0)" } ?? ""). Set one with: gesture set 3-finger-swipe-left --shortcut ctrl+shift+tab")
            return
        }
        if !config.enabled { print("All gestures are paused. Turn them on with: gesture resume\n") }
        printTable(rules.map { [$0.gesture.rawValue, describe($0.actions), notes($0)] })
    }

    private mutating func set() throws {
        let app = try takeApp()
        let modifiers = try takeModifiers() ?? []
        let isOff = arguments.flag("off")
        let interval = try takeRepeat()
        let actions = try arguments.actions()
        let gesture = try takeGesture()
        guard !actions.isEmpty else {
            throw GestureError("What should it do? Add an action, like --shortcut cmd+w. See: gesture actions")
        }
        guard interval == nil || gesture.canRepeat else { throw GestureError("\(gesture.rawValue) can't repeat: the fingers are up once it is done.") }
        let rule = Rule(gesture, app: app, modifiers: modifiers, actions: actions, enabled: !isOff, repeatEvery: interval)
        var replaced: Rule?
        try store.update { config in
            replaced = config.gestures.first { $0.id == rule.id }
            config.set(rule)
        }
        print("\(gesture.rawValue)\(notes(rule, before: " ")): \(describe(actions))")
        if let replaced, replaced.actions != actions { print("It was: \(describe(replaced.actions))") }
        for conflict in SystemGesture.conflicts(with: [gesture]) {
            print("macOS uses this gesture too, for \"\(conflict.name)\". Turn that off in System Settings, Trackpad, More Gestures.")
        }
    }

    private mutating func remove() throws {
        if arguments.flag("all") {
            try arguments.finish()
            let count = try store.load().gestures.count
            try store.update { $0.gestures = [] }
            print("Removed \(count) gestures.")
            return
        }
        let key = try takeKey()
        try store.update { config in
            try check(key, in: config)
            config.remove(key)
        }
        print("Removed \(key.gesture.rawValue).")
    }

    private mutating func turn(on: Bool) throws {
        let key = try takeKey()
        try store.update { config in
            try check(key, in: config)
            for index in config.gestures.indices where config.gestures[index].id == key {
                config.gestures[index].enabled = on
            }
        }
        print("\(key.gesture.rawValue) is \(on ? "on" : "off").")
    }

    private mutating func pause(_ isPaused: Bool) throws {
        try arguments.finish()
        try store.update { $0.enabled = !isPaused }
        print(isPaused ? "All gestures are paused." : "Gestures are on.")
    }

    private func check(_ key: Rule.Key, in config: Config) throws {
        guard !config.gestures.contains(where: { $0.id == key }) else { return }
        let others = config.gestures.filter { $0.gesture == key.gesture }
        guard others.isEmpty else {
            throw GestureError("\(key.gesture.rawValue) is set only with: \(others.map { notes($0) }.joined(separator: "; ")). Add the same --app or --holding.")
        }
        throw GestureError("Nothing is set on \(key.gesture.rawValue).")
    }

    private mutating func listGestures() throws {
        let json = arguments.flag("json")
        try arguments.finish()
        struct Entry: Encodable { let gesture: Gesture, name: String, fingers: Int, canRepeat: Bool }
        guard !json else {
            return try printJSON(Gesture.all.map { Entry(gesture: $0, name: $0.name, fingers: $0.fingers, canRepeat: $0.canRepeat) })
        }
        printTable(Gesture.all.map { [$0.rawValue, $0.name] })
    }

    private mutating func listActions() throws {
        let json = arguments.flag("json")
        try arguments.finish()
        let choices: [(kind: Action.Kind, values: [(String, String)])] = [
            (.shortcut, [("cmd+shift+4", "Press a keyboard shortcut")]),
            (.window, WindowMove.allCases.map { ($0.rawValue, $0.title) }),
            (.system, SystemAction.allCases.map { ($0.rawValue, $0.title) }),
            (.click, MouseClick.allCases.map { ($0.rawValue, $0.title) }),
            (.open, [("Safari", "Open an app, a file, a folder or a URL")]),
            (.type, [("some text", "Type text")]),
            (.shell, [("say hello", "Run a command with zsh")]),
            (.appleScript, [("beep", "Run an AppleScript")]),
            (.runShortcut, [("name", "Run a shortcut of the Shortcuts app")]),
            (.wait, [("0.5", "Wait, in seconds")]),
            (.nothing, [("", "Do nothing")]),
        ]
        struct Entry: Encodable { let kind: String, value: String, does: String }
        guard !json else {
            return try printJSON(choices.flatMap { choice in choice.values.map { Entry(kind: choice.kind.rawValue, value: $0.0, does: $0.1) } })
        }
        printTable(choices.flatMap { choice in
            choice.values.map { ["--\(choice.kind.rawValue) \($0.0.contains(" ") ? "\"\($0.0)\"" : $0.0)", $0.1] }
        })
    }

    // MARK: Trying

    private mutating func perform() throws {
        let gesture = try takeGesture()
        let reply = try AppConnection.ask(ControlRequest(.perform, value: gesture.rawValue))
        print("Did \(reply?.message ?? gesture.rawValue).")
    }

    private mutating func runActions() throws {
        let actions = try arguments.actions()
        try arguments.finish()
        guard !actions.isEmpty else { throw GestureError("Which action? See: gesture actions") }
        _ = try AppConnection.ask(ControlRequest(.run, actions: actions))
    }

    private mutating func watch() throws {
        let json = arguments.flag("json")
        try arguments.finish()
        try AppConnection.watch { performed in
            guard !json else {
                if let line = try? JSONEncoder().encode(performed) { print(String(decoding: line, as: UTF8.self)) }
                return
            }
            print("\(performed.gesture.rawValue): \(performed.action ?? "nothing is on it here")")
        }
    }

    // MARK: In and out

    private mutating func importGestures() throws {
        let replaces = arguments.flag("replace"), isDryRun = arguments.flag("dry-run")
        let file = try arguments.option("file")
        let source = try arguments.rest()
        guard !source.isEmpty else { throw GestureError("Import what? \"bettertouchtool\", or a file.") }

        let rules: [Rule], skipped: [BetterTouchToolImport.Skipped]
        var settings: Settings?
        var others = 0
        let isBetterTouchTool = ["bettertouchtool", "btt"].contains(source.lowercased())
        if !isBetterTouchTool, let config = try readConfig(url(source)) {
            rules = config.gestures
            skipped = []
            settings = config.settings
        } else {
            guard let file = isBetterTouchTool ? file.map(url) ?? BetterTouchToolImport.database : url(source) else {
                throw GestureError("BetterTouchTool's gestures aren't on this Mac.")
            }
            let found = try BetterTouchToolImport(file: file)
            rules = found.rules
            skipped = found.skipped
            others = found.others
        }

        if !isDryRun {
            try store.update { config in
                if replaces { config.gestures = [] }
                if replaces, let settings { config.settings = settings }
                rules.forEach { config.set($0) }
            }
        }
        printTable(rules.map { [$0.gesture.rawValue, describe($0.actions), notes($0)] })
        print("\n\(isDryRun ? "Would import" : "Imported") \(rules.count) gestures.")
        if !skipped.isEmpty { print("Not imported:") }
        for each in skipped { print("  \(each.gesture): \(each.reason)") }
        guard others > 0 else { return }
        print("BetterTouchTool also has \(others) trigger\(others == 1 ? "" : "s") for other things, like the keyboard or a mouse. They only work while it runs.")
    }

    /// Nil when the file is of something else, like BetterTouchTool.
    private func readConfig(_ file: URL) throws -> Config? {
        guard FileManager.default.fileExists(atPath: file.path) else { throw GestureError("There is no file at \(file.path).") }
        let data = try Data(contentsOf: file)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], json["gestures"] != nil else { return nil }
        return try ConfigStore.decode(data)
    }

    private mutating func export() throws {
        let path = try arguments.rest()
        let config = try store.load()
        guard !path.isEmpty else { return try printJSON(config) }
        try ConfigStore.encode(config).write(to: url(path), options: .atomic)
        print("Exported \(config.gestures.count) gestures to \(url(path).path).")
    }

    private func url(_ path: String) -> URL { URL(fileURLWithPath: (path as NSString).expandingTildeInPath) }

    // MARK: The app

    private mutating func status() throws {
        let json = arguments.flag("json")
        try arguments.finish()
        guard let status = try AppConnection.ask(ControlRequest(.status), opensApp: false)?.status else {
            throw GestureError("Gesture isn't running. Open it with: gesture open")
        }
        let config = try store.load()
        let conflicts = SystemGesture.conflicts(with: config.active)
        struct Report: Encodable { let app: AppStatus, gestures: Int, conflicts: [SystemGesture] }
        guard !json else { return try printJSON(Report(app: status, gestures: config.gestures.count, conflicts: conflicts)) }

        print("Gesture \(status.version): \(describe(status.state))")
        var rows = [["Gestures", "\(config.gestures.filter(\.enabled).count) on, \(config.gestures.filter { !$0.enabled }.count) off"]]
        rows.append(["Trackpads", "\(status.trackpads)" + (status.secondsSinceLastTouch.map { ", last touched \(Int($0)) s ago" } ?? ", not touched yet")])
        rows += status.permissions.filter(\.isNeeded).map { [$0.name, $0.isAllowed ? "allowed" : "NOT ALLOWED. \($0.reason) Run: gesture permissions allow"] }
        rows.append(["Opens at login", status.launchesAtLogin ? "yes" : "no"])
        if let update = status.update { rows.append(["Update", "\(update) is out. Run: gesture update"]) }
        if let error = status.error { rows.append(["Last error", error]) }
        rows += conflicts.map { ["macOS uses too", "\($0.gestures.map(\.rawValue).joined(separator: ", ")), for \"\($0.name)\""] }
        printTable(rows)
    }

    private func describe(_ state: AppStatus.State) -> String {
        switch state {
        case .working: return "gestures work"
        case .paused: return "paused. Run: gesture resume"
        case .needsAccessibility: return "needs access to press shortcuts and move windows. Run: gesture permissions allow"
        case .waitingForBetterTouchTool: return "waits for BetterTouchTool to quit. Run: gesture quit-bettertouchtool"
        case .noTrackpad: return "no trackpad is connected"
        }
    }

    private mutating func permissions() throws {
        let json = arguments.flag("json")
        let word = try arguments.next()
        try arguments.finish()
        guard word == nil || word == "allow" else { throw GestureError("Only \"allow\" goes here.") }
        guard let status = try AppConnection.ask(ControlRequest(word == nil ? .status : .allow))?.status else { return }
        guard !json else { return try printJSON(status.permissions) }
        printTable(status.permissions.map { [$0.name, $0.isAllowed ? "allowed" : $0.isNeeded ? "NOT ALLOWED" : "not needed now", $0.reason] })
        let missing = status.permissions.filter { $0.isNeeded && !$0.isAllowed }
        guard word != nil, !missing.isEmpty else { return }
        guard missing[0].name == AccessGuide.name else {
            print("\nmacOS asks for \(missing[0].name), or System Settings opened where it is turned on.")
            return
        }
        print("\nOpened System Settings, Privacy & Security, \(AccessGuide.name). There:")
        for (index, step) in AccessGuide.steps.enumerated() { print("  \(index + 1). \(step)") }
    }

    private mutating func settings() throws {
        let json = arguments.flag("json")
        let name = try arguments.next(), value = try arguments.next()
        try arguments.finish()
        let config = try store.load()
        guard let name else {
            let login = try AppConnection.ask(ControlRequest(.status), opensApp: false)?.status?.launchesAtLogin
            guard !json else { return try printJSON(config.settings) }
            printTable(Self.settingNames.map { [$0.name, $0.read(config.settings), $0.does] } + [["open-at-login", login.map { $0 ? "on" : "off" } ?? "?", "Opens Gesture when you log in"]])
            return
        }
        if name == "open-at-login" {
            guard let value else { throw GestureError("on or off?") }
            let reply = try AppConnection.ask(ControlRequest(.launchAtLogin, value: try isOn(value) ? "on" : "off"))
            print("open-at-login: \(reply?.status?.launchesAtLogin == true ? "on" : "off")")
            return
        }
        guard let setting = Self.settingNames.first(where: { $0.name == name }) else {
            throw GestureError("There is no setting \"\(name)\". See: gesture settings")
        }
        guard let value else { return print(setting.read(config.settings)) }
        let updated = try store.update { try setting.write(&$0.settings, value) }
        print("\(name): \(setting.read(updated.settings))")
    }

    private struct SettingName {
        let name: String
        let does: String
        let read: (Settings) -> String
        let write: (inout Settings, String) throws -> Void

        init(_ name: String, _ does: String, _ path: WritableKeyPath<Settings, Double>, _ range: ClosedRange<Double>) {
            self.name = name
            self.does = "\(does), \(range.lowerBound.formatted()) to \(range.upperBound.formatted())"
            read = { $0[keyPath: path].formatted(.number.locale(Locale(identifier: "en_US_POSIX"))) }
            write = { settings, value in
                guard let number = Double(value), range.contains(number) else {
                    throw GestureError("\(name) takes a number from \(range.lowerBound.formatted()) to \(range.upperBound.formatted()).")
                }
                settings[keyPath: path] = number
            }
        }

        init(_ name: String, _ does: String, _ path: WritableKeyPath<Settings, Bool>) {
            self.name = name
            self.does = does
            read = { $0[keyPath: path] ? "on" : "off" }
            write = { settings, value in settings[keyPath: path] = try isOn(value) }
        }
    }

    private static let settingNames = [
        SettingName("swipe-distance", "How far fingers move for a swipe, in millimeters", \.swipeDistance, Settings.ranges.swipeDistance),
        SettingName("tap-time", "The longest a tap lasts, in seconds", \.tapTime, Settings.ranges.tapTime),
        SettingName("double-tap-time", "The longest between a double tap's taps, in seconds", \.doubleTapTime, Settings.ranges.doubleTapTime),
        SettingName("hold-time", "How long touch and hold takes, in seconds", \.holdTime, Settings.ranges.holdTime),
        SettingName("show-gestures", "Shows on screen what each gesture did", \.showsGestures),
        SettingName("run-with-bettertouchtool", "Works while BetterTouchTool runs too, instead of waiting", \.runsWithBetterTouchTool),
    ]

    private mutating func open() throws {
        let page = try arguments.next()
        try arguments.finish()
        guard page == nil || ["gestures", "settings"].contains(page) else { throw GestureError("Open gestures or settings.") }
        _ = try AppConnection.ask(ControlRequest(.open, value: page))
    }

    private mutating func update() throws {
        let onlyChecks = arguments.flag("check")
        try arguments.finish()
        let reply = try AppConnection.ask(ControlRequest(onlyChecks ? .checkForUpdates : .installUpdate))
        if let message = reply?.message { return print(message) }
        print(reply?.status?.update.map { "Gesture \($0) is out. Install it with: gesture update" } ?? "Gesture \(AppConnection.version) is the latest version.")
    }

    // MARK: Reading words

    private mutating func takeGesture() throws -> Gesture {
        let text = try arguments.rest()
        guard !text.isEmpty else { throw GestureError("Which gesture? See: gesture gestures") }
        guard let gesture = Gesture(parsing: text) else { throw GestureError("There is no gesture \"\(text)\". See: gesture gestures") }
        return gesture
    }

    private mutating func takeKey() throws -> Rule.Key {
        let app = try takeApp(), modifiers = try takeModifiers() ?? []
        return Rule(try takeGesture(), app: app, modifiers: modifiers, actions: []).id
    }

    /// An app's bundle identifier, from it or the app's name.
    private mutating func takeApp() throws -> String? {
        guard let name = try arguments.option("app") else { return nil }
        if let url = AppFinder.app(name), let bundleID = Bundle(url: url)?.bundleIdentifier { return bundleID }
        // An app that isn't here can still be named by its identifier.
        guard name.contains("."), !name.contains("/"), !name.contains(" ") else { throw GestureError("There is no app \"\(name)\" on this Mac.") }
        return name
    }

    private mutating func takeModifiers() throws -> Set<Modifier>? {
        guard let text = try arguments.option("holding") else { return nil }
        return Set(try text.split(whereSeparator: { ",+ ".contains($0) }).map { word in
            guard let modifier = Modifier(parsing: String(word)) else { throw GestureError("\"\(word)\" isn't a key to hold. Use cmd, shift, opt, ctrl or fn.") }
            return modifier
        })
    }

    private mutating func takeRepeat() throws -> Double? {
        guard let value = arguments.optionalValue("repeat", isValue: { Double($0) != nil }) else { return nil }
        guard let text = value else { return 0.2 }
        guard let seconds = Double(text), Rule.repeatRange.contains(seconds) else {
            throw GestureError("--repeat takes seconds, from \(Rule.repeatRange.lowerBound) to \(Rule.repeatRange.upperBound).")
        }
        return seconds
    }

    // MARK: Writing

    private func describe(_ actions: [Action]) -> String {
        actions.map { action in
            switch action {
            case .nothing: return "nothing"
            default: return "\(action.kind.rawValue) \(action.value.replacingOccurrences(of: "\n", with: "⏎"))"
            }
        }.joined(separator: ", then ")
    }

    private func notes(_ rule: Rule, before: String = "") -> String {
        var notes: [String] = []
        if let app = rule.app { notes.append("in \(app)") }
        if !rule.modifiers.isEmpty { notes.append("holding \(Modifier.sorted(rule.modifiers).map(\.rawValue).joined(separator: "+"))") }
        if let interval = rule.repeatEvery { notes.append("repeating every \(interval.formatted()) s") }
        if !rule.enabled { notes.append("off") }
        return notes.isEmpty ? "" : before + notes.joined(separator: ", ")
    }

    private func printTable(_ rows: [[String]]) {
        let widths = rows.reduce(into: [Int]()) { widths, row in
            for (index, cell) in row.enumerated() {
                if index == widths.count { widths.append(0) }
                widths[index] = max(widths[index], cell.count)
            }
        }
        for row in rows {
            let cells = row.enumerated().map { $1.padding(toLength: max(widths[$0], $1.count), withPad: " ", startingAt: 0) }
            print(cells.joined(separator: "  ").replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression))
        }
    }

    private func printJSON<Value: Encodable>(_ value: Value) throws {
        print(String(decoding: try ConfigStore.encode(value), as: UTF8.self), terminator: "")
    }
}

private func isOn(_ value: String) throws -> Bool {
    switch value.lowercased() {
    case "on", "true", "yes", "1": return true
    case "off", "false", "no", "0": return false
    default: throw GestureError("on or off?")
    }
}
