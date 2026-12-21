import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("Look setting (Black or Liquid Glass)")
struct IslandLookTests {
    private func defaults() -> UserDefaults {
        let name = "NotchyTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func defaultsToBlackAndKeepsTheChoice() {
        let d = defaults()
        #expect(IslandLook.load(d, arguments: []) == .black)
        for look in IslandLook.allCases {
            d.set(look.rawValue, forKey: IslandLook.defaultsKey)
            #expect(IslandLook.load(d, arguments: []) == look)
        }
    }

    @Test func anUnknownSavedValueFallsBackToBlack() {
        let d = defaults()
        d.set("chrome", forKey: IslandLook.defaultsKey)
        #expect(IslandLook.load(d, arguments: []) == .black)
        d.set(1, forKey: IslandLook.defaultsKey)
        #expect(IslandLook.load(d, arguments: []) == .black)
    }

    @Test func demoModeIgnoresTheSavedChoiceAndUsesTheGlassFlag() {
        let d = defaults()
        d.set(IslandLook.glass.rawValue, forKey: IslandLook.defaultsKey)
        #expect(IslandLook.load(d, arguments: ["Notchy", "--demo"]) == .black)
        #expect(IslandLook.load(defaults(), arguments: ["Notchy", "--demo", "--glass"]) == .glass)
        // The flag means nothing outside demo mode.
        #expect(IslandLook.load(defaults(), arguments: ["Notchy", "--glass"]) == .black)
    }

    @Test func glassOnlyWhenChosenSupportedAndTransparencyAllowed() {
        #expect(IslandLook.glass.effective(glassAvailable: true, reduceTransparency: false) == .glass)
        #expect(IslandLook.glass.effective(glassAvailable: false, reduceTransparency: false) == .black)
        #expect(IslandLook.glass.effective(glassAvailable: true, reduceTransparency: true) == .black)
        for available in [true, false] {
            for reduce in [true, false] {
                #expect(IslandLook.black.effective(glassAvailable: available, reduceTransparency: reduce) == .black)
            }
        }
    }

    @Test func explainsWhyGlassIsOffInPlainWords() {
        #expect(IslandLook.unavailableNote(glassAvailable: true, reduceTransparency: false) == nil)
        #expect(IslandLook.unavailableNote(glassAvailable: false, reduceTransparency: false)?.contains("macOS 26") == true)
        let reduce = IslandLook.unavailableNote(glassAvailable: true, reduceTransparency: true)
        #expect(reduce?.contains("System Settings → Accessibility → Display") == true)
    }

    @Test func theCameraStripStaysSolidThenFades() {
        #expect(IslandLook.bandStops(band: 0) == nil)
        let stops = IslandLook.bandStops(band: 32, fade: 12)!
        #expect(abs(stops.solid - 32.0 / 44.0) < 0.0001)
        #expect(stops.clear == 1)
    }

    @Test func onlyGlassKeepsTheWindowActive() {
        #expect(IslandLook.keepsWindowActive(look: .glass, glassAvailable: true, reduceTransparency: false))
        #expect(!IslandLook.keepsWindowActive(look: .glass, glassAvailable: false, reduceTransparency: false))
        #expect(!IslandLook.keepsWindowActive(look: .glass, glassAvailable: true, reduceTransparency: true))
        #expect(!IslandLook.keepsWindowActive(look: .black, glassAvailable: true, reduceTransparency: false))
    }

    /// The panel answers AppKit's active-appearance question: always yes with glass, AppKit's own answer otherwise, so
    /// the Black look draws exactly as before. Fails when a new macOS renames the hooks the glass look relies on.
    @Test @MainActor func panelDrawsActiveOnlyWithGlass() {
        let selector = NotchPanel.activeAppearanceSelector
        #expect(class_getInstanceMethod(NSWindow.self, selector) != nil)
        #expect(class_getInstanceMethod(NSWindow.self, NotchPanel.keyStateRefreshSelector) != nil)
        let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        func active() -> Bool {
            typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
            return unsafeBitCast(panel.method(for: selector), to: Getter.self)(panel, selector)
        }
        #expect(active() == panel.inheritedActiveAppearance())
        panel.keepsActiveAppearance = true
        #expect(active())
        panel.keepsActiveAppearance = false
        #expect(active() == panel.inheritedActiveAppearance())
    }

    @Test func choicesAreNamedInPlainWordsWithBlackFirst() {
        #expect(IslandLook.allCases.map(\.title) == ["Black", "Liquid Glass"])
        #expect(IslandLook.allCases.first == .black)
    }
}
