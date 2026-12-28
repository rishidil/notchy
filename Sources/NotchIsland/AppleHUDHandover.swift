import Foundation

/// Volume and brightness on a Mac with Apple's island: Apple's island shows them, so Notchy hands the center over.
///
/// The regular island measurement is a slow poll (`DynamicIsland.refreshInterval`), so on its own Notchy would notice
/// Apple's island growing for a volume or brightness change up to 0.8 s late. Instead the change itself starts a short
/// burst of measurements: the CoreAudio volume listener and DisplayServices' brightness notification (both events, no
/// permission needed), and the volume and brightness keys when Accessibility is already allowed. The burst measures
/// quickly while Apple's island moves and slower while it holds still, so Notchy follows it as it grows, waits while
/// it's showing, follows it back, then stops. Nothing runs between bursts. One measurement reads the window list and
/// hit-tests the menu bar overlay (`DynamicIsland.measuredFrame`: about 2 ms, more with many windows open), so a burst
/// never measures every display frame.
///
/// The change itself makes room for a size before it's measured: the size Apple's island last grew to for that HUD, so
/// Notchy starts moving in the same moment Apple's HUD appears instead of a measurement later. A key press always
/// does. A change event (CoreAudio, DisplayServices) does while its last prediction came true: other changes
/// (auto-brightness, Control Center, AirPods, other apps) may not show Apple's HUD at all, so one that Apple's island
/// didn't grow for stops change events from predicting until Apple's island grows for one again (at most one wrong
/// move). Mute shares volume's remembered size: Apple shows both in the same volume HUD.
///
/// The same burst follows Apple's island for the other things it shows on its own that Notchy hears about as they
/// happen: the charger plugged in or out (IOKit's power-source notification; Apple's charging pill) and AirPods or Beats
/// headphones connecting (IOBluetooth; Apple's card). Both are change events, so they lay out a remembered size only
/// while the last one came true.
///
/// Pure state, so the timing decisions are testable. Times are seconds on any monotonic clock.
struct AppleHUDHandover {
    typealias Measurement = DynamicIsland.Measurement

    /// What Apple's island is about to show on its own: the volume and brightness HUDs, its charging pill when the
    /// charger is plugged in (`charger`) or out (`unplugged`), and its card for AirPods and Beats headphones connecting.
    /// Each has its own remembered size and its own trust, since each grows Apple's island differently (and Apple's
    /// island may show nothing at all for an unplug, which then never moves Notchy for a plug-in's size).
    enum Kind: Hashable, CaseIterable {
        case volume, brightness, charger, unplugged, headphones

        init(_ hud: HUDKind) { self = hud == .volume ? .volume : .brightness }

        /// The thing Apple's island shows for it (see `IslandOwnership`).
        var item: IslandOwnership.Item {
            switch self {
            case .volume: .volumeHUD
            case .brightness: .brightnessHUD
            case .charger, .unplugged: .battery
            case .headphones: .headphonesConnected
            }
        }

        /// Events a device sends on its own, not the person's hand: a loose charging cable or a Bluetooth headset that
        /// keeps reconnecting can send them over and over (see `admits`).
        var isDeviceEvent: Bool { self == .charger || self == .unplugged || self == .headphones }
    }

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
    /// Apple's island at rest is the smallest the regular measurement saw over this long. A change can be reported
    /// after Apple's HUD is already up (brightness especially), so the reading at that moment isn't the resting size.
    static let restWindow: TimeInterval = 3
    /// A loose cable: this many charger or headphone events within `flapWindow` and Notchy stops following them until
    /// they slow down. Each one would otherwise start (or keep alive) a burst of measurements for as long as the cable
    /// keeps flapping. The regular slow measurement still moves Notchy for Apple's charging pill meanwhile.
    static let flapLimit = 4
    static let flapWindow: TimeInterval = 30

    enum Step: Equatable {
        /// Lay Notchy out around this (nil: Apple's island wasn't found), and measure again after `next` seconds.
        case apply(Measurement?, next: TimeInterval)
        /// Lay Notchy out around this and stop measuring; the regular measurement takes over.
        case finish(Measurement?)
    }

    private(set) var isActive = false
    private var kind: Kind = .volume
    private var predicts = false
    private var lastChange: TimeInterval = 0
    private(set) var resting: Measurement?
    private var peak: Measurement?
    /// Apple's island is larger than at rest right now (since the last key press, if there was one during this burst).
    private var grown = false
    private var everGrown = false
    /// This burst began with a key press while Apple's island was at rest: if it doesn't grow, a remembered size is wrong.
    private var keyAtRest = false
    private var backSince: TimeInterval?
    private var previous: Measurement?
    private var steady: [(at: TimeInterval, measurement: Measurement)] = []
    /// The size Apple's island last grew to for each HUD, so the next key press can make room straight away.
    private(set) var learned: [Kind: Measurement] = [:]
    /// HUDs whose change events (not key presses) may lay out the learned size: the last such prediction came true.
    private(set) var trustsChanges: Set<Kind> = []
    /// This burst laid out a learned size for a change event (not a key press).
    private var predictedChange = false
    /// Something else Apple's island shows joined this burst (the charger plugged in during a volume change, say): its
    /// peak may be either one's, so nothing is learned from it.
    private var mixed = false
    /// When recent device events arrived (`Kind.isDeviceEvent`), within `flapWindow`, oldest first. Settable so tests
    /// that replay plug-ins faster than real life can say each one is a separate, settled plug-in.
    var deviceEvents: [TimeInterval] = []

