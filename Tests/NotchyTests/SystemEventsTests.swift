import Foundation
import Testing
@testable import NotchIsland

// `scripts/motion-check.sh --events` plays what macOS and Apple's island do on their own through demo-only hooks. These
// tests keep the hooks honest: they take the same path as the real events, they do nothing outside the demo, and the
// journey the script plays is made of states the demo knows.

enum SystemEventsJourney {
    /// Mirrors the `--events` sequence in scripts/motion-check.sh.
    static let states = ["idle", "timer-live", "power-plug", "idle", "power-unplug", "home", "power-plug", "home", "idle", "music",
                         "apple-hud-key", "idle", "timer-live", "apple-hud-key", "idle", "notification", "power-unplug", "idle",
                         "agents-compact", "power-plug", "idle", "tab-claude", "apple-hud", "home", "space-switch", "idle",
                         "power-unplug", "idle"]

    static func scriptSequence() throws -> [String] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let script = try String(contentsOf: root.appendingPathComponent("scripts/motion-check.sh"), encoding: .utf8)
        guard let start = script.range(of: "if [ \"$EVENTS\" = 1 ]; then"),
              let end = script.range(of: "\nfi\n", range: start.upperBound..<script.endIndex) else { return [] }
        var seq = ""
        for line in script[start.upperBound..<end.lowerBound].split(separator: "\n") {
            let code = line.trimmingCharacters(in: .whitespaces)
            guard code.hasPrefix("SEQ=\""), let close = code.lastIndex(of: "\"") else { continue }
            seq += code[code.index(code.startIndex, offsetBy: 5)..<close].replacingOccurrences(of: "$SEQ", with: "")
        }
        return seq.split(separator: ",").map(String.init)
    }
}

