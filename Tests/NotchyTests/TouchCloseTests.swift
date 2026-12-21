import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

/// Touchscreen Macs: the island closes by itself after you stop touching it, and swiping up closes it.
/// (Bug on 1.25.0: an island opened with a finger stayed open until you clicked.)
@MainActor
@Suite struct TouchCloseTests {
    private func sample(_ phase: TouchInput.Phase, _ x: CGFloat, _ y: CGFloat, t: TimeInterval,
                        scrolling: Bool = false) -> TouchInput.Sample {
        TouchInput.Sample(phase: phase, location: CGPoint(x: x, y: y), time: t, inScrollingContent: scrolling)
    }

    /// Opens the island the way a finger does: lands on it, taps (SwiftUI's tap), lifts. The pointer rests elsewhere.
    private func tapOpen(_ vm: NotchViewModel, pointer: CGPoint = CGPoint(x: 900, y: 900)) {
        vm.handleTouch(sample(.began, 500, 990, t: 0), onIsland: true, pointer: pointer)
        vm.handleTap()
        vm.handleTouch(sample(.ended, 500, 990, t: 0.1), onIsland: true, pointer: pointer)
    }

    /// Stands in for the main queue's timer: holds the close after the last touch until the test moves time on.
    @MainActor final class ManualClock {
        private(set) var now: TimeInterval = 0
        private var pending: [(due: TimeInterval, work: DispatchWorkItem)] = []
        /// Delays asked for, in order (cancelled ones included).
        private(set) var requested: [TimeInterval] = []

        func attach(to vm: NotchViewModel) {
            vm.scheduleTouchWork = { delay, work in
                self.requested.append(delay)
                self.pending.append((self.now + delay, work))
            }
        }

        var hasLiveWork: Bool { pending.contains { !$0.work.isCancelled } }

        /// Moves time on, running (in order) every work item that falls due, including ones they schedule.
        func advance(_ seconds: TimeInterval) {
            let target = now + seconds
            while let i = pending.indices.filter({ pending[$0].due <= target }).min(by: { pending[$0].due < pending[$1].due }) {
                let item = pending.remove(at: i)
                now = item.due
                if !item.work.isCancelled { item.work.perform() }
            }
            now = target
        }
    }

    /// A view model whose touch timing runs on a manual clock and that never reads this Mac's real mouse.
    private func touchVM() -> (NotchViewModel, ManualClock) {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.pointerInput = .init(location: { CGPoint(x: 900, y: 900) }, buttonDown: { false }, onIsland: { false })
        let clock = ManualClock()
        clock.attach(to: vm)
        return (vm, clock)
    }

