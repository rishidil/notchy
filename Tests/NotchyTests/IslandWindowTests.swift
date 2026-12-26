import CoreGraphics
import Testing
@testable import NotchIsland

/// With a Dynamic Island the panel takes clicks and touches whenever the island shows, so its window must cover only the
/// island: transparent canvas around it would block other apps (it did, as a 780 × 900 pt window).
@Suite("Dynamic Island window frame", .serialized)
struct IslandWindowTests {
    /// A 14-inch MacBook Pro's screen.
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func frame(_ body: CGSize, offset: CGFloat = 0) -> CGRect {
        NotchViewModel.islandWindowFrame(screen: screen, body: body, offsetY: offset)
    }

    /// The window is centered on the screen, touches its top edge, and holds the whole island.
    private func expectHugs(_ f: CGRect, _ body: CGSize, offset: CGFloat = 0, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(f.midX == screen.midX, sourceLocation: sourceLocation)
        #expect(f.maxY == screen.maxY, sourceLocation: sourceLocation)
        #expect(f.width >= body.width && f.width <= body.width + 4, sourceLocation: sourceLocation)
        #expect(f.height >= offset + body.height && f.height <= offset + body.height + 4, sourceLocation: sourceLocation)
        #expect(f.width.truncatingRemainder(dividingBy: 2) == 0, sourceLocation: sourceLocation) // center on a whole point
    }

    @Test func closedIslandIsJustTheBand() {
        let body = CGSize(width: 185, height: 38)
        let f = frame(body)
        expectHugs(f, body)
        #expect(f.height < 50)
    }

    @Test func aLiveActivityLeavesTheRestOfTheScreenClickable() {
        // "Working" beside Apple's island, and a pop-up hanging below it.
        for body in [CGSize(width: 330, height: 38), CGSize(width: 420, height: 38 + 34), CGSize(width: 420, height: 38 + 62)] {
            let f = frame(body)
            expectHugs(f, body)
            // The middle of the screen, where the old 780 × 900 window sat, is outside it.
            #expect(!f.contains(CGPoint(x: screen.midX, y: screen.midY)))
            #expect(!f.contains(CGPoint(x: screen.midX - 300, y: screen.maxY - 200)))
        }
    }

    @Test func theHUDIsOneLineUnderTheBand() {
        // Volume or brightness (when Notchy shows them): the band plus one line.
        let body = CGSize(width: 330, height: 38 + 26)
        let f = frame(body)
        expectHugs(f, body)
        #expect(f.height < 80)
    }

    @Test func openIslandIsNeverClipped() {
        let body = CGSize(width: 640, height: 420)
        expectHugs(frame(body), body)
        // Even the widest, tallest island fits in the window, within the old canvas.
        let widest = CGSize(width: NotchViewModel.maxExpandedWidth, height: NotchViewModel.islandCanvasHeight - 24)
        let f = frame(widest)
        expectHugs(f, widest)
        #expect(f.width <= NotchViewModel.canvasWidth && f.height <= NotchViewModel.islandCanvasHeight)
    }

    @Test func slidDownBelowATallAppleIslandIncludesTheSlide() {
        let offset = DynamicIsland.panelOffset(islandBottom: 192, bandHeight: 32)
        #expect(offset > 0)
        let body = CGSize(width: 600, height: 300)
        expectHugs(frame(body, offset: offset), body, offset: offset)
    }

    @Test func neverTallerThanTheScreen() {
        let small = CGRect(x: 0, y: 0, width: 1280, height: 700)
        let f = NotchViewModel.islandWindowFrame(screen: small, body: CGSize(width: 600, height: 800), offsetY: 0)
        #expect(f.minY >= small.minY && f.maxY == small.maxY)
    }

    @Test func worksOnASecondScreen() {
        let second = CGRect(x: -1728, y: 200, width: 1728, height: 1117)
        let body = CGSize(width: 330, height: 38)
        let f = NotchViewModel.islandWindowFrame(screen: second, body: body, offsetY: 0)
        #expect(f.midX == second.midX && f.maxY == second.maxY)
    }

    @Test func coversBothSizesWhileAnimatingThenSettles() {
        let closed = frame(CGSize(width: 330, height: 38))
        let open = frame(CGSize(width: 640, height: 420))
        // Opening grows the window at once; closing keeps it big until the island has shrunk.
        let opening = NotchViewModel.islandWindowFrame(during: closed, to: open, screen: screen)
        #expect(opening.contains(open))
        #expect(opening.maxY == open.maxY && opening.midX == open.midX) // same top edge and center
        #expect(NotchViewModel.islandWindowFrame(during: open, to: closed, screen: screen) == open) // shrinking adds nothing
        // Nothing yet (first layout): straight to the target.
        #expect(NotchViewModel.islandWindowFrame(during: .zero, to: closed, screen: screen) == closed)
    }

