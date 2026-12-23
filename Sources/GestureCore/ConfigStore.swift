import Foundation

/// The config file, which the app and the command line both read and change.
public struct ConfigStore: Sendable {
    /// Where everything of Gesture's is. GESTURE_HOME moves it, for trying things out.
    public static let folder: URL = {
        if let home = ProcessInfo.processInfo.environment["GESTURE_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: (home as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Gesture", isDirectory: true)
    }()

    public static let shared = ConfigStore(file: folder.appendingPathComponent("config.json"))

    public let file: URL

    public init(file: URL) {
        self.file = file
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: file.path) }

    public func load() throws -> Config {
        guard exists else { return Config() }
        return try Self.decode(Data(contentsOf: file))
    }

    /// Changes what is in the file now, one process at a time.
    @discardableResult
    public func update(_ change: (inout Config) throws -> Void) throws -> Config {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(file.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        defer { if lock >= 0 { close(lock) } }
        if lock >= 0 { flock(lock, LOCK_EX) }

        let isNew = !exists
        let old = try load()
        var config = old
        try change(&config)
        guard config != old || isNew else { return config }
        try Self.encode(config).write(to: file, options: .atomic)
        return config
    }

    public static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value) + Data("\n".utf8)
    }

    public static func decode(_ data: Data) throws -> Config {
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch let error as DecodingError {
            throw GestureError(describe(error))
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .dataCorrupted(let context), .keyNotFound(_, let context), .typeMismatch(_, let context), .valueNotFound(_, let context):
            let path = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
            return "The config can't be read\(path.isEmpty ? "" : " at \(path)"): \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}
