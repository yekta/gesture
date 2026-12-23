import GestureCore
import SwiftUI

struct MainView: View {
    static let size = NSSize(width: 560, height: 700)

    @Bindable var model: AppModel
    @State private var edited: EditedRule?

    var body: some View {
        Group {
            if !model.isWelcomed {
                WelcomeView(model: model)
            } else if model.page == .gestures {
                GestureList(model: model, edited: $edited)
            } else {
                SettingsView(model: model)
            }
        }
        .frame(minWidth: 480, idealWidth: Self.size.width, maxWidth: .infinity, minHeight: 480, idealHeight: Self.size.height, maxHeight: .infinity)
        .toolbar {
            if model.isWelcomed {
                ToolbarItem(placement: .navigation) {
                    Toggle("Gestures on", isOn: Binding(get: { model.config.enabled }, set: { isOn in model.update { $0.enabled = isOn } }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .help(model.config.enabled ? "Pause all gestures" : "Turn gestures back on")
                }
                ToolbarItem(placement: .principal) {
                    Picker("Page", selection: $model.page) {
                        Text("Gestures").tag(AppModel.Page.gestures)
                        Text("Settings").tag(AppModel.Page.settings)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Gesture", systemImage: "plus") {
                        model.page = .gestures
                        edited = EditedRule()
                    }
                    .keyboardShortcut("n")
                    .help("Add a gesture (⌘N)")
                }
            }
        }
        .sheet(item: $edited) { edited in
            GestureEditor(model: model, edited: edited)
        }
    }
}

/// What the editor starts from: a gesture there is, or a new one.
struct EditedRule: Identifiable {
    let id = UUID()
    var original: Rule?
}

/// The gestures by app, and in each by how many fingers they take.
private struct GestureList: View {
    let model: AppModel
    @Binding var edited: EditedRule?

    var body: some View {
        Form {
            Notices(model: model)
            if model.config.gestures.isEmpty {
                EmptyList(model: model, edited: $edited)
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.rules) { rule in
                        GestureRow(model: model, rule: rule) { edited = EditedRule(original: rule) }
                    }
                } header: {
                    HStack(spacing: 6) {
                        if let app = section.app {
                            Image(nsImage: app.icon)
                            Text("\(app.name), \(section.title)")
                        } else {
                            Text(section.title.prefix(1).uppercased() + section.title.dropFirst())
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .opacity(model.config.enabled ? 1 : 0.55)
        .animation(.default, value: model.config.enabled)
    }

    private struct ListSection: Identifiable {
        let app: AppInfo?
        let title: String
        let rules: [Rule]

        var id: String { (app?.id ?? "") + title }
    }

    /// Every app's first, then each app's own.
    private var sections: [ListSection] {
        let order = Dictionary(uniqueKeysWithValues: Gesture.all.enumerated().map { ($0.element, $0.offset) })
        let byApp = Dictionary(grouping: model.config.gestures, by: \.app)
        let apps = byApp.keys.compactMap { $0 }.map(AppInfo.init(bundleID:)).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return ([nil] + apps.map(Optional.some)).flatMap { app -> [ListSection] in
            let byFingers = Dictionary(grouping: byApp[app?.id] ?? [], by: \.gesture.fingers)
            return byFingers.keys.sorted().map { fingers in
                let rules = (byFingers[fingers] ?? []).sorted { (order[$0.gesture] ?? 0, $0.modifiers.count) < (order[$1.gesture] ?? 0, $1.modifiers.count) }
                return ListSection(app: app, title: "\(fingers) finger\(fingers == 1 ? "" : "s")", rules: rules)
            }
        }
    }
}

private struct GestureRow: View {
    let model: AppModel
    let rule: Rule
    let edit: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: edit) {
            HStack(spacing: 12) {
                TrackpadPicture(gesture: rule.gesture, isMoving: isHovered)
                    .frame(height: 34)
                HStack(spacing: 5) {
                    ForEach(Modifier.sorted(rule.modifiers), id: \.self) { modifier in
                        Text(modifier.symbol)
                            .foregroundStyle(.secondary)
                    }
                    Text(rule.gesture.shortName)
                }
                Spacer(minLength: 12)
                actions
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isHovered ? .secondary : .quaternary)
            }
            .opacity(rule.enabled ? 1 : 0.4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Edit…", action: edit)
            Button(rule.enabled ? "Turn Off" : "Turn On") {
                model.update { config in
                    var rule = rule
                    rule.enabled.toggle()
                    config.set(rule)
                }
            }
            Button("Try It") { model.run(rule.actions) }
            Divider()
            Button("Delete", role: .destructive) { model.update { $0.remove(rule.id) } }
        }
        .accessibilityLabel("\(rule.gesture.name): \(rule.title)")
    }

    private var actions: some View {
        HStack(spacing: 8) {
            ForEach(Array(rule.actions.prefix(2).enumerated()), id: \.offset) { index, action in
                if index > 0 {
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                ActionLabel(action: action)
            }
            if rule.actions.count > 2 {
                Text("+\(rule.actions.count - 2)")
                    .foregroundStyle(.secondary)
            }
            if rule.repeatEvery != nil {
                Image(systemName: "repeat")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Repeats while your fingers stay down")
            }
        }
    }
}

private struct EmptyList: View {
    let model: AppModel
    @Binding var edited: EditedRule?

    var body: some View {
        Section {
            VStack(spacing: 14) {
                TrackpadPicture(gesture: .swipe(3, .up), isMoving: true)
                    .frame(height: 84)
                VStack(spacing: 4) {
                    Text("No gestures yet")
                        .font(.title3.weight(.semibold))
                    Text("Pick something to do on the trackpad, and what your Mac does then.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                HStack {
                    Button("Use Suggested") {
                        model.update { config in Config.suggested.forEach { config.set($0) } }
                    }
                    Button("Add Gesture…") { edited = EditedRule() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }
}

/// What keeps gestures from working, each with the button that fixes it.
private struct Notices: View {
    let model: AppModel

    var body: some View {
        if !model.hasAccess {
            Notice(
                title: "Let Gesture press shortcuts and move windows",
                detail: AccessGuide.steps.joined(separator: " ") + " If it is there already, remove it with − first.",
                button: "Open System Settings", action: Permissions.requestAccessibility
            )
        }
        if model.isHeldByBetterTouchTool {
            Notice(
                title: "Waiting for BetterTouchTool to quit",
                detail: "Both would act on every gesture. Turn off its launch at login too, or it comes back.",
                button: "Quit BetterTouchTool", action: model.quitBetterTouchTool
            )
        }
        if model.hasAccess, model.needsFinderAccess, model.hasFinderAccess != true {
            Notice(
                title: "Allow Gesture to empty the Trash",
                detail: model.hasFinderAccess == nil ? "macOS asks once whether Gesture may control Finder. Click Allow." : "Turn on Finder under Gesture in the list that opens.",
                button: model.hasFinderAccess == nil ? "Allow…" : "Open System Settings", action: model.requestFinderAccess
            )
        }
        if !model.conflicts.isEmpty {
            Notice(
                title: "macOS uses some of these gestures too",
                detail: "Turn off \(names(model.conflicts)) under More Gestures, or both happen.",
                button: "Open Trackpad Settings", action: Permissions.openTrackpadSettings
            )
        }
        if let error = model.configError ?? model.actionError {
            Notice(title: "Something didn't work", detail: error, button: "Dismiss") { model.actionError = nil }
        }
        if let update = model.updater.available {
            Notice(
                title: "Gesture \(update.version) is available", detail: "You have \(Updater.currentVersion). It restarts once installed.",
                button: model.updater.isInstalling ? "Installing…" : "Install and Restart", symbol: "arrow.down.circle.fill", color: .accentColor
            ) { Task { await model.updater.install() } }
        }
    }

    private func names(_ conflicts: [SystemGesture]) -> String {
        Set(conflicts.map { "“\($0.name)”" }).sorted().formatted(.list(type: .and))
    }
}

private struct Notice: View {
    let title: String
    let detail: String
    let button: String
    var symbol = "exclamationmark.triangle.fill"
    var color = Color.orange
    let action: () -> Void

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .fontWeight(.medium)
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(button, action: action)
                    .fixedSize()
            }
        }
    }
}
