import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

// Regression net for what the closed island shows when things happen at the same moment: every pop-up on top of every
// live activity, at every size, with and without Apple's Dynamic Island, and with each of Notchy's Live Activities in
// Apple's island (or on its way there). See CLAUDE.md, "Tests", and `RegressionInvariantTests` for the shared fixtures.

/// Every pop-up Notchy can raise, with the tab and kind its real caller passes.
enum PopUpFixture {
    static let airPods = BluetoothService.makeDevice(id: "a1", name: "AirPods Pro", isConnected: true, major: 0x04, minor: 0x06,
                                                     isAppleVendor: true)
    static let beatsPill = BluetoothService.makeDevice(id: "a2", name: "Beats Pill", isConnected: true, major: 0x04, minor: 0x05,
                                                       isAppleVendor: true)
    static let otherHeadphones = BluetoothService.makeDevice(id: "a3", name: "WH-1000XM5", isConnected: true, major: 0x04,
                                                             minor: 0x06, isAppleVendor: false)
    static let keyboard = BluetoothService.makeDevice(id: "a4", name: "Magic Keyboard", isConnected: true, major: 0x05,
                                                      minor: 0x10, isAppleVendor: true)
    static let unknownMaker = BluetoothService.makeDevice(id: "a5", name: "AirPods", isConnected: true, major: 0, minor: 0)

    struct PopUp: CustomStringConvertible {
        var name: String
        var transient: Transient
        var tab: NotchTab?
        var kind: NotchActivityKind?
        var description: String { name }
    }

    static let all: [PopUp] = [
        .init(name: "volume", transient: .hud(.volume)),
        .init(name: "brightness", transient: .hud(.brightness)),
        .init(name: "charger", transient: .battery),
        .init(name: "notification", transient: .notification(DemoData.messageItem)),
        .init(name: "timer done", transient: .timerDone),
        .init(name: "AirPods", transient: .device(airPods)),
        .init(name: "Beats speaker", transient: .device(beatsPill)),
        .init(name: "other headphones", transient: .device(otherHeadphones)),
        .init(name: "keyboard", transient: .device(keyboard)),
        .init(name: "unknown maker", transient: .device(unknownMaker)),
        .init(name: "low battery", transient: .toast(symbol: "battery.25percent", text: "Battery at 20% · Turn on Low Power Mode",
                                                     tint: .orange), kind: .battery),
        .init(name: "agent needs you", transient: .toast(symbol: "hand.raised.fill", text: "Agent needs you · Migrate", tint: .orange),
              tab: .agents),
        .init(name: "agent finished", transient: .toast(symbol: "checkmark.circle.fill", text: "Agent finished · Rate limits",
                                                        tint: .green), tab: .agents),
        .init(name: "answer", transient: NotchViewModel.answerToast(onDevice: true, firstLine: "Fort Mason on the 8th"),
              tab: .claude, kind: NotchViewModel.answerPopUpKind),
        .init(name: "score", transient: .toast(symbol: "hockey.puck.fill", text: "BOS 3 – 2 NYR", tint: .white), tab: .sports),
        .init(name: "update", transient: .toast(symbol: "arrow.down.circle.fill", text: "Notchy 1.35 is ready", tint: .white),
              kind: .updates),
        .init(name: "feedback", transient: .toast(symbol: "checkmark", text: "Copied", tint: .white)),
    ]
}

/// What the closed island can show, mapped back to the line in `IslandOwnership` that decides it.
func ownershipItems(of activity: LiveActivity) -> [IslandOwnership.Item] {
    switch activity {
    case .none: return []
    case .music: return [.music]
    case .battery: return [.battery]
    case .event: return [.meetingSoon]
    case .timer: return [.timer]
    case .timerDone: return [.timerDone]
    case .hud(let kind): return [kind == .volume ? .volumeHUD : .brightnessHUD]
    case .notification: return [.notification]
    case .device(let d): return [IslandOwnership.item(for: d)]
    case .toast: return [.otherPopUp]
    case .agents(_, let waiting): return [waiting > 0 ? .agentsNeedYou : .agentsRunning]
    case .claude: return [.aiWorking]
    case .listening: return [.voice]
    case .sports: return [.sports]
    }
}

@Suite("Regression net: pop-ups on top of every live activity")
struct PopUpOverActivityInvariantTests {
    /// Everything Apple's island might be showing for Notchy: nothing, or each Live Activity accepted or on its way.
    static let natives: [IslandOwnership.Native] = [.init()]
        + [IslandStatus.Destination.timer, .claude, .agents].flatMap { [IslandOwnership.Native(live: $0), .init(pending: $0)] }

