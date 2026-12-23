import AppKit
import GestureCore

/// Answers the command line.
@MainActor
final class ControlHandler {
    private let model: AppModel
    private let actions: AppActions
    private var server: ControlServer?
    private var watchers: [ControlConnection] = []

    init(model: AppModel, actions: AppActions) {
        self.model = model
        self.actions = actions
        model.onPerformed = { [weak self] performed in
            self?.watchers.removeAll { !$0.send(ControlReply(performed: performed)) }
        }
    }

    func start() {
        do {
            server = try ControlServer { [weak self] request, connection in
                Task { @MainActor in
                    guard let self else { return }
                    do {
                        connection.send(try await self.answer(request, connection))
                    } catch {
                        connection.send(ControlReply(error: error.localizedDescription))
                    }
                }
            }
        } catch {
            NSLog("Gesture: %@", error.localizedDescription)
        }
    }

    private func answer(_ request: ControlRequest, _ connection: ControlConnection) async throws -> ControlReply {
        switch request.command {
        case .status:
            break
        case .perform:
            guard let gesture = request.value.flatMap(Gesture.init(parsing:)) else { throw GestureError("Which gesture?") }
            let found = try model.simulate(gesture)
            guard !found.isEmpty else { throw GestureError("\(gesture.rawValue) wasn't recognized.") }
            return ControlReply(message: found.map(\.rawValue).joined(separator: ", "))
        case .run:
            try await model.runNow(request.actions ?? [])
        case .watch:
            watchers.append(connection)
        case .open:
            if let page = request.value.flatMap(AppModel.Page.init(rawValue:)) { model.page = page }
            actions.showWindow()
        case .allow:
            if !model.hasAccess {
                Permissions.requestAccessibility()
            } else if model.needsFinderAccess, model.hasFinderAccess != true {
                model.requestFinderAccess()
            }
        case .launchAtLogin:
            model.setLaunchAtLogin(request.value != "off")
            if let error = model.loginItemError { throw GestureError(error) }
        case .checkForUpdates:
            try await model.updater.refresh()
        case .installUpdate:
            try await model.updater.refresh()
            guard let update = model.updater.available else { return ControlReply(message: "Gesture \(Updater.currentVersion) is the latest version.") }
            Task { await model.updater.install() }
            return ControlReply(message: "Installing Gesture \(update.version). It restarts by itself.")
        case .quitBetterTouchTool:
            model.quitBetterTouchTool()
        case .quit:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
        }
        return ControlReply(status: model.status)
    }
}
