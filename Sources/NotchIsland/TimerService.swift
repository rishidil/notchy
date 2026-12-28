import AppKit
import SwiftUI

enum PomodoroPhase: String, Equatable {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short break"
        case .longBreak: "Long break"
        }
    }

    var symbol: String { self == .focus ? "brain.head.profile" : "cup.and.saucer.fill" }
    var color: Color { self == .focus ? Color(red: 1, green: 0.42, blue: 0.36) : .green }
}

/// The Pomodoro settings, their ranges and steps: the one definition the Timer tab and Settings both use.
enum PomodoroSetting: CaseIterable {
    case focus, shortBreak, longBreak, cycles

    var range: ClosedRange<Int> {
        switch self {
        case .focus: 5...120
        case .shortBreak: 1...30
        case .longBreak: 5...60
        case .cycles: 2...8
        }
    }

    var step: Int {
        switch self {
        case .focus, .longBreak: 5
        case .shortBreak, .cycles: 1
        }
    }

    var defaultValue: Int {
        switch self {
        case .focus: 25
        case .shortBreak: 5
        case .longBreak: 15
        case .cycles: 4
        }
    }

    var key: String {
        switch self {
        case .focus: "pomodoroFocus"
        case .shortBreak: "pomodoroShort"
        case .longBreak: "pomodoroLong"
        case .cycles: "pomodoroCycles"
        }
    }

    /// `value` kept within the range.
    func clamped(_ value: Int) -> Int { min(max(value, range.lowerBound), range.upperBound) }

    /// One step up (`by: 1`) or down (`by: -1`), never past the range.
    func stepped(_ value: Int, by direction: Int) -> Int { clamped(value + direction * step) }

    /// The saved value (an old one outside today's range comes back clamped), or the default.
    func stored(in defaults: UserDefaults) -> Int { clamped(defaults.object(forKey: key) as? Int ?? defaultValue) }
}

final class TimerService: ObservableObject {
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var total: TimeInterval = 0
    private(set) var lastDuration: TimeInterval = 300
    /// Non-nil while a Pomodoro session is running.
    @Published private(set) var phase: PomodoroPhase?
    @Published private(set) var completedFocus = 0
    // Each is kept within its `PomodoroSetting` range, whoever sets it, and saved.
    @Published private var pomodoro: [PomodoroSetting: Int] = [:]
    var focusMinutes: Int {
        get { pomodoro[.focus] ?? PomodoroSetting.focus.defaultValue }
        set { set(.focus, newValue) }
    }
    var shortBreakMinutes: Int {
        get { pomodoro[.shortBreak] ?? PomodoroSetting.shortBreak.defaultValue }
        set { set(.shortBreak, newValue) }
    }
    var longBreakMinutes: Int {
        get { pomodoro[.longBreak] ?? PomodoroSetting.longBreak.defaultValue }
        set { set(.longBreak, newValue) }
    }
    var cyclesBeforeLongBreak: Int {
        get { pomodoro[.cycles] ?? PomodoroSetting.cycles.defaultValue }
        set { set(.cycles, newValue) }
    }
    /// Where the Pomodoro settings are kept (tests pass their own).
    private let defaults: UserDefaults
    var onFinish: (() -> Void)?
    /// Fired when a Pomodoro phase ends and the next one begins.
    var onPhaseChange: ((PomodoroPhase) -> Void)?
    /// The sound when a timer or phase ends (tests make it silent).
    var chime: () -> Void = { NSSound(named: "Glass")?.play() }
    private var timer: Timer?
    /// Watches for the Mac waking while a timer is scheduled (and only then).
    private var wakeObserver: NSObjectProtocol?
    /// Where wake notifications come from, and the clock. Tests pass their own, so they never touch the real ones.
    private let wakeCenter: NotificationCenter
    private let now: () -> Date

    init(wakeCenter: NotificationCenter = NSWorkspace.shared.notificationCenter, now: @escaping () -> Date = Date.init,
         defaults: UserDefaults = AppDefaults.store) {
        self.wakeCenter = wakeCenter
        self.now = now
        self.defaults = defaults
        for setting in PomodoroSetting.allCases { pomodoro[setting] = setting.stored(in: defaults) }
    }

    /// Keeps a Pomodoro setting within its range, and saves it.
    private func set(_ setting: PomodoroSetting, _ value: Int) {
        let kept = setting.clamped(value)
        defaults.set(kept, forKey: setting.key)
        if pomodoro[setting] != kept { pomodoro[setting] = kept }
    }

    var isActive: Bool { endDate != nil || pausedRemaining != nil }
    var isRunning: Bool { endDate != nil }

