import GestureCore
import SwiftUI

/// Makes a gesture, or changes one: what the fingers do, what happens then, and where.
struct GestureEditor: View {
    let model: AppModel
    let edited: EditedRule

    @Environment(\.dismiss) private var dismiss
    @State private var gesture: Gesture?
    @State private var steps: [Step]
    @State private var app: String?
    @State private var modifiers: Set<Modifier>
    @State private var enabled: Bool
    @State private var repeatEvery: Double?
    @State private var isPicking: Bool
    @State private var showsMore: Bool

    /// An action being put together, which may have no value yet.
    struct Step: Identifiable {
        let id = UUID()
        var kind: Action.Kind
        var action: Action?
    }

    init(model: AppModel, edited: EditedRule) {
        self.model = model
        self.edited = edited
        let rule = edited.original
        _gesture = State(initialValue: rule?.gesture)
        _steps = State(initialValue: rule?.actions.map { Step(kind: $0.kind, action: $0) } ?? [Step(kind: .shortcut)])
        _app = State(initialValue: rule?.app)
        _modifiers = State(initialValue: rule?.modifiers ?? [])
        _enabled = State(initialValue: rule?.enabled ?? true)
        _repeatEvery = State(initialValue: rule?.repeatEvery)
        _isPicking = State(initialValue: rule == nil)
        _showsMore = State(initialValue: rule.map { !$0.modifiers.isEmpty || $0.repeatEvery != nil } ?? false)
    }

    var body: some View {
        VStack(spacing: 0) {
            if isPicking {
                GesturePicker(model: model, selected: gesture) { picked in
                    gesture = picked
                    if !picked.canRepeat { repeatEvery = nil }
                    isPicking = false
                }
            } else if let gesture {
                form(gesture)
            }
            Divider()
            buttons
        }
        .frame(width: 500, height: 600)
    }

    private func form(_ gesture: Gesture) -> some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    TrackpadPicture(gesture: gesture, isMoving: true)
                        .frame(height: 110)
                    Text(gesture.name)
                        .font(.title3.weight(.semibold))
                    Button("Change…") { isPicking = true }
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            ForEach($steps) { $step in
                Section {
                    ActionEditor(step: $step)
                } header: {
                    HStack {
                        Text(step.id == steps.first?.id ? "Does this" : "Then this")
                        Spacer()
                        if steps.count > 1 {
                            Button("Remove", systemImage: "minus.circle.fill") { steps.removeAll { $0.id == step.id } }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .help("Remove this step")
                        }
                    }
                }
            }

