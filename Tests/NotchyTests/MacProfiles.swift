import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

// Every kind of Mac Notchy supports, as plain data that any suite can sweep: `for mac in MacProfile.all { … }`.
//
// Geometry is in points at the display's default scaling, as NSScreen reports it (frame, safeAreaInsets.top, the
// camera gap between auxiliaryTopLeftArea and auxiliaryTopRightArea, and the menu bar). Notch numbers are approximate
// readings: what matters to Notchy is that a notch is about 185 pt wide and 32 pt tall at the default scaling and
// scales with it, so `scaled(_:)` derives every Displays setting from "Larger Text" (0.76) to "More Space" (1.19).
// Hardware facts the tests can't fake (a real Dynamic Island's animations, the physical camera housing) stay on the
// on-screen checklist in docs/test-coverage.md.

struct MacProfile: CustomStringConvertible, Sendable {
    enum OS: Int, CaseIterable, Sendable, Comparable {
        case sonoma = 14, sequoia = 15, tahoe = 26, v27 = 27
        static func < (a: OS, b: OS) -> Bool { a.rawValue < b.rawValue }
        /// Liquid Glass and Apple's on-device model need macOS 26.
        var hasLiquidGlass: Bool { self >= .tahoe }
        var hasFoundationModels: Bool { self >= .tahoe }
    }

    /// One screen as NSScreen describes it.
    struct Screen: Sendable {
        var name: String
        var frame: CGSize
        var builtIn: Bool
        var safeTop: CGFloat = 0
        var cameraWidth: CGFloat = 0
        var menuBar: CGFloat = 24
        var multiTouch = false
        var hasNotch: Bool { safeTop > 0 && cameraWidth > 0 }

        var display: DynamicIsland.Display {
            .init(builtIn: builtIn, multiTouch: multiTouch, safeTop: safeTop, cameraWidth: cameraWidth, menuBar: menuBar)
        }

        /// The same screen at another Displays setting: points per inch change, the physical notch doesn't.
        func scaled(_ factor: CGFloat) -> Screen {
            var s = self
            s.frame = CGSize(width: (frame.width * factor).rounded(), height: (frame.height * factor).rounded())
            s.safeTop = (safeTop * factor).rounded()
            s.cameraWidth = (cameraWidth * factor).rounded()
            s.menuBar = hasNotch ? s.safeTop : menuBar
            return s
        }
    }

    var name: String
    var model: String
    var os: OS
    var hasBattery: Bool
    /// Apple Intelligence can run here (Apple silicon, macOS 26+, a supported region and language, turned on).
    var appleIntelligence: Bool
    /// Screens in NSScreen.screens order; `main` is the one with keyboard focus.
    var screens: [Screen]
    var main: Int = 0

    var hasDynamicIsland: Bool { DynamicIsland.models.contains(model) }
    var description: String { "\(name) (\(model), macOS \(os.rawValue))" }

    // MARK: Screens

    static func notch(_ name: String, _ w: CGFloat, _ h: CGFloat, camera: CGFloat = 185) -> Screen {
        Screen(name: name, frame: CGSize(width: w, height: h), builtIn: true, safeTop: 32, cameraWidth: camera, menuBar: 32)
    }
    static func plainBuiltIn(_ name: String, _ w: CGFloat, _ h: CGFloat) -> Screen {
        Screen(name: name, frame: CGSize(width: w, height: h), builtIn: true, menuBar: 24)
    }
    static func external(_ name: String = "Studio Display", _ w: CGFloat = 2560, _ h: CGFloat = 1440, menuBar: CGFloat = 24) -> Screen {
        Screen(name: name, frame: CGSize(width: w, height: h), builtIn: false, menuBar: menuBar)
    }
    /// Apple's Dynamic Island panel: a touchscreen whose camera gap reports the closed pill (or only the lens).
    static func dynamicIslandPanel(_ name: String, _ w: CGFloat, _ h: CGFloat, camera: CGFloat = 59) -> Screen {
        Screen(name: name, frame: CGSize(width: w, height: h), builtIn: true, safeTop: 32, cameraWidth: camera, menuBar: 32, multiTouch: true)
    }

    /// Displays settings from "Larger Text" to "More Space" (the default is 1).
    static let scalings: [CGFloat] = [0.76, 0.88, 1, 1.09, 1.19]

