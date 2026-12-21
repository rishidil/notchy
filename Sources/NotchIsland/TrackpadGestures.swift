import AppKit
import SwiftUI

/// A two-finger sideways swipe anywhere over the open island switches tabs. Vertical scrolling is left alone, so it
/// keeps scrolling inside the current tab (nothing inside a tab scrolls sideways).
///
/// Fed with trackpad scroll events. Fires once per gesture, after the fingers have travelled far enough, mostly
/// sideways. Mouse wheels (no precise deltas) and momentum (the glide after the fingers lift) are ignored.
struct TabSwipe {
    /// Which way the fingers moved.
    enum Direction: Equatable { case left, right }

    /// How far (in points) the fingers travel sideways before it counts.
    static let threshold: CGFloat = 60

    private var dx: CGFloat = 0, dy: CGFloat = 0
    private var active = false // inside a gesture that may still switch tabs

    /// Forget any gesture in progress (the island collapsed).
    mutating func reset() { dx = 0; dy = 0; active = false }

    /// - Parameters:
    ///   - inverted: `NSEvent.isDirectionInvertedFromDevice`, true with natural scrolling (the deltas then follow the
    ///     fingers: positive x means the fingers moved right).
    mutating func update(phase: NSEvent.Phase, momentumPhase: NSEvent.Phase, precise: Bool,
                         deltaX: CGFloat, deltaY: CGFloat, inverted: Bool) -> Direction? {
        guard precise, momentumPhase.isEmpty else { return nil }
        if phase.contains(.began) { dx = 0; dy = 0; active = true }
        if phase.contains(.ended) || phase.contains(.cancelled) { active = false; return nil }
        guard active, phase.contains(.began) || phase.contains(.changed) else { return nil }
        dx += inverted ? deltaX : -deltaX
        dy += inverted ? deltaY : -deltaY
        if abs(dy) >= Self.threshold, abs(dx) <= 2 * abs(dy) { active = false; return nil } // a vertical scroll
        guard abs(dx) >= Self.threshold, abs(dx) > 2 * abs(dy) else { return nil }
        active = false // handled: ignore the rest of this gesture
        return dx < 0 ? .left : .right
    }
}

extension NotchViewModel {
    /// How long switching tabs in the open island takes (its height eases to the new tab's).
    static let tabSwitchDuration = 0.15

    /// The animation for switching to another tab: eased while the island is open, none while it's closed (opening it
    /// springs to the new tab's size anyway).
    static func tabSwitchAnimation(expanded: Bool) -> Animation? {
        expanded ? .easeInOut(duration: tabSwitchDuration) : nil
    }

    /// Switching tabs from the tab bar, a slide across it or a swipe, and demo mode's tab states, so
    /// `scripts/motion-check.sh` tests the same motion as a click. (Home shortcuts spring to their tab, and the Home
    /// calendar card still switches without animation: they don't come through here.)
    func selectTab(_ t: NotchTab) {
        guard let animation = Self.tabSwitchAnimation(expanded: isExpanded), t != tab else { tab = t; return }
        // With a Dynamic Island the island's own spring (`IslandResizeAnimation`) moves it, not this ease.
        if !hasDynamicIsland { MotionLog.easeNextChange(duration: Self.tabSwitchDuration) }
        withAnimation(animation) { tab = t }
    }

    /// Fingers moving left show the tab to the right, like turning a page. Stops at the first and last tab.
    func swipeTabs(_ direction: TabSwipe.Direction) {
        guard isExpanded, !showsDropActions, let i = tabs.firstIndex(of: tab) else { return }
        let next = direction == .left ? i + 1 : i - 1
        guard tabs.indices.contains(next) else {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) // already at the end
            return
        }
        selectTab(tabs[next])
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
