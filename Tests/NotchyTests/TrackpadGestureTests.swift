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

    @Test func mostlyVerticalMovesDoNothing() {
        var s = ThreeFingerSwipe()
        #expect(s.update(fingers(0.5, 0.5)) == nil)
        #expect(s.update(fingers(0.38, 0.2)) == nil) // 0.12 sideways but 0.3 up: a Mission Control swipe
    }
}