    // MARK: The table

    static let laptops: [MacProfile] = [
        MacProfile(name: "MacBook Air 13\" (M1, no notch)", model: "MacBookAir10,1", os: .sonoma, hasBattery: true,
                   appleIntelligence: false, screens: [plainBuiltIn("Built-in", 1440, 900)]),
        MacProfile(name: "MacBook Pro 13\" (M2, no notch)", model: "Mac14,7", os: .sequoia, hasBattery: true,
                   appleIntelligence: false, screens: [plainBuiltIn("Built-in", 1440, 900)]),
        MacProfile(name: "MacBook Air 13\" (M2)", model: "Mac14,2", os: .sonoma, hasBattery: true,
                   appleIntelligence: false, screens: [notch("Built-in", 1470, 956, camera: 180)]),
        MacProfile(name: "MacBook Air 15\" (M3)", model: "Mac15,13", os: .sequoia, hasBattery: true,
                   appleIntelligence: false, screens: [notch("Built-in", 1710, 1112, camera: 180)]),
        MacProfile(name: "MacBook Air 13\" (M4)", model: "Mac16,12", os: .tahoe, hasBattery: true,
                   appleIntelligence: true, screens: [notch("Built-in", 1470, 956, camera: 180)]),
        MacProfile(name: "MacBook Pro 14\" (M3)", model: "Mac15,3", os: .tahoe, hasBattery: true,
                   appleIntelligence: false, screens: [notch("Built-in", 1512, 982)]), // Apple Intelligence off
        MacProfile(name: "MacBook Pro 16\" (M4 Max)", model: "Mac16,5", os: .v27, hasBattery: true,
                   appleIntelligence: true, screens: [notch("Built-in", 1728, 1117)]),
        MacProfile(name: "MacBook Pro 14\" (M5, notch)", model: "Mac17,2", os: .v27, hasBattery: true,
                   appleIntelligence: true, screens: [notch("Built-in", 1512, 982)]),
        MacProfile(name: "MacBook Pro 14\" (M5 Pro, Dynamic Island)", model: "Mac17,12", os: .v27, hasBattery: true,
                   appleIntelligence: true, screens: [dynamicIslandPanel("Built-in", 1512, 982)]),
        MacProfile(name: "MacBook Pro 16\" (M5 Max, Dynamic Island, lens only)", model: "Mac17,13", os: .v27, hasBattery: true,
                   appleIntelligence: true, screens: [dynamicIslandPanel("Built-in", 1728, 1117, camera: 20)]),
    ]

    static let desktops: [MacProfile] = [
        MacProfile(name: "Mac mini (M2)", model: "Mac14,3", os: .sonoma, hasBattery: false, appleIntelligence: false,
                   screens: [external("Dell U2720Q", 1920, 1080)]),
        MacProfile(name: "iMac 24\" (M4)", model: "Mac16,2", os: .tahoe, hasBattery: false, appleIntelligence: true,
                   screens: [plainBuiltIn("Built-in Retina", 2240, 1260)]),
        MacProfile(name: "Mac Studio (M4 Max), two displays", model: "Mac16,9", os: .v27, hasBattery: false, appleIntelligence: true,
                   screens: [external(), external("Pro Display XDR", 3008, 1692)], main: 1),
        MacProfile(name: "Mac Pro (M2 Ultra), auto-hidden menu bar", model: "Mac14,8", os: .sequoia, hasBattery: false,
                   appleIntelligence: false, screens: [external(menuBar: 0)]),
    ]

    /// Laptops with other displays: an external display as main, the notch screen listed second, clamshell.
    static let setups: [MacProfile] = {
        var out: [MacProfile] = []
        for mac in laptops {
            var docked = mac
            docked.name += ", external display is main"
            docked.screens = [external()] + mac.screens
            docked.main = 0
            out.append(docked)
            var clamshell = mac
            clamshell.name += ", lid closed"
            clamshell.screens = [external()]
            out.append(clamshell)
            var hidden = mac
            hidden.name += ", auto-hidden menu bar"
            hidden.screens = mac.screens.map { var s = $0; if !s.hasNotch { s.menuBar = 0 }; return s }
            out.append(hidden)
        }
        return out
    }()