    /// A reading from the regular (slow) measurement, between bursts.
    mutating func noteSteady(_ measured: Measurement?, at now: TimeInterval) {
        steady.removeAll { now - $0.at > Self.restWindow }
        if let measured { steady.append((now, measured)) }
    }

    /// Whether a change may start or extend a burst. Records device events (charger, headphones); once they come faster
    /// than `flapLimit` per `flapWindow` (a loose cable), they're ignored until they slow down, so a running burst
    /// ends within `maxDuration` and no new one starts. Key presses and volume or brightness changes always pass: those
    /// are the person's own hand. Called before measuring, so an ignored event costs nothing.
    mutating func admits(_ kind: Kind, key: Bool, at now: TimeInterval) -> Bool {
        guard kind.isDeviceEvent, !key else { return true }
        deviceEvents.removeAll { now - $0 >= Self.flapWindow }
        deviceEvents.append(now)
        if deviceEvents.count > Self.flapLimit { deviceEvents.removeFirst(deviceEvents.count - Self.flapLimit - 1) }
        return deviceEvents.count <= Self.flapLimit
    }

    /// Apple's island at rest: the smallest of the recent regular readings and `current`.
    func restingSize(at now: TimeInterval, current: Measurement?) -> Measurement? {
        steady.filter { now - $0.at <= Self.restWindow }.map(\.measurement).reduce(current, Self.smaller)
    }

    /// A volume or brightness change that Apple's island is about to show (or already shows). `current` is Apple's island
    /// right now; it's only needed to start a burst (nil if one is running). `key`: the change is a key press, so a
    /// remembered size may be laid out before it's measured. Returns what to lay out now and when to measure next, or nil
    /// when the running burst already covers it.
    mutating func begin(_ kind: Kind, at now: TimeInterval, current: Measurement?, key: Bool) -> Step? {
        let wasActive = isActive
        if !wasActive {
            isActive = true
            resting = restingSize(at: now, current: current)
            previous = current
            peak = nil
            predicts = false
            backSince = nil
            // Reported late: Apple's island already shows it.
            grown = current.map { Self.isLarger($0, than: resting) } ?? false
            everGrown = grown
            if grown { peak = current }
            keyAtRest = key && !grown
            predictedChange = false
            mixed = false
            self.kind = kind
        } else if kind != self.kind {
            mixed = true
        }
        lastChange = now
        if key {
            self.kind = kind
            predicts = true
            if wasActive {
                // A new press: Apple's island may grow again after shrinking from the last one.
                grown = false
                backSince = nil
            }
        }
        // A change event predicts only at the start of a burst, and only while its last prediction came true.
        let changeGuess = !key && !wasActive && !grown && trustsChanges.contains(kind)
        if changeGuess, learned[kind] != nil {
            predicts = true
            predictedChange = true
        }
        let guess = key || changeGuess ? learned[kind] : nil
        if wasActive {
            guard let guess else { return nil }
            return .apply(Self.union(guess, previous), next: Self.fastInterval)
        }
        return .apply(Self.union(guess, current), next: Self.fastInterval)
    }

    /// One measurement during a burst.
    mutating func sample(_ measured: Measurement?, at now: TimeInterval) -> Step {
        guard isActive else { return .finish(measured) }
        let elapsed = now - lastChange
        let moving = measured != previous
        previous = measured
        if let measured, Self.isLarger(measured, than: resting) {
            grown = true
            everGrown = true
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
            // A key press from rest that Apple's island didn't grow for: the remembered size is wrong now (a different
            // HUD style, an external display showing it). Forget it rather than jump for it again.
            if keyAtRest, !everGrown { learned[kind] = nil }
            // A change event Apple's island didn't show: keep the size for key presses, but stop guessing for events.
            if predictedChange, !everGrown { trustsChanges.remove(kind) }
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
        if everGrown, !mixed, let peak {
            learned[kind] = peak
            trustsChanges.insert(kind)
        }
        cancel()
        return .finish(measured)
    }

    static func isLarger(_ m: Measurement, than resting: Measurement?) -> Bool {
        guard let resting else { return true }
        return m.width > resting.width + tolerance || m.bottom > resting.bottom + tolerance
    }

    static func smaller(_ a: Measurement?, _ b: Measurement?) -> Measurement? {
        guard let a else { return b }
        guard let b else { return a }
        return Measurement(width: min(a.width, b.width), bottom: min(a.bottom, b.bottom))
    }

    static func union(_ a: Measurement?, _ b: Measurement?) -> Measurement? {
        guard let a else { return b }
        guard let b else { return a }
        return Measurement(width: max(a.width, b.width), bottom: max(a.bottom, b.bottom))
    }

    /// Which HUD a media key (an `NSEvent` of type `.systemDefined`, subtype 8) belongs to, for key presses only (not
    /// releases). Sound up/down and mute are volume; brightness up/down are brightness. nil for anything else.
    static func kind(subtype: Int16, data1: Int) -> Kind? {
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
