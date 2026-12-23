import AppKit
import GestureCore
import SwiftUI

/// What the menus do, shared by the menu bar item and the main menu.
@MainActor
final class AppActions: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    /// Gesture is in the Dock while its window is open.
    @objc func showWindow() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    private func makeWindow() -> NSWindow {
        let content = NSHostingController(rootView: MainView(model: model))
        content.sceneBridgingOptions = [.toolbars]
        content.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: content)
        window.title = "Gesture"
        window.titleVisibility = .hidden
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.setContentSize(MainView.size)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("Main")
        return window
    }

    @objc func showGestures() {
        model.page = .gestures
        showWindow()
    }

    @objc func showSettings() {
        model.page = .settings
        showWindow()
    }

    @objc func toggleEnabled() {
        model.update { $0.enabled.toggle() }
    }

    @objc func checkForUpdates() {
        Task { await model.updater.check() }
    }

    @objc func installUpdate() {
        Task { await model.updater.install() }
    }

    @objc func showAbout() {
        NSApp.activate()
        let link = NSAttributedString(
            string: "github.com/yekta/gesture",
            attributes: [.link: Updater.repository, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]
        )
        NSApp.orderFrontStandardAboutPanel(options: [.credits: link])
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private lazy var actions = AppActions(model: model)
    private lazy var control = ControlHandler(model: model, actions: actions)
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make(actions: actions)
        let statusItem = StatusItemController(model: model, actions: actions)
        self.statusItem = statusItem
        model.onChange = { [weak statusItem] in statusItem?.update() }
        model.start()
        control.start()
        statusItem.update()

        guard !model.isWelcomed || !model.hasAccess else { return }
        actions.showWindow()
    }

    /// Opening the app again, from Finder or Spotlight, shows its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        actions.showWindow()
        return false
    }
}

enum MainMenu {
    @MainActor
    static func make(actions: AppActions) -> NSMenu {
        let main = NSMenu()

        let app = NSMenu()
        app.addItem(item("About Gesture", #selector(AppActions.showAbout), target: actions))
        app.addItem(item("Check for Updates…", #selector(AppActions.checkForUpdates), target: actions))
        app.addItem(.separator())
        app.addItem(item("Settings…", #selector(AppActions.showSettings), key: ",", target: actions))
        app.addItem(.separator())
        app.addItem(item("Hide Gesture", #selector(NSApplication.hide(_:)), key: "h"))
        app.addItem(item("Quit Gesture", #selector(NSApplication.terminate(_:)), key: "q"))

        let edit = NSMenu(title: "Edit")
        edit.addItem(item("Undo", Selector(("undo:")), key: "z"))
        edit.addItem(item("Redo", Selector(("redo:")), key: "Z"))
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), key: "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), key: "c"))
        edit.addItem(item("Paste", #selector(NSText.paste(_:)), key: "v"))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), key: "a"))

        let window = NSMenu(title: "Window")
        window.addItem(item("Close", #selector(NSWindow.performClose(_:)), key: "w"))
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"))

        for (title, menu) in [("Gesture", app), ("Edit", edit), ("Window", window)] {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            main.addItem(holder)
        }
        NSApp.windowsMenu = window
        return main
    }

    private static func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }
}
