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
    static func openAutomation() {
        open("Privacy_Automation")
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

    /// Whether Gesture may ask Finder to empty the Trash. Nil when macOS hasn't asked the user yet.
    /// With `asks`, it asks, and this waits for the answer.
    static func finderAccess(asks: Bool) async -> Bool? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
                let status = AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, asks)
                switch status {
                case noErr: continuation.resume(returning: true)
                case OSStatus(errAEEventNotPermitted): continuation.resume(returning: false)
                default: continuation.resume(returning: nil)
                }
            }
        }
    }
}