    @Test func growingNeverReachesPastTheScreen() {
        // A short screen: the island's target already fills its height, so the overshoot room can't add any more, or
        // the window would reach onto a display below.
        let short = CGRect(x: 0, y: 300, width: 1280, height: 700)
        let closed = NotchViewModel.islandWindowFrame(screen: short, body: CGSize(width: 185, height: 38), offsetY: 0)
        let tall = NotchViewModel.islandWindowFrame(screen: short, body: CGSize(width: 640, height: 800), offsetY: 0)
        #expect(tall.height == short.height)
        let opening = NotchViewModel.islandWindowFrame(during: closed, to: tall, screen: short)
        #expect(short.contains(opening))
        #expect(opening.contains(tall) && opening.maxY == short.maxY && opening.midX == short.midX)
        // A narrow screen caps the width the same way.
        let narrow = CGRect(x: 0, y: 0, width: 640, height: 900)
        let small = NotchViewModel.islandWindowFrame(screen: narrow, body: CGSize(width: 185, height: 38), offsetY: 0)
        let wide = CGRect(x: 0, y: 900 - 420, width: 640, height: 420)
        let widening = NotchViewModel.islandWindowFrame(during: small, to: wide, screen: narrow)
        #expect(narrow.contains(widening))
    }

    @Test func theRegularMeasurementWaitsWhileAsleepHandingOverOrSwitchingDesktops() {
        // `updateIsland()` measures only through this gate.
        #expect(NotchViewModel.measuresIsland(awake: true, handingOver: false, switchingSpaces: false))
        #expect(!NotchViewModel.measuresIsland(awake: false, handingOver: false, switchingSpaces: false)) // display asleep
        #expect(!NotchViewModel.measuresIsland(awake: true, handingOver: true, switchingSpaces: false))
        #expect(!NotchViewModel.measuresIsland(awake: true, handingOver: false, switchingSpaces: true))
    }

    @MainActor @Test func followsTheViewModel() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.notchSize = CGSize(width: 185, height: 32)
        // Closed and idle: just the band.
        let idle = vm.islandWindowFrame(screenFrame: screen)
        expectHugs(idle, vm.shapeSize)
        #expect(idle.height < 50)
        // A pop-up under the band: a little taller, still nowhere near the middle of the screen.
        _ = vm.present(.toast(symbol: "timer", text: "Timer set for 5 minutes", tint: .orange), for: 5)
        let hud = vm.islandWindowFrame(screenFrame: screen)
        expectHugs(hud, vm.shapeSize)
        #expect(hud.height > idle.height && hud.height < 100)
        // Apple's island opens below the band: the window grows by the slide. Applied directly, so the test doesn't
        // depend on whether the display is awake (`updateIsland` measures only then).
        vm.applyIsland(DynamicIsland.Measurement(width: 330, bottom: 192), animation: .default)
        #expect(vm.panelOffsetY > 0)
        let slid = vm.islandWindowFrame(screenFrame: screen)
        expectHugs(slid, vm.shapeSize, offset: vm.panelOffsetY)
        #expect(slid.height > hud.height)
    }

    // MARK: Room for the spring's overshoot

    @Test func growingLeavesRoomForTheSpringsOvershoot() {
        let closed = frame(CGSize(width: 185, height: 38))
        let open = frame(CGSize(width: 640, height: 420))
        let opening = NotchViewModel.islandWindowFrame(during: closed, to: open, screen: screen)
        // Spring at damping 0.8: about 1.5% past the end. The window allows more on each side and at the bottom.
        let overshootW = (open.width - closed.width) * 0.015, overshootH = (open.height - closed.height) * 0.015
        #expect(opening.width >= open.width + 2 * overshootW)
        #expect(opening.height >= open.height + overshootH)
        #expect(opening.width.truncatingRemainder(dividingBy: 2) == 0)
        // Never past the old canvas.
        let widest = frame(CGSize(width: NotchViewModel.canvasWidth, height: NotchViewModel.islandCanvasHeight))
        let huge = NotchViewModel.islandWindowFrame(during: closed, to: widest, screen: screen)
        #expect(huge.width <= 2 * ceil(NotchViewModel.canvasWidth / 2) && huge.height <= NotchViewModel.islandCanvasHeight)
    }

    /// Switching between tabs of the same width (different heights) before the window shrank added the overshoot room
    /// again on top of the room already there, so the window grew wider with every switch (656, 670, 684…) and its
    /// transparent edge could catch clicks. The room is measured from the target now, so it never piles up.
    @Test func quickTabSwitchesDontKeepWideningTheWindow() {
        let closed = frame(CGSize(width: 188, height: 38))
        var current = closed, last = closed
        var smallest: CGSize? = nil
        var widths: [CGFloat] = []
        for height in [300, 420, 260, 380, 340] as [CGFloat] {
            let target = frame(CGSize(width: 642, height: height))
            guard let step = NotchViewModel.islandWindowStep(current: current, lastTarget: last, target: target,
                                                             screen: screen, smallest: smallest) else { continue }
            if let set = step.setNow { current = set }
            last = target
            smallest = step.smallest // the delayed shrink never runs: every switch comes before it
            widths.append(current.width)
        }
        #expect(Set(widths).count == 1, "the window's width stays put across same-width switches: \(widths)")
        let open = frame(CGSize(width: 642, height: 300)).width
        #expect(widths[0] <= open + 2 * ceil((open - closed.width) * NotchViewModel.overshootAllowance / 2))
    }
}
