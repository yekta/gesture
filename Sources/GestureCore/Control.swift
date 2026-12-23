import Foundation

/// What the command line asks the running app. Both ends speak lines of JSON over a socket in
/// Gesture's folder, which only the user can open.
public struct ControlRequest: Codable, Sendable {
    public enum Command: String, Codable, Sendable {
        case status, perform, run, watch, open, allow, launchAtLogin
        case checkForUpdates, installUpdate, quitBetterTouchTool, quit
    }

    public var command: Command
    public var value: String?
    public var actions: [Action]?

    public init(_ command: Command, value: String? = nil, actions: [Action]? = nil) {
        self.command = command
        self.value = value
        self.actions = actions
    }
}

public struct ControlReply: Codable, Sendable {
    public var error: String?
    public var message: String?
    public var status: AppStatus?
    public var performed: PerformedGesture?

    public init(error: String? = nil, message: String? = nil, status: AppStatus? = nil, performed: PerformedGesture? = nil) {
        self.error = error
        self.message = message
        self.status = status
        self.performed = performed
    }
}

public struct AppStatus: Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case working, paused
        case needsAccessibility = "needs-accessibility"
        case waitingForBetterTouchTool = "waiting-for-bettertouchtool"
        case noTrackpad = "no-trackpad"
    }

    public struct Permission: Codable, Sendable {
        public var name: String
        public var reason: String
        public var isAllowed: Bool
        /// Whether a gesture in use needs it.
        public var isNeeded: Bool

        public init(name: String, reason: String, isAllowed: Bool, isNeeded: Bool) {
            self.name = name
            self.reason = reason
            self.isAllowed = isAllowed
            self.isNeeded = isNeeded
        }
    }

    public var version: String
    public var state: State
    public var permissions: [Permission]
    public var trackpads: Int
    public var secondsSinceLastTouch: Double?
    public var launchesAtLogin: Bool
    public var update: String?
    public var error: String?

    public init(version: String, state: State, permissions: [Permission], trackpads: Int, secondsSinceLastTouch: Double?, launchesAtLogin: Bool, update: String?, error: String?) {
        self.version = version
        self.state = state
        self.permissions = permissions
        self.trackpads = trackpads
        self.secondsSinceLastTouch = secondsSinceLastTouch
        self.launchesAtLogin = launchesAtLogin
        self.update = update
        self.error = error
    }
}

/// A gesture that was done, and what came of it.
public struct PerformedGesture: Codable, Sendable {
    public var gesture: Gesture
    public var app: String?
    /// What it did; nothing when no action is on it here.
    public var action: String?

    public init(gesture: Gesture, app: String?, action: String?) {
        self.gesture = gesture
        self.app = app
        self.action = action
    }
}

public enum ControlSocket {
    public static let file = ConfigStore.folder.appendingPathComponent("control.sock")

    static func withAddress<Result>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> Result) throws -> Result {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(file.path.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw GestureError("The path of \(file.path) is too long for a socket.")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func open() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw GestureError("No socket: \(String(cString: strerror(errno)))") }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        ignoreBrokenPipe(descriptor)
        return descriptor
    }

    static func ignoreBrokenPipe(_ descriptor: Int32) {
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }
}

/// One end of a connection, reading and writing a line at a time.
public final class ControlConnection: @unchecked Sendable {
    private let descriptor: Int32
    private var buffer = Data()
    private let writing = NSLock()

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }

    /// Connects to the app. Nil when it isn't running.
    public static func toApp() throws -> ControlConnection? {
        let descriptor = try ControlSocket.open()
        let result = try ControlSocket.withAddress { connect(descriptor, $0, $1) }
        guard result == 0 else {
            close(descriptor)
            return nil
        }
        return ControlConnection(descriptor: descriptor)
    }

    /// Returns false once the other end is gone.
    @discardableResult
    public func send<Message: Encodable>(_ message: Message) -> Bool {
        guard var data = try? JSONEncoder().encode(message) else { return false }
        data.append(0x0A)
        writing.lock()
        defer { writing.unlock() }
        return data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = write(descriptor, bytes.baseAddress! + sent, bytes.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }

    /// The next message, or nil once the other end is gone.
    public func receive<Message: Decodable>(_: Message.Type) throws -> Message? {
        while true {
            if let end = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<end]
                defer { buffer = Data(buffer[(end + 1)...]) }
                return try JSONDecoder().decode(Message.self, from: line)
            }
            var chunk = [UInt8](repeating: 0, count: 4096)
            let count = read(descriptor, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0, buffer.count < 1 << 20 else { return nil }
            buffer.append(contentsOf: chunk[..<count])
        }
    }
}

/// The app's end: hands each request to `handler` with the connection to answer on.
public final class ControlServer: @unchecked Sendable {
    private let descriptor: Int32

    public init(handler: @escaping @Sendable (ControlRequest, ControlConnection) -> Void) throws {
        try FileManager.default.createDirectory(at: ConfigStore.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(ControlSocket.file.path)
        let descriptor = try ControlSocket.open()
        self.descriptor = descriptor
        let bound = try ControlSocket.withAddress { bind(descriptor, $0, $1) }
        guard bound == 0, chmod(ControlSocket.file.path, 0o600) == 0, listen(descriptor, 8) == 0 else {
            throw GestureError("The command line can't reach Gesture: \(String(cString: strerror(errno)))")
        }
        Thread.detachNewThread {
            while true {
                let client = accept(descriptor, nil, nil)
                guard client >= 0 else {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    return
                }
                ControlSocket.ignoreBrokenPipe(client)
                let connection = ControlConnection(descriptor: client)
                Thread.detachNewThread {
                    do {
                        guard let request = try connection.receive(ControlRequest.self) else { return }
                        handler(request, connection)
                    } catch {
                        connection.send(ControlReply(error: "The app doesn't know this request. Its version and the command line's may differ."))
                    }
                }
            }
        }
    }
}
