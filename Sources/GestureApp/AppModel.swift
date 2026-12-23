import AppKit
import GestureCore
import Observation
import ServiceManagement

@MainActor
@Observable
final class AppModel {
    private enum Key {
        static let isWelcomed = "isWelcomed"
    }

    enum Page: String, CaseIterable {
        case gestures, settings
    }

    private(set) var config = Config()
    /// Why the config file can't be read or written.
    private(set) var configError: String?
    /// What went wrong with the last gesture's action.
    var actionError: String?

    private(set) var hasAccess = Permissions.hasAccessibility
    /// Whether Finder does what Gesture asks. Nil until macOS has asked the user.
    private(set) var hasFinderAccess: Bool?
    private(set) var isBetterTouchToolRunning = false
    private(set) var conflicts: [SystemGesture] = []
    private(set) var trackpads = 0
    private(set) var launchesAtLogin = SMAppService.mainApp.status == .enabled
    private(set) var loginItemError: String?
    private(set) var commandLineTool = CommandLineTool.State.notInstalled

    var page = Page.gestures
    /// Whether the user has been through the first steps.
    var isWelcomed: Bool {
        didSet { defaults.set(isWelcomed, forKey: Key.isWelcomed) }
    }
    /// Shows the gesture made on the trackpad instead of doing its action, while one is picked.
    var isPicking = false {
        didSet { updateEngine() }
    }
    private(set) var pickedGesture: Gesture?

    let updater = Updater()
    @ObservationIgnored var onChange: (() -> Void)?
    /// Each gesture done, for the command line's watch.
    @ObservationIgnored var onPerformed: ((PerformedGesture) -> Void)?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let store = ConfigStore.shared
    @ObservationIgnored private let engine = TrackpadEngine.shared
    @ObservationIgnored private let runner = ActionRunner()
    @ObservationIgnored private let hud = HUD()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var fileWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var repeating: Task<Void, Never>?

    init() {
        isWelcomed = defaults.bool(forKey: Key.isWelcomed)
    }

    func start() {
        reload()
        watchFile()
        engine.onGesture = { [weak self] gesture in
            MainActor.assumeIsolated { self?.handle(gesture) }
        }
        engine.onFingersUp = { [weak self] in
            MainActor.assumeIsolated { self?.repeating?.cancel() }
        }
        engine.start()
        commandLineTool = CommandLineTool.link()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        updater.start()
    }

    // MARK: State

    var state: AppStatus.State {
        guard hasAccess else { return .needsAccessibility }
        guard config.enabled else { return .paused }
        guard !isHeldByBetterTouchTool else { return .waitingForBetterTouchTool }
        return trackpads == 0 ? .noTrackpad : .working
    }

    var isHeldByBetterTouchTool: Bool {
        isBetterTouchToolRunning && !config.settings.runsWithBetterTouchTool
    }

    var needsFinderAccess: Bool {
        config.gestures.contains { $0.enabled && $0.actions.contains(.system(.emptyTrash)) }
    }

    /// Looks at what can change outside of Gesture.
    private func refresh() {
        let access = Permissions.hasAccessibility
        if access, !engine.isReadingClicks { engine.startReadingClicks() }
        let old = state
        set(\.hasAccess, access)
        set(\.trackpads, engine.trackpads)
        set(\.launchesAtLogin, SMAppService.mainApp.status == .enabled)
        let bundleIDs = BetterTouchToolImport.bundleIDs.map { $0.lowercased() }
        set(\.isBetterTouchToolRunning, NSWorkspace.shared.runningApplications.contains { app in
            app.bundleIdentifier.map { bundleIDs.contains($0.lowercased()) } ?? false
        })
        set(\.conflicts, SystemGesture.conflicts(with: config.active))
        if needsFinderAccess, hasFinderAccess != true { refreshFinderAccess() }
        guard state != old else { return }
        updateEngine()
        onChange?()
    }

