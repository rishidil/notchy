import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

// Regression net for "every kind of Mac": a table of real Mac models, display scalings, display arrangements and macOS
// versions, fed through the same pure placement (`DynamicIsland.placement`) and the same view model the app uses.
// Each row is what AppKit reports for that Mac (screen frame, safe area, the camera housing between the auxiliary top
// areas, menu bar height). See CLAUDE.md, "Tests".

/// One screen as AppKit reports it.
struct ScreenFixture {
    var frame: CGRect
    var display: DynamicIsland.Display
}

/// One Mac setup: its model, its screens (the first is the primary, the one with the menu bar at the origin), the
/// screen with keyboard focus, and the macOS version.
struct MacFixture: CustomStringConvertible {
    var name: String
    var model: String
    var screens: [ScreenFixture]
    var mainIndex: Int?
    var os: Int
    /// Which screen the island must pick, and whether it has a notch or Apple's island there.
    var expectedIndex: Int
    var expectedNotch: Bool
    var expectedIsland: Bool

    var description: String { "\(name), macOS \(os)" }
    /// Liquid Glass needs macOS 26 (`IslandLook.glassAvailable`).
    var glassAvailable: Bool { os >= 26 }
}

enum MacTable {
    /// A notched built-in screen at a "looks like" size. The camera housing is a fixed number of pixels, so in points
    /// it grows as the scaling gives more space and shrinks for larger text. Measured on a 14" MacBook Pro at its
    /// default (185 × 32 pt); the other models and scalings are estimated from that, which is why the checks below are
    /// relations ("the closed island covers whatever notch the screen reports"), not fixed numbers.
    static func notched(width: CGFloat, height: CGFloat, defaultWidth: CGFloat, at origin: CGPoint = .zero) -> ScreenFixture {
        let scale = width / defaultWidth
        let safeTop = (32 * scale).rounded()
        return ScreenFixture(frame: CGRect(origin: origin, size: CGSize(width: width, height: height)),
                             display: .init(builtIn: true, safeTop: safeTop, cameraWidth: (185 * scale).rounded(),
                                            menuBar: max(safeTop, 24) + 5))
    }

    /// A Mac with Apple's Dynamic Island (measured on a 14" M5 Pro: 40 pt band, 59 pt pill, 45 pt menu bar). Some
    /// scalings report only the lens (24 pt) or nothing.
    static func island(width: CGFloat, height: CGFloat, cameraWidth: CGFloat = 59, touch: Bool = false,
                       at origin: CGPoint = .zero) -> ScreenFixture {
        ScreenFixture(frame: CGRect(origin: origin, size: CGSize(width: width, height: height)),
                      display: .init(builtIn: true, multiTouch: touch, safeTop: cameraWidth > 0 ? 40 : 0,
                                     cameraWidth: cameraWidth, menuBar: 45))
    }

    /// A screen without a notch: an external display, an iMac, or an older MacBook. `menuBar` is 0 when it hides itself.
    static func plain(_ width: CGFloat, _ height: CGFloat, builtIn: Bool = false, menuBar: CGFloat = 24,
                      at origin: CGPoint = .zero) -> ScreenFixture {
        ScreenFixture(frame: CGRect(origin: origin, size: CGSize(width: width, height: height)),
                      display: .init(builtIn: builtIn, menuBar: menuBar))
    }

    static let studio = plain(2560, 1440)

