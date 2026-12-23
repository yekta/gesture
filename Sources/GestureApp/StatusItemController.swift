import AppKit
import GestureCore

/// The menu bar item and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let actions: AppActions
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(model: AppModel, actions: AppActions) {
        self.model = model
        self.actions = actions
        super.init()
        item.button?.image = GestureMark.image()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
    }

    func update() {
        item.button?.appearsDisabled = model.state != .working
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let problem {
            let row = NSMenuItem(title: problem, action: #selector(AppActions.showWindow), keyEquivalent: "")
            row.target = actions
            row.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(row)
            menu.addItem(.separator())
        }
        if let update = model.updater.available {
            let title = model.updater.isInstalling ? "Installing \(update.version)…" : "Install \(update.version) and Restart"
            let install = add(title, #selector(AppActions.installUpdate), to: menu)
            install.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
            install.isEnabled = !model.updater.isInstalling
            menu.addItem(.separator())
        }
        let enabled = add("Gestures On", #selector(AppActions.toggleEnabled), to: menu)
        enabled.state = model.config.enabled ? .on : .off
        menu.addItem(.separator())
        add("Gestures…", #selector(AppActions.showGestures), to: menu)
        add("Settings…", #selector(AppActions.showSettings), key: ",", to: menu)
        add("About Gesture", #selector(AppActions.showAbout), to: menu)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Gesture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private var problem: String? {
        switch model.state {
        case .needsAccessibility: return "Needs Accessibility Access…"
        case .waitingForBetterTouchTool: return "Waiting for BetterTouchTool to Quit…"
        case .noTrackpad: return "No Trackpad"
        case .working, .paused: return nil
        }
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = actions
        menu.addItem(item)
        return item
    }
}
