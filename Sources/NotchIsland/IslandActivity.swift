import Foundation

extension IslandStatus {
    /// Timer changes carry a deadline, never a ticking counter. Remove search terms and tool names here,
    /// before the value reaches the publisher or WidgetKit.
    static func current(phase: PomodoroPhase?, end: Date?, paused: TimeInterval?,
                        ai: StreamAccumulator.Activity?, running: Int, waiting: Int, now: Date = Date()) -> Self? {
        let kind = phase.flatMap { Phase(rawValue: $0.rawValue) } ?? .timer
        if let end, end.timeIntervalSinceReferenceDate.isFinite, end > now { return .timer(kind, end: end) }
        if let paused, paused.isFinite, let seconds = Int(exactly: ceil(max(0, paused))) {
            return .paused(kind, seconds: seconds)
        }
        if waiting > 0 { return .agents(running: running, waiting: waiting) }
        switch ai {
        case .thinking: return .ai(.thinking)
        case .searching: return .ai(.searching)
        case .working: return .ai(.working)
        case .writing: return .ai(.writing)
        case nil: return running > 0 ? .agents(running: running, waiting: 0) : nil
        }
    }
}

extension NotchViewModel {
    var islandStatus: IslandStatus? {
        guard hasDynamicIsland else { return nil }
        let showAgents = isTabEnabled(.agents)
        let showTimer = isTabEnabled(.timer) && allowsActivity(.timer)
        return .current(phase: timer.phase, end: showTimer ? timer.endDate : nil,
                        paused: showTimer ? timer.pausedRemaining : nil,
                        ai: isTabEnabled(.claude) && allowsActivity(.ai) && assistant.isStreaming ? assistant.activity : nil,
                        running: showAgents && allowsActivity(.agentsWorking) ? agents.runningCount : 0,
                        waiting: showAgents && allowsActivity(.agentsNeedYou) ? agents.attentionCount : 0)
    }
}

@MainActor
protocol IslandPublishing: AnyObject {
    func start(_ status: IslandStatus, dismissed: @escaping () -> Void) throws
    func update(_ status: IslandStatus) async
    func end() async
}

/// Serialize updates and ends so rapid changes (e.g. cancel, then restart) never create two activities.
/// A rejected request leaves the local panel untouched. A dismissed one stays dismissed for that task.
///
/// `onChange` reports the destination macOS is showing. `onPending` reports the destination being requested or switched
/// to right now, from the moment it's wanted until it's accepted, rejected or dismissed, or until `pendingLimit` passes
/// (one one-shot timer, never repeating), so the local panel can hold its own copy back without losing it if macOS
/// never answers.
///
/// If any ActivityKit call (an update or an end, whatever it changes) is still unanswered after `pendingLimit` (one
/// one-shot timer per call, never repeating), the session is `stalled`: it stops holding Notchy's copies back for later
/// changes (one hold per stall, not one per change), and stops claiming the old activity is still current, so Notchy
/// shows its own up-to-date copy. It stays that way, even as late calls return, until a call comes back within the limit
/// or the last late call returns with nothing queued behind it (so the copy doesn't blink on and off when macOS is
/// persistently slow). `stop()` waits for the end to be sent, even behind a late call, so its caller must bound the wait
/// (the app gives it 2 s): quitting never waits for a stuck call.
@MainActor
final class IslandActivitySession {
    /// Waits for a duration. Tests pass their own, so no test depends on real time.
    typealias Sleeper = @MainActor (Duration) async throws -> Void

    private let publisher: IslandPublishing
    private let onChange: (IslandStatus.Destination?) -> Void
    private let onPending: (IslandStatus.Destination?) -> Void
    private let pendingLimit: Duration
    private let sleeper: Sleeper
    private(set) var pending: IslandStatus.Destination?
    private var pendingExpired = false
    private var stalled = false
    /// Whether the call being watched right now has already outlasted the limit.
    private var callRanLate = false
    private var announced: IslandStatus.Destination?
    private var expiry: Task<Void, Never>?
    private var desired: IslandStatus?
    private var timerID: UUID?
    /// The timer run whose Live Activity the person dismissed. It stays dismissed even if a size that hides timers takes
    /// the request away and brings it back; a new timer (new ID) or an explicit retry can publish again.
    private var dismissedTimerID: UUID?
    /// The timer run behind the publication macOS is showing (nil when it isn't a timer). A dismissal belongs to this
    /// run, never to the one currently wanted: a restart or a size change may have changed what's wanted while the
    /// older publication was still on screen.
    private var publishedTimerID: UUID?
    private var displayed: IslandStatus? {
        didSet {
            if displayed == nil { publishedTimerID = nil }
            announceLive()
            updatePending()
        }
    }
    // Plain flags: every code path that changes one calls `updatePending()` once itself, so a change that touches
    // several of them (`set`) never reports a half-updated destination.
    private var dismissed = false
    private var rejected = false
    private var stopped = false
    private var work: Task<Void, Never>?
    private var quitWaiters: [CheckedContinuation<Void, Never>] = []

    init(publisher: IslandPublishing, pendingLimit: Duration = .seconds(3),
         onChange: @escaping (IslandStatus.Destination?) -> Void,
         onPending: @escaping (IslandStatus.Destination?) -> Void = { _ in },
         sleeper: @escaping Sleeper = { try await Task.sleep(for: $0) }) {
        self.publisher = publisher
        self.pendingLimit = pendingLimit
        self.sleeper = sleeper
        self.onChange = onChange
        self.onPending = onPending
    }

