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
        // Fewer than three (a finger lifted): forget where the fingers started, so a finger put back down elsewhere
        // can't look like a swipe. `done` stays until every finger lifts, so a handled gesture can't fire again.
        guard touches.count == 3 else { start = nil; return nil }
        guard !done else { return nil }
        let n = CGFloat(touches.count)
        let center = CGPoint(x: touches.map(\.x).reduce(0, +) / n, y: touches.map(\.y).reduce(0, +) / n)
        guard let start else { self.start = center; return nil }
        let dx = center.x - start.x, dy = center.y - start.y
        guard abs(dx) >= Self.threshold, abs(dx) > 1.5 * abs(dy) else { return nil }
        done = true
        return dx < 0 ? .left : .right
    }

    /// The direction of a native swipe event (`NSEvent.deltaX`, sent when Trackpad → "Swipe between pages" uses three
    /// fingers). AppKit reports +1 for a swipe to the left and -1 for a swipe to the right.
    static func direction(swipeDeltaX deltaX: CGFloat) -> Direction? {
        deltaX > 0 ? .left : deltaX < 0 ? .right : nil
    }
}

/// One physical swipe can reach Notchy twice: as raw touches and as a native swipe event. Lets only the first source
/// through for a short moment, so the tab moves once instead of jumping two tabs (or back). Repeated swipes from the
/// same source still work; touches already fire once per gesture.
struct SwipeGate {
    enum Source { case touches, system }
    static let window: TimeInterval = 0.5

    private var last: (source: Source, time: TimeInterval)?

    mutating func allow(_ source: Source, at time: TimeInterval) -> Bool {
        if let last, last.source != source, time - last.time < Self.window { return false }
        last = (source, time)
        return true
    }
}

/// Reads three-finger swipes while the island is open. The panel only becomes key for tabs with a text field, and
/// AppKit hands `touchesBegan` & co. only to the key window, so this watches the app's incoming trackpad events
/// instead (a local monitor sees them before they're dispatched, key window or not). Installed only while the island
/// is expanded and removed when it closes, so nothing runs while idle.
final class TrackpadSwipeMonitor {
    var onSwipe: ((ThreeFingerSwipe.Direction) -> Void)?
    /// True while the pointer is over the island; swipes anywhere else are ignored.
    var isOverIsland: () -> Bool = { false }

    private var monitor: Any?
    private var tracker = ThreeFingerSwipe()
    private var gate = SwipeGate()

    func start() {
        guard monitor == nil else { return }
        tracker = ThreeFingerSwipe()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.gesture, .swipe]) { [weak self] event in
            self?.handle(event)
            return event // never swallow: the island's own views still get the event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        tracker = ThreeFingerSwipe()
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .gesture: // touches on the trackpad
            let touches = event.touches(matching: .touching, in: nil).map(\.normalizedPosition)
            guard let direction = tracker.update(touches), isOverIsland() else { return }
            fire(direction, from: .touches, at: event.timestamp)
        case .swipe: // macOS recognized the swipe itself ("Swipe between pages" set to three fingers)
            guard isOverIsland(), let direction = ThreeFingerSwipe.direction(swipeDeltaX: event.deltaX) else { return }
            fire(direction, from: .system, at: event.timestamp)
        default:
            break
        }
    }

    private func fire(_ direction: ThreeFingerSwipe.Direction, from source: SwipeGate.Source, at time: TimeInterval) {
        guard gate.allow(source, at: time) else { return }
        onSwipe?(direction)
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
