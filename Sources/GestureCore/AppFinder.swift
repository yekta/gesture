import AppKit

public enum AppFinder {
    private static let folders = [
        "/Applications", "/Applications/Setapp", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
        NSHomeDirectory() + "/Applications", "/System/Library/CoreServices", "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
    ]

    /// The app that `target` names, by its bundle identifier, path or name.
    public static func app(_ target: String) -> URL? {
        if target.contains("/") {
            let path = (target as NSString).expandingTildeInPath
            return path.hasSuffix(".app") && FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target) { return app }
        let name = target.hasSuffix(".app") ? target : target + ".app"
        return folders.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
