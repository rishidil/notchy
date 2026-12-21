import AppKit

/// The pure rules behind `AppFocus`, kept apart so they can be tested without AppKit side effects.
enum FocusRules {
    /// What to do once one of Notchy's windows has gone away.
    enum Handoff: Equatable {
        /// Leave activation alone: Notchy isn't active, or something of Notchy's is still on screen.
        case keep
        /// Give activation and the keyboard back to this app (the one used before Notchy).
        case returnTo(pid_t)
        /// No app to return to: step aside and let macOS pick the next app.
        case deactivate
    }

    /// Notchy is an accessory app: it has no Dock icon and its menus are only useful while one of its own windows is on
    /// screen. Being the active app with nothing to show leaves every menu in the menu bar dead and keystrokes going
    /// nowhere, so as soon as that happens, activation goes back to the app that had it before.
    static func handoff(notchyIsActive: Bool, hasVisibleWindow: Bool, hasModal: Bool,
                        previousApp: pid_t?, previousAppIsRunning: Bool) -> Handoff {
        guard notchyIsActive, !hasVisibleWindow, !hasModal else { return .keep }
        if let previousApp, previousAppIsRunning { return .returnTo(previousApp) }
        return .deactivate
    }

    /// Which app to return to later: any app the user switches to, except Notchy itself.
    static func remembers(activated pid: pid_t, ownPID: pid_t) -> Bool { pid != ownPID && pid > 0 }

    /// While Settings is open Notchy is a regular app (Dock icon, its own menu bar with Edit and Window menus), so the
    /// menu bar works and copy, paste and Command-W work in its text fields. Otherwise it stays out of the Dock.
    static func activationPolicy(settingsOpen: Bool) -> NSApplication.ActivationPolicy {
        settingsOpen ? .regular : .accessory
    }

    /// The tabs with a text field (To-Do's new item, the Agents composer, the AI tab's question box): the only ones the
    /// island's panel takes the keyboard for.
    static let textFieldTabs: Set<NotchTab> = [.todo, .agents, .claude]

    /// Whether the island's panel may take the keyboard: only while it's open on a tab with a text field, and never in
    /// a hidden render (website clips).
    static func panelWantsKey(expanded: Bool, tab: NotchTab, hiddenRender: Bool) -> Bool {
        expanded && textFieldTabs.contains(tab) && !hiddenRender
    }

    /// The island's panel must let go of the keyboard as soon as it closes or leaves a tab with a text field.
    static func panelDropsKey(wantsKey: Bool, panelIsKey: Bool) -> Bool { !wantsKey && panelIsKey }

    /// Quit and the other app-wide menu items only act while Notchy is the active app (Settings is in front). When only
    /// the island's panel has the keyboard, the menu bar still belongs to another app, so Command-Q meant for that app
    /// must not quit Notchy.
    static func appMenuItemsEnabled(notchyIsActive: Bool) -> Bool { notchyIsActive }

    /// Plain facts about one of Notchy's windows, so the classification below can be tested without AppKit.
    struct WindowFacts: Equatable {
        var isVisible = false
        var isMiniaturized = false
        var isNotchPanel = false
        var isKey = false
        var canBecomeKey = false
        var className = "NSWindow"
    }

    /// A window people use: Settings (even minimized in the Dock, so Command-Tab back to it isn't bounced away), a file
    /// picker, a sharing window, or the island while you're typing in it. Not the idle island or menu bar items.
    static func isUserWindow(_ w: WindowFacts) -> Bool {
        if w.isNotchPanel { return w.isVisible && w.isKey }
        guard w.isVisible || w.isMiniaturized else { return false }
        return w.canBecomeKey && !w.className.contains("StatusBar")
    }

    /// After the island let go of the keyboard: if one of Notchy's other windows (Settings, open behind another app)
    /// picked it up although Notchy isn't the active app, typing would go there instead of the app in front.
    static func keyboardStuckInNotchy(notchyIsActive: Bool, notchyHasKeyWindow: Bool) -> Bool {
        !notchyIsActive && notchyHasKeyWindow
    }

    /// Close and Minimize act on Notchy's own windows, never the borderless island.
    static func windowMenuItemsEnabled(keyWindowIsNotchPanel: Bool, hasKeyWindow: Bool) -> Bool {
        hasKeyWindow && !keyWindowIsNotchPanel
    }
}

