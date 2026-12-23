import AppKit
import GestureCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let model: AppModel
    @State private var importResult: String?

    var body: some View {
        Form {
            Section {
                Toggle("Gestures on", isOn: Binding(get: { model.config.enabled }, set: { isOn in model.update { $0.enabled = isOn } }))
                Toggle("Open at login", isOn: Binding(get: { model.launchesAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if let error = model.loginItemError {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Toggle(isOn: setting(\.showsGestures)) {
                    Text("Show what a gesture did")
                    Text("For a moment, at the bottom of the screen.")
                }
            }

            Section("Feel") {
                ValueSlider(title: "Swipe length", value: setting(\.swipeDistance), range: 6...40, step: 1) { "\(Int($0)) mm" }
                ValueSlider(title: "Longest tap", value: setting(\.tapTime), range: 0.15...0.6, step: 0.05) { milliseconds($0) }
                ValueSlider(title: "Double tap within", value: setting(\.doubleTapTime), range: 0.15...0.6, step: 0.05) { milliseconds($0) }
                ValueSlider(title: "Hold for", value: setting(\.holdTime), range: 0.2...1.5, step: 0.1) { milliseconds($0) }
            }

            Section {
                CommandLineRow(model: model)
            } header: {
                Text("Command line")
            } footer: {
                Text("Everything here works from the gesture command too, so you can ask an AI to set your gestures up. Tell it to run gesture help first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Your gestures") {
                LabeledContent("Bring gestures in") {
                    if let database = BetterTouchToolImport.database {
                        Button("From BetterTouchTool") { importGestures(from: database) }
                    }
                    Button("From a File…", action: chooseFile)
                }
                LabeledContent("Save them to a file") {
                    Button("Export…", action: export)
                }
                if let importResult {
                    Text(importResult)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                HStack {
                    Text("Version \(Updater.currentVersion)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Check for Updates") { Task { await model.updater.check() } }
                        .disabled(model.updater.isChecking || model.updater.isInstalling)
                    Button("Quit Gesture") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setting<Value>(_ path: WritableKeyPath<Settings, Value>) -> Binding<Value> {
        Binding(get: { model.config.settings[keyPath: path] }, set: { value in model.update { $0.settings[keyPath: path] = value } })
    }

    private func milliseconds(_ seconds: Double) -> String { "\(Int((seconds * 1000).rounded())) ms" }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.message = "Choose gestures exported from Gesture, or a preset exported from BetterTouchTool."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importGestures(from: url)
    }

    private func importGestures(from file: URL) {
        do {
            importResult = try model.importGestures(from: file)
        } catch {
            importResult = error.localizedDescription
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Gestures.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ConfigStore.encode(model.config).write(to: url)
            importResult = nil
        } catch {
            importResult = error.localizedDescription
        }
    }
}

/// Whether the `gesture` command is there, and the button that puts it there.
struct CommandLineRow: View {
    let model: AppModel

    var body: some View {
        switch model.commandLineTool {
        case .linked(let path):
            LabeledContent {
                Text(path)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } label: {
                Label { Text("The gesture command is installed") } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
        case .needsAdministrator:
            LabeledContent("The gesture command") {
                Button("Install…", action: model.linkCommandLineTool)
            }
        case .notInstalled:
            Text("Move Gesture to Applications and open it from there to install the gesture command.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 12) {
                Slider(value: Binding(get: { value }, set: { value = ($0 / step).rounded() * step }), in: range)
                    .labelsHidden()
                    .frame(width: 160)
                Text(format(value))
                    .monospacedDigit()
                    .frame(width: 56, alignment: .trailing)
            }
        }
    }
}
