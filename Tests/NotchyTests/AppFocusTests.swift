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

    /// The panel used to call `resignKey()`, which is only a notification hook and never gave the keyboard back.
    @Test func panelNoLongerCallsResignKeyDirectly() throws {
        let source = try String(contentsOf: Self.sources.appendingPathComponent("NotchWindowController.swift"), encoding: .utf8)
        #expect(!source.contains("panel.resignKey()"))
        #expect(source.contains("panel.orderOut(nil)"))
    }

    /// Every place that brings Notchy forward goes through `AppFocus`, which hands activation back afterwards.
    @Test func activationGoesThroughAppFocus() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.sources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "AppFocus.swift" }
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(!source.contains("NSApp.activate(ignoringOtherApps"), "\(file.lastPathComponent)")
        }
    }

    private static var sources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/NotchIsland")
    }
}
