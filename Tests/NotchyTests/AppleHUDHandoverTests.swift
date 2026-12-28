import Foundation
import Testing
@testable import NotchIsland

@Suite("Handing volume and brightness over to Apple's island")
struct AppleHUDHandoverTests {
    typealias M = DynamicIsland.Measurement
    private let pill = M(width: 126, bottom: 29)
    private let hud = M(width: 300, bottom: 60)

    private func next(_ step: AppleHUDHandover.Step?) -> TimeInterval? {
        if case .apply(_, let next)? = step { return next }
        return nil
    }

    private func shown(_ step: AppleHUDHandover.Step?) -> M? {
        switch step {
        case .apply(let m, _)?, .finish(let m)?: return m
        case nil: return nil
        }
    }

    /// Runs a burst against Apple's island as `island(t)` describes it, measuring when the burst asks to. Returns when
    /// each layout was applied and when the burst finished.
    private func run(_ h: inout AppleHUDHandover, from start: TimeInterval = 0, island: (TimeInterval) -> M?)
        -> (applied: [(TimeInterval, M?)], end: TimeInterval) {
        var t = start + AppleHUDHandover.fastInterval
        var applied: [(TimeInterval, M?)] = []
        while t < start + 10 {
            let step = h.sample(island(t), at: t)
            applied.append((t, shown(step)))
            guard let wait = next(step) else { return (applied, t) }
            t += wait
        }
        Issue.record("the burst never stopped")
        return (applied, t)
    }

    /// A handover that has seen Apple's island grow to `hud` for this kind once (from a key press at rest).
    private func learnedHandover(_ kind: AppleHUDHandover.Kind = .volume) -> AppleHUDHandover {
        var h = AppleHUDHandover()
        h.noteSteady(pill, at: 0)
        _ = h.begin(kind, at: 0, current: pill, key: true)
        _ = run(&h) { t in (0.05..<1).contains(t) ? hud : pill }
        return h
    }

    // MARK: The burst

    @Test func followsAppleGrowingWithinOneFastIntervalAndStopsAfterItShrinks() throws {
        var h = AppleHUDHandover()
        // First time: nothing learned yet, so Notchy lays out around what's there now.
        let r1 = h.begin(.volume, at: 0, current: pill, key: true)
        #expect(r1 == .apply(pill, next: AppleHUDHandover.fastInterval))
        // Apple's island grows 60 ms after the key and shows the HUD for 1.5 s.
        let result = run(&h) { t in (0.06..<1.56).contains(t) ? hud : pill }
        let firstGrown = try #require(result.applied.first { $0.1 == hud }?.0)
        #expect(firstGrown - 0.06 <= AppleHUDHandover.fastInterval + 0.001)
        let shrank = try #require(result.applied.first { $0.0 >= 1.56 && $0.1 == pill }?.0)
        #expect(shrank - 1.56 <= AppleHUDHandover.slowInterval + 0.001)
        // Stops on its own soon after Apple's island is back: no measuring left running.
        #expect(result.end < 1.56 + AppleHUDHandover.slowInterval + AppleHUDHandover.settle + 0.1)
        #expect(!h.isActive)
        #expect(h.learned[.volume] == hud)
    }

    @Test func measuresSlowlyWhileAppleHoldsStill() {
        var h = AppleHUDHandover()
        _ = h.begin(.volume, at: 0, current: pill, key: true)
        var t = 0.0
        var paces: [TimeInterval] = []
        while t < 1.4 {
            t += paces.last ?? AppleHUDHandover.fastInterval
            if let n = next(h.sample(t < 0.05 ? pill : hud, at: t)) { paces.append(n) }
        }
        // Quick right after the key, slow once Apple's island has settled at its HUD size.
        #expect(paces.first == AppleHUDHandover.fastInterval)
        #expect(paces.last == AppleHUDHandover.slowInterval)
    }

    // MARK: Key presses lay out a remembered size