    /// Every combination of what's going on at once (8 flags: voice, timer, agents waiting, agents running, the AI
    /// answering, a live game, music, a meeting in 5 minutes).
    static var ongoing: [NotchViewModel.ActivityInputs] {
        (0..<256).map { bits in
            var i = NotchViewModel.ActivityInputs()
            i.listening = bits & 1 != 0
            i.timerActive = bits & 2 != 0
            i.agentsWaiting = bits & 4 != 0 ? 1 : 0
            i.agentsRunning = bits & 8 != 0 ? 2 : 0
            i.claudeWorking = bits & 16 != 0
            i.sports = bits & 32 != 0 ? SportsLine(symbol: "hockey.puck.fill", text: "BOS 3 – 2 NYR", score: "3–2") : nil
            i.musicPlaying = bits & 64 != 0
            i.eventMinutes = bits & 128 != 0 ? 5 : nil
            return i
        }
    }

    /// The sizes, each with its default choices and with everything switched on.
    static var minimals: [(String, MinimalConfig)] {
        var out: [(String, MinimalConfig)] = [("Large", MinimalConfig())]
        for size in [NotchSize.medium, .small] {
            var defaults = MinimalConfig()
            defaults.size = size
            var everything = defaults
            for kind in NotchActivityKind.choices { everything.set(kind, on: true, for: size) }
            out += [("\(size.rawValue) defaults", defaults), ("\(size.rawValue) all on", everything)]
        }
        return out
    }

    /// What Apple's island shows, written out by hand from Apple's announcement and macOS 27 itself (see
    /// `IslandOwnership`), not read from that table: Now Playing, volume, brightness, AirPods and Beats headphones
    /// and the charger are Apple's; the timer, agents and the AI are Apple's only while it has Notchy's Live Activity
    /// for them (or is being handed it). Everything else is Notchy's.
    static func specShows(_ item: IslandOwnership.Item, dynamicIsland: Bool, native: IslandOwnership.Native) -> Bool {
        guard dynamicIsland else { return true }
        let inApple = { (d: IslandStatus.Destination) in native.live == d || native.pending == d }
        switch item {
        case .music, .volumeHUD, .brightnessHUD, .headphonesConnected, .battery: return false
        case .timer: return !inApple(.timer)
        case .agentsNeedYou, .agentsRunning: return !inApple(.agents)
        case .aiWorking: return !inApple(.claude)
        default: return true
        }
    }

    /// CLAUDE.md's priority for the closed island, first wins: pop-ups, voice, timer, an agent that needs you, the AI
    /// working, agents running, a followed game, music, a meeting soon (within 10 minutes). With Apple's island, music
    /// is only the lyric under it, and Small has no row for that. Ownership comes from `specShows`; the size's choices
    /// are an input (the person's).
    static func expectedOngoing(_ i: NotchViewModel.ActivityInputs, sizeAllows: (NotchActivityKind) -> Bool) -> LiveActivity {
        let shows = { specShows($0, dynamicIsland: i.hasDynamicIsland, native: i.native) }
        if i.listening { return .listening }
        if !i.hasNotch && !i.showMenuBarActivities { return .none }
        if i.timerActive && shows(.timer) && sizeAllows(.timer) { return .timer }
        let waiting = shows(.agentsNeedYou) && sizeAllows(.agentsNeedYou) ? i.agentsWaiting : 0
        let running = shows(.agentsRunning) && sizeAllows(.agentsWorking) ? i.agentsRunning : 0
        if waiting > 0 { return .agents(running: running, waiting: waiting) }
        if i.claudeWorking && shows(.aiWorking) && sizeAllows(.ai) { return .claude }
        if running > 0 { return .agents(running: running, waiting: 0) }
        if let line = i.sports, sizeAllows(.sports) { return .sports(line) }
        let music = i.musicPlaying && (!i.hasDynamicIsland || (i.lyricsInNotch && i.lyricSynced && i.minimal.size != .small))
        if music && sizeAllows(.music) { return .music }
        if let m = i.eventMinutes, m >= 0, m <= 10, sizeAllows(.meeting) { return .event(minutes: m) }
        return .none
    }

