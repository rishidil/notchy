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
@MainActor
final class IslandActivitySession {
    private let publisher: IslandPublishing
    private let onChange: (IslandStatus.Destination?) -> Void
    private var desired: IslandStatus?
    private var timerID: UUID?
    private var displayed: IslandStatus? {
        didSet {
            if displayed?.destination != oldValue?.destination { onChange(displayed?.destination) }
        }
    }
    private var dismissed = false
    private var rejected = false
    private var stopped = false
    private var work: Task<Void, Never>?

    init(publisher: IslandPublishing, onChange: @escaping (IslandStatus.Destination?) -> Void) {
        self.publisher = publisher
        self.onChange = onChange
    }

    func set(_ status: IslandStatus?, timerID: UUID? = nil) {
        let newTimer = status?.destination == .timer && self.timerID != timerID
        guard !stopped, desired != status || newTimer else { return }
        if desired?.destination != status?.destination || newTimer {
            dismissed = false
            rejected = false
        }
        self.timerID = status?.destination == .timer ? timerID : nil
        desired = status
        schedule()
    }

    func retry(explicit: Bool = false) {
        guard !stopped, desired != nil, rejected || (explicit && dismissed) else { return }
        if explicit { dismissed = false }
        rejected = false
        schedule()
    }

    private func schedule() {
        guard work == nil else { return }
        work = Task { [weak self] in await self?.drain() }
    }

    private func drain() async {
        defer { work = nil }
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
                        self.displayed = nil
                        self.schedule()
                    }
                    displayed = next
                } catch {
                    rejected = true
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
        await settle()
    }
}
