import AppKit
import GestureCore
import SwiftUI

/// Says for a moment, at the bottom of the screen, what a gesture did.
@MainActor
final class HUD {
    private var panel: NSPanel?
    private var hiding: Task<Void, Never>?

    func show(_ rule: Rule) {
        let content = NSHostingView(rootView: HUDView(rule: rule))
        let size = content.fittingSize
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView = content
        let screen = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 60, width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        return panel
    }
}

private struct HUDView: View {
    let rule: Rule

    var body: some View {
        HStack(spacing: 12) {
            TrackpadPicture(gesture: rule.gesture)
                .frame(height: 30)
            ForEach(Array(rule.actions.enumerated()), id: \.offset) { _, action in
                ActionLabel(action: action)
                    .frame(maxWidth: 260)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(.primary.opacity(0.1)) }
        .padding(12)
        .fixedSize()
    }
}