    @Test func aKeyPressMakesRoomStraightAwayForAHUDAppleHasShownBefore() {
        var h = learnedHandover(.brightness)
        #expect(h.learned[.brightness] == hud)
        // Next press: the remembered size is laid out in the same turn, before any measurement.
        let r2 = h.begin(.brightness, at: 20, current: pill, key: true)
        #expect(shown(r2) == hud)
        // While Apple's island is still animating up, Notchy doesn't shrink back to the half-grown size.
        let half = M(width: 200, bottom: 40)
        let r3 = h.sample(half, at: 20.05)
        #expect(shown(r3) == hud)
    }

    @Test func aChangeEventMovesAtOnceToTheSizeAppleShowedLastTime() {
        // No Accessibility: the CoreAudio volume listener is the first sign. Notchy moves in that same turn, to the size
        // Apple's island grew to last time, instead of waiting a measurement for Apple's HUD to appear.
        var h = learnedHandover()
        #expect(h.trustsChanges.contains(.volume))
        let r = h.begin(.volume, at: 30, current: pill, key: false)
        #expect(shown(r) == hud)
        // Apple's island is still animating up: Notchy holds the predicted size instead of shrinking back.
        #expect(shown(h.sample(M(width: 200, bottom: 40), at: 30.03)) == hud)
        // Then the real measurements take over and the burst ends after Apple's island is back.
        let result = run(&h, from: 30.03) { t in t < 31.5 ? hud : pill }
        #expect(result.applied.last?.1 == pill)
        #expect(!h.isActive)
        #expect(h.trustsChanges.contains(.volume))
    }

    @Test func aChangeAppleDoesntShowMovesAtMostOnceAndKeepsTheSizeForKeys() {
        // Auto-brightness, Control Center, AirPods, other apps: Apple's island may not show anything for them.
        var h = learnedHandover()
        let r4 = h.begin(.volume, at: 30, current: pill, key: false)
        #expect(shown(r4) == hud) // predicted
        let result = run(&h, from: 30) { _ in pill }
        #expect(result.applied.last?.1 == pill) // and back
        #expect(result.end - 30 < AppleHUDHandover.growthWindow + AppleHUDHandover.fastInterval + 0.01)
        // That guess was wrong, so the next change event doesn't jump ahead...
        #expect(!h.trustsChanges.contains(.volume))
        let r5 = h.begin(.volume, at: 40, current: pill, key: false)
        #expect(shown(r5) == pill)
        _ = run(&h, from: 40) { _ in pill }
        // ...but the size is still there for a key press, which moves at once.
        #expect(h.learned[.volume] == hud)
        let r6 = h.begin(.volume, at: 50, current: pill, key: true)
        #expect(shown(r6) == hud)
        // Apple's island grows for it, so change events may predict again.
        _ = run(&h, from: 50) { t in t < 51 ? hud : pill }
        #expect(h.trustsChanges.contains(.volume))
    }

    @Test func nothingLearnedYetMeansNoGuess() {
        var h = AppleHUDHandover()
        let r = h.begin(.brightness, at: 0, current: pill, key: false)
        #expect(r == .apply(pill, next: AppleHUDHandover.fastInterval))
    }

    @Test func aKeyPressFromRestThatAppleDoesntShowForgetsAWrongGuess() {
        var h = learnedHandover()
        // Apple's island doesn't show it this time (an external display, say): the guess goes back and is forgotten.
        _ = h.begin(.volume, at: 50, current: pill, key: true)
        let result = run(&h, from: 50) { _ in pill }
        #expect(result.end - 50 < AppleHUDHandover.growthWindow + AppleHUDHandover.fastInterval + 0.01)
        #expect(result.applied.last?.1 == pill)
        #expect(h.learned[.volume] == nil)
    }

    // MARK: Late reports

