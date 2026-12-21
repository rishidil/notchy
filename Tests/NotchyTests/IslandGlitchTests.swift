import AppKit
import Testing
@testable import NotchIsland

/// Glitches seen on a MacBook Pro with Apple's Dynamic Island: the island jumping around while switching desktops, and
/// blinking away while switching tabs.
@Suite("Island stays still", .serialized)
struct IslandGlitchTests {
    typealias M = DynamicIsland.Measurement
    private let pill = M(width: 126, bottom: 29)

    // MARK: Switching desktops

    @Test func holdsUntilTwoReadingsAgree() {
        var hold = SpaceSwitchHold()
        #expect(!hold.isActive)
        #expect(hold.begin() == SpaceSwitchHold.settleDelay)
        #expect(hold.isActive)
        // Mid-slide readings: missing, tiny, too wide. None of them is laid out.
        #expect(hold.check(nil) == .wait(SpaceSwitchHold.recheckInterval))
        #expect(hold.check(M(width: 40, bottom: 20)) == .wait(SpaceSwitchHold.recheckInterval))
        #expect(hold.check(M(width: 400, bottom: 29)) == .wait(SpaceSwitchHold.recheckInterval))
        #expect(hold.isActive)
        // Settled: the same size twice (a point of wobble is the same).
        #expect(hold.check(pill) == .wait(SpaceSwitchHold.recheckInterval))
        #expect(hold.check(M(width: 127, bottom: 29)) == .apply(M(width: 127, bottom: 29)))
        #expect(!hold.isActive)
    }

    @Test func neverHoldsForever() {
        var hold = SpaceSwitchHold()
        _ = hold.begin()
        var step = SpaceSwitchHold.Step.wait(0)
        var checks = 0
        while case .wait = step, checks < 20 {
            checks += 1
            step = hold.check(M(width: CGFloat(100 + checks * 10), bottom: 29)) // still moving
        }
        #expect(checks == SpaceSwitchHold.maxChecks)
        #expect(!hold.isActive)
    }

    @Test func anotherSwitchRestartsTheHold() {
        var hold = SpaceSwitchHold()
        _ = hold.begin()
        _ = hold.check(pill)
        // A second swipe before the first settled: the earlier reading doesn't count.
        _ = hold.begin()
        #expect(hold.check(pill) == .wait(SpaceSwitchHold.recheckInterval))
        #expect(hold.check(pill) == .apply(pill))
    }

    @MainActor @Test func theLayoutDoesntMoveDuringASwitch() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.notchSize = CGSize(width: 185, height: 32)
        vm.applyIsland(pill, animation: .default)
        let gap = vm.islandGap, bottom = vm.islandBottom
        // Apple's island measures off-center and tiny mid-slide.
        vm.measureIsland = { M(width: 40, bottom: 12) }
        _ = vm.spaceHold.begin()
        vm.updateIsland()
        #expect(vm.islandGap == gap && vm.islandBottom == bottom)
        vm.spaceHold.cancel()
        vm.measureIsland = nil
    }

    // MARK: Giving the keyboard back

    @MainActor final class SpyWindow: HandbackWindow {
        var calls: [String] = []
        func makeKeyAndOrderFront(_ sender: Any?) { calls.append("key") }
        func orderOut(_ sender: Any?) { calls.append("out") }
    }

    @MainActor @Test func droppingTheKeyboardNeverOrdersTheIslandOut() {
        let panel = SpyWindow(), sink = SpyWindow()
        KeyboardHandback.drop(from: panel, via: sink)
        // The island is untouched, so it can't blink; the sink takes the keyboard and leaves the screen.
        #expect(panel.calls.isEmpty)
        #expect(sink.calls == ["key", "out"])
    }

    @MainActor @Test func theSinkIsOnlyKeyableWhileHandingBack() {
        let sink = KeySinkPanel(contentRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        #expect(!sink.canBecomeKey && !sink.canBecomeMain)
        sink.accepting = true
        #expect(sink.canBecomeKey)
    }
}
