import CoreGraphics
import Testing
@testable import NotchIsland

@Suite("Three-finger tab swipe")
struct TrackpadGestureTests {
    private func fingers(_ x: CGFloat, _ y: CGFloat = 0.5, count: Int = 3) -> [CGPoint] {
        (0..<count).map { CGPoint(x: x + CGFloat($0) * 0.08, y: y) }
    }

    @Test func threeFingersSidewaysFireOncePerGesture() {
        var s = ThreeFingerSwipe()
        #expect(s.update(fingers(0.5)) == nil)   // fingers down
        #expect(s.update(fingers(0.45)) == nil)  // not far enough yet
        #expect(s.update(fingers(0.38)) == .left)
        #expect(s.update(fingers(0.2)) == nil)   // same gesture keeps going: no second tab change
        #expect(s.update([]) == nil)             // lifted
        #expect(s.update(fingers(0.3)) == nil)
        #expect(s.update(fingers(0.45)) == .right)
    }

    @Test func twoFingersNeverSwitchTabs() {
        // Two-finger scrolling belongs to the tab's own content.
        var s = ThreeFingerSwipe()
        for x in stride(from: 0.8, through: 0.1, by: -0.05) {
            #expect(s.update(fingers(CGFloat(x), count: 2)) == nil)
        }
    }

    @Test func fourFingersAreLeftToTheSystem() {
        var s = ThreeFingerSwipe()
        #expect(s.update(fingers(0.5)) == nil)
        #expect(s.update(fingers(0.5, count: 4)) == nil) // a fourth finger joins: Mission Control, Spaces…
        #expect(s.update(fingers(0.2)) == nil)           // back to three in the same gesture: still ignored
        #expect(s.update([]) == nil)
        #expect(s.update(fingers(0.5)) == nil)
        #expect(s.update(fingers(0.35)) == .left)        // a fresh gesture works again
    }

    @Test func liftingAndReplacingAFingerIsNotASwipe() {
        // Three still fingers; one lifts and comes back down far to the side. The center jumps, but nothing moved.
        var s = ThreeFingerSwipe()
        #expect(s.update([CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.4, y: 0.5), CGPoint(x: 0.6, y: 0.5)]) == nil)
        #expect(s.update([CGPoint(x: 0.4, y: 0.5), CGPoint(x: 0.6, y: 0.5)]) == nil)
        #expect(s.update([CGPoint(x: 0.4, y: 0.5), CGPoint(x: 0.6, y: 0.5), CGPoint(x: 0.9, y: 0.5)]) == nil)
        // A real swipe from the new position still counts.
        #expect(s.update([CGPoint(x: 0.25, y: 0.5), CGPoint(x: 0.45, y: 0.5), CGPoint(x: 0.75, y: 0.5)]) == .left)
    }

    @Test func aHandledSwipeDoesNotFireAgainAfterAFingerLifts() {
        var s = ThreeFingerSwipe()
        #expect(s.update(fingers(0.5)) == nil)
        #expect(s.update(fingers(0.35)) == .left)
        #expect(s.update(fingers(0.35, count: 2)) == nil) // one finger lifts…
        #expect(s.update(fingers(0.35)) == nil)           // …and comes back
        #expect(s.update(fingers(0.1)) == nil)            // same gesture: no second tab change
        #expect(s.update([]) == nil)
        #expect(s.update(fingers(0.5)) == nil)
        #expect(s.update(fingers(0.65)) == .right)
    }

    @Test func nativeSwipeDirectionMatchesFingers() {
        // AppKit: deltaX is +1 for a swipe to the left, -1 to the right; same meaning as the touch path.
        #expect(ThreeFingerSwipe.direction(swipeDeltaX: 1) == .left)
        #expect(ThreeFingerSwipe.direction(swipeDeltaX: -1) == .right)
        #expect(ThreeFingerSwipe.direction(swipeDeltaX: 0) == nil)
    }

    @Test func oneSwipeSeenTwiceMovesOnce() {
        var gate = SwipeGate()
        #expect(gate.allow(.touches, at: 10) == true)
        #expect(gate.allow(.system, at: 10.2) == false)  // the same swipe, reported again by macOS
        #expect(gate.allow(.touches, at: 10.3) == true)  // a new touch swipe is fine (touches fire once per gesture)
        #expect(gate.allow(.system, at: 11) == true)     // later: a Mac without raw touches still works
        #expect(gate.allow(.system, at: 11.2) == true)
        #expect(gate.allow(.touches, at: 11.4) == false)
    }

    @Test func mostlyVerticalMovesDoNothing() {
        var s = ThreeFingerSwipe()
        #expect(s.update(fingers(0.5, 0.5)) == nil)
        #expect(s.update(fingers(0.38, 0.2)) == nil) // 0.12 sideways but 0.3 up: a Mission Control swipe
    }
}
