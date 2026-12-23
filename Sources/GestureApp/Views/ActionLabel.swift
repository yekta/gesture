import AppKit
import GestureCore
import SwiftUI

/// What a gesture does, as keycaps for a shortcut or a symbol and a name.
struct ActionLabel: View {
    let action: Action

    var body: some View {
        switch action {
        case .shortcut(let combo):
            KeyCaps(combo: combo)
        case .window(let move):
            HStack(spacing: 6) {
                WindowPicture(move: move)
                    .frame(width: 21, height: 14)
                Text(action.title)
            }
        case .open(let target):
            HStack(spacing: 6) {
                if let app = AppFinder.app(target) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable()
                        .frame(width: 18, height: 18)
                    Text("Open \(AppInfo.name(of: app))")
                } else {
                    Image(systemName: isMissing(target) ? "questionmark.app.dashed" : "arrow.up.right.square")
                        .foregroundStyle(.secondary)
                    Text(action.title)
                }
            }
            .help(isMissing(target) ? "It isn't on this Mac." : target)
        default:
            HStack(spacing: 6) {
                Image(systemName: action.symbol)
                    .foregroundStyle(.secondary)
                Text(action.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func isMissing(_ target: String) -> Bool {
        guard AppFinder.app(target) == nil else { return false }
        if target.contains("://") { return false }
        return !FileManager.default.fileExists(atPath: (target as NSString).expandingTildeInPath)
    }
}

extension Action {
    var symbol: String {
        guard case .system(let action) = self else { return kind.symbol }
        return action.symbol
    }
}

extension Action.Kind {
    var symbol: String {
        switch self {
        case .shortcut: return "keyboard"
        case .window: return "macwindow"
        case .system: return "switch.2"
        case .click: return "cursorarrow.click"
        case .open: return "arrow.up.right.square"
        case .type: return "character.cursor.ibeam"
        case .shell: return "terminal"
        case .appleScript: return "applescript"
        case .runShortcut: return "square.2.layers.3d"
        case .wait: return "clock"
        case .nothing: return "nosign"
        }
    }
}

struct KeyCaps: View {
    let combo: KeyCombo

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(combo.symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .padding(.horizontal, 5)
                    .frame(minWidth: 22, minHeight: 21)
                    .background {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(.primary.opacity(0.08))
                            .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(combo.text)
    }
}

/// A small screen with the part a window goes to filled in.
struct WindowPicture: View {
    let move: WindowMove

    var body: some View {
        if let area = move.area {
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
                let radius = size.height * 0.2
                context.stroke(Path(roundedRect: bounds, cornerRadius: radius), with: .color(.secondary.opacity(0.7)), lineWidth: 1)
                let inside = bounds.insetBy(dx: 2, dy: 2)
                let part = CGRect(
                    x: inside.minX + area.minX * inside.width, y: inside.minY + area.minY * inside.height,
                    width: area.width * inside.width, height: area.height * inside.height
                )
                context.fill(Path(roundedRect: part, cornerRadius: radius * 0.5), with: .color(.accentColor))
            }
            .accessibilityHidden(true)
        } else {
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
        }
    }

    private var symbol: String {
        switch move {
        case .center: return "rectangle.center.inset.filled"
        case .restore: return "arrow.uturn.backward"
        case .fullscreen: return "arrow.up.left.and.arrow.down.right"
        case .minimize: return "minus.rectangle"
        case .close: return "xmark.rectangle"
        case .nextDisplay: return "rectangle.righthalf.inset.filled.arrow.right"
        case .previousDisplay: return "rectangle.lefthalf.inset.filled.arrow.left"
        default: return "macwindow"
        }
    }
}

/// An app's name and icon by its bundle identifier.
struct AppInfo: Hashable, Identifiable {
    let id: String
    let name: String
    let path: String?

    init(bundleID: String) {
        id = bundleID
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        path = url?.path
        name = url.map(Self.name(of:)) ?? bundleID
    }

    init?(url: URL) {
        guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return nil }
        id = bundleID
        path = url.path
        name = Self.name(of: url)
    }

    static func name(of url: URL) -> String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    var icon: NSImage {
        let icon = path.map { NSWorkspace.shared.icon(forFile: $0) }
            ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        let sized = icon.copy() as? NSImage ?? icon
        sized.size = NSSize(width: 16, height: 16)
        return sized
    }

    /// The apps in the Dock now, by name.
    static var running: [AppInfo] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { $0.bundleURL.flatMap(AppInfo.init(url:)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Lets the user choose one of all apps.
    @MainActor
    static func choose() -> AppInfo? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Choose"
        guard panel.runModal() == .OK else { return nil }
        return panel.url.flatMap(AppInfo.init(url:))
    }
}
