import AppKit
import GestureCore
import SwiftUI

/// Shows a shortcut, and takes a new one from the keyboard after a click.
struct ShortcutField: View {
    @Binding var combo: KeyCombo?
    @State private var recorder = ShortcutRecorder()

    var body: some View {
        Button {
            recorder.isRecording ? recorder.stop() : recorder.start { combo = $0 }
        } label: {
            Group {
                if recorder.isRecording {
                    Text("Press the keys…")
                        .foregroundStyle(.secondary)
                } else if let combo {
                    KeyCaps(combo: combo)
                } else {
                    Text("Click, then press the keys")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.primary.opacity(0.05))
                    .strokeBorder(recorder.isRecording ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)), lineWidth: recorder.isRecording ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Click to record another shortcut")
        .onAppear { if combo == nil { recorder.start { combo = $0 } } }
        .onDisappear { recorder.stop() }
    }
}

/// Reads one shortcut. An event tap gets the keys before macOS does, so that ⇧⌘4 can be recorded
/// without taking a screenshot.
@MainActor
@Observable
final class ShortcutRecorder {
    private(set) var isRecording = false
    @ObservationIgnored private var done: ((KeyCombo) -> Void)?
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var resigned: NSObjectProtocol?

    func start(_ done: @escaping (KeyCombo) -> Void) {
        stop()
        self.done = done
        isRecording = true
        resigned = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard type == .keyDown, let context else { return Unmanaged.passUnretained(event) }
            let recorder = Unmanaged<ShortcutRecorder>.fromOpaque(context).takeUnretainedValue()
            let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode)), flags = event.flags
            MainActor.assumeIsolated { recorder.record(code, flags) }
            return nil
        }
        tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        if let tap {
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        } else {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.record(event.keyCode, CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)))
                return nil
            }
        }
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resigned { NotificationCenter.default.removeObserver(resigned) }
        tap = nil
        source = nil
        monitor = nil
        resigned = nil
        done = nil
        isRecording = false
    }

    private func record(_ code: UInt16, _ flags: CGEventFlags) {
        var modifiers = Modifier.held(in: flags)
        // The arrow and function keys always say Fn is held.
        if (96...126).contains(code) { modifiers.remove(.fn) }
        let done = done
        stop()
        done?(KeyCombo(keyCode: code, modifiers: modifiers))
    }
}