    @Test func aLateChangeKeepsTheRestingSizeFromTheRegularMeasurement() throws {
        // The brightness reading arrives after Apple's HUD is already up.
        var h = AppleHUDHandover()
        h.noteSteady(pill, at: 9)
        let r6 = h.begin(.brightness, at: 10, current: hud, key: false)
        #expect(shown(r6) == hud)
        #expect(h.resting == pill)
        let result = run(&h, from: 10) { t in t < 11.2 ? hud : pill }
        // Notchy follows Apple's island back right away instead of waiting for the slow poll...
        let back = try #require(result.applied.first { $0.1 == pill }?.0)
        #expect(back - 11.2 <= AppleHUDHandover.slowInterval + 0.001)
        #expect(result.end < 11.2 + AppleHUDHandover.slowInterval + AppleHUDHandover.settle + 0.1)
        // ...and remembers the size for the next key press.
        #expect(h.learned[.brightness] == hud)
    }

    @Test func theRestingSizeIsTheSmallestRecentReading() {
        var h = AppleHUDHandover()
        h.noteSteady(pill, at: 0)
        h.noteSteady(hud, at: 1)   // the regular measurement caught Apple's HUD
        #expect(h.restingSize(at: 2, current: hud) == pill)
        // Readings older than the window don't count: Apple's island can really have a larger resting size now.
        #expect(h.restingSize(at: 0 + AppleHUDHandover.restWindow + 1.5, current: hud) == hud)
        #expect(h.restingSize(at: 20, current: nil) == nil)
    }

    @Test func aLateChangeAfterAppleShrankDoesntRestartTheBurstOrForget() {
        var h = AppleHUDHandover()
        h.noteSteady(pill, at: 0)
        _ = h.begin(.volume, at: 0, current: pill, key: true)
        var t = 0.0
        while t < 1.2 { t += 0.05; _ = h.sample(t < 1 ? hud : pill, at: t) }
        // Apple's island is back; now the (late) change report arrives.
        let r7 = h.begin(.volume, at: t, current: nil, key: false)
        #expect(r7 == nil)
        var finished: TimeInterval?
        while finished == nil, t < 3 {
            t += 0.05
            if case .finish = h.sample(pill, at: t) { finished = t }
        }
        #expect((finished ?? 99) < 1 + AppleHUDHandover.settle + 0.15)
        #expect(h.learned[.volume] == hud)
    }

    @Test func aSecondKeyPressInABurstAddsNoMeasurement() {
        var fresh = AppleHUDHandover()
        _ = fresh.begin(.volume, at: 0, current: pill, key: true)
        // Running, nothing remembered: nothing to lay out, the burst's own timer measures.
        let r8 = fresh.begin(.volume, at: 0.08, current: nil, key: true)
        #expect(r8 == nil)

        var h = learnedHandover()
        _ = h.begin(.volume, at: 20, current: pill, key: true)
        _ = h.sample(hud, at: 20.03)
        let r9 = h.begin(.volume, at: 20.08, current: nil, key: true)
        #expect(r9 == .apply(hud, next: AppleHUDHandover.fastInterval))
    }

    @Test func holdingTheKeyKeepsTheBurstGoingButNeverForever() {
        var h = AppleHUDHandover()
        h.noteSteady(pill, at: 0)
        _ = h.begin(.volume, at: 0, current: pill, key: true)
        var t = 0.0
        var stopped = false
        // Key repeats every 80 ms for 2 s while Apple's island shows the HUD.
        while t < 2 {
            t += 0.04
            if t.truncatingRemainder(dividingBy: 0.08) < 0.04 { _ = h.begin(.volume, at: t, current: nil, key: true) }
            if case .finish = h.sample(hud, at: t) { stopped = true }
        }
        #expect(!stopped && h.isActive)
        // Apple's island stuck large (some other card): the burst still ends, and the regular measurement takes over.
        var last = AppleHUDHandover.Step.apply(nil, next: 0)
        while case .apply = last, t < 20 { t += 0.1; last = h.sample(hud, at: t) }
        #expect(!h.isActive)
        #expect(t <= 2 + AppleHUDHandover.maxDuration + 0.2)
    }

    // MARK: Small pieces

