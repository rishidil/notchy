import Foundation

/// Volume and brightness on a Mac with Apple's island: Apple's island shows them, so Notchy hands the center over.
///
/// The regular island measurement is a slow poll (`DynamicIsland.refreshInterval`), so on its own Notchy would notice
/// Apple's island growing for a volume or brightness change up to half a second late. Instead the change itself (the
/// CoreAudio volume listener, a brightness change, or the media key) starts a short burst of measurements: quick while
/// Apple's island moves, slower while it holds still, so Notchy follows it as it grows, waits while it's showing,
/// follows it back, then stops. Nothing runs between bursts. One measurement reads the window list (about 0.5 ms, more
/// with many windows open), so a burst never measures every display frame. If Apple's island has shown this HUD before, Notchy makes room for that size straight away, before
/// the first measurement.
///
/// Pure state, so the timing decisions are testable. Times are seconds on any monotonic clock.
struct AppleHUDHandover {
    typealias Measurement = DynamicIsland.Measurement

    /// Time between measurements while Apple's island grows or shrinks (and right after a change, when it's about to).
    static let fastInterval: TimeInterval = 1.0 / 30
    /// Time between measurements while Apple's island holds still, showing the HUD.
    static let slowInterval: TimeInterval = 0.1
    /// A remembered size stays at least this long after a key press, while Apple's island animates up to it.
    static let hold: TimeInterval = 0.35
    /// Apple's island that hasn't grown by now isn't showing this change (Notchy's own slider, say): stop measuring.
    static let growthWindow: TimeInterval = 0.6
    /// Apple's island back at its resting size for this long: the hand-over is over.
    static let settle: TimeInterval = 0.25
    /// Never measure longer than this after the last change, whatever Apple's island does.
    static let maxDuration: TimeInterval = 4
    /// Growth smaller than this (points) is Apple's island wobbling, not a HUD.
    static let tolerance: CGFloat = 4

    enum Step: Equatable {
        /// Lay Notchy out around this (nil: Apple's island wasn't found), and measure again after `next` seconds.
        case apply(Measurement?, next: TimeInterval)
        /// Lay Notchy out around this and stop measuring; the regular measurement takes over.
        case finish(Measurement?)
    }

    private(set) var isActive = false
    private var kind: HUDKind = .volume
    private var predicts = false
    private var lastChange: TimeInterval = 0
    private var resting: Measurement?
    private var peak: Measurement?
    private var grown = false
    private var backSince: TimeInterval?
    private var previous: Measurement?
    /// The size Apple's island last grew to for each HUD, so the next one can make room straight away.
    private(set) var learned: [HUDKind: Measurement] = [:]

    /// A volume or brightness change that Apple's island is about to show. `current` is Apple's island right now.
    /// `predict` is false for changes Notchy made itself (Apple's island may not show those), so no room is made for a
    /// remembered size. Returns what to lay out around right now.
    mutating func begin(_ kind: HUDKind, at now: TimeInterval, current: Measurement?, predict: Bool) -> Measurement? {
        if !isActive {
            isActive = true
            resting = current
            previous = current
            peak = nil
            predicts = false
        }
        // Each change gets its own chance to grow (Apple's island may be shrinking away from the last one).
        grown = false
        self.kind = kind
        predicts = predicts || predict
        lastChange = now
        backSince = nil
        guard predict, let guess = learned[kind] else { return current }
        return Self.union(guess, current)
    }

    /// One measurement during a burst.
    mutating func sample(_ measured: Measurement?, at now: TimeInterval) -> Step {
        guard isActive else { return .finish(measured) }
        let elapsed = now - lastChange
        let moving = measured != previous
        previous = measured
        if let measured, Self.isLarger(measured, than: resting) {
            grown = true
            peak = Self.union(peak, measured)
            backSince = nil
        } else if grown, backSince == nil {
            backSince = now
        }
        var shown = measured
        if predicts, elapsed < Self.hold, let guess = learned[kind] { shown = Self.union(guess, measured) }

        if grown, let backSince, now - backSince >= Self.settle {
            return finish(measured)
        }
        if !grown, elapsed >= Self.growthWindow {
            // A remembered size that Apple's island didn't grow to is wrong now (a different HUD style, an external
            // display showing it): forget it rather than jump for it again.
            if predicts { learned[kind] = nil }
            return finish(measured)
        }
        if elapsed >= Self.maxDuration { return finish(measured) }
        let quick = moving || elapsed < Self.growthWindow || backSince != nil
        return .apply(shown, next: quick ? Self.fastInterval : Self.slowInterval)
    }

    /// Stop without a final measurement (the display slept, Apple's island went away).
    mutating func cancel() {
        isActive = false
        backSince = nil
    }

    private mutating func finish(_ measured: Measurement?) -> Step {
        if grown, let peak { learned[kind] = peak }
        cancel()
        return .finish(measured)
    }

    static func isLarger(_ m: Measurement, than resting: Measurement?) -> Bool {
        guard let resting else { return true }
        return m.width > resting.width + tolerance || m.bottom > resting.bottom + tolerance
    }

    static func union(_ a: Measurement?, _ b: Measurement?) -> Measurement? {
        guard let a else { return b }
        guard let b else { return a }
        return Measurement(width: max(a.width, b.width), bottom: max(a.bottom, b.bottom))
    }

    /// Which HUD a media key (an `NSEvent` of type `.systemDefined`, subtype 8) belongs to, for key presses only (not
    /// releases). Sound up/down and mute are volume; brightness up/down are brightness. nil for anything else.
    static func kind(subtype: Int16, data1: Int) -> HUDKind? {
        guard subtype == 8 else { return nil }
        let code = (data1 & 0xFFFF_0000) >> 16
        let isDown = (data1 & 0xFF00) >> 8 == 0xA
        guard isDown else { return nil }
        switch code {
        case 0, 1, 7: return .volume
        case 2, 3: return .brightness
        default: return nil
        }
    }
}