    /// Waits for a condition that the main queue settles (hover's own close), with a generous timeout.
    private func eventually(timeout: TimeInterval = 10, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    // MARK: Regression tests (fail on 1.25.0)

    @Test func aTouchedIslandClosesByItselfAfterTheDelay() {
        let (vm, clock) = touchVM()
        tapOpen(vm)
        #expect(vm.isExpanded)
        #expect(clock.requested.last == vm.touchCloseDelay) // the usual five seconds
        clock.advance(vm.touchCloseDelay - 0.01)
        #expect(vm.isExpanded) // not before the delay
        clock.advance(0.02)
        #expect(!vm.isExpanded)
    }

    @Test func anIslandTappedOpenWithoutAReportedTouchStillClosesByItself() {
        // If macOS doesn't mark the finger as a touch, a tap with the pointer off the island still can't be a mouse.
        let (vm, clock) = touchVM()
        vm.handleTap()
        #expect(vm.isExpanded)
        clock.advance(vm.touchCloseDelay)
        #expect(!vm.isExpanded)
    }

    @Test func swipingUpWithAFingerClosesTheIsland() {
        let (vm, _) = touchVM()
        vm.expand()
        vm.handleTouch(sample(.began, 500, 900, t: 0), onIsland: true)
        vm.handleTouch(sample(.moved, 502, 920, t: 0.05), onIsland: true)
        #expect(vm.isExpanded)
        vm.handleTouch(sample(.moved, 503, 945, t: 0.1), onIsland: true)
        #expect(!vm.isExpanded) // closes while the finger is still moving, like iPhone
    }

    // MARK: What keeps it open

    @Test func touchingAgainRestartsTheDelay() {
        let (vm, clock) = touchVM()
        tapOpen(vm)
        clock.advance(3)
        vm.handleTouch(sample(.began, 500, 950, t: 1), onIsland: true)
        clock.advance(10) // finger still down well past the first deadline
        #expect(vm.isExpanded)
        vm.handleTouch(sample(.ended, 500, 950, t: 2), onIsland: true)
        clock.advance(vm.touchCloseDelay - 0.01)
        #expect(vm.isExpanded) // the delay starts again from the last touch
        clock.advance(0.02)
        #expect(!vm.isExpanded)
    }

    @Test func typingKeepsATouchedIslandOpen() {
        let (vm, clock) = touchVM()
        tapOpen(vm)
        vm.composerActive = true
        vm.panelIsKey = true
        clock.advance(60)
        #expect(vm.isExpanded)
        vm.composerActive = false
        clock.advance(1) // re-checked about once a second
        #expect(!vm.isExpanded)
    }

    @Test func anIslandOpenedFromTheMenuBarStaysOpenAfterATouch() {
        let (vm, clock) = touchVM()
        vm.toggleFromMenuBar()
        vm.handleTouch(sample(.began, 500, 950, t: 0), onIsland: true)
        vm.handleTouch(sample(.ended, 500, 950, t: 0.1), onIsland: true)
        clock.advance(60)
        #expect(vm.isExpanded) // stays until a second tap on the button or a tap elsewhere
    }

    @Test func aTapElsewhereClosesATouchedIsland() {
        let (vm, _) = touchVM()
        tapOpen(vm)
        vm.pressedElsewhere()
        #expect(!vm.isExpanded)
    }

    @Test func aMouseClickElsewhereDoesNothingWithoutATouch() {
        let (vm, _) = touchVM()
        vm.expand()
        vm.pressedElsewhere()
        #expect(vm.isExpanded)
    }

    // MARK: Pointer left behind by a touch

    @Test func aPointerLeftOnTheIslandByATouchIsNotHovering() {
        let (vm, clock) = touchVM()
        let parked = CGPoint(x: 500, y: 990)
        tapOpen(vm, pointer: parked)
        #expect(vm.pointerParkedByTouch(at: parked))
        #expect(vm.pointerParkedByTouch(at: CGPoint(x: 501, y: 989))) // tiny jitter is still parked
        clock.advance(vm.touchCloseDelay)
        #expect(!vm.isExpanded)
        #expect(vm.pointerParkedByTouch(at: parked)) // and it doesn't open it again
    }

    @Test func movingTheMouseAfterATouchHandsHoveringBack() async {
        let (vm, clock) = touchVM()
        tapOpen(vm, pointer: CGPoint(x: 500, y: 990))
        #expect(!vm.pointerParkedByTouch(at: CGPoint(x: 700, y: 700))) // the mouse moved
        #expect(!vm.touch.isActive)
        #expect(!clock.hasLiveWork) // the touch close is called off: the pointer decides now
        vm.setHovering(false) // it's off the island: closes like any pointer leaving (hover's own short delay)
        #expect(await eventually { !vm.isExpanded })
    }

    @Test func movingTheMouseOntoTheIslandAfterATouchKeepsItOpen() {
        let (vm, clock) = touchVM()
        tapOpen(vm, pointer: CGPoint(x: 500, y: 990))
        #expect(!vm.pointerParkedByTouch(at: CGPoint(x: 520, y: 980)))
        vm.setHovering(true)
        clock.advance(60)
        #expect(vm.isExpanded) // the mouse is on it now: the touch delay no longer applies
    }

    @Test func aSidewaysFingerDragDoesNotCloseTheIsland() {
        let (vm, _) = touchVM()
        vm.expand()
        vm.handleTouch(sample(.began, 500, 900, t: 0), onIsland: true)
        vm.handleTouch(sample(.moved, 560, 910, t: 0.1), onIsland: true)
        vm.handleTouch(sample(.moved, 600, 960, t: 0.2), onIsland: true) // went sideways first: a slider, not a swipe
        vm.handleTouch(sample(.ended, 600, 960, t: 0.25), onIsland: true)
        #expect(vm.isExpanded)
    }

    @Test func swipingDownOrInAListDoesNotClose() {
        let (vm, _) = touchVM()
        vm.expand()
        vm.handleTouch(sample(.began, 500, 900, t: 0), onIsland: true)
        vm.handleTouch(sample(.moved, 500, 850, t: 0.1), onIsland: true)
        vm.handleTouch(sample(.ended, 500, 850, t: 0.2), onIsland: true)
        #expect(vm.isExpanded)
        vm.handleTouch(sample(.began, 500, 900, t: 1, scrolling: true), onIsland: true)
        vm.handleTouch(sample(.moved, 500, 980, t: 1.1), onIsland: true) // scrolls the list instead
        vm.handleTouch(sample(.ended, 500, 980, t: 1.2), onIsland: true)
        #expect(vm.isExpanded)
    }

    @Test func aSwipeThatStartsOffTheIslandDoesNotClose() {
        let (vm, _) = touchVM()
        vm.expand()
        vm.handleTouch(sample(.began, 500, 900, t: 0), onIsland: false)
        vm.handleTouch(sample(.moved, 500, 980, t: 0.1), onIsland: false)
        #expect(vm.isExpanded)
    }

    // MARK: Pure decisions

    @Test func swipeThresholds() {
        // Far enough up while the finger is down.
        #expect(TouchSwipe.isDismiss(dx: 0, dy: 40, elapsed: 1, lifted: false))
        #expect(TouchSwipe.isDismiss(dx: 19, dy: 40, elapsed: 1, lifted: false))
        #expect(!TouchSwipe.isDismiss(dx: 21, dy: 40, elapsed: 1, lifted: false)) // too diagonal
        #expect(!TouchSwipe.isDismiss(dx: 0, dy: 39, elapsed: 0.05, lifted: false)) // not yet
        #expect(!TouchSwipe.isDismiss(dx: 0, dy: -60, elapsed: 0.1, lifted: true)) // down
        // A quick flick when the finger lifts.
        #expect(TouchSwipe.isDismiss(dx: 0, dy: 20, elapsed: 0.05, lifted: true)) // 400 pt/s
        #expect(!TouchSwipe.isDismiss(dx: 0, dy: 20, elapsed: 0.2, lifted: true)) // 100 pt/s: a slow nudge
        #expect(!TouchSwipe.isDismiss(dx: 0, dy: 10, elapsed: 0.01, lifted: true)) // too short
        #expect(!TouchSwipe.isDismiss(dx: 0, dy: 20, elapsed: 0.05, lifted: false))
        #expect(!TouchSwipe.isDismiss(dx: 0, dy: 20, elapsed: 0, lifted: true))
    }

    @Test func swipeStartRules() {
        #expect(TouchSwipe.canStart(expanded: true, onIsland: true, inScrollingContent: false))
        #expect(!TouchSwipe.canStart(expanded: false, onIsland: true, inScrollingContent: false))
        #expect(!TouchSwipe.canStart(expanded: true, onIsland: false, inScrollingContent: false))
        #expect(!TouchSwipe.canStart(expanded: true, onIsland: true, inScrollingContent: true))
    }

    @Test func aSwipeFiresOncePerFinger() {
        var s = TouchSwipe()
        var r: Bool
        s.began(at: .zero, time: 0, eligible: true)
        r = s.moved(to: CGPoint(x: 0, y: 50), time: 0.1); #expect(r)
        r = s.moved(to: CGPoint(x: 0, y: 100), time: 0.2); #expect(!r)
        r = s.ended(at: CGPoint(x: 0, y: 120), time: 0.25); #expect(!r)
        s.began(at: .zero, time: 1, eligible: false)
        r = s.moved(to: CGPoint(x: 0, y: 100), time: 1.1); #expect(!r)
    }

    @Test func onlyLeftButtonPointerEventsFromAFingerAreTouches() {
        #expect(TouchInput.isTouchMouseEvent(type: .leftMouseDown, subtype: { .touch }))
        #expect(TouchInput.isTouchMouseEvent(type: .leftMouseDragged, subtype: { .touch }))
        #expect(TouchInput.isTouchMouseEvent(type: .leftMouseUp, subtype: { .touch }))
        #expect(!TouchInput.isTouchMouseEvent(type: .leftMouseDown, subtype: { .mouseEvent }))
        #expect(!TouchInput.isTouchMouseEvent(type: .rightMouseDown, subtype: { .touch }))
        // Never asks other events for a subtype (AppKit raises for, say, key or scroll events).
        #expect(!TouchInput.isTouchMouseEvent(type: .scrollWheel, subtype: { Issue.record("asked"); return .touch }))
        #expect(!TouchInput.isTouchMouseEvent(type: .keyDown, subtype: { Issue.record("asked"); return .touch }))
        #expect(TouchInput.carriesTouches(.directTouch) && TouchInput.carriesTouches(.gesture))
        #expect(!TouchInput.carriesTouches(.leftMouseDown))
    }

    @Test func touchPhases() {
        #expect(TouchInput.phase(.began) == .began)
        #expect(TouchInput.phase(.moved) == .moved)
        #expect(TouchInput.phase(.ended) == .ended)
        #expect(TouchInput.phase(.cancelled) == .cancelled)
        #expect(TouchInput.phase(.stationary) == nil)
    }

    @Test func aFingerReportedTwiceCountsOnce() {
        var s = TouchStream()
        var r: Bool
        r = s.accept(.began, from: .directTouch, finger: 1); #expect(r)
        r = s.accept(.began, from: .touchMouse); #expect(!r)           // the same finger as a pointer event
        r = s.accept(.moved, from: .touchMouse); #expect(!r)
        r = s.accept(.began, from: .directTouch, finger: 2); #expect(!r) // a second finger
        r = s.accept(.moved, from: .directTouch, finger: 2); #expect(!r)
        r = s.accept(.moved, from: .directTouch, finger: 1); #expect(r)
        #expect(s.isTouching)
        r = s.accept(.ended, from: .touchMouse); #expect(!r)
        r = s.accept(.ended, from: .directTouch, finger: 1); #expect(r)
        #expect(!s.isTouching)
        r = s.accept(.began, from: .touchMouse); #expect(r)             // the next finger may come either way
        r = s.accept(.ended, from: .touchMouse); #expect(r)
    }

    @Test func pointerEventsMarkedAsTouchAreRecognised() throws {
        // A real event as macOS builds it: a left-button press whose subtype says it came from a finger.
        let cg = try #require(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                      mouseCursorPosition: CGPoint(x: 10, y: 10), mouseButton: .left))
        cg.setIntegerValueField(.mouseEventSubtype, value: Int64(NSEvent.EventSubtype.touch.rawValue))
        let event = try #require(NSEvent(cgEvent: cg))
        #expect(TouchInput.isTouchMouseEvent(type: event.type, subtype: { event.subtype }))
        let plainCG = try #require(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                           mouseCursorPosition: .zero, mouseButton: .left))
        let plain = try #require(NSEvent(cgEvent: plainCG))
        #expect(!TouchInput.isTouchMouseEvent(type: plain.type, subtype: { plain.subtype }))
    }

    @Test func idleCloseDecision() {
        typealias S = NotchViewModel.TouchIdleStep
        #expect(NotchViewModel.touchIdleStep(touchActive: true, fingerDown: false, openedFromMenuBar: false, keptOpen: false) == S.close)
        #expect(NotchViewModel.touchIdleStep(touchActive: true, fingerDown: false, openedFromMenuBar: false, keptOpen: true) == S.wait)
        #expect(NotchViewModel.touchIdleStep(touchActive: true, fingerDown: true, openedFromMenuBar: false, keptOpen: false) == S.nothing)
        #expect(NotchViewModel.touchIdleStep(touchActive: true, fingerDown: false, openedFromMenuBar: true, keptOpen: false) == S.nothing)
        #expect(NotchViewModel.touchIdleStep(touchActive: false, fingerDown: false, openedFromMenuBar: false, keptOpen: false) == S.nothing)
    }

    // MARK: Review fixes

    @Test func aLostFingerLiftDoesNotBreakHoveringOrTheTimedClose() {
        let (vm, clock) = touchVM()
        vm.expand()
        vm.handleTouch(sample(.began, 500, 990, t: 10), onIsland: true) // the lift never arrives (a menu took it)
        let moved = CGPoint(x: 700, y: 700)
        #expect(vm.pointerParkedByTouch(at: moved)) // a finger is down, by our count
        #expect(!vm.endStuckTouch(now: 10.5))         // too soon to tell
        #expect(vm.endStuckTouch(now: 11.5))          // silent for a second with no button down: it lifted
        #expect(!vm.touch.fingerDown)
        #expect(!vm.pointerParkedByTouch(at: moved))  // the moved mouse hovers again
        clock.advance(vm.touchCloseDelay)             // (and the timed close was scheduled for the lost lift)
        #expect(clock.requested == [vm.touchCloseDelay])
    }

    @Test func aFingerHeldStillWithTheButtonDownIsNotStuck() {
        let (vm, _) = touchVM()
        vm.pointerInput.buttonDown = { true }
        vm.handleTouch(sample(.began, 500, 990, t: 10), onIsland: true)
        #expect(!vm.endStuckTouch(now: 30))
        #expect(vm.touch.fingerDown)
    }

    @Test func aForgottenFingerLetsTheNextTouchIn() {
        var s = TouchStream()
        var r = s.accept(.began, from: .directTouch, finger: 1); #expect(r)
        s.reset() // its lift was lost
        r = s.accept(.began, from: .directTouch, finger: 2); #expect(r)
    }

    @Test func aTrackpadClickMarkedAsTouchIsNotAFinger() throws {
        // Until a touchscreen Mac shows otherwise, only direct NSTouches count: a trackpad click may carry `.touch`.
        let panel = NotchPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless],
                               backing: .buffered, defer: true)
        let cg = try #require(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                      mouseCursorPosition: CGPoint(x: 10, y: 10), mouseButton: .left))
        cg.setIntegerValueField(.mouseEventSubtype, value: Int64(NSEvent.EventSubtype.touch.rawValue))
        let event = try #require(NSEvent(cgEvent: cg))
        #expect(panel.touchSamples(from: event).isEmpty)
    }

    @Test func aQuickMouseClickOnTheIslandDoesNotStartTheTouchTimer() {
        // Clicked before the next hover sample: the pointer is on the island, so it's a mouse, not a finger.
        let (vm, clock) = touchVM()
        vm.pointerInput.onIsland = { true }
        vm.handleTap()
        #expect(vm.isExpanded)
        #expect(clock.requested.isEmpty)
        #expect(!vm.touch.isActive)
    }

    @Test func thePointerMovingToWhereTheFingerLiftedStaysParked() {
        let (vm, clock) = touchVM()
        tapOpen(vm, pointer: CGPoint(x: 900, y: 900)) // the pointer was elsewhere when the finger lifted at (500, 990)
        #expect(vm.pointerParkedByTouch(at: CGPoint(x: 500, y: 990))) // macOS moved it under the finger afterwards
        clock.advance(vm.touchCloseDelay)
        #expect(!vm.isExpanded)
    }

    @Test func aTouchCloseNeverClosesALaterOpening() {
        let (vm, clock) = touchVM()
        tapOpen(vm)
        clock.advance(3)
        vm.collapse()
        vm.expand() // opened again another way (a shortcut or a link)
        clock.advance(2.5) // past the first opening's deadline
        #expect(vm.isExpanded)
    }

    @Test func aFingerOnAListThatScrollsIsFound() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        let host = NSHostingView(rootView: ScrollView {
            VStack(spacing: 0) { ForEach(0..<40) { Text("Row \($0)").frame(height: 20) } }
        }.frame(width: 300, height: 200))
        host.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        #expect(NotchPanel.verticalScroller(in: host, containing: CGPoint(x: 150, y: 100)))
        let short = NSHostingView(rootView: ScrollView { Text("One row") }.frame(width: 300, height: 200))
        short.frame = host.frame
        window.contentView = short
        short.layoutSubtreeIfNeeded()
        #expect(!NotchPanel.verticalScroller(in: short, containing: CGPoint(x: 150, y: 100)))
    }

    // MARK: CodeRabbit fixes

    @Test func typingAToDoKeepsATouchedIslandOpen() {
        // The To-Do field reports its focus like the AI and Agents composers, so the timed close waits for it.
        let (vm, clock) = touchVM()
        tapOpen(vm)
        vm.composerActive = true // what TodoTab's field now sets while it has focus
        vm.panelIsKey = true
        clock.advance(30)
        #expect(vm.isExpanded)
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/NotchIsland/FeatureTabs.swift")
        let source = (try? String(contentsOf: path, encoding: .utf8)) ?? ""
        var todo = ""
        if let start = source.range(of: "struct TodoTab") { todo = String(source[start.lowerBound...].prefix(2500)) }
        #expect(todo.contains(".onChange(of: focused) { vm.composerActive = $0 }"))
        #expect(todo.contains(".onDisappear { vm.composerActive = false }"))
    }

    @Test func aSecondUnreportedTapClosesByItselfToo() {
        let (vm, clock) = touchVM()
        vm.handleTap()
        clock.advance(vm.touchCloseDelay)
        #expect(!vm.isExpanded)
        vm.handleTap() // the pointer hasn't moved: the first session still parks it
        #expect(vm.isExpanded)
        clock.advance(vm.touchCloseDelay)
        #expect(!vm.isExpanded)
    }
}