    @Test func aWobblingPillIsntAHUD() {
        #expect(!AppleHUDHandover.isLarger(M(width: 128, bottom: 31), than: pill))
        #expect(AppleHUDHandover.isLarger(M(width: 126, bottom: 40), than: pill))
        #expect(AppleHUDHandover.isLarger(pill, than: nil))
    }

    @Test func readsTheVolumeAndBrightnessKeys() {
        func data1(_ code: Int, down: Bool) -> Int { (code << 16) | (down ? 0x0A00 : 0x0B00) }
        #expect(AppleHUDHandover.kind(subtype: 8, data1: data1(0, down: true)) == .volume)    // sound up
        #expect(AppleHUDHandover.kind(subtype: 8, data1: data1(1, down: true)) == .volume)    // sound down
        #expect(AppleHUDHandover.kind(subtype: 8, data1: data1(7, down: true)) == .volume)    // mute
        #expect(AppleHUDHandover.kind(subtype: 8, data1: data1(2, down: true)) == .brightness)
        #expect(AppleHUDHandover.kind(subtype: 8, data1: data1(3, down: true)) == .brightness)
        #expect(AppleHUDHandover.kind(subtype: 8, data1: data1(0, down: false)) == nil)       // key up
        #expect(AppleHUDHandover.kind(subtype: 8, data1: data1(16, down: true)) == nil)       // play/pause
        #expect(AppleHUDHandover.kind(subtype: 7, data1: data1(0, down: true)) == nil)        // not a media key
    }

    @Test func brightnessStepsCountButDriftDoesnt() {
        var s = BrightnessStep()
        // A key press, reported in small pieces as macOS animates it: one step once it adds up.
        let r10 = s.notice(old: 0.50, new: 0.51, at: 0)
        #expect(!r10)
        let r11 = s.notice(old: 0.51, new: 0.53, at: 0.05)
        #expect(r11)
        let r12 = s.notice(old: 0.53, new: 0.54, at: 0.1)
        #expect(!r12)   // the rest of the animation, under a step
        // Auto-brightness: a little at a time, over seconds.
        var d = BrightnessStep()
        var level: Float = 0.5
        var steps = 0
        for i in 0..<20 {
            let next = level + 0.004
            if d.notice(old: level, new: next, at: Double(i) * 1.2) { steps += 1 }
            level = next
        }
        #expect(steps == 0)
    }

    // MARK: The model, timer included

    @MainActor private func islandModel(_ island: @escaping () -> M?, measured: (() -> Void)? = nil) -> NotchViewModel {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.notchSize = CGSize(width: 126, height: 32)
        vm.measureIsland = { measured?(); return island() }
        vm.expand(allowBrief: false)
        vm.updateIsland() // the regular measurement: Apple's island at rest
        return vm
    }

