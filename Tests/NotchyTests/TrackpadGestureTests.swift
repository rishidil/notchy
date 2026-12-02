import AppKit
import Testing
@testable import NotchIsland

@Suite("Two-finger tab swipe")
struct TrackpadGestureTests {
    /// Feeds one trackpad gesture (began, changed…, ended); returns what fired along the way.
    private func swipe(_ s: inout TabSwipe, _ steps: [(CGFloat, CGFloat)], inverted: Bool = true,
                       end: Bool = true) -> [TabSwipe.Direction] {
        var fired: [TabSwipe.Direction] = []
        for (i, (dx, dy)) in steps.enumerated() {
            if let d = s.update(phase: i == 0 ? .began : .changed, momentumPhase: [], precise: true,
                                deltaX: dx, deltaY: dy, inverted: inverted) { fired.append(d) }
        }
        if end, let d = s.update(phase: .ended, momentumPhase: [], precise: true, deltaX: 0, deltaY: 0, inverted: inverted) {
            fired.append(d)
        }
        return fired
    }

    private let left: [(CGFloat, CGFloat)] = Array(repeating: (-15, 1), count: 8)  // fingers move left, natural scrolling
    private let right: [(CGFloat, CGFloat)] = Array(repeating: (15, -1), count: 8)

    @Test func fingersLeftAndRight() {
        var s = TabSwipe()
        #expect(swipe(&s, left) == [.left])
        #expect(swipe(&s, right) == [.right])
    }

    @Test func respectsTraditionalScrollDirection() {
        // Natural scrolling off: the deltas point the other way, the fingers didn't.
        var s = TabSwipe()
        #expect(swipe(&s, right, inverted: false) == [.left])
        #expect(swipe(&s, left, inverted: false) == [.right])
    }

    @Test func collapsingForgetsAHalfFinishedSwipe() {
        var s = TabSwipe()
        #expect(swipe(&s, Array(left.prefix(3)), end: false).isEmpty) // 45 pt: not yet a swipe
        s.reset()                                                      // the island collapsed mid-gesture
        for _ in 0..<3 {                                               // the rest of that gesture after reopening
            #expect(s.update(phase: .changed, momentumPhase: [], precise: true,
                             deltaX: -15, deltaY: 1, inverted: true) == nil)
        }
    }

    @Test func firesOncePerGesture() {
        var s = TabSwipe()
        #expect(swipe(&s, Array(repeating: (-15, 0), count: 30)) == [.left]) // keeps going: still one tab
        #expect(swipe(&s, left) == [.left])                                   // next gesture works again
    }

    @Test func verticalScrollingIsLeftAlone() {
        var s = TabSwipe()
        #expect(swipe(&s, Array(repeating: (0, 20), count: 10)).isEmpty)
        #expect(swipe(&s, Array(repeating: (-8, 8), count: 20)).isEmpty) // diagonal: not clearly sideways
        // Scrolled down first, then drifted sideways in the same gesture: still a scroll.
        #expect(swipe(&s, Array(repeating: (0, 20), count: 4) + Array(repeating: (-30, 0), count: 10)).isEmpty)
    }

    @Test func shortMovesDoNothing() {
        var s = TabSwipe()
        #expect(swipe(&s, Array(repeating: (-10, 0), count: 5)).isEmpty) // 50 pt < threshold
    }

    @Test func momentumAndMouseWheelsAreIgnored() {
        var s = TabSwipe()
        #expect(swipe(&s, [(-10, 0), (-10, 0)], end: true).isEmpty)
        // The glide after the fingers lift never switches tabs.
        for _ in 0..<20 {
            #expect(s.update(phase: [], momentumPhase: .changed, precise: true, deltaX: -30, deltaY: 0, inverted: true) == nil)
        }
        // A mouse wheel tilted sideways (no precise deltas) never does either.
        #expect(s.update(phase: .began, momentumPhase: [], precise: false, deltaX: -100, deltaY: 0, inverted: true) == nil)
        #expect(s.update(phase: .changed, momentumPhase: [], precise: false, deltaX: -100, deltaY: 0, inverted: true) == nil)
    }

    @Test func everySidewaysSwipeSwitchesTabs() {
        // Nothing inside a tab scrolls sideways, so back-to-back swipes each switch a tab, wherever they start.
        var s = TabSwipe()
        #expect(swipe(&s, left) == [.left])
        #expect(swipe(&s, left) == [.left])
        #expect(swipe(&s, right) == [.right])
    }
}

@Suite("Bluetooth row: up/down scrolling moves it sideways")
struct SideScrollMappingTests {
    /// Feeds one trackpad gesture (began, changed…, ended); returns the total the row moved.
    private func gesture(_ m: inout SideScrollMapping, _ steps: [(CGFloat, CGFloat)]) -> CGFloat {
        var total: CGFloat = 0
        for (i, (dx, dy)) in steps.enumerated() {
            total += m.delta(phase: i == 0 ? .began : .changed, momentumPhase: [], precise: true, deltaX: dx, deltaY: dy)
        }
        total += m.delta(phase: .ended, momentumPhase: [], precise: true, deltaX: 0, deltaY: 0)
        return total
    }

    @Test func scrollingDownRevealsTheRight() {
        // AppKit applies the natural-scrolling setting to the deltas: "scroll down" (content moves up) arrives as a
        // negative deltaY whether the fingers moved up (natural on) or down (natural off). Either way: reveal the right.
        var m = SideScrollMapping()
        #expect(gesture(&m, Array(repeating: (0, -10), count: 5)) == 50)
        #expect(gesture(&m, Array(repeating: (1, 10), count: 5)) == -50) // scrolling up goes back left
    }

    @Test func sidewaysMovementNeverMovesTheRow() {
        var m = SideScrollMapping()
        #expect(gesture(&m, Array(repeating: (-15, 1), count: 8)) == 0) // a tab swipe
        #expect(m.axis == .sideways)
        // Once a gesture is sideways, drifting up or down later in it doesn't move the row either.
        #expect(gesture(&m, [(-10, 0)] + Array(repeating: (0, -20), count: 5)) == 0)
    }

    @Test func glidesWithMomentumOnlyAfterAnUpDownGesture() {
        var m = SideScrollMapping()
        _ = gesture(&m, Array(repeating: (0, -10), count: 3))
        #expect(m.delta(phase: [], momentumPhase: .changed, precise: true, deltaX: 0, deltaY: -6) == 6)
        _ = gesture(&m, Array(repeating: (-15, 0), count: 3))
        #expect(m.delta(phase: [], momentumPhase: .changed, precise: true, deltaX: -6, deltaY: -6) == 0)
    }

    @Test func mouseWheelLinesBecomePoints() {
        var m = SideScrollMapping()
        #expect(m.delta(phase: [], momentumPhase: [], precise: false, deltaX: 0, deltaY: -1) == SideScrollMapping.lineStep)
        #expect(m.delta(phase: [], momentumPhase: [], precise: false, deltaX: 0, deltaY: 2) == -2 * SideScrollMapping.lineStep)
        #expect(m.delta(phase: [], momentumPhase: [], precise: false, deltaX: -3, deltaY: 0) == 0) // tilted sideways
    }

    @Test func clampsAtBothEnds() {
        #expect(SideScrollMapping.clamp(-20, content: 740, visible: 690) == 0)
        #expect(SideScrollMapping.clamp(30, content: 740, visible: 690) == 30)
        #expect(SideScrollMapping.clamp(400, content: 740, visible: 690) == 50)
        #expect(SideScrollMapping.clamp(25, content: 400, visible: 690) == 0) // everything fits: never moves
    }
}
