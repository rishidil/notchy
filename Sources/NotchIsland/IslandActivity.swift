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
        let showTimer = isTabEnabled(.timer)
        return .current(phase: timer.phase, end: showTimer ? timer.endDate : nil,
                        paused: showTimer ? timer.pausedRemaining : nil,
                        ai: isTabEnabled(.claude) && assistant.isStreaming ? assistant.activity : nil,
                        running: showAgents ? agents.runningCount : 0, waiting: showAgents ? agents.attentionCount : 0)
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
/// If a request is still unanswered when that time passes (an ActivityKit call that never returns keeps the queue
/// busy), the session is `stalled`: it stops holding Notchy's copies back for later changes (one hold per stall, not
/// one per change), and stops claiming the old activity is still current, so Notchy shows its own up-to-date copy. When
/// the stuck call finally returns, the session goes back to normal.
@MainActor
final class IslandActivitySession {
    private let publisher: IslandPublishing
    private let onChange: (IslandStatus.Destination?) -> Void
    private let onPending: (IslandStatus.Destination?) -> Void
    private let pendingLimit: Duration
    private(set) var pending: IslandStatus.Destination?
    private var pendingExpired = false
    private var stalled = false
    private var announced: IslandStatus.Destination?
    private var expiry: Task<Void, Never>?
    private var desired: IslandStatus?
    private var timerID: UUID?
    private var displayed: IslandStatus? {
        didSet {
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

    init(publisher: IslandPublishing, pendingLimit: Duration = .seconds(3),
         onChange: @escaping (IslandStatus.Destination?) -> Void,
         onPending: @escaping (IslandStatus.Destination?) -> Void = { _ in }) {
        self.publisher = publisher
        self.pendingLimit = pendingLimit
        self.onChange = onChange
        self.onPending = onPending
    }

    /// The destination Notchy is waiting on macOS for, if any.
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

    /// `rearm` restarts the hold for a request that is still pending but is a new one (a new timer replacing a pending
    /// timer): same destination, so nothing is reported, but the clock starts over.
    private func updatePending(rearm: Bool = false) {
        let new = computePending()
        let changed = new != pending
        guard changed || (rearm && new != nil) else { return }
        pending = new
        expiry?.cancel()
        expiry = nil
        if new != nil {
            let limit = pendingLimit
            expiry = Task { [weak self] in
                try? await Task.sleep(for: limit)
                guard !Task.isCancelled, let self else { return }
                self.pendingExpired = true
                // Still busy after the limit: the platform call is stuck. Don't hold Notchy's copies back again for
                // every later change; wait for the call to return.
                if self.work != nil { self.stalled = true }
                self.announceLive()
                self.updatePending()
            }
        }
        if changed { onPending(new) }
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
        self.timerID = status?.destination == .timer ? timerID : nil
        desired = status
        updatePending(rearm: fresh && !stalled)
        schedule()
    }

    func retry(explicit: Bool = false) {
        guard !stopped, desired != nil, rejected || (explicit && dismissed) else { return }
        if explicit { dismissed = false }
        if !stalled { pendingExpired = false }
        rejected = false
        updatePending()
        schedule()
    }

    private func schedule() {
        guard work == nil else { return }
        work = Task { [weak self] in await self?.drain() }
    }

    private func drain() async {
        defer {
            work = nil
            if stalled {
                stalled = false
                pendingExpired = false
                announceLive()
                updatePending()
            }
        }
        while desired != displayed && !dismissed && !rejected {
            guard let next = desired else {
                displayed = nil
                await publisher.end()
                continue
            }
            if displayed == nil {
                do {
                    try publisher.start(next) { [weak self] in
                        guard let self else { return }
                        self.dismissed = self.desired?.destination == self.displayed?.destination
                        self.displayed = nil // reports the change and updates `pending`
                        self.schedule()
                    }
                    displayed = next
                } catch {
                    rejected = true
                    updatePending()
                }
            } else {
                await publisher.update(next)
                if displayed != nil { displayed = next }
            }
        }
    }

    func settle() async { await work?.value }

    func stop() async {
        set(nil)
        stopped = true
        updatePending()
        // A stuck call never returns; don't hold up quitting for it.
        if !stalled { await settle() }
    }
}