            Section {
                AppPicker(app: $app)
                DisclosureGroup("More", isExpanded: $showsMore) {
                    LabeledContent("Only while holding") {
                        HStack(spacing: 4) {
                            ForEach(Modifier.allCases, id: \.self) { modifier in
                                Toggle(modifier.symbol, isOn: Binding(
                                    get: { modifiers.contains(modifier) },
                                    set: { isOn in if isOn { modifiers.insert(modifier) } else { modifiers.remove(modifier) } }
                                ))
                                .toggleStyle(.button)
                                .help(modifier.name)
                            }
                        }
                    }
                    if gesture.canRepeat {
                        Toggle("Repeat while your fingers stay down", isOn: Binding(
                            get: { repeatEvery != nil }, set: { repeatEvery = $0 ? 0.2 : nil }
                        ))
                        if let interval = repeatEvery {
                            LabeledContent("Every") {
                                HStack {
                                    Slider(value: Binding(get: { interval }, set: { repeatEvery = ($0 * 20).rounded() / 20 }), in: 0.05...1)
                                        .frame(width: 140)
                                    Text("\(interval.formatted(.number.precision(.fractionLength(2)))) s")
                                        .monospacedDigit()
                                        .frame(width: 50, alignment: .trailing)
                                }
                            }
                        }
                    }
                    Button("Add Another Step") { steps.append(Step(kind: .shortcut)) }
                    if edited.original != nil {
                        Toggle("Turned on", isOn: $enabled)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private var buttons: some View {
        HStack {
            if let original = edited.original {
                Button("Delete", role: .destructive) {
                    model.update { $0.remove(original.id) }
                    dismiss()
                }
            }
            Spacer()
            if let clash {
                Text("Replaces “\(clash.title)”")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(edited.original == nil ? "Add" : "Save", action: save)
                .keyboardShortcut(.defaultAction)
                .disabled(rule == nil)
        }
        .padding(16)
    }

    private var rule: Rule? {
        let actions = steps.compactMap(\.action)
        guard let gesture, !isPicking, actions.count == steps.count else { return nil }
        return Rule(gesture, app: app, modifiers: modifiers, actions: actions, enabled: enabled, repeatEvery: repeatEvery)
    }

    /// The gesture this one would take the place of.
    private var clash: Rule? {
        guard let rule, rule.id != edited.original?.id else { return nil }
        return model.config.gestures.first { $0.id == rule.id }
    }

    private func save() {
        guard let rule else { return }
        model.update { config in
            if let original = edited.original {
                config.replace(original.id, with: rule)
            } else {
                config.set(rule)
            }
        }
        dismiss()
    }
}

/// All gestures by how many fingers they take. One made on the trackpad picks itself.
private struct GesturePicker: View {
    let model: AppModel
    let selected: Gesture?
    let pick: (Gesture) -> Void
    @State private var fingers = 3

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text("What do your fingers do?")
                    .font(.title3.weight(.semibold))
                Text("Do it on the trackpad now, or pick it here.")
                    .foregroundStyle(.secondary)
            }
            Picker("Fingers", selection: $fingers) {
                ForEach(1...5, id: \.self) { count in
                    Text("\(count) finger\(count == 1 ? "" : "s")").tag(count)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(Gesture.gestures(fingers: fingers), id: \.self) { gesture in
                        GestureTile(gesture: gesture, isSelected: gesture == selected) { pick(gesture) }
                    }
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.automatic)
        }
        .padding([.horizontal, .top], 20)
        .onAppear {
            if let selected { fingers = selected.fingers }
            model.startPicking()
        }
        .onDisappear { model.isPicking = false }
        .onChange(of: model.pickedGesture) { _, gesture in
            guard let gesture else { return }
            pick(gesture)
        }
    }
}

private struct GestureTile: View {
    let gesture: Gesture
    let isSelected: Bool
    let pick: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 7) {
                TrackpadPicture(gesture: gesture, isMoving: isHovered)
                    .frame(height: 48)
                Text(gesture.shortName)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.horizontal, 6)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.08 : 0.035)))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(gesture.name)
    }
}

/// Everywhere, or one app.
private struct AppPicker: View {
    @Binding var app: String?

    var body: some View {
        LabeledContent("Works in") {
            Menu {
                Button("All apps") { app = nil }
                Divider()
                ForEach(AppInfo.running) { running in
                    Button { app = running.id } label: {
                        Label { Text(running.name) } icon: { Image(nsImage: running.icon) }
                    }
                }
                Divider()
                Button("Another App…") { if let chosen = AppInfo.choose() { app = chosen.id } }
            } label: {
                if let app {
                    let info = AppInfo(bundleID: app)
                    Label { Text(info.name) } icon: { Image(nsImage: info.icon) }
                        .labelStyle(.titleAndIcon)
                } else {
                    Text("All apps")
                }
            }
            .fixedSize()
        }
    }
}

private struct ActionEditor: View {
    @Binding var step: GestureEditor.Step