    /// Every setup, on every macOS it can run (Apple's island needs macOS 27; the M5 Pro ships with it).
    static var all: [MacFixture] {
        var rows: [MacFixture] = []
        func add(_ name: String, model: String, _ screens: [ScreenFixture], main: Int? = 0, index: Int, notch: Bool,
                 island: Bool = false, oses: [Int] = [14, 15, 26, 27]) {
            for os in oses {
                rows.append(MacFixture(name: name, model: model, screens: screens, mainIndex: main, os: os,
                                       expectedIndex: index, expectedNotch: notch, expectedIsland: island))
            }
        }
        // Notched MacBooks at every "looks like" size, from Larger Text to More Space.
        let notchedMacs: [(String, String, CGFloat, [CGSize])] = [
            ("MacBook Air 13\"", "Mac14,2", 1470, [.init(width: 1024, height: 665), .init(width: 1280, height: 832),
                                                   .init(width: 1470, height: 956), .init(width: 1710, height: 1112)]),
            ("MacBook Air 15\"", "Mac14,15", 1710, [.init(width: 1280, height: 832), .init(width: 1440, height: 935),
                                                    .init(width: 1710, height: 1112), .init(width: 1920, height: 1248)]),
            ("MacBook Pro 14\"", "Mac15,6", 1512, [.init(width: 1147, height: 745), .init(width: 1352, height: 878),
                                                   .init(width: 1512, height: 982), .init(width: 1800, height: 1169)]),
            ("MacBook Pro 16\"", "Mac15,7", 1728, [.init(width: 1312, height: 848), .init(width: 1496, height: 967),
                                                   .init(width: 1728, height: 1117), .init(width: 2056, height: 1329)]),
        ]
        for (name, model, defaultWidth, sizes) in notchedMacs {
            for s in sizes {
                add("\(name) at \(Int(s.width))×\(Int(s.height))", model: model,
                    [notched(width: s.width, height: s.height, defaultWidth: defaultWidth)], index: 0, notch: true)
            }
            // The laptop beside a bigger primary display (to its right, and below it), focus on either.
            let laptop = sizes[2]
            add("\(name) right of a Studio Display", model: model,
                [studio, notched(width: laptop.width, height: laptop.height, defaultWidth: defaultWidth, at: CGPoint(x: 2560, y: 0))],
                main: 0, index: 1, notch: true, oses: [15, 27])
            add("\(name) below a Studio Display, focus on the laptop", model: model,
                [studio, notched(width: laptop.width, height: laptop.height, defaultWidth: defaultWidth, at: CGPoint(x: 400, y: -laptop.height))],
                main: 1, index: 1, notch: true, oses: [14, 26])
            // The laptop is primary and an external display sits to its left, above it.
            add("\(name) with a 4K display to its upper left", model: model,
                [notched(width: laptop.width, height: laptop.height, defaultWidth: defaultWidth),
                 plain(1920, 1080, at: CGPoint(x: -1920, y: laptop.height - 200))],
                main: 1, index: 0, notch: true, oses: [15, 27])
            // Lid closed: only the external display is left.
            add("\(name) in clamshell on a Studio Display", model: model, [studio], index: 0, notch: false)
        }
        // Apple's Dynamic Island (macOS 27 only).
        // (The 16" frame is the one DynamicIslandTests measures against; More Space is the 14"'s 1800 pt width.)
        for (name, model, w, h, more) in [("MacBook Pro 14\" M5 Pro", "Mac17,13", 1512.0, 993.0, CGSize(width: 1800, height: 1182)),
                                          ("MacBook Pro 16\" M5 Max", "Mac17,11", 1736, 1133, CGSize(width: 2056, height: 1342))] {
            add("\(name)", model: model, [island(width: w, height: h)], index: 0, notch: true, island: true, oses: [27])
            add("\(name) at More Space (lens only)", model: model, [island(width: more.width, height: more.height, cameraWidth: 24)],
                index: 0, notch: true, island: true, oses: [27])
            add("\(name) reporting no camera area", model: model, [island(width: w, height: h, cameraWidth: 0)],
                index: 0, notch: true, island: true, oses: [27])
            add("\(name) beside a primary Studio Display", model: model,
                [studio, island(width: w, height: h, at: CGPoint(x: -w, y: 0))], main: 0, index: 1, notch: true, island: true,
                oses: [27])
            add("\(name) in clamshell", model: model, [studio], index: 0, notch: false, oses: [27])
        }
        // A future Mac with Apple's island that isn't in the model list yet: a built-in touchscreen with a camera band.
        add("Unlisted Mac with a touchscreen and a camera band", model: "Mac99,1", [island(width: 1512, height: 993, cameraWidth: 24, touch: true)],
            index: 0, notch: true, island: true, oses: [27])
        // The M5 MacBook Pros without Apple's island have a regular notch.
        add("MacBook Pro 14\" M5 (notch)", model: "Mac17,6", [notched(width: 1512, height: 982, defaultWidth: 1512)],
            index: 0, notch: true, oses: [26, 27])
        // No notch at all: older MacBooks, iMac, and desktops on external displays (with and without an auto-hidden
        // menu bar, and with two displays where the focused one isn't the primary).
        add("MacBook Air 13\" (2020)", model: "MacBookAir10,1", [plain(1440, 900, builtIn: true)], index: 0, notch: false)
        add("MacBook Pro 13\" (2022)", model: "Mac14,7", [plain(1440, 900, builtIn: true, menuBar: 0)], index: 0, notch: false)
        add("iMac 24\"", model: "Mac15,4", [plain(2240, 1260, builtIn: true)], index: 0, notch: false)
        add("Mac mini on a 1080p display", model: "Mac16,10", [plain(1920, 1080)], index: 0, notch: false)
        add("Mac mini on a small 1280×720 display", model: "Mac16,10", [plain(1280, 720)], index: 0, notch: false)
        add("Mac Studio on a Pro Display XDR", model: "Mac16,9", [plain(3008, 1692)], index: 0, notch: false)
        add("Mac Studio, two displays, focus on the second", model: "Mac16,9",
            [studio, plain(1920, 1080, at: CGPoint(x: 2560, y: 360))], main: 1, index: 1, notch: false)
        add("Mac Pro, display above the primary, auto-hidden menu bar", model: "Mac14,8",
            [plain(2560, 1440, menuBar: 0), plain(3008, 1692, at: CGPoint(x: -224, y: 1440))], main: 1, index: 1, notch: false)
        return rows
    }
}

