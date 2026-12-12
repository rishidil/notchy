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

    /// True if `key` was seen less than `cooldown` ago (does not remember anything).
    func isQuiet(_ key: String, cooldown override: TimeInterval? = nil, now: Date = Date()) -> Bool {
        last[key].map { Self.age(of: $0, at: now) < (override ?? cooldown) } ?? false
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
///
/// A connection is only "used up" when its pop-up really shows: the device is first marked pending while Notchy reads
/// its battery, and if it has left again by then (AirPods out of the case, a flap) nothing is shown and the next real
/// connection can still announce.
struct DeviceAnnouncer {
    static let cooldown: TimeInterval = 10 * 60
    /// Devices macOS reports within this many seconds of Notchy starting were already connected: noted, not announced.
    static let launchSweep: TimeInterval = 4
    /// A check that never reported back (should not happen) stops blocking after this long.
    static let pendingTimeout: TimeInterval = 30

    enum Connect: Equatable {
        /// Nothing to show now (already seen, launch sweep, or already being checked).
        case quiet
        /// Wait for the battery, then call `verified(_:stillConnected:)`.
        case verify
    }

    private var gate = RepeatGate(cooldown: DeviceAnnouncer.cooldown, renewOnRepeat: true)
    private var pending: [String: Date] = [:]

    /// A device connected. `sinceLaunch` is how long Notchy has been running.
    mutating func connected(_ id: String, sinceLaunch: TimeInterval = .infinity, now: Date = Date()) -> Connect {
        if sinceLaunch <= Self.launchSweep { // already connected when Notchy started
            gate.record(id, now: now)
            return .quiet
        }
        if let since = pending[id], (0..<Self.pendingTimeout).contains(now.timeIntervalSince(since)) {
            return .quiet // macOS reported the same connection twice while it's being checked
        }
        // Peek without consuming: only a pop-up that really shows counts as announced.
        if gate.isQuiet(id, now: now) { gate.record(id, now: now); return .quiet } // a repeat visit renews the quiet window
        pending[id] = now
        return .verify
    }

    /// The battery wait is over. True: show the pop-up now (and the device counts as announced). False: it left again,
    /// nothing is shown and its next connection announces as if this one never happened.
    mutating func verified(_ id: String, stillConnected: Bool, now: Date = Date()) -> Bool {
        guard pending.removeValue(forKey: id) != nil else { return false }
        guard stillConnected else { return false }
        gate.record(id, now: now)
        return true
    }

    /// A disconnect counts as being seen, so a quick reconnect is the same visit. A device that was still being
    /// checked has not been announced, so its drop changes nothing (the check will find it gone).
    mutating func disconnected(_ id: String, now: Date = Date()) {
        guard pending[id] == nil else { return }
        gate.record(id, now: now)
    }

    /// Forget checks in flight (Bluetooth monitoring stopped).
    mutating func cancelChecks() { pending = [:] }
}

/// When to announce a T3 Code agent. A thread's status can flicker (approval granted, next one asked a moment later;
/// running → idle → running), and each flicker is a "change" to the watcher. What counts as the same event:
/// - needs you: the same open request(s). A new request always announces; the same one reappearing does not.
/// - finished: the same completed run. A follow-up that finishes is a new run and always announces.
struct AgentAnnouncer {
    /// How long an announced request or run is remembered.
    static let memory: TimeInterval = 3600
    /// Without request ids (status text only), the same thread stays quiet this long.
    static let statusOnlyCooldown: TimeInterval = 20
    private var gate = RepeatGate(cooldown: AgentAnnouncer.memory)

    static func key(_ transition: AgentsService.Transition, for t: AgentsService.AgentThread) -> (key: String, cooldown: TimeInterval) {
        switch transition {
        case .needsInput:
            if !t.requestKey.isEmpty { return ("needs:\(t.id):\(t.requestKey)", memory) }
            return ("needs:\(t.id):\(t.status)", statusOnlyCooldown)
        case .finished:
            if !t.runKey.isEmpty { return ("done:\(t.id):\(t.runKey)", memory) }
            return ("done:\(t.id):\(Int(t.updatedAt.timeIntervalSince1970))", memory)
        }
    }

    mutating func allow(_ transition: AgentsService.Transition, thread t: AgentsService.AgentThread, now: Date = Date()) -> Bool {
        let k = Self.key(transition, for: t)
        return gate.pass(k.key, cooldown: k.cooldown, now: now)
    }

    /// What to announce for a change of thread list: the real transitions, minus repeats of the same event.
    mutating func announcements(from old: [AgentsService.AgentThread], to new: [AgentsService.AgentThread],
                                now: Date = Date()) -> [(AgentsService.Transition, AgentsService.AgentThread)] {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [(AgentsService.Transition, AgentsService.AgentThread)] = []
        for t in new {
            guard let prev = before[t.id], let transition = AgentsService.transition(from: prev, to: t),
                  allow(transition, thread: t, now: now) else { continue }
            out.append((transition, t))
        }
        return out
    }
}

/// Plugging in or unplugging the charger. The pop-up shows the live state, so a burst (a loose cable) collapses into the
/// one pop-up that's already open, which ends up showing the final state. Once it has closed, a change to a state that
/// isn't what it showed pops up again, so a deliberate unplug and re-plug a few seconds apart is never hidden.
struct PowerPopupPolicy {
    /// How long the charger pop-up stays open.
    static let popUpSeconds: TimeInterval = 3
    private var shownAt: Date?
    private var state: Bool? // what the pop-up shows (or will show) right now

    /// A power source change (`onAC` is the state now). True: show the pop-up.
    mutating func shouldShow(onAC: Bool, now: Date = Date()) -> Bool {
        defer { state = onAC }
        if let shownAt {
            let age = now.timeIntervalSince(shownAt)
            if age >= 0 && age < Self.popUpSeconds { return false } // open: it shows the live state
        }
        guard state != onAC else { return false } // a duplicate notification for what's already shown
        shownAt = now
        return true
    }
}
