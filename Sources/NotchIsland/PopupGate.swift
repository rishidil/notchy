import Foundation

/// Keeps one underlying event from popping up again and again. Pure and timer-free: a table of "when did I last see
/// this key", checked only when something happens, with an injectable clock so it's easy to test.
///
/// Used wherever the same real-world event can be reported many times: a Bluetooth device that drops and rejoins, a
/// charger that flaps, an agent whose status flickers, a score that's corrected and re-sent.
struct RepeatGate {
    /// How long after the last sighting the same key stays quiet.
    let cooldown: TimeInterval
    /// True: every sighting (even a suppressed one) restarts the clock, so something that keeps flapping stays quiet
    /// for as long as it flaps. False: the clock starts when the pop-up shows, so it can speak again after `cooldown`.
    let renewOnRepeat: Bool
    /// Entries older than this are forgotten (must be at least the longest cooldown passed to `pass`).
    let retention: TimeInterval
    /// The table never grows past this, however many distinct keys appear.
    let maxEntries: Int

    private var last: [String: Date] = [:]

    init(cooldown: TimeInterval, renewOnRepeat: Bool = false, retention: TimeInterval = 3600, maxEntries: Int = 256) {
        self.cooldown = cooldown
        self.renewOnRepeat = renewOnRepeat
        self.retention = max(retention, cooldown)
        self.maxEntries = maxEntries
    }

    /// True if `key` may pop up now (and remembers it). `cooldown` overrides the default for this one key.
    mutating func pass(_ key: String, cooldown override: TimeInterval? = nil, now: Date = Date()) -> Bool {
        let window = override ?? cooldown
        let quiet = last[key].map { Self.age(of: $0, at: now) < window } ?? false
        if !quiet || renewOnRepeat { remember(key, now: now) }
        return !quiet
    }

    /// Notes that `key` happened without asking whether to announce it (a device already connected at launch, say).
    mutating func record(_ key: String, now: Date = Date()) {
        remember(key, now: now)
    }

    var count: Int { last.count }

    /// A clock set back (or a date in the future) counts as long ago, so a wrong clock can't silence something for good.
    private static func age(of date: Date, at now: Date) -> TimeInterval {
        let age = now.timeIntervalSince(date)
        return age < 0 ? .infinity : age
    }

    private mutating func remember(_ key: String, now: Date) {
        last[key] = now
        guard last.count > maxEntries else { return }
        last = last.filter { Self.age(of: $0.value, at: now) < retention }
        if last.count > maxEntries { // a flood of distinct keys: keep the newest
            last = Dictionary(uniqueKeysWithValues: last.sorted { $0.value > $1.value }.prefix(maxEntries).map { ($0.key, $0.value) })
        }
    }
}

/// When to announce a Bluetooth device that connected. Each device announces at most once per `cooldown`, and a device
/// that drops and rejoins inside that window (iPhones do it all the time, for Handoff) never announces again.
struct DeviceAnnouncer {
    static let cooldown: TimeInterval = 10 * 60
    private var gate = RepeatGate(cooldown: DeviceAnnouncer.cooldown, renewOnRepeat: true)

    /// `initialSweep`: macOS reports devices that were already connected when Notchy started; those are noted, not announced.
    mutating func connected(_ id: String, initialSweep: Bool = false, now: Date = Date()) -> Bool {
        let first = gate.pass(id, now: now)
        return first && !initialSweep
    }

    /// A disconnect counts as being seen, so a quick reconnect is the same session.
    mutating func disconnected(_ id: String, now: Date = Date()) {
        gate.record(id, now: now)
    }
}

/// When to announce a T3 Code agent. The status of a thread can flicker (approval granted, next one asked a moment
/// later; running → idle → running), and each flicker is a "change" to the watcher.
struct AgentAnnouncer {
    static let needsYouCooldown: TimeInterval = 20
    static let finishedCooldown: TimeInterval = 60
    private var gate = RepeatGate(cooldown: AgentAnnouncer.needsYouCooldown)

    mutating func allow(_ transition: AgentsService.Transition, threadID: String, now: Date = Date()) -> Bool {
        switch transition {
        case .needsInput: gate.pass("needs:\(threadID)", cooldown: Self.needsYouCooldown, now: now)
        case .finished: gate.pass("done:\(threadID)", cooldown: Self.finishedCooldown, now: now)
        }
    }
}

/// Plugging in or unplugging the charger. A loose cable can flap several times a second; the pop-up shows the live
/// state, so one pop-up per burst is enough.
enum PowerPopup {
    static func makeGate() -> RepeatGate { RepeatGate(cooldown: 5, renewOnRepeat: true) }
    static let key = "power"
}