@Suite("Regression net: every kind of Mac", .serialized)
struct MacModelInvariantTests {
    private func cleanDefaults() -> UserDefaults {
        let name = "NotchyTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// Every row picks the screen the island belongs on (the notch or Apple's island over the primary or the focused
    /// screen) and finds a notch or Apple's island exactly where there is one. (Apple's island rows run only on macOS 27:
    /// those Macs ship with it, so placement doesn't need the version.)
    @Test func everyMacPicksTheRightScreenAndShape() throws {
        let d = cleanDefaults()
        for mac in MacTable.all {
            let p = try #require(DynamicIsland.placement(displays: mac.screens.map(\.display), mainIndex: mac.mainIndex,
                                                         model: mac.model, defaults: d), "\(mac)")
            #expect(p.index == mac.expectedIndex, "[\(mac)] island on screen \(p.index + 1), not \(mac.expectedIndex + 1)")
            #expect(p.hasNotch == mac.expectedNotch, "[\(mac)] notch \(p.hasNotch)")
            #expect(p.hasDynamicIsland == mac.expectedIsland, "[\(mac)] Dynamic Island \(p.hasDynamicIsland)")
            let display = mac.screens[p.index].display
            if p.hasNotch && !p.hasDynamicIsland {
                // The closed island is the camera housing's size, so it hides it exactly at every scaling.
                #expect(p.size == CGSize(width: display.cameraWidth, height: display.safeTop), "[\(mac)] notch \(p.size)")
            }
            if !p.hasNotch {
                // The idle logo sits inside the menu bar (or a normal-height one when the menu bar hides itself).
                #expect(p.size.height <= max(display.menuBar, 24) && p.size.height <= 32 && p.size.height >= 24,
                        "[\(mac)] idle island \(p.size) for a \(display.menuBar) pt menu bar")
            }
            if p.hasDynamicIsland {
                #expect(p.size.height >= display.menuBar && p.size.width >= 59, "[\(mac)] band \(p.size) under Apple's pill")
            }
        }
    }

    /// Plugging and unplugging displays while running: the island follows the notch (or Apple's island) whenever the
    /// built-in screen is there, and moves to the focused screen when it isn't, whatever order the screens are listed in.
    @Test func plugAndUnplugKeepsTheIslandOnTheBuiltInScreen() throws {
        let d = cleanDefaults()
        for (model, builtIn) in [("Mac15,6", MacTable.notched(width: 1512, height: 982, defaultWidth: 1512)),
                                 ("Mac17,13", MacTable.island(width: 1512, height: 993))] {
            let tv = MacTable.plain(1920, 1080)
            let sequence: [[ScreenFixture]] = [[builtIn], [builtIn, MacTable.studio], [MacTable.studio, builtIn],
                                               [MacTable.studio, builtIn, tv], [MacTable.studio, tv], [tv], [builtIn]]
            for screens in sequence {
                // Focus on each screen, on none (AppKit has no main screen for a moment), and on one just unplugged.
                for main in screens.indices.map(Optional.some) + [nil, screens.count] {
                    let p = try #require(DynamicIsland.placement(displays: screens.map(\.display), mainIndex: main, model: model,
                                                                 defaults: d))
                    let builtInIndex = screens.firstIndex { $0.display.builtIn }
                    let focused = main.flatMap { screens.indices.contains($0) ? $0 : nil } ?? 0
                    let label = "[\(model) \(screens.count) screens, focus \(String(describing: main))]"
                    #expect(p.index == builtInIndex ?? focused, "\(label) screen \(p.index)")
                    #expect(p.hasNotch == (builtInIndex != nil), "\(label) notch \(p.hasNotch)")
                    #expect(p.hasDynamicIsland == (builtInIndex != nil && model == "Mac17,13"), "\(label) island \(p.hasDynamicIsland)")
                }
            }
        }
    }

    /// Liquid Glass falls back to black on macOS 14 and 15 (and with Reduce transparency), and then the panel keeps
    /// AppKit's own active-window answer. Settings says why in plain words.
    @Test func glassFallsBackToBlackBeforeTahoe() {
        for os in [14, 15, 26, 27] {
            let available = os >= 26
            for look in IslandLook.allCases {
                for reduce in [false, true] {
                    let effective = look.effective(glassAvailable: available, reduceTransparency: reduce)
                    #expect(effective == (look == .glass && available && !reduce ? .glass : .black), "[macOS \(os) \(look) \(reduce)]")
                    #expect(IslandLook.keepsWindowActive(look: look, glassAvailable: available, reduceTransparency: reduce)
                            == (effective == .glass))
                    let note = IslandLook.unavailableNote(glassAvailable: available, reduceTransparency: reduce)
                    #expect((note == nil) == (available && !reduce), "[macOS \(os) reduce \(reduce)] note \(String(describing: note))")
                }
            }
        }
    }

    /// The closed and open states each Mac goes through (the demo journey's states, without the spring replay).
    static var states: [String] {
        IslandSweep.closedStates.flatMap { [$0, "idle"] } + ["home", "tab-claude", "claude", "calendar-month", "home-custom", "idle"]
            + IslandSweep.tabStates + ["idle"]
    }

    /// A view model laid out the way `NotchWindowController.layout` lays it out on this Mac.
    @MainActor static func model(_ mac: MacFixture, placement p: DynamicIsland.Placement, size: NotchSize, look: IslandLook) -> NotchViewModel {
        let vm = NotchViewModel(hasDynamicIsland: p.hasDynamicIsland, isolatedForTests: true)
        DemoData.apply(to: vm)
        vm.hasNotch = p.hasNotch
        vm.notchSize = p.size
        vm.demoSetIslandLook(look.effective(glassAvailable: mac.glassAvailable, reduceTransparency: false))
        if p.hasDynamicIsland {
            vm.measureIsland = { [weak vm] in
                guard let vm else { return nil }
                return DynamicIsland.simulatedMeasurement(cutout: vm.notchSize.width, bandHeight: vm.notchSize.height,
                                                          musicPlaying: vm.music.isPlaying && vm.music.hasTrack, expanded: false)
            }
        } else {
            vm.measureIsland = { nil }
        }
        if size != .large {
            var minimal = MinimalConfig()
            minimal.size = size
            for kind in NotchActivityKind.choices { minimal.set(kind, on: true, for: size, largeTabs: Set(vm.largeNotchTabs)) }
            vm.minimal = minimal
            vm.demoSetSize(size)
        }
        IslandSweep.measure(vm)
        return vm
    }

    /// On every Mac in the table, at every size, in every state: the window Notchy asks for stays on the island's own
    /// screen (never reaching onto a display beside, above or below it), with its top edge on that screen's top and its
    /// center on that screen's center; the island fits in the window and on the screen; a notch is always covered by
    /// the closed island (the camera housing never peeks out beside it); and on a Mac without a notch the closed island
    /// keeps out of the menu bar's way (one line under it at most, never wider than half the screen).
    @Test @MainActor func theIslandFitsItsScreenOnEveryMac() async throws {
        let d = cleanDefaults()
        var failures: [String] = []
        func fail(_ s: String) { if failures.count < 25 { failures.append(s) } }
        // The layout doesn't depend on the macOS version (only the look does, checked above): each setup once, on the
        // newest macOS it runs, in both looks beside Apple's island.
        let rows = MacTable.all
        for mac in rows where mac.os == rows.filter({ $0.name == mac.name }).map(\.os).max() {
            let p = try #require(DynamicIsland.placement(displays: mac.screens.map(\.display), mainIndex: mac.mainIndex,
                                                         model: mac.model, defaults: d))
            let screen = mac.screens[p.index].frame
            for size in NotchSize.allCases {
                for look in (p.hasDynamicIsland ? IslandLook.allCases : [.black]) { // the notch in both looks: IslandConfig.all
                    try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
                    let vm = Self.model(mac, placement: p, size: size, look: look)
                    defer { vm.timer.cancel(); vm.voice.cancel(); vm.dismissTransient(); vm.collapse() }
                    let label = "\(mac) \(size.rawValue) \(look.rawValue)"
                    for state in Self.states {
                        IslandSweep.show(state, on: vm)
                        let window: CGRect
                        if p.hasDynamicIsland {
                            window = vm.islandWindowFrame(screenFrame: screen)
                        } else {
                            window = CGRect(x: screen.midX - NotchViewModel.canvasWidth / 2, y: screen.maxY - vm.canvasHeight,
                                            width: NotchViewModel.canvasWidth, height: vm.canvasHeight)
                        }
                        let island = NotchViewModel.islandRect(in: window, shape: vm.shapeSize, offsetX: vm.bodyOffsetX,
                                                               offsetY: vm.panelOffsetY)
                        if !screen.insetBy(dx: -0.5, dy: -0.5).contains(window) {
                            fail("[\(label)] \(state): window \(window) leaves its screen \(screen)")
                        }
                        if window.maxY != screen.maxY || abs(window.midX - screen.midX) > 0.5 {
                            fail("[\(label)] \(state): window \(window) not at the top center of \(screen)")
                        }
                        guard !vm.isHiddenIdle else { continue }
                        if !window.insetBy(dx: -0.5, dy: -0.5).contains(island) {
                            fail("[\(label)] \(state): island \(island) outside its window \(window)")
                        }
                        if !vm.isExpanded && p.hasNotch && !p.hasDynamicIsland
                            && (island.width < p.size.width || vm.shapeSize.height < p.size.height
                                || island.minX > screen.midX - p.size.width / 2 + 0.5 || island.maxX < screen.midX + p.size.width / 2 - 0.5) {
                            fail("[\(label)] \(state): closed island \(island) doesn't cover the \(p.size) notch")
                        }
                        if !vm.isExpanded && !p.hasNotch {
                            if vm.shapeSize.width > screen.width / 2 { fail("[\(label)] \(state): closed island \(vm.shapeSize) too wide") }
                            if vm.activity == .none && vm.shapeSize.height > p.size.height {
                                fail("[\(label)] \(state): idle island \(vm.shapeSize) taller than the menu bar strip \(p.size)")
                            }
                        }
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.count) failures: \(failures)")
    }
}