    /// For every pop-up × everything going on × size × Apple's island (none, or each Live Activity live or pending) ×
    /// the lyric setting:
    /// - nothing Apple's island shows (on its own, or as Notchy's Live Activity) is ever drawn by Notchy too;
    /// - a pop-up shows exactly when its outcome says `.shown`, and then it is what the closed island shows;
    /// - a pop-up that doesn't show leaves the live activity exactly as it was (no blank, no stale line);
    /// - the live activity follows CLAUDE.md's priority, minus what Apple's island and the size take.
    @Test func everyPopUpOverEveryActivityFollowsOwnershipThenSizeThenPriority() {
        var failures: [String] = []
        func fail(_ s: String) { if failures.count < 20 { failures.append(s) } }
        for dynamicIsland in [false, true] {
            for native in dynamicIsland ? Self.natives : [.init()] {
                for (sizeName, minimal) in Self.minimals {
                    for lyrics in [false, true] {
                        for base in Self.ongoing {
                            var i = base
                            i.hasDynamicIsland = dynamicIsland
                            i.native = native
                            i.minimal = minimal
                            i.lyricsInNotch = lyrics
                            i.lyricSynced = lyrics
                            let shows = { Self.specShows($0, dynamicIsland: dynamicIsland, native: native) }
                            let sizeAllows = { minimal.allows($0, largeTabs: nil, hasDynamicIsland: dynamicIsland) }
                            let ongoing = NotchViewModel.activity(i)
                            let label = "[\(dynamicIsland ? "DI \(native)" : "notch") \(sizeName) lyrics \(lyrics)]"
                            let expected = Self.expectedOngoing(i, sizeAllows: sizeAllows)
                            if ongoing != expected { fail("\(label) ongoing \(ongoing), expected \(expected) for \(base)") }
                            // The edges of "a meeting soon", no notch with menu bar activities on and off, and Notchy
                            // replacing Apple's volume pop-up: what's going on beneath the pop-ups.
                            for (hasNotch, menuBar) in [(true, true), (false, true), (false, false)] {
                                for minutes in [nil, -1, 0, 10, 11] as [Int?] where !(hasNotch && minutes == nil) {
                                    var k = i
                                    k.hasNotch = hasNotch
                                    k.showMenuBarActivities = menuBar
                                    if i.eventMinutes != nil { k.eventMinutes = minutes }
                                    let got = NotchViewModel.activity(k), want = Self.expectedOngoing(k, sizeAllows: sizeAllows)
                                    if got != want { fail("\(label) notch \(hasNotch) menu bar \(menuBar) meeting \(String(describing: minutes)): \(got), expected \(want)") }
                                }
                            }
                            for item in ownershipItems(of: ongoing) where !shows(item) {
                                // With Apple's island, music is only ever the lyric under it.
                                if item == .music, dynamicIsland, lyrics { continue }
                                fail("\(label) Notchy shows \(ongoing) while Apple's island owns \(item)")
                            }
                            for popUp in PopUpFixture.all {
                                var j = i
                                j.transient = popUp.transient
                                j.transientTab = popUp.tab
                                j.transientKind = popUp.kind
                                let outcome = NotchViewModel.popUpOutcome(popUp.transient, tab: popUp.tab, kind: popUp.kind,
                                                                          hasDynamicIsland: dynamicIsland, native: native,
                                                                          minimal: minimal)
                                let shown = NotchViewModel.activity(j)
                                for item in ownershipItems(of: shown) where !shows(item) {
                                    if item == .music, dynamicIsland, lyrics { continue }
                                    fail("\(label) \(popUp): Notchy shows \(shown) while Apple's island owns \(item)")
                                }
                                if (outcome == .ownedByAppleIsland) == shows(IslandOwnership.item(for: popUp.transient)) {
                                    fail("\(label) \(popUp): \(outcome), but Apple's island \(shows(IslandOwnership.item(for: popUp.transient)) ? "doesn't show" : "shows") it")
                                }
                                if outcome == .shown {
                                    if ownershipItems(of: shown) != [IslandOwnership.item(for: popUp.transient)] {
                                        fail("\(label) \(popUp): shown, but the island shows \(shown)")
                                    }
                                } else if shown != ongoing {
                                    fail("\(label) \(popUp) (\(outcome)): the live activity changed \(ongoing) → \(shown)")
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.count) failures: \(failures)")
    }

    /// Without Apple's island Notchy owns everything: every pop-up and every live activity shows at Large.
    @Test func withoutApplesIslandEveryPopUpShowsAtLarge() {
        for popUp in PopUpFixture.all {
            #expect(NotchViewModel.popUpOutcome(popUp.transient, tab: popUp.tab, kind: popUp.kind, hasDynamicIsland: false,
                                                native: .init(), minimal: MinimalConfig()) == .shown, "\(popUp)")
        }
    }

    /// The pop-ups Apple's island shows itself never show in Notchy on an island Mac, at any size or Live Activity
    /// state; the rest stay Notchy's at Large.
    @Test func applesOwnPopUpsNeverShowBesideIt() {
        let apple: Set<String> = ["volume", "brightness", "charger", "AirPods", "unknown maker"] // a nameless maker named "AirPods"
        for native in PopUpOverActivityInvariantTests.natives {
            for (sizeName, minimal) in Self.minimals {
                for popUp in PopUpFixture.all {
                    let outcome = NotchViewModel.popUpOutcome(popUp.transient, tab: popUp.tab, kind: popUp.kind,
                                                              hasDynamicIsland: true, native: native, minimal: minimal)
                    if apple.contains(popUp.name) {
                        #expect(outcome == .ownedByAppleIsland, "[\(sizeName) \(native)] \(popUp) shows beside Apple's island")
                    } else if sizeName == "Large" {
                        #expect(outcome == .shown, "[\(native)] \(popUp) is lost on an island Mac")
                    }
                }
            }
        }
    }
}

@Suite("Regression net: pop-ups over live activities on screen", .serialized)
struct PopUpOverActivityOnScreenTests {
    /// The live activities the demo can put on the closed island.
    static let activities = ["idle", "timer-live", "agents-live", "agents-compact", "approval-live", "claude-live",
                             "sports-live", "music", "voice"]

    /// Every pop-up over every live activity, in every size, look and screen (Apple's island resting or open, a notch,
    /// a hidden render), through the real view model:
    /// - a pop-up Apple's island owns, or the size leaves out, never reaches the screen and leaves what was there;
    /// - one that shows is the closed island's activity, a single slim line (one line plus a notification's buttons);
    /// - once it ends, the island goes back to the same live activity, same shape;
    /// - and at every 120 Hz step of the springs in between, the window holds the island, top edge on the screen's top.
    @Test @MainActor func everyPopUpOverEveryActivityStaysInsideTheWindow() async {
        var failures: [String] = []
        func fail(_ s: String) { if failures.count < 20 { failures.append(s) } }
        for config in IslandConfig.all {
            try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.voice.cancel(); vm.dismissTransient(); vm.collapse() }
            var snapshots: [(step: String, target: IslandTarget)] = [("start", IslandSweep.target(vm, config))]
            for activity in Self.activities {
                IslandSweep.show("idle", on: vm)
                IslandSweep.show(activity, on: vm)
                let before = vm.activity, beforeShape = vm.shapeSize
                snapshots.append((activity, IslandSweep.target(vm, config)))
                for popUp in PopUpFixture.all {
                    let label = "[\(config)] \(activity) + \(popUp)"
                    let outcome = vm.present(popUp.transient, for: 60, tab: popUp.tab, kind: popUp.kind)
                    IslandSweep.measure(vm)
                    snapshots.append(("\(activity) + \(popUp)", IslandSweep.target(vm, config)))
                    if outcome == .shown {
                        if vm.transient != popUp.transient { fail("\(label): shown but not on the island") }
                        if ownershipItems(of: vm.activity) != [IslandOwnership.item(for: popUp.transient)] {
                            fail("\(label): shown, but the island shows \(vm.activity)")
                        }
                        if vm.collapsedSize.height > vm.bandHeight + 62 {
                            fail("\(label): \(vm.collapsedSize.height) pt tall over a \(vm.bandHeight) pt band")
                        }
                    } else if vm.activity != before || vm.shapeSize != beforeShape {
                        fail("\(label) (\(outcome)): changed \(before) \(beforeShape) → \(vm.activity) \(vm.shapeSize)")
                    }
                    if vm.hasDynamicIsland, case .hud = vm.activity { fail("\(label): Notchy's HUD under Apple's") }
                    if vm.hasDynamicIsland, case .battery = vm.activity { fail("\(label): Notchy's charger under Apple's") }
                    vm.dismissTransient()
                    IslandSweep.measure(vm)
                    snapshots.append(("\(activity) after \(popUp)", IslandSweep.target(vm, config)))
                    if vm.activity != before || vm.shapeSize != beforeShape {
                        fail("\(label): after it ended \(vm.activity) \(vm.shapeSize), not \(before) \(beforeShape)")
                    }
                }
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            // The springs between all of those, quick enough to interrupt each other and slow enough to settle.
            for gap in [0.13, 0.6] {
                runJourney(snapshots, fitsIsland: config.fitsIsland, gap: gap) { step, t, island, window, target, _ in
                    guard target.visible else { return }
                    if !window.insetBy(dx: -0.5, dy: -0.5).contains(island) {
                        fail("[\(config) gap \(gap)] \(step) at \(String(format: "%.3f", t)) s: island \(island) outside \(window)")
                    }
                    if island.maxY > IslandSweep.screen.maxY + 0.5 || window.maxY != IslandSweep.screen.maxY {
                        fail("[\(config) gap \(gap)] \(step): left the screen's top (island \(island), window \(window))")
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.count) failures: \(failures)")
    }
}
