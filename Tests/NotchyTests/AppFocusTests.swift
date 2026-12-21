import AppKit
import Testing
@testable import NotchIsland

/// Notchy must never stay the active app with nothing on screen (every menu in the menu bar goes dead and typing goes
/// nowhere), and the island's panel must let go of the keyboard when it closes.
@Suite("Menu bar and keyboard focus")
struct AppFocusTests {
    @Test func settingsClosedHandsActivationBackToThePreviousApp() {
        #expect(FocusRules.handoff(notchyIsActive: true, hasVisibleWindow: false, hasModal: false,
                                   previousApp: 4242, previousAppIsRunning: true) == .returnTo(4242))
    }

    @Test func aQuitPreviousAppMeansStepAsideInstead() {
        #expect(FocusRules.handoff(notchyIsActive: true, hasVisibleWindow: false, hasModal: false,
                                   previousApp: 4242, previousAppIsRunning: false) == .deactivate)
        #expect(FocusRules.handoff(notchyIsActive: true, hasVisibleWindow: false, hasModal: false,
                                   previousApp: nil, previousAppIsRunning: false) == .deactivate)
    }

    @Test func keepsActivationWhileSomethingOfNotchysIsOnScreen() {
        // Settings still open, or a file picker / AirDrop window, or typing in the island.
        #expect(FocusRules.handoff(notchyIsActive: true, hasVisibleWindow: true, hasModal: false,
                                   previousApp: 4242, previousAppIsRunning: true) == .keep)
        // A modal file picker running from Settings.
        #expect(FocusRules.handoff(notchyIsActive: true, hasVisibleWindow: false, hasModal: true,
                                   previousApp: 4242, previousAppIsRunning: true) == .keep)
    }

    @Test func neverTakesActivationWhenNotchyIsNotActive() {
        // The usual case: the island is a non-activating panel, and another app owns the menu bar.
        #expect(FocusRules.handoff(notchyIsActive: false, hasVisibleWindow: false, hasModal: false,
                                   previousApp: 4242, previousAppIsRunning: true) == .keep)
    }

    @Test func remembersOtherAppsButNeverItself() {
        #expect(FocusRules.remembers(activated: 4242, ownPID: 100))
        #expect(!FocusRules.remembers(activated: 100, ownPID: 100))
        #expect(!FocusRules.remembers(activated: 0, ownPID: 100))
    }

    @Test func regularAppOnlyWhileSettingsIsOpen() {
        #expect(FocusRules.activationPolicy(settingsOpen: true) == .regular)
        #expect(FocusRules.activationPolicy(settingsOpen: false) == .accessory)
    }

    @Test func panelLetsGoOfTheKeyboardWhenItNoLongerWantsIt() {
        #expect(FocusRules.panelDropsKey(wantsKey: false, panelIsKey: true))
        #expect(!FocusRules.panelDropsKey(wantsKey: true, panelIsKey: true))
        #expect(!FocusRules.panelDropsKey(wantsKey: false, panelIsKey: false))
    }

    @Test func quitOnlyActsWhileNotchyIsInFront() {
        // Typing in the island leaves another app's menu bar up: Command-Q there must not quit Notchy.
        #expect(!FocusRules.appMenuItemsEnabled(notchyIsActive: false))
        #expect(FocusRules.appMenuItemsEnabled(notchyIsActive: true))
    }

    @Test func settingsCountsEvenWhenMinimized() {
        // Command-Tab back to Notchy with Settings in the Dock must not bounce activation away.
        let minimized = FocusRules.WindowFacts(isVisible: false, isMiniaturized: true, canBecomeKey: true)
        #expect(FocusRules.isUserWindow(minimized))
        let open = FocusRules.WindowFacts(isVisible: true, canBecomeKey: true)
        #expect(FocusRules.isUserWindow(open))
        let closed = FocusRules.WindowFacts(isVisible: false, isMiniaturized: false, canBecomeKey: true)
        #expect(!FocusRules.isUserWindow(closed))
    }

    @Test func theIslandOnlyCountsWhileYoureTypingInIt() {
        #expect(!FocusRules.isUserWindow(.init(isVisible: true, isNotchPanel: true, isKey: false, canBecomeKey: false)))
        #expect(FocusRules.isUserWindow(.init(isVisible: true, isNotchPanel: true, isKey: true, canBecomeKey: true)))
        // Ordered out for a moment while handing the keyboard back.
        #expect(!FocusRules.isUserWindow(.init(isVisible: false, isMiniaturized: false, isNotchPanel: true, isKey: true)))
    }

    @Test func menuBarItemsAndTooltipsDontCount() {
        #expect(!FocusRules.isUserWindow(.init(isVisible: true, canBecomeKey: true, className: "NSStatusBarWindow")))
        #expect(!FocusRules.isUserWindow(.init(isVisible: true, canBecomeKey: false, className: "NSToolTipPanel")))
        #expect(FocusRules.isUserWindow(.init(isVisible: true, canBecomeKey: true, className: "NSOpenPanel")))
    }

    @Test func keyboardStuckInSettingsBehindAnotherAppIsGivenBack() {
        #expect(FocusRules.keyboardStuckInNotchy(notchyIsActive: false, notchyHasKeyWindow: true))
        #expect(!FocusRules.keyboardStuckInNotchy(notchyIsActive: true, notchyHasKeyWindow: true)) // Settings in front
        #expect(!FocusRules.keyboardStuckInNotchy(notchyIsActive: false, notchyHasKeyWindow: false))
    }

    @Test func closeAndMinimizeNeverActOnTheIsland() {
        #expect(!FocusRules.windowMenuItemsEnabled(keyWindowIsNotchPanel: true, hasKeyWindow: true))
        #expect(FocusRules.windowMenuItemsEnabled(keyWindowIsNotchPanel: false, hasKeyWindow: true))
        #expect(!FocusRules.windowMenuItemsEnabled(keyWindowIsNotchPanel: false, hasKeyWindow: false))
    }

    /// Every place that brings Notchy forward goes through `AppFocus`, which hands activation back afterwards.
    @Test func activationGoesThroughAppFocus() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.sources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "AppFocus.swift" }
        #expect(!files.isEmpty)
        let forbidden = ["NSApp.activate(", "NSApplication.shared.activate(", "NSRunningApplication.current.activate("]
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for call in forbidden {
                #expect(!source.contains(call), "\(file.lastPathComponent) calls \(call)")
            }
        }
    }

    private static var sources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/NotchIsland")
    }
}
