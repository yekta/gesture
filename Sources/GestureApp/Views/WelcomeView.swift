import AppKit
import GestureCore
import SwiftUI

/// The first steps: what Gesture is, the access it needs, and which gestures to start with.
struct WelcomeView: View {
    let model: AppModel
    @State private var step = Step.hello
    @State private var start = Start.suggested
    @State private var quitsBetterTouchTool = true
    @State private var importError: String?

    private let found = BetterTouchToolImport.database.flatMap { try? BetterTouchToolImport(file: $0) }

    private enum Step: Int, CaseIterable {
        case hello, access, gestures, ready
    }

    private enum Start {
        case betterTouchTool, suggested, empty
    }

    init(model: AppModel) {
        self.model = model
        if found?.rules.isEmpty == false { _start = State(initialValue: .betterTouchTool) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case .hello: hello
                case .access: access
                case .gestures: gestures
                case .ready: ready
                }
            }
            .frame(maxWidth: 420, maxHeight: .infinity)
            .padding(.horizontal, 32)
            .transition(.blurReplace)
            footer
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth, value: step)
        .animation(.smooth, value: model.hasAccess)
    }

    // MARK: The steps

    private var hello: some View {
        VStack(spacing: 28) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            StepTitle(title: "Welcome to Gesture", detail: "Your trackpad can do much more than scroll.")
            HStack(spacing: 14) {
                ForEach([Gesture.swipe(3, .left), .tap(4), .restTap(2, .right)], id: \.self) { gesture in
                    TrackpadPicture(gesture: gesture, isMoving: true)
                        .frame(height: 62)
                }
            }
            Spacer()
        }
    }

    private var access: some View {
        VStack(spacing: 24) {
            Spacer()
            StepTitle(
                title: model.hasAccess ? "Gesture has access" : "Allow Accessibility access",
                detail: model.hasAccess ? "It can press shortcuts and move windows for you." : "macOS asks you to allow this before an app can press shortcuts and move windows for you."
            )
            AccessPicture(isOn: model.hasAccess)
            if !model.hasAccess {
                VStack(alignment: .leading, spacing: 10) {
                    Instruction(number: 1, text: "Click Open System Settings below.")
                    Instruction(number: 2, text: "Find Gesture in the list, and turn on its switch.")
                    Instruction(number: 3, text: "Come back here. Gesture notices by itself.")
                }
                Button("Open System Settings", action: Permissions.requestAccessibility)
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
    }

    private var gestures: some View {
        VStack(spacing: 22) {
            Spacer()
            if model.config.gestures.isEmpty {
                StepTitle(title: "Pick your first gestures", detail: "You can change every one of them later.")
                VStack(spacing: 10) {
                    if let found, !found.rules.isEmpty {
                        StartCard(
                            title: "Bring mine from BetterTouchTool", detail: "\(found.rules.count) trackpad gestures, as you set them up",
                            gestures: found.rules.prefix(3).map(\.gesture), isSelected: start == .betterTouchTool
                        ) { start = .betterTouchTool }
                    }
                    StartCard(
                        title: "Start with suggestions", detail: "Switch tabs, snap windows, middle click",
                        gestures: [.swipe(3, .right), .swipe(4, .up), .tap(3)], isSelected: start == .suggested
                    ) { start = .suggested }
                    StartCard(title: "Start empty", detail: "Add your own one by one", gestures: [], isSelected: start == .empty) { start = .empty }
                }
                if let importError {
                    Text(importError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            } else {
                StepTitle(title: "Your gestures are here", detail: "You have \(model.config.gestures.count) of them already.")
            }
            if model.isBetterTouchToolRunning {
                Toggle(isOn: $quitsBetterTouchTool) {
                    Text("Quit BetterTouchTool")
                    Text("Gesture waits while it runs, since both would act on every gesture.\(otherTriggers)")
                }
                .toggleStyle(.checkbox)
            }
            Spacer()
        }
    }

    /// What stops with BetterTouchTool.
    private var otherTriggers: String {
        guard let others = found?.others, others > 0 else { return "" }
        return " Its \(others) trigger\(others == 1 ? "" : "s") for the keyboard, a mouse and so on stop\(others == 1 ? "s" : "") with it."
    }

    private var ready: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(.green)
            StepTitle(title: "You're all set", detail: "Gesture lives in the menu bar. Click it there to change your gestures.")
            Form {
                Toggle("Open at login", isOn: Binding(get: { model.launchesAtLogin }, set: { model.setLaunchAtLogin($0) }))
                CommandLineRow(model: model)
                if !model.conflicts.isEmpty {
                    LabeledContent("macOS uses some of these gestures too") {
                        Button("Turn Them Off…", action: Permissions.openTrackpadSettings)
                    }
                }
                if model.needsFinderAccess, model.hasFinderAccess != true {
                    LabeledContent("Emptying the Trash needs your OK") {
                        Button("Allow…", action: model.requestFinderAccess)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            Text("Using an AI? Ask it to run **gesture help**, and tell it what you want.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: Moving on

    private var footer: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(Step.allCases, id: \.self) { each in
                    Circle()
                        .fill(each == step ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            HStack {
                if step != .hello {
                    Button("Back") { step = Step(rawValue: step.rawValue - 1) ?? .hello }
                }
                Spacer()
                if step == .access, !model.hasAccess {
                    Button("Later", action: advance)
                } else {
                    Button(step == .ready ? "Done" : "Continue", action: advance)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
        .padding(20)
    }

    private func advance() {
        if step == .gestures, !takeGestures() { return }
        guard let next = Step(rawValue: step.rawValue + 1) else {
            model.isWelcomed = true
            return
        }
        // Opening at login is what an app like this is for. The last step shows it, to turn off.
        if next == .ready, !model.launchesAtLogin { model.setLaunchAtLogin(true) }
        step = next
    }

    private func takeGestures() -> Bool {
        if quitsBetterTouchTool, model.isBetterTouchToolRunning { model.quitBetterTouchTool() }
        guard model.config.gestures.isEmpty else { return true }
        switch start {
        case .betterTouchTool: model.update { found?.add(to: &$0) }
        case .suggested: model.update { config in Config.suggested.forEach { config.set($0) } }
        case .empty: break
        }
        importError = model.configError
        return importError == nil
    }
}

private struct StepTitle: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.largeTitle.weight(.bold))
            Text(detail)
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Instruction: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.callout.weight(.semibold))
                .frame(width: 24, height: 24)
                .background(.tint.opacity(0.15), in: .circle)
            Text(text)
        }
    }
}

/// How Gesture's row looks in System Settings, with the switch to turn on.
private struct AccessPicture: View {
    let isOn: Bool
    @State private var isPointing = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
            Text("Gesture")
            Spacer()
            Toggle("Gesture", isOn: .constant(isOn || isPointing))
                .toggleStyle(.switch)
                .labelsHidden()
                .allowsHitTesting(false)
        }
        .padding(12)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.1)) }
        .accessibilityHidden(true)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.3))
                withAnimation { isPointing.toggle() }
            }
        }
    }
}

private struct StartCard: View {
    let title: String
    let detail: String
    let gestures: [Gesture]
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .fontWeight(.medium)
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(gestures, id: \.self) { TrackpadPicture(gesture: $0).frame(height: 22) }
                }
            }
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.primary.opacity(0.04))
                    .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.08)), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