    func remaining(at date: Date) -> TimeInterval {
        if let p = pausedRemaining { return p }
        if let e = endDate { return max(0, e.timeIntervalSince(date)) }
        return 0
    }

    func progress(at date: Date) -> Double {
        total > 0 ? remaining(at: date) / total : 0
    }

    /// Changes whenever a new timer or Pomodoro starts (not on pause/resume), so Undo can tell it's the same one.
    private(set) var sessionID = UUID()

    /// The longest countdown Notchy runs: a day. Longer requests are shortened to it.
    static let maxSeconds: TimeInterval = 24 * 3600

    /// A length that can be counted down: at least a second, at most `maxSeconds`. Nil for nonsense (NaN, infinity,
    /// zero or negative), which can arrive from a `notchy://timer` link any website can open.
    static func validLength(_ seconds: TimeInterval) -> TimeInterval? {
        guard seconds.isFinite, seconds >= 1 else { return nil }
        return min(seconds, maxSeconds)
    }

    func start(seconds: TimeInterval) {
        guard let seconds = Self.validLength(seconds) else { return }
        phase = nil
        sessionID = UUID()
        run(seconds: seconds)
    }

    private func run(seconds: TimeInterval) {
        total = seconds
        lastDuration = seconds
        pausedRemaining = nil
        endDate = now().addingTimeInterval(seconds)
        schedule()
    }

    func restart() { start(seconds: lastDuration) }

    func pause() {
        guard let e = endDate else { return }
        pausedRemaining = max(0, e.timeIntervalSince(now()))
        endDate = nil
        unschedule()
    }

    func resume() {
        guard let p = pausedRemaining else { return }
        endDate = now().addingTimeInterval(p)
        pausedRemaining = nil
        schedule()
    }

    func addMinute() {
        if let e = endDate { endDate = e.addingTimeInterval(60) } else if let p = pausedRemaining { pausedRemaining = p + 60 }
        total += 60
        schedule()
    }

    // MARK: Pomodoro

    func startPomodoro() {
        completedFocus = 0
        sessionID = UUID()
        begin(.focus)
    }

    /// Ends the current phase early and moves on to the next one.
    func skipPhase() {
        guard phase != nil else { return }
        advance()
    }

    private func minutes(for p: PomodoroPhase) -> Int {
        switch p {
        case .focus: focusMinutes
        case .shortBreak: shortBreakMinutes
        case .longBreak: longBreakMinutes
        }
    }

    private func begin(_ p: PomodoroPhase) {
        phase = p
        run(seconds: Double(minutes(for: p)) * 60)
    }

    private func advance() {
        guard let p = phase else { return }
        let next: PomodoroPhase
        if p == .focus {
            completedFocus += 1
            next = completedFocus % max(1, cyclesBeforeLongBreak) == 0 ? .longBreak : .shortBreak
        } else {
            next = .focus
        }
        begin(next)
        onPhaseChange?(next)
    }

    func cancel() {
        phase = nil
        endDate = nil
        pausedRemaining = nil
        unschedule()
    }

    private func schedule() {
        timer?.invalidate()
        guard let e = endDate else { return unschedule() }
        let t = Timer(fire: e, interval: 0, repeats: false) { [weak self] _ in self?.fire() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // A run-loop timer counts only the time the Mac is awake: after the lid was closed past the end, it would fire
        // minutes late while the island sat at 0:00. On wake, check the end time again.
        if wakeObserver == nil {
            wakeObserver = wakeCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.woke()
            }
        }
    }

    private func unschedule() {
        timer?.invalidate()
        timer = nil
        if let wakeObserver { wakeCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    /// The Mac woke: a timer whose end passed during sleep finishes now; one still running is set again.
    private func woke() {
        guard let e = endDate else { return unschedule() }
        if now() >= e {
            timer?.invalidate()
            timer = nil
            fire()
        } else {
            schedule()
        }
    }

    private func fire() {
        if phase != nil {
            chime()
            advance()
            return
        }
        endDate = nil
        pausedRemaining = nil
        unschedule()
        chime()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [chime] in chime() }
        onFinish?()
    }

    /// Whole seconds to show. Never traps: anything that isn't a sensible length reads as 0.
    private static func displaySeconds(_ t: TimeInterval) -> Int {
        t.isFinite ? Int(min(max(t, 0), 100 * maxSeconds).rounded(.up)) : 0
    }

    static func format(_ t: TimeInterval) -> String {
        let s = displaySeconds(t)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Compact form for the collapsed island.
    static func shortFormat(_ t: TimeInterval) -> String {
        let s = displaySeconds(t)
        if s >= 3600 { return String(format: "%dh%02d", s / 3600, (s % 3600) / 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