    /// Every laptop at every Displays setting.
    static let scaled: [MacProfile] = laptops.flatMap { mac in
        scalings.filter { $0 != 1 }.map { f in
            var m = mac
            m.name += " at \(f)× scaling"
            m.screens = mac.screens.map { $0.scaled(f) }
            return m
        }
    }

    static let all: [MacProfile] = laptops + desktops + setups + scaled
}

@Suite("Every kind of Mac: where the island goes")
struct MacProfileSweepTests {
    /// The table covers what Notchy promises: notch and no-notch laptops, Dynamic Island Macs, desktops, every macOS.
    @Test func theTableCoversEveryKindOfMac() {
        let all = MacProfile.all
        #expect(all.contains { $0.hasDynamicIsland })
        #expect(all.contains { !$0.hasDynamicIsland && $0.screens.contains(where: \.hasNotch) })
        #expect(all.contains { !$0.screens.contains(where: \.builtIn) })
        #expect(all.contains { !$0.hasBattery } && all.contains { $0.hasBattery })
        #expect(Set(all.map(\.os)) == Set(MacProfile.OS.allCases))
        #expect(all.contains { $0.os.hasFoundationModels && !$0.appleIntelligence }) // Apple Intelligence off
        for mac in all { #expect(!mac.appleIntelligence || mac.os.hasFoundationModels, "\(mac)") }
    }

    /// On every Mac, setup and Displays setting: the island goes on the notch (or Apple's island) screen when there is
    /// one, wherever it is in the list; it takes the camera's size there; without a notch it's a small pill on the main
    /// screen no taller than the menu bar would be, and it never ends up zero-sized or wider than the screen.
    @Test func theIslandGoesWhereThisMacNeedsIt() throws {
        let defaults = throwawayDefaults()
        for mac in MacProfile.all {
            let p = try #require(DynamicIsland.placement(displays: mac.screens.map(\.display), mainIndex: mac.main,
                                                         model: mac.model, defaults: defaults), "\(mac)")
            let screen = mac.screens[p.index]
            let builtInWithCamera = mac.screens.firstIndex { $0.builtIn && $0.hasNotch }
            #expect(p.size.width > 0 && p.size.height > 0 && p.size.width < screen.frame.width, "\(mac): \(p.size)")
            if mac.hasDynamicIsland, let i = mac.screens.firstIndex(where: \.builtIn) {
                #expect(p.index == i && p.hasDynamicIsland && p.hasNotch, "\(mac)")
                #expect(p.size.width >= 40 && p.size.width <= DynamicIsland.maxIslandWidth && p.size.height >= 32, "\(mac): \(p.size)")
            } else if let i = builtInWithCamera {
                #expect(p.index == i && p.hasNotch && !p.hasDynamicIsland, "\(mac)")
                #expect(p.size == CGSize(width: screen.cameraWidth, height: screen.safeTop), "\(mac): \(p.size)")
            } else {
                #expect(!p.hasNotch && !p.hasDynamicIsland, "\(mac)")
                #expect(p.index == mac.main, "\(mac): on screen \(p.index), not the main one")
                #expect(p.size.height >= 24 && p.size.height <= 32, "\(mac): \(p.size.height) pt tall")
            }
        }
    }

    /// Settings → Features → Notch → Dynamic Island: Off on a Dynamic Island Mac gives the plain camera-notch layout,
    /// and On (for Macs Notchy doesn't recognize yet) applies only to a built-in screen: never to an external display.
    @Test func theDynamicIslandSettingOnlyAppliesWhereItCan() throws {
        for mode in ["off", "on"] {
            let defaults = throwawayDefaults()
            defaults.set(mode, forKey: "dynamicIsland")
            for mac in MacProfile.all {
                let p = try #require(DynamicIsland.placement(displays: mac.screens.map(\.display), mainIndex: mac.main,
                                                             model: mac.model, defaults: defaults))
                let hasBuiltIn = mac.screens.contains(where: \.builtIn)
                if mode == "off" { #expect(!p.hasDynamicIsland, "\(mac)") }
                if mode == "on" { #expect(p.hasDynamicIsland == hasBuiltIn, "\(mac)") }
            }
        }
    }
}
