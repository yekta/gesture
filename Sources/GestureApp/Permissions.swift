import AppKit
import ApplicationServices
import GestureCore

/// What macOS has to allow Gesture.
enum Permissions {
    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Puts Gesture in System Settings' list, with its switch off, and opens the list.
    @MainActor
    static func requestAccessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        open("Privacy_Accessibility")
    }

    @MainActor
    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    @MainActor
    static func openTrackpadSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
