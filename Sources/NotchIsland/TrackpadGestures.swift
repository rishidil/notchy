import AppKit
import SwiftUI

/// Three fingers moving sideways on the trackpad over the open island switch tabs. Two-finger scrolling is left alone,
/// so it keeps scrolling inside the current tab.
///
/// Fed with the positions of the fingers touching the trackpad (normalized 0…1, from `NSTouch.normalizedPosition`).
/// Fires once per gesture, after the fingers have travelled far enough, mostly sideways.
struct ThreeFingerSwipe {
    enum Direction: Equatable { case left, right }

    /// How far (as a fraction of the trackpad's width) the fingers travel before it counts.
    static let threshold: CGFloat = 0.1

    private var start: CGPoint?
    private var done = false

    mutating func update(_ touches: [CGPoint]) -> Direction? {
        guard !touches.isEmpty else { self = ThreeFingerSwipe(); return nil } // all fingers lifted: start over
        if touches.count > 3 { done = true; return nil } // four or more fingers: a system gesture, not ours
        guard touches.count == 3, !done else { return nil }
        let n = CGFloat(touches.count)
        let center = CGPoint(x: touches.map(\.x).reduce(0, +) / n, y: touches.map(\.y).reduce(0, +) / n)
        guard let start else { self.start = center; return nil }
        let dx = center.x - start.x, dy = center.y - start.y
        guard abs(dx) >= Self.threshold, abs(dx) > 1.5 * abs(dy) else { return nil }
        done = true
        return dx < 0 ? .left : .right
    }
}

extension NotchViewModel {
    /// Fingers moving left show the tab to the right, like turning a page. Stops at the first and last tab.
    func swipeTabs(_ direction: ThreeFingerSwipe.Direction) {
        guard isExpanded, !showsDropActions, let i = tabs.firstIndex(of: tab) else { return }
        let next = direction == .left ? i + 1 : i - 1
        guard tabs.indices.contains(next) else {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) // already at the end
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) { tab = tabs[next] }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

enum TrackpadSettings {
    /// True when macOS uses three-finger sideways swipes itself (Trackpad → More Gestures → "Swipe between full-screen
    /// applications" set to three fingers). macOS then takes the gesture before Notchy sees it.
    static var systemUsesThreeFingerSwipe: Bool {
        let keys = ["TrackpadThreeFingerHorizSwipeGesture"]
        return ["com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad"].contains { domain in
            keys.contains { UserDefaults(suiteName: domain)?.integer(forKey: $0) == 2 }
        }
    }

    static func open() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}