    var body: some View {
        Picker("Action", selection: Binding(get: { step.kind }, set: { kind in
            guard kind != step.kind else { return }
            step.kind = kind
            step.action = kind.usual
        })) {
            ForEach(Action.Kind.allCases, id: \.self) { kind in
                Label(kind.title, systemImage: kind.symbol).tag(kind)
            }
        }
        switch step.kind {
        case .shortcut:
            ShortcutField(combo: Binding(get: {
                guard case .shortcut(let combo)? = step.action else { return nil }
                return combo
            }, set: { step.action = $0.map(Action.shortcut) }))
        case .window:
            WindowMovePicker(move: Binding(get: {
                guard case .window(let move)? = step.action else { return .maximize }
                return move
            }, set: { step.action = .window($0) }))
        case .system:
            choice("Do", SystemAction.allCases, { if case .system(let action)? = step.action { action } else { nil } }, Action.system) {
                Label($0.title, systemImage: $0.symbol)
            }
        case .click:
            choice("Click", MouseClick.allCases, { if case .click(let click)? = step.action { click } else { nil } }, Action.click) {
                Text($0.title)
            }
        case .open:
            HStack {
                text("App, file or web address", prompt: "Safari, ~/Downloads or https://…")
                Menu("Choose", systemImage: "folder") {
                    ForEach(AppInfo.running) { app in
                        Button { step.action = .open(app.id) } label: {
                            Label { Text(app.name) } icon: { Image(nsImage: app.icon) }
                        }
                    }
                    Divider()
                    Button("Another App…") { if let app = AppInfo.choose() { step.action = .open(app.id) } }
                    Button("File or Folder…", action: chooseFile)
                }
                .labelStyle(.iconOnly)
                .fixedSize()
            }
        case .type: text("Text", prompt: "Text to type", isLong: true)
        case .shell: text("Command", prompt: "say hello", isLong: true, isCode: true)
        case .appleScript: text("Script", prompt: "tell application \"Music\" to playpause", isLong: true, isCode: true)
        case .runShortcut: text("Name", prompt: "The shortcut's name in the Shortcuts app")
        case .wait:
            LabeledContent("Seconds") {
                TextField("Seconds", value: Binding(get: {
                    guard case .wait(let seconds)? = step.action else { return 0.5 }
                    return seconds
                }, set: { step.action = .wait((0...60).clamp($0)) }), format: .number)
                    .labelsHidden()
                    .frame(width: 70)
            }
        case .nothing:
            Text("Turns this gesture off where it works, while other apps keep theirs.")
                .foregroundStyle(.secondary)
        }
    }

    private func choice<Choice: Hashable, Row: View>(
        _ title: String, _ choices: [Choice], _ chosen: @escaping () -> Choice?, _ make: @escaping (Choice) -> Action, @ViewBuilder row: @escaping (Choice) -> Row
    ) -> some View {
        Picker(title, selection: Binding(get: { chosen() ?? choices[0] }, set: { step.action = make($0) })) {
            ForEach(choices, id: \.self) { row($0).tag($0) }
        }
    }

    private func text(_ title: String, prompt: String, isLong: Bool = false, isCode: Bool = false) -> some View {
        TextField(title, text: Binding(
            get: { step.action?.value ?? "" },
            set: { step.action = try? Action(kind: step.kind, value: $0) }
        ), prompt: Text(prompt), axis: isLong ? .vertical : .horizontal)
            .labelsHidden()
            .lineLimit(isLong ? 2...6 : 1...1)
            .font(isCode ? .body.monospaced() : .body)
            .textFieldStyle(.roundedBorder)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        step.action = .open(url.path)
    }
}

private struct WindowMovePicker: View {
    @Binding var move: WindowMove

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(WindowMove.allCases, id: \.self) { choice in
                    Button { move = choice } label: {
                        WindowPicture(move: choice)
                            .frame(width: 34, height: choice.area == nil ? 17 : 23)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(choice == move ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.primary.opacity(0.04)))
                                    .strokeBorder(choice == move ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 1.5)
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(choice.title)
                    .accessibilityLabel(choice.title)
                }
            }
            Text(move.title)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private extension Action.Kind {
    var title: String {
        switch self {
        case .shortcut: return "Press a shortcut"
        case .window: return "Move the window"
        case .system: return "Control the Mac"
        case .click: return "Click the mouse"
        case .open: return "Open something"
        case .type: return "Type text"
        case .shell: return "Run a shell command"
        case .appleScript: return "Run an AppleScript"
        case .runShortcut: return "Run a Shortcut"
        case .wait: return "Wait"
        case .nothing: return "Do nothing"
        }
    }

    /// What it is before the user has chosen. Nil when there is nothing to start from.
    var usual: Action? {
        switch self {
        case .window: return .window(.maximize)
        case .system: return .system(.missionControl)
        case .click: return .click(.middle)
        case .wait: return .wait(0.5)
        case .nothing: return .nothing
        default: return nil
        }
    }
}