/// The Settings window. While the island is handing the keyboard back it refuses to become key, so AppKit can't pass
/// the keyboard to it when Notchy isn't the app in front.
final class SettingsWindow: NSWindow {
    override var canBecomeKey: Bool { !AppFocus.shared.isDroppingKey && super.canBecomeKey }
}

/// Keeps Notchy from holding on to activation or the keyboard when it has nothing on screen.
///
/// Event-driven only: it listens for app switches and window closes, and never polls.
final class AppFocus: NSObject, NSMenuItemValidation {
    static let shared = AppFocus()

    /// The last app other than Notchy that was active: where activation goes back to.
    private var previousApp: NSRunningApplication?
    private var observers: [NSObjectProtocol] = []
    private var settingsOpen = false
    /// Bumped whenever another app becomes active, so a pending grace check from an older activation does nothing.
    private var activationGeneration = 0
    /// True only while the island's panel is letting go of the keyboard (see `SettingsWindow`).
    private(set) var isDroppingKey = false
    private var sharingDelegate: SharingDelegate?
    /// Opens Settings at a page (set by the app delegate, which owns the view model).
    var openSettings: ((SettingsPage) -> Void)?

    func start() {
        guard observers.isEmpty else { return }
        let own = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication,
           FocusRules.remembers(activated: front.processIdentifier, ownPID: own) {
            previousApp = front
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  FocusRules.remembers(activated: app.processIdentifier, ownPID: own) else { return }
            self?.previousApp = app
            self?.activationGeneration &+= 1 // another app is in front: cancel any pending grace hand-back
        })
        // Any of Notchy's windows closing (Settings, a file picker, the AirDrop window): once it's gone, give activation
        // back if nothing else of Notchy's is on screen.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.returnFocusIfIdle() } // after the window is actually gone
        })
        NSApp.mainMenu = makeMainMenu()
    }

    /// How long Notchy may stay active with nothing on screen, after an activation that shows nothing of its own.
    static let activationGrace: TimeInterval = 1.5

    // MARK: Settings

    /// Called when the Settings window closes: activation back to the previous app first, then back to an accessory
    /// app. (Switching policy first can deactivate Notchy and let macOS pick some other app.)
    func settingsDidClose() {
        settingsOpen = false
        DispatchQueue.main.async { [weak self] in // after the window is actually gone
            self?.returnFocusIfIdle()
            self?.applyPolicy()
        }
    }

    /// Returns true if the policy changed.
    @discardableResult
    private func applyPolicy() -> Bool {
        let policy = FocusRules.activationPolicy(settingsOpen: settingsOpen)
        guard NSApp.activationPolicy() != policy else { return false }
        NSApp.setActivationPolicy(policy)
        return true
    }

    /// Shows Settings in front with a working menu bar. Activating in the same run loop turn as the switch from
    /// accessory to regular is known to leave the menu bar unresponsive until you switch apps and back, because the
    /// Dock and menu bar haven't registered the new policy yet. Activating on the next turn avoids that, without the
    /// heavier workaround of bouncing activation through the Dock.
    func showSettings(_ window: NSWindow) {
        settingsOpen = true
        let changed = applyPolicy()
        window.makeKeyAndOrderFront(nil)
        if changed {
            DispatchQueue.main.async { [weak self] in self?.activate() }
        } else {
            activate()
        }
    }

    /// Brings Notchy forward for a window of its own (Settings, a file picker). The window's closing hands activation
    /// back. `handBackAfter`: the activation shows nothing of Notchy's (an island request that needs a foreground
    /// start), so hand back after that long unless another app has taken over meanwhile.
    func activate(handBackAfter grace: TimeInterval? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        guard let grace else { return }
        let generation = activationGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + grace) { [weak self] in
            guard let self, self.activationGeneration == generation else { return }
            self.returnFocusIfIdle()
        }
    }

    /// AirDrop and similar services whose window belongs to Notchy: activation is handed back when the service
    /// finishes or is cancelled, however long that takes. (Mail compose opens Mail, which activates itself, so it
    /// doesn't go through here.)
    func share(_ name: NSSharingService.Name, items: [Any]) {
        guard let service = NSSharingService(named: name) else { return }
        let delegate = SharingDelegate { [weak self] in
            self?.sharingDelegate = nil
            DispatchQueue.main.async { self?.returnFocusIfIdle() }
        }
        sharingDelegate = delegate
        service.delegate = delegate
        activate()
        service.perform(withItems: items)
    }

    // MARK: Handing back

    private static func facts(_ w: NSWindow) -> FocusRules.WindowFacts {
        .init(isVisible: w.isVisible, isMiniaturized: w.isMiniaturized, isNotchPanel: w is NotchPanel, isKey: w.isKeyWindow,
              canBecomeKey: w.canBecomeKey, className: String(describing: type(of: w)))
    }

    /// The island's panel let go of the keyboard (an invisible sink window took it and left the screen; see
    /// `KeyboardHandback`). Settings refuses to become key meanwhile, so nothing of Notchy's should hold the keyboard
    /// while another app is in front; if something still does, give it back to that app.
    func panelDroppingKey(_ drop: () -> Void) {
        isDroppingKey = true
        drop()
        isDroppingKey = false
        if FocusRules.keyboardStuckInNotchy(notchyIsActive: NSApp.isActive, notchyHasKeyWindow: NSApp.keyWindow != nil),
           let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            NSApp.yieldActivation(to: front)
            front.activate()
        }
        returnFocusIfIdle() // Notchy itself was active with nothing else on screen
    }

    func returnFocusIfIdle() {
        let action = FocusRules.handoff(
            notchyIsActive: NSApp.isActive,
            hasVisibleWindow: NSApp.windows.contains { FocusRules.isUserWindow(Self.facts($0)) },
            hasModal: NSApp.modalWindow != nil,
            previousApp: previousApp?.processIdentifier,
            previousAppIsRunning: previousApp.map { !$0.isTerminated } ?? false)
        switch action {
        case .keep:
            return
        case .returnTo:
            guard let app = previousApp else { return }
            NSApp.yieldActivation(to: app)
            app.activate()
        case .deactivate:
            NSApp.deactivate()
        }
    }

    // MARK: Main menu

    /// A standard menu bar: shown only while Notchy is active (Settings in front). Its Edit menu also gives the island's
    /// text fields copy, paste, select all and undo.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu(title: "Notchy")
        appMenu.addItem(item("About Notchy", #selector(showAbout), target: self))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings…", #selector(openSettingsFromMenu), key: ",", target: self))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Quit Notchy", #selector(quit), key: "q", target: self))
        add(appMenu, to: main)

        let edit = NSMenu(title: "Edit")
        edit.addItem(item("Undo", Selector(("undo:")), key: "z"))
        let redo = item("Redo", Selector(("redo:")), key: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), key: "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), key: "c"))
        edit.addItem(item("Paste", #selector(NSText.paste(_:)), key: "v"))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), key: "a"))
        add(edit, to: main)

        let window = NSMenu(title: "Window")
        window.addItem(item("Minimize", #selector(minimizeWindow), key: "m", target: self))
        window.addItem(item("Close", #selector(closeWindow), key: "w", target: self))
        add(window, to: main)
        NSApp.windowsMenu = window
        return main
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }

    private func add(_ menu: NSMenu, to main: NSMenu) {
        let holder = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        main.addItem(holder)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(closeWindow) || menuItem.action == #selector(minimizeWindow) {
            return FocusRules.windowMenuItemsEnabled(keyWindowIsNotchPanel: NSApp.keyWindow is NotchPanel,
                                                     hasKeyWindow: NSApp.keyWindow != nil)
        }
        return FocusRules.appMenuItemsEnabled(notchyIsActive: NSApp.isActive)
    }

    @objc private func closeWindow() {
        guard let w = NSApp.keyWindow, !(w is NotchPanel) else { return }
        w.performClose(nil)
    }

    @objc private func minimizeWindow() {
        guard let w = NSApp.keyWindow, !(w is NotchPanel) else { return }
        w.performMiniaturize(nil)
    }

    @objc private func showAbout() { openSettings?(.about) }
    @objc private func openSettingsFromMenu() { openSettings?(.tabs) }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Tells `AppFocus` when a sharing service is done, either way.
private final class SharingDelegate: NSObject, NSSharingServiceDelegate {
    private let finished: () -> Void
    init(finished: @escaping () -> Void) { self.finished = finished }
    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) { finished() }
    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) { finished() }
}
