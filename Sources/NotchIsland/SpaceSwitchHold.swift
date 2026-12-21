import Foundation

/// Switching desktops or full-screen apps on a Mac with Apple's Dynamic Island.
///
/// macOS slides the menu bar, and Apple's island with it, and may hide or show the menu bar on the way. For about a
/// second the window list reports Apple's island off-center, missing, or mid-animation. Copying those sizes made the
/// island around it shrink to a tiny pill, grow too wide and then settle. Instead, the switch itself (macOS's
/// active-space notification, an event) starts a hold: Notchy keeps its last steady layout, then measures a few times
/// close together and lays out again only once two readings in a row agree (or after a few tries). Nothing runs between
/// switches; a hold is a handful of one-shot timers.
///
/// Pure state, so the timing decisions are testable.
struct SpaceSwitchHold {
    typealias Measurement = DynamicIsland.Measurement

    /// The first check after the (last) switch: long enough for the slide and Apple's island to settle.
    static let settleDelay: TimeInterval = 0.7
    /// Between checks once the slide is over.
    static let recheckInterval: TimeInterval = 0.12
    /// Never check more often than this per switch; the last reading is then used as it is.
    static let maxChecks = 5
    /// Readings this close (points) count as the same: Apple's island wobbles by a point or two.
    static let tolerance: CGFloat = 2

    enum Step: Equatable {
        /// Still moving: keep the layout and measure again after this long.
        case wait(TimeInterval)
        /// Steady: lay out around this (nil: Apple's island wasn't found) and stop holding.
        case apply(Measurement?)
    }

    private(set) var isActive = false
    private var previous: Measurement?
    private var hasPrevious = false
    private var checks = 0

    /// A switch started (or another one followed before the last settled). Returns when to check first.
    mutating func begin() -> TimeInterval {
        isActive = true
        hasPrevious = false
        previous = nil
        checks = 0
        return Self.settleDelay
    }

    /// One measurement while holding.
    mutating func check(_ measured: Measurement?) -> Step {
        guard isActive else { return .apply(measured) }
        checks += 1
        if (hasPrevious && Self.same(previous, measured)) || checks >= Self.maxChecks {
            cancel()
            return .apply(measured)
        }
        previous = measured
        hasPrevious = true
        return .wait(Self.recheckInterval)
    }

    /// Stop holding without laying out (the display slept, Apple's island went away).
    mutating func cancel() {
        isActive = false
        hasPrevious = false
        previous = nil
        checks = 0
    }

    static func same(_ a: Measurement?, _ b: Measurement?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return abs(a.width - b.width) <= tolerance && abs(a.bottom - b.bottom) <= tolerance
        default: return false
        }
    }
}

extension NotchViewModel {
    /// macOS switched desktops or full-screen apps (or showed or hid the menu bar for one): keep the island exactly where
    /// it is until Apple's island has settled again.
    func spaceDidChange() {
        guard hasDynamicIsland, measureIsland != nil, Efficiency.shared.isAwake else { return }
        scheduleSpaceCheck(after: spaceHold.begin())
    }

    private func scheduleSpaceCheck(after seconds: TimeInterval) {
        spaceHoldTimer?.invalidate()
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.spaceCheckTick() }
        timer.tolerance = seconds * 0.1
        RunLoop.main.add(timer, forMode: .common)
        spaceHoldTimer = timer
    }

    private func spaceCheckTick() {
        spaceHoldTimer = nil
        guard hasDynamicIsland, Efficiency.shared.isAwake, let measureIsland else {
            spaceHold.cancel()
            return
        }
        switch spaceHold.check(measureIsland()) {
        case .wait(let seconds):
            scheduleSpaceCheck(after: seconds)
        case .apply(let measured):
            // Start fresh: readings from before the switch say nothing about now.
            islandTracker = DynamicIsland.Tracker()
            let steady = islandTracker.sample(measured)
            hudHandover.noteSteady(steady, at: ProcessInfo.processInfo.systemUptime)
            if !hudHandover.isActive { applyIsland(steady, animation: Self.spring) }
        }
    }
}