@Suite("System events: the demo hooks behind motion-check --events", .serialized)
struct SystemEventsTests {
    @Test @MainActor func theScriptPlaysTheJourneyTheTestsCheck() throws {
        #expect(try SystemEventsJourney.scriptSequence() == SystemEventsJourney.states)
        // Every state is one the demo knows (an unknown name would do nothing and still "pass" on screen).
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
        for state in Set(SystemEventsJourney.states) { #expect(DemoData.apply(state: state, on: vm), "\(state) isn't a demo state") }
        #expect(!DemoData.apply(state: "no-such-state", on: vm) && !DemoData.apply(state: "tab-nope", on: vm))
        // The charger alternates, so every plug and unplug is a real change.
        let power = SystemEventsJourney.states.filter { $0.hasPrefix("power-") }
        #expect(power.count >= 4)
        for (a, b) in zip(power, power.dropFirst()) { #expect(a != b, "\(a) twice in a row changes nothing") }
    }

    /// The demo charger goes through the same path as an IOKit reading: one power-source change per real change, a
    /// reading each time, and nothing for a repeat.
    @Test func theDemoChargerActsLikeARealOne() {
        let battery = BatteryMonitor(readsMac: false)
        var changes = 0, readings = 0
        battery.onPowerSourceChange = { changes += 1 }
        battery.onReading = { readings += 1 }
        battery.demoPowerSource(onAC: true)
        #expect(battery.onAC && battery.isCharging && changes == 1 && readings == 1)
        battery.demoPowerSource(onAC: true) // the same reading again: nothing published
        #expect(changes == 1 && readings == 1)
        battery.demoPowerSource(onAC: false)
        #expect(!battery.onAC && !battery.isCharging && changes == 2 && readings == 2)
        #expect(battery.level == BatteryMonitor.sample.level) // never the Mac's real battery
    }

    /// Outside the demo, the scripted Apple island does nothing: the real reading stays in place.
    @Test @MainActor func scriptingApplesIslandIsDemoOnly() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        let before = vm.measureIslandChanges
        vm.demoScriptAppleIsland(widen: 110, lower: 0, hold: 1.5)
        vm.demoAppleHUD(key: true)
        #expect(vm.measureIslandChanges == before)
    }

    /// Apple's island as the demo scripts it, every frame: it starts at rest, is fully grown 0.25 s in, holds, and is
    /// back at rest 0.25 s after the hold, never smaller than at rest and never past its peak; its top never moves.
    @Test func theScriptedAppleIslandGrowsHoldsAndComesBack() {
        let rest = DynamicIsland.Measurement(width: 200, bottom: 32, top: 4)
        for (widen, lower, hold) in [(CGFloat(150), CGFloat(46), 1.2), (110, 0, 1.5)] {
            let curve = NotchViewModel.scriptedAppleIsland(rest: rest, widen: widen, lower: lower, hold: hold)
            #expect(curve(0) == rest && curve(0.5 + hold) == rest && curve(3) == rest)
            #expect(curve(0.25) == .init(width: 200 + widen, bottom: 32 + lower, top: 4))
            #expect(curve(0.25 + hold) == .init(width: 200 + widen, bottom: 32 + lower, top: 4))
            for frame in 0...180 {
                let m = curve(Double(frame) / 60)
                #expect(m.width >= 200 && m.width <= 200 + widen && m.bottom >= 32 && m.bottom <= 32 + lower && m.top == 4)
            }
        }
    }

    /// Plugging in through the journey, in every size, look and screen: on a Mac with Apple's island the charger pop-up
    /// is Apple's, so Notchy's pop-up decision never shows its own; without it, Notchy shows its own. (Apple's island
    /// itself is scripted only in the real demo, which `motion-check.sh --events` checks on screen.)
    @Test @MainActor func theChargerPopUpBelongsToWhoeverShowsCharging() {
        for config in IslandConfig.all where config.look == .black {
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
            var sawPopUp = false
            for state in SystemEventsJourney.states {
                IslandSweep.show(state, on: vm)
                guard state.hasPrefix("power-") else { continue }
                // The charger change really happened (so "no pop-up" below means Notchy held it back, not that nothing ran).
                #expect(vm.battery.onAC == (state == "power-plug"), "[\(config)] \(state) didn't reach the battery")
                if case .battery? = vm.transient { sawPopUp = true }
                if config.dynamicIsland {
                    if case .battery? = vm.transient { Issue.record("[\(config)] Notchy's charger pop-up drew under Apple's after \(state)") }
                }
            }
            #expect(config.dynamicIsland || sawPopUp, "[\(config)] plugging in never showed Notchy's charger pop-up")
        }
    }

    /// The charger through the journey on a Mac with Apple's island, in every size, look and screen: Apple's charging
    /// pill grows (110 pt wider, as the demo scripts it) right after IOKit reports the change. Whenever some of Notchy is
    /// on screen, the change itself must start following Apple's island within one fast step of the hand-over burst,
    /// not at the next slow measurement (0.4 to 0.8 s), so Notchy's live-activity line is never drawn under the pill.
    /// The burst is the only timer, and it's one-shot.
    @Test @MainActor func notchyStepsAsideForApplesChargingPillAtOnce() {
        for config in IslandConfig.all where config.dynamicIsland && config.screen != .offscreen {
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse(); vm.hudHandover.cancel(); vm.handoverTimer?.invalidate() }
            // The config's own reading of Apple's island (demo states such as `space-switch` script their own for a while).
            let rest = vm.measureIsland
            var checked = 0
            for state in SystemEventsJourney.states {
                guard state.hasPrefix("power-") else { IslandSweep.show(state, on: vm); continue }
                // Apple's island as the config reads it, plus the charging pill once it has grown. Read on the test's
                // clock: the demo's own scripted pill (installed by the hook) runs on the wall clock, so it's replaced.
                var grown = false
                let reader: () -> DynamicIsland.Measurement? = {
                    guard let m = rest?() else { return nil }
                    return grown ? DynamicIsland.Measurement(width: m.width + 110, bottom: m.bottom, top: m.top) : m
                }
                vm.measureIsland = rest
                IslandSweep.measure(vm)
                let hidden = vm.isHiddenIdle
                // The journey plugs in many times a second; each is a separate plug-in, not a loose cable.
                vm.hudHandover.deviceEvents = []
                DemoData.apply(state: state, on: vm) // IOKit's power-source change, through the real path
                vm.measureIsland = reader
                if hidden {
                    // Nothing of Notchy beside Apple's island: nothing to move, so nothing runs.
                    #expect(vm.handoverTimer == nil, "[\(config)] \(state) measured with nothing on screen")
                } else {
                    checked += 1
                    #expect(vm.hudHandover.isActive, "[\(config)] \(state) waited for the slow measurement")
                    let due = vm.handoverTimer?.fireDate.timeIntervalSinceNow ?? .infinity
                    #expect(due <= AppleHUDHandover.fastInterval * 1.2, "[\(config)] \(state): next look at Apple's island in \(due) s")
                    // Apple's pill grows; the burst's next measurement lays Notchy out around it.
                    grown = true
                    if vm.handoverTimer != nil { vm.handoverTick() }
                    let pill = vm.measureIsland?()
                    #expect(vm.islandGap >= DynamicIsland.reservedWidth(cutout: vm.notchSize.width, measured: pill?.width,
                                                                       musicPlaying: vm.music.isPlaying && vm.music.hasTrack),
                            "[\(config)] \(state): Notchy drawn under Apple's charging pill")
                }
                // Apple's pill goes away; the regular measurement takes over again.
                vm.hudHandover.cancel(); vm.handoverTimer?.invalidate(); vm.handoverTimer = nil
                vm.measureIsland = rest
                IslandSweep.measure(vm)
            }
            #expect(checked > 0, "[\(config)] the journey never plugged in during a live activity")
        }
    }

    /// Without Apple's island there's nothing to follow: the charger never starts a burst (its pop-up is Notchy's own).
    @Test @MainActor func aNotchMacNeverMeasuresForTheCharger() {
        for config in IslandConfig.all where !config.dynamicIsland && config.look == .black {
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
            for state in SystemEventsJourney.states {
                IslandSweep.show(state, on: vm)
                #expect(!vm.hudHandover.isActive && vm.handoverTimer == nil, "[\(config)] \(state) started a burst")
            }
        }
    }
}
