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

    /// The island's panel must let go of the keyboard as soon as it closes or leaves a tab with a text field.
    static func panelDropsKey(wantsKey: Bool, panelIsKey: Bool) -> Bool { !wantsKey && panelIsKey }

    /// Quit and the other app-wide menu items only act while Notchy is the active app (Settings is in front). When only
    /// the island's panel has the keyboard, the menu bar still belongs to another app, so Command-Q meant for that app
    /// must not quit Notchy.
    static func appMenuItemsEnabled(notchyIsActive: Bool) -> Bool { notchyIsActive }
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
        })
        // Any of Notchy's windows closing (Settings, a file picker, the AirDrop window): once it's gone, give activation
        // back if nothing else of Notchy's is on screen.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.returnFocusIfIdle() } // after the window is actually gone
        })
        // Something brought Notchy forward but showed nothing (an island request that needs a foreground start, a
        // sharing service that opened another app): once it's had a moment, hand activation back. One check per
        // activation, no timer left running.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.activationGrace) { self?.returnFocusIfIdle() }
        })
        NSApp.mainMenu = makeMainMenu()
    }

    /// How long Notchy may stay active with nothing on screen before giving activation back.
    static let activationGrace: TimeInterval = 1.5

    // MARK: Settings

    /// Called before the Settings window is shown: become a regular app so the menu bar and shortcuts work.
    func settingsWillOpen() {
        settingsOpen = true
        applyPolicy()
    }

    /// Called when the Settings window closes: back to an accessory app, and activation back to the previous app.
    func settingsDidClose() {
        settingsOpen = false
        DispatchQueue.main.async { [weak self] in
            self?.applyPolicy()
            self?.returnFocusIfIdle()
        }
    }

    private func applyPolicy() {
        let policy = FocusRules.activationPolicy(settingsOpen: settingsOpen)
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    /// Brings Notchy forward for a window of its own (Settings, a file picker, a sharing window).
    func activate() {
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Handing back

    /// A window people can see and use: Settings, a file picker, a sharing window, or the island while you're typing in
    /// it. Not the idle island or menu bar items.
    private static func isUserWindow(_ w: NSWindow) -> Bool {
        guard w.isVisible else { return false }
        if w is NotchPanel { return w.isKeyWindow }
        return w.canBecomeKey && !String(describing: type(of: w)).contains("StatusBar")
    }

    func returnFocusIfIdle() {
        let action = FocusRules.handoff(
            notchyIsActive: NSApp.isActive,
            hasVisibleWindow: NSApp.windows.contains(where: Self.isUserWindow),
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
        appMenu.addItem(item("Settings…", #selector(showSettings), key: ",", target: self))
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
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"))
        window.addItem(item("Close", #selector(NSWindow.performClose(_:)), key: "w"))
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
        FocusRules.appMenuItemsEnabled(notchyIsActive: NSApp.isActive)
    }

    @objc private func showAbout() { openSettings?(.about) }
    @objc private func showSettings() { openSettings?(.tabs) }
    @objc private func quit() { NSApp.terminate(nil) }
}