    /// Changes what is shown only when it is different, so that nothing redraws every second.
    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, Value>, _ value: Value) {
        guard self[keyPath: path] != value else { return }
        self[keyPath: path] = value
    }

    private func refreshFinderAccess() {
        Task {
            let access = await Permissions.finderAccess(asks: false)
            set(\.hasFinderAccess, access)
        }
    }

    /// Asks macOS to ask the user, or opens System Settings once they have said no.
    func requestFinderAccess() {
        guard hasFinderAccess != false else {
            Permissions.openAutomation()
            return
        }
        Task { hasFinderAccess = await Permissions.finderAccess(asks: true) }
    }

    func quitBetterTouchTool() {
        let bundleIDs = BetterTouchToolImport.bundleIDs.map { $0.lowercased() }
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier.map({ bundleIDs.contains($0.lowercased()) }) ?? false {
            app.terminate()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func linkCommandLineTool() {
        commandLineTool = CommandLineTool.linkAsAdministrator()
    }

    // MARK: The config

    func update(_ change: (inout Config) -> Void) {
        do {
            use(try store.update(change))
            configError = nil
        } catch {
            configError = error.localizedDescription
        }
    }

    private func use(_ new: Config) {
        guard new != config else { return }
        config = new
        set(\.conflicts, SystemGesture.conflicts(with: config.active))
        if needsFinderAccess { refreshFinderAccess() }
        updateEngine()
        onChange?()
    }

    private func reload() {
        do {
            use(try store.load())
            configError = nil
        } catch {
            // The last config that could be read stays in use.
            configError = error.localizedDescription
        }
    }

    /// The file is replaced whenever it is saved, so its folder is what is watched.
    private func watchFile() {
        let folder = ConfigStore.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        watcher.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        watcher.setCancelHandler { close(descriptor) }
        watcher.resume()
        fileWatcher = watcher
    }

    // MARK: Gestures

    private func updateEngine() {
        let interest = isPicking ? Set(Gesture.all) : state == .working ? config.active : []
        engine.update(interest: interest, settings: config.settings)
        if state != .working { repeating?.cancel() }
    }

    func startPicking() {
        pickedGesture = nil
        isPicking = true
    }

    private func handle(_ gesture: Gesture) {
        guard !isPicking else {
            pickedGesture = gesture
            return
        }
        perform(gesture)
    }

    /// Does what `gesture` does in the app in front.
    private func perform(_ gesture: Gesture, repeats: Bool = true) {
        repeating?.cancel()
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let held = Modifier.held(in: CGEventSource.flagsState(.combinedSessionState))
        let rule = config.rule(for: gesture, app: app, held: held)
        onPerformed?(PerformedGesture(gesture: gesture, app: app, action: rule?.title))
        guard let rule else { return }
        if config.settings.showsGestures { hud.show(rule) }
        run(rule.actions)
        guard repeats, let interval = rule.repeatEvery, gesture.canRepeat else { return }
        repeating = Task {
            // The first repeat takes longer, as with a key held down.
            try? await Task.sleep(for: .seconds(max(interval, 0.4)))
            while !Task.isCancelled {
                try? await runner.run(rule.actions)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func run(_ actions: [Action]) {
        Task {
            do {
                try await runner.run(actions)
                set(\.actionError, nil)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    /// Does `gesture` as a hand would, through the recognizer, for the command line.
    func simulate(_ gesture: Gesture) throws -> [Gesture] {
        switch state {
        case .working, .noTrackpad: break
        case .needsAccessibility: throw GestureError("Gesture needs access to press shortcuts and move windows first. Run: gesture permissions allow")
        case .paused: throw GestureError("Gesture is paused. Run: gesture resume")
        case .waitingForBetterTouchTool: throw GestureError("Gesture waits while BetterTouchTool runs. Run: gesture quit-bettertouchtool")
        }
        guard config.active.contains(gesture) else {
            throw GestureError("Nothing is on \(gesture.rawValue).")
        }
        let found = engine.perform(gesture)
        for gesture in found { perform(gesture, repeats: false) }
        return found
    }

    /// Runs actions right away, and says what went wrong.
    func runNow(_ actions: [Action]) async throws {
        guard hasAccess else { throw GestureError("Gesture needs access to press shortcuts and move windows first. Run: gesture permissions allow") }
        try await runner.run(actions)
    }

    // MARK: The command line

    var status: AppStatus {
        var permissions = [
            AppStatus.Permission(name: AccessGuide.name, reason: "To press shortcuts, move windows and take clicks.", isAllowed: hasAccess, isNeeded: true),
        ]
        permissions.append(.init(name: "Automation of Finder", reason: "To empty the Trash.", isAllowed: hasFinderAccess == true, isNeeded: needsFinderAccess))
        return AppStatus(
            version: Updater.currentVersion, state: state, permissions: permissions, trackpads: trackpads,
            secondsSinceLastTouch: engine.secondsSinceLastTouch, launchesAtLogin: launchesAtLogin,
            update: updater.available?.version, error: configError ?? actionError
        )
    }
}

// MARK: Bringing gestures in

extension AppModel {
    /// Adds the gestures of a file of Gesture's or of BetterTouchTool's, and says what came of it.
    func importGestures(from file: URL) throws -> String {
        if let config = try? ConfigStore.decode(Data(contentsOf: file)), !config.gestures.isEmpty {
            update { current in config.gestures.forEach { current.set($0) } }
            return "Added \(count(config.gestures.count))."
        }
        let found = try BetterTouchToolImport(file: file)
        update { found.add(to: &$0) }
        guard !found.skipped.isEmpty else { return "Added \(count(found.rules.count)) from BetterTouchTool." }
        let left = found.skipped.map { "\($0.gesture): \($0.reason)" }.joined(separator: "\n")
        return "Added \(count(found.rules.count)) from BetterTouchTool. Not brought over:\n\(left)"
    }

    private func count(_ gestures: Int) -> String {
        "\(gestures) gesture\(gestures == 1 ? "" : "s")"
    }
}
