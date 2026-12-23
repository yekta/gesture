import AppKit
import GestureCore

/// Asks the app, which is opened in the background when it isn't running.
enum AppConnection {
    static let bundleID = "com.yekta.Gesture"

    static func ask(_ request: ControlRequest, opensApp: Bool = true) throws -> ControlReply? {
        guard let connection = try connect(opensApp: opensApp) else { return nil }
        connection.send(request)
        guard let reply = try connection.receive(ControlReply.self) else { throw GestureError("Gesture didn't answer.") }
        if let error = reply.error { throw GestureError(error) }
        return reply
    }

    static func watch(_ each: (PerformedGesture) -> Void) throws {
        guard let connection = try connect(opensApp: true) else { return }
        connection.send(ControlRequest(.watch))
        while let reply = try connection.receive(ControlReply.self) {
            if let performed = reply.performed { each(performed) }
        }
        throw GestureError("Gesture quit.")
    }

    private static func connect(opensApp: Bool) throws -> ControlConnection? {
        if let connection = try ControlConnection.toApp() { return connection }
        guard opensApp else { return nil }
        guard let app = app else { throw GestureError("Gesture.app isn't installed.") }
        let opening = Process()
        opening.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opening.arguments = ["-g", app.path]
        try opening.run()
        opening.waitUntilExit()
        for _ in 0..<50 {
            usleep(100_000)
            if let connection = try ControlConnection.toApp() { return connection }
        }
        throw GestureError("Gesture didn't open.")
    }

    /// The app this command is in, or else the installed one.
    private static var app: URL? {
        let tool = Bundle.main.executableURL?.resolvingSymlinksInPath()
        let around = tool?.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        if let around, around.pathExtension == "app" { return around }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static var version: String {
        app.flatMap(Bundle.init(url:))?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}