    @MainActor private func spin(until done: () -> Bool, limit: TimeInterval = testPatience) {
        var patience = Patience(limit, step: 0.01) // counted in checks, like every wait in Waiting.swift
        while !done(), patience.spend() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    @Test @MainActor func aLateVolumeReportFollowsAppleThereAndBackThenHandsBackToTheRegularMeasurement() {
        var island = M(width: 126, bottom: 29)
        let vm = islandModel { island }
        defer { vm.collapse() }
        // CoreAudio reports the change after Apple's HUD is already up.
        island = M(width: 300, bottom: 80)
        vm.appleHUDChanged(.volume, key: false)
        #expect(vm.islandBottom == 80 && vm.isFloating)
        #expect(vm.hudHandover.isActive && vm.handoverTimer != nil)
        // While the burst measures, the regular measurement stays out of the way.
        vm.updateIsland()
        // Apple's HUD goes away: the burst's own timer follows it back and stops, without waiting for the slow poll.
        spin(until: { false }, limit: 0.3)
        #expect(vm.hudHandover.isActive)
        island = M(width: 126, bottom: 29)
        spin(until: { !vm.hudHandover.isActive })
        #expect(!vm.hudHandover.isActive && vm.handoverTimer == nil)
        #expect(vm.islandBottom == 29 && !vm.isFloating)
        #expect(vm.hudHandover.learned[.volume] == M(width: 300, bottom: 80))
        // The regular measurement is back in charge.
        island = M(width: 200, bottom: 29)
        vm.updateIsland()
        #expect(vm.islandGap == DynamicIsland.reservedWidth(cutout: 126, measured: 200, musicPlaying: false))
    }

    @Test @MainActor func changesJumpAheadUntilOneIsWrongAndRepeatsDontAddMeasurements() {
        var island = M(width: 126, bottom: 29)
        var measurements = 0
        let vm = islandModel({ island }, measured: { measurements += 1 })
        defer { vm.collapse(); vm.hudHandover.cancel(); vm.handoverTimer?.invalidate() }
        // Teach it Apple's volume HUD size.
        island = M(width: 300, bottom: 80)
        vm.appleHUDChanged(.volume, key: false)
        island = M(width: 126, bottom: 29)
        spin(until: { !vm.hudHandover.isActive })
        #expect(vm.hudHandover.learned[.volume] == M(width: 300, bottom: 80))

        // The next change event moves Notchy at once, in the same turn, before anything is measured.
        vm.appleHUDChanged(.volume, key: false)
        #expect(vm.islandBottom == 80)
        // Apple's island didn't show it this time (Control Center, AirPods): Notchy goes back, keeps the size, and the
        // next change event waits for a measurement instead of jumping again.
        spin(until: { !vm.hudHandover.isActive })
        #expect(vm.islandBottom == 29)
        #expect(vm.hudHandover.learned[.volume] != nil)
        vm.appleHUDChanged(.volume, key: false)
        #expect(vm.islandBottom == 29)
        spin(until: { !vm.hudHandover.isActive })

        // A key press: Notchy moves before Apple's island has grown at all.
        vm.appleHUDChanged(.volume, key: true)
        #expect(vm.islandBottom == 80)
        // Key repeats while the burst runs don't measure on their own.
        let before = measurements
        vm.appleHUDChanged(.volume, key: true)
        vm.appleHUDChanged(.volume, key: true)
        #expect(measurements == before)
    }

    @Test @MainActor func nothingHappensWithoutAppleIslandOrWhileNotchyIsHidden() {
        let flat = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        flat.measureIsland = { M(width: 300, bottom: 80) }
        flat.appleHUDChanged(.volume, key: true)
        #expect(!flat.hudHandover.isActive && flat.handoverTimer == nil)

        let hidden = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        hidden.measureIsland = { M(width: 300, bottom: 80) }
        #expect(hidden.isHiddenIdle)
        hidden.appleHUDChanged(.brightness, key: true)
        #expect(!hidden.hudHandover.isActive && hidden.handoverTimer == nil)
    }

    // MARK: The charger and headphones

    /// Once Apple's charging pill has been seen, the next plug-in moves Notchy aside in the same turn, before anything
    /// is measured, and the burst follows it back and stops (nothing keeps measuring afterwards).
    @Test @MainActor func theChargerMovesNotchyAsideInTheSameTurnOnceApplesPillIsKnown() {
        var island = M(width: 126, bottom: 29)
        let vm = islandModel { island }
        defer { vm.collapse(); vm.hudHandover.cancel(); vm.handoverTimer?.invalidate() }
        // First plug-in: the burst follows Apple's pill as it grows, then back.
        vm.battery.demoPowerSource(onAC: true)
        #expect(vm.hudHandover.isActive && vm.handoverTimer != nil)
        island = M(width: 236, bottom: 29)
        spin(until: { vm.islandGap >= DynamicIsland.reservedWidth(cutout: 126, measured: 236, musicPlaying: false) })
        #expect(vm.islandGap >= DynamicIsland.reservedWidth(cutout: 126, measured: 236, musicPlaying: false))
        island = M(width: 126, bottom: 29)
        spin(until: { !vm.hudHandover.isActive })
        #expect(vm.handoverTimer == nil && vm.hudHandover.learned[.charger] == M(width: 236, bottom: 29))
        // Unplugging is its own: Apple's island may show nothing for it, so a plug-in's size never moves Notchy for it.
        vm.battery.demoPowerSource(onAC: false)
        #expect(vm.hudHandover.isActive && vm.islandGap == DynamicIsland.reservedWidth(cutout: 126, measured: 126, musicPlaying: false))
        spin(until: { !vm.hudHandover.isActive })
        #expect(vm.handoverTimer == nil && vm.hudHandover.learned[.unplugged] == nil)
        // The next plug-in makes room for the pill before Apple's island has grown at all.
        vm.battery.demoPowerSource(onAC: true)
        #expect(vm.islandGap == DynamicIsland.reservedWidth(cutout: 126, measured: 236, musicPlaying: false))
        // Volume's remembered size is its own: the charger didn't teach it anything.
        #expect(vm.hudHandover.learned[.volume] == nil)
    }

    /// AirPods and Beats headphones: Apple's island shows its card as they connect, so Notchy follows it from the moment
    /// the connection is seen. A keyboard or a speaker is Notchy's own pop-up, and a Mac without Apple's island has
    /// nothing to follow.
    @Test @MainActor func connectingAirPodsFollowsApplesCardButOtherDevicesDont() {
        let airPods = BluetoothService.makeDevice(id: "aa", name: "AirPods Pro", isConnected: true, major: 0x04, minor: 0x06,
                                                  isAppleVendor: true)
        let keyboard = BluetoothService.makeDevice(id: "bb", name: "Keyboard", isConnected: true, major: 0x05, minor: 0x10,
                                                   isAppleVendor: false)
        let vm = islandModel { M(width: 126, bottom: 29) }
        defer { vm.collapse(); vm.hudHandover.cancel(); vm.handoverTimer?.invalidate() }
        vm.appleIslandAnnounces(keyboard)
        #expect(!vm.hudHandover.isActive && vm.handoverTimer == nil)
        vm.bluetooth.onConnecting?(airPods) // the real hook BluetoothService fires
        #expect(vm.hudHandover.isActive && vm.handoverTimer != nil)
        vm.hudHandover.cancel(); vm.handoverTimer?.invalidate(); vm.handoverTimer = nil
        // A first pairing: the maker isn't known yet, but it's headphones, so Apple's card may come.
        let newPair = BluetoothService.makeDevice(id: "cc", name: "Headphones", isConnected: true, major: 0x04, minor: 0x06)
        vm.appleIslandAnnounces(newPair)
        #expect(vm.hudHandover.isActive)

        let flat = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        flat.measureIsland = { M(width: 300, bottom: 80) }
        flat.appleIslandAnnounces(airPods)
        flat.battery.demoPowerSource(onAC: true)
        #expect(!flat.hudHandover.isActive && flat.handoverTimer == nil)
    }

    /// Every kind of thing Apple's island shows on its own maps to what `IslandOwnership` says Apple owns, so the burst
    /// only ever runs for something Apple's island really draws.
    @Test func everyHandoverKindIsSomethingApplesIslandOwns() {
        for kind in AppleHUDHandover.Kind.allCases {
            #expect(IslandOwnership.owner(of: kind.item, hasDynamicIsland: true, native: .init()) == .apple, "\(kind)")
            #expect(IslandOwnership.owner(of: kind.item, hasDynamicIsland: false, native: .init()) == .notchy, "\(kind)")
        }
    }

    /// The charger plugged in during a volume change: the burst follows both, but its peak may be the charging pill's,
    /// so volume doesn't learn it (the next volume key would jump to the pill's size).
    @Test func aBurstThatMixesTwoThingsLearnsNeither() {
        var h = AppleHUDHandover()
        h.noteSteady(pill, at: 0)
        _ = h.begin(.volume, at: 0, current: pill, key: false)
        _ = h.begin(.charger, at: 0.02, current: nil, key: false)
        _ = run(&h) { t in (0.05..<1).contains(t) ? hud : pill }
        #expect(!h.isActive && h.learned.isEmpty)
        // On its own, the same burst teaches volume its size.
        var alone = AppleHUDHandover()
        alone.noteSteady(pill, at: 0)
        _ = alone.begin(.volume, at: 0, current: pill, key: false)
        _ = run(&alone) { t in (0.05..<1).contains(t) ? hud : pill }
        #expect(alone.learned[.volume] == hud)
    }

    // MARK: A loose cable

    /// Plays a cable that connects and disconnects every `every` seconds for `seconds`, with Apple's charging pill
    /// shown the whole time, through `admits` and `begin` the way the model does. Returns how long the burst measured.
    private func flap(_ h: inout AppleHUDHandover, every: TimeInterval, for seconds: TimeInterval, from start: TimeInterval = 0)
        -> TimeInterval {
        let pillShowing = M(width: 236, bottom: 29)
        var nextEvent = start, nextSample = TimeInterval.infinity, measuring = 0.0, onAC = true
        var burstStart: TimeInterval?
        while min(nextEvent, nextSample) < start + seconds + 10 {
            if nextEvent <= nextSample, nextEvent < start + seconds {
                let t = nextEvent
                nextEvent += every
                onAC.toggle()
                let kind: AppleHUDHandover.Kind = onAC ? .charger : .unplugged
                guard h.admits(kind, key: false, at: t) else { continue }
                let current: M? = h.isActive ? nil : pillShowing
                if case .apply(_, let wait)? = h.begin(kind, at: t, current: current, key: false) {
                    if burstStart == nil { burstStart = t }
                    nextSample = min(nextSample, t + wait)
                }
            } else if nextSample.isFinite {
                let t = nextSample
                if case .apply(_, let wait) = h.sample(pillShowing, at: t) {
                    nextSample = t + wait
                } else {
                    measuring += t - (burstStart ?? t)
                    burstStart = nil
                    nextSample = .infinity
                }
            } else {
                break
            }
        }
        if let burstStart { measuring += start + seconds + 10 - burstStart }
        return measuring
    }

    @Test func aLooseChargingCableCantKeepNotchyMeasuring() {
        // Every half second for two minutes: without a cap the burst never ends.
        var h = AppleHUDHandover()
        h.noteSteady(pill, at: 0)
        let measured = flap(&h, every: 0.5, for: 120)
        let cap = Double(AppleHUDHandover.flapLimit) * 0.5 + AppleHUDHandover.maxDuration + 0.5
        #expect(measured <= cap, "measured for \(measured) s of a 120 s flap")
        #expect(!h.isActive)
        // Once the cable settles, the next plug-in is followed again.
        let afterwards = h.admits(.charger, key: false, at: 120 + AppleHUDHandover.flapWindow)
        #expect(afterwards)
    }

    @Test func aFlappingCableNeverBlocksKeysOrVolumeAndBrightness() {
        var h = AppleHUDHandover()
        for i in 0..<20 { _ = h.admits(i.isMultiple(of: 2) ? .charger : .unplugged, key: false, at: Double(i) * 0.5) }
        let charger = h.admits(.charger, key: false, at: 10), headphones = h.admits(.headphones, key: false, at: 10)
        #expect(!charger && !headphones)
        for kind in [AppleHUDHandover.Kind.volume, .brightness] {
            let change = h.admits(kind, key: false, at: 10), key = h.admits(kind, key: true, at: 10)
            #expect(change && key)
        }
    }

    @Test func pluggingInAFewTimesIsStillFollowedEachTime() {
        // Someone plugging in and out a few times in a row isn't a loose cable.
        var h = AppleHUDHandover()
        for i in 0..<AppleHUDHandover.flapLimit {
            let admitted = h.admits(i.isMultiple(of: 2) ? .charger : .unplugged, key: false, at: Double(i) * 2)
            #expect(admitted)
        }
    }
}
