import Foundation
import Testing
@testable import NotchIsland

@Suite("Handing volume and brightness over to Apple's island")
struct AppleHUDHandoverTests {
    typealias M = DynamicIsland.Measurement
    private let pill = M(width: 126, bottom: 29)
    private let hud = M(width: 300, bottom: 60)

    private func next(_ step: AppleHUDHandover.Step) -> TimeInterval? {
        if case .apply(_, let next) = step { return next }
        return nil
    }

    private func shown(_ step: AppleHUDHandover.Step) -> M? {
        switch step {
        case .apply(let m, _), .finish(let m): return m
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

    @Test func followsAppleGrowingWithinOneFastIntervalAndStopsAfterItShrinks() throws {
        var h = AppleHUDHandover()
        // First time: nothing learned yet, so Notchy lays out around what's there now.
        #expect(h.begin(.volume, at: 0, current: pill, predict: true) == pill)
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
        _ = h.begin(.volume, at: 0, current: pill, predict: true)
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

    @Test func makesRoomStraightAwayForAHUDAppleHasShownBefore() {
        var h = AppleHUDHandover()
        _ = h.begin(.brightness, at: 0, current: pill, predict: true)
        _ = run(&h) { t in (0.05..<1).contains(t) ? hud : pill }
        #expect(h.learned[.brightness] == hud)

        // Next press: the remembered size is laid out in the same turn, before any measurement.
        #expect(h.begin(.brightness, at: 20, current: pill, predict: true) == hud)
        // While Apple's island is still animating up, Notchy doesn't shrink back to the half-grown size.
        let half = M(width: 200, bottom: 40)
        #expect(shown(h.sample(half, at: 20.05)) == hud)
    }

    @Test func changesNotchyMadeItselfDontJumpToARememberedSize() {
        var h = AppleHUDHandover()
        _ = h.begin(.volume, at: 0, current: pill, predict: true)
        _ = run(&h) { t in (0.05..<1).contains(t) ? hud : pill }
        #expect(h.begin(.volume, at: 30, current: pill, predict: false) == pill)
        #expect(shown(h.sample(pill, at: 30.03)) == pill)
    }

    @Test func stopsQuicklyWhenAppleDoesntGrowAndForgetsAWrongGuess() {
        var h = AppleHUDHandover()
        _ = h.begin(.volume, at: 0, current: pill, predict: true)
        _ = run(&h) { t in (0.05..<1).contains(t) ? hud : pill }

        // Apple's island doesn't show it this time (an external display, say): the guess goes back and is forgotten.
        _ = h.begin(.volume, at: 50, current: pill, predict: true)
        let result = run(&h, from: 50) { _ in pill }
        #expect(result.end - 50 < AppleHUDHandover.growthWindow + AppleHUDHandover.fastInterval + 0.01)
        #expect(result.applied.last?.1 == pill)
        #expect(h.learned[.volume] == nil)
    }

    @Test func holdingTheKeyKeepsTheBurstGoingButNeverForever() {
        var h = AppleHUDHandover()
        _ = h.begin(.volume, at: 0, current: pill, predict: true)
        var t = 0.0
        var stopped = false
        // Key repeats every 80 ms for 2 s while Apple's island shows the HUD.
        while t < 2 {
            t += 0.04
            if t.truncatingRemainder(dividingBy: 0.08) < 0.04 { _ = h.begin(.volume, at: t, current: hud, predict: true) }
            if case .finish = h.sample(hud, at: t) { stopped = true }
        }
        #expect(!stopped && h.isActive)
        // Apple's island stuck large (some other card): the burst still ends, and the regular measurement takes over.
        var last = AppleHUDHandover.Step.apply(nil, next: 0)
        while case .apply = last, t < 20 { t += 0.1; last = h.sample(hud, at: t) }
        #expect(!h.isActive)
        #expect(t <= 2 + AppleHUDHandover.maxDuration + 0.2)
    }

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

    @Test @MainActor func modelHandsOverOnAVolumeChangeWithoutWaitingForThePoll() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.notchSize = CGSize(width: 126, height: 32)
        var island = M(width: 126, bottom: 29)
        vm.measureIsland = { island }
        vm.expand(allowBrief: false)
        defer { vm.collapse() }
        vm.updateIsland()
        let before = vm.islandBottom
        // Apple's island has grown; a volume change arrives: Notchy re-lays out in the same turn, no poll needed.
        island = M(width: 300, bottom: 80)
        vm.appleHUDChanged(.volume, predict: true)
        #expect(vm.islandBottom == 80 && vm.islandBottom != before)
        #expect(vm.isFloating)
        #expect(vm.hudHandover.isActive)
        // While the burst measures, the slow poll stays out of the way.
        island = M(width: 126, bottom: 29)
        vm.updateIsland()
        #expect(vm.islandBottom == 80)
        vm.hudHandover.cancel()
        vm.handoverTimer?.invalidate()
    }

    @Test @MainActor func nothingHappensWithoutAppleIslandOrWhileNotchyIsHidden() {
        let flat = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        flat.measureIsland = { M(width: 300, bottom: 80) }
        flat.appleHUDChanged(.volume, predict: true)
        #expect(!flat.hudHandover.isActive && flat.handoverTimer == nil)

        let hidden = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        hidden.measureIsland = { M(width: 300, bottom: 80) }
        #expect(hidden.isHiddenIdle)
        hidden.appleHUDChanged(.brightness, predict: true)
        #expect(!hidden.hudHandover.isActive && hidden.handoverTimer == nil)
    }
}
