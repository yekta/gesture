import Foundation
import GestureCore

/// The `gesture` command, which comes inside the app and is linked to where shells look for it.
enum CommandLineTool {
    private static let tool = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/gesture")
    private static let folders = ["/opt/homebrew/bin", "/usr/local/bin"]

    enum State: Equatable {
        case linked(String)
        /// No folder of the shell's can be written to without an administrator.
        case needsAdministrator
        /// The app isn't in a place it stays in.
        case notInstalled
    }

    /// Links the command wherever it can be without asking. A newer app is in the same place, so
    /// the link stays right.
    static func link() -> State {
        guard isInstalled else { return .notInstalled }
        for folder in folders where isOurs(folder + "/gesture") {
            return .linked(folder + "/gesture")
        }
        for folder in folders where FileManager.default.isWritableFile(atPath: folder) {
            let link = folder + "/gesture"
            guard canReplace(link) else { continue }
            try? FileManager.default.removeItem(atPath: link)
            guard (try? FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: tool.path)) != nil else { continue }
            return .linked(link)
        }
        return .needsAdministrator
    }

    /// Asks for an administrator's password, and links it for everyone.
    static func linkAsAdministrator() -> State {
        let command = "mkdir -p /usr/local/bin && ln -sf '\(tool.path)' /usr/local/bin/gesture"
        let script = "do shell script \"\(command)\" with prompt \"Gesture wants to install its command line tool.\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        return link()
    }

    private static var isInstalled: Bool {
        let path = Bundle.main.bundlePath
        return ["/Applications/", NSHomeDirectory() + "/Applications/"].contains { path.hasPrefix($0) }
            && FileManager.default.isExecutableFile(atPath: tool.path)
    }

    private static func isOurs(_ link: String) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == tool.path
    }

    /// Nothing there, or a link to a Gesture that was somewhere else.
    private static func canReplace(_ link: String) -> Bool {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link) else {
            return !FileManager.default.fileExists(atPath: link)
        }
        return target.hasSuffix("Gesture.app/Contents/Helpers/gesture")
    }
}