    /// The destination Notchy is waiting on macOS for, if any.
    /// Whether the serialized loop has something to do. A dismissed timer is never republished, but an unrelated
    /// publication still on screen (e.g. agents shown while the timer was hidden) must still be ended.
    private var hasWork: Bool {
        guard desired != displayed, !rejected else { return false }
        return !dismissed || (displayed != nil && displayed?.destination != desired?.destination)
    }

    private func computePending() -> IslandStatus.Destination? {
        guard !stopped, !dismissed, !rejected, !pendingExpired, let wanted = desired?.destination,
              wanted != displayed?.destination else { return nil }
        return wanted
    }

    /// What Notchy may treat as showing in Apple's island: nothing while a stuck request makes that unknowable.
    private func announceLive() {
        let live = stalled ? nil : displayed?.destination
        guard live != announced else { return }
        announced = live
        onChange(live)
    }

    private func updatePending() {
        let new = computePending()
        guard new != pending else { return }
        pending = new
        expiry?.cancel()
        expiry = nil
        if new != nil {
            let limit = pendingLimit
            let sleeper = sleeper
            expiry = Task { [weak self] in
                try? await sleeper(limit)
                guard !Task.isCancelled, let self else { return }
                self.pendingExpired = true
                self.updatePending()
            }
        }
        onPending(new)
    }

    func set(_ status: IslandStatus?, timerID: UUID? = nil) {
        let newTimer = status?.destination == .timer && self.timerID != timerID
        guard !stopped, desired != status || newTimer else { return }
        let fresh = desired?.destination != status?.destination || newTimer
        if fresh {
            dismissed = false
            rejected = false
            if !stalled { pendingExpired = false }
        }
        if status?.destination == .timer, let timerID {
            if timerID != dismissedTimerID { dismissedTimerID = nil } else { dismissed = true }
        }
        self.timerID = status?.destination == .timer ? timerID : nil
        desired = status
        updatePending()
        schedule()
    }

    func retry(explicit: Bool = false) {
        guard !stopped, desired != nil, rejected || (explicit && dismissed) else { return }
        if explicit { dismissed = false; dismissedTimerID = nil }
        if !stalled { pendingExpired = false }
        rejected = false
        updatePending()
        schedule()
    }

    private func schedule() {
        guard work == nil else { return }
        work = Task { [weak self] in await self?.drain() }
    }

    /// Watches one platform call. If it's still unanswered after the limit, the call is stuck: stop claiming the old
    /// activity is current and stop holding Notchy's copies back, until the call returns.
    private func watch() -> Task<Void, Never> {
        let limit = pendingLimit
        let sleeper = sleeper
        callRanLate = false
        return Task { [weak self] in
            try? await sleeper(limit)
            guard !Task.isCancelled, let self else { return }
            self.callRanLate = true
            self.stalled = true
            self.pendingExpired = true
            self.announceLive()
            self.updatePending()
        }
    }

    /// The call returned. Once stalled, the session stays stalled (so Notchy's own copy doesn't blink on and off while
    /// every call is slow) until a call comes back within the limit, or the last late call returns with nothing queued.
    private func answered(_ watch: Task<Void, Never>) {
        watch.cancel()
        let anotherCallFollows = hasWork
        if callRanLate && anotherCallFollows { return }
        recover()
    }

    private func recover() {
        guard stalled else { return }
        stalled = false
        pendingExpired = false
        announceLive()
        updatePending()
    }

    private func wakeQuitWaiters() {
        let waiters = quitWaiters
        quitWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    private func drain() async {
        defer {
            work = nil
            recover()
            wakeQuitWaiters()
        }
        while hasWork {
            if dismissed {
                // Timer A stays dismissed; only clean up the unrelated publication.
                displayed = nil
                let guarded = watch()
                await publisher.end()
                answered(guarded)
                continue
            }
            guard let next = desired else {
                displayed = nil
                let guarded = watch()
                await publisher.end()
                answered(guarded)
                continue
            }
            if displayed == nil {
                do {
                    let run = next.destination == .timer ? timerID : nil
                    try publisher.start(next) { [weak self] in
                        guard let self else { return }
                        // The dismissed publication is the one on screen, whatever is wanted now.
                        let shown = self.displayed?.destination
                        let shownRun = self.publishedTimerID
                        if shown == .timer { self.dismissedTimerID = shownRun }
                        self.dismissed = shown == self.desired?.destination && (shown != .timer || shownRun == self.timerID)
                        self.displayed = nil // reports the change and updates `pending`
                        self.schedule()
                    }
                    publishedTimerID = run
                    displayed = next
                } catch {
                    rejected = true
                    updatePending()
                }
            } else {
                let run = next.destination == .timer ? timerID : nil
                let guarded = watch()
                await publisher.update(next)
                if displayed != nil {
                    // A different run may have taken over while the call waited, with the same content as this update. The
                    // screen then already shows what it wants, so the publication belongs to that run: otherwise dismissing
                    // it would compare the old run's identity and publish the same content again.
                    let wantsSame = desired == next
                    publishedTimerID = wantsSame && next.destination == .timer ? timerID : run
                    displayed = next
                }
                answered(guarded)
            }
        }
    }

    func settle() async { await work?.value }

    func stop() async {
        set(nil)
        stopped = true
        updatePending()
        // Wait for the serialized end to run, even if an earlier call is late: it may still return in time to clean up.
        // A call that never returns must not hold up quitting, so the caller bounds this wait (the app gives it 2 s).
        guard work != nil else { return }
        await withCheckedContinuation { quitWaiters.append($0) }
    }
}
