import AppKit

/// Keeps Notchy's CPU use low: shared timer helper (coalescing + pausing while the screen is off),
/// a self CPU monitor that switches on an efficiency mode, and anonymous diagnostics for bug reports.
final class Efficiency: ObservableObject {
    static let shared = Efficiency()

    enum Mode: String, CaseIterable, Identifiable {
        case automatic, on, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: "Automatic"
            case .on: "Always on"
            case .off: "Off"
            }
        }
    }

    /// Display on, Mac awake, session active and screen unlocked (`AwakeState`). Background work pauses otherwise.
    @Published private(set) var isAwake = true {
        // Going to sleep breaks a run of samples even when no sample lands while asleep (a lid closed between two).
        didSet { if !isAwake { trip.gap() } }
    }
    /// Average CPU use of this process over the last 30s (0–100, may exceed 100 on multi-core).
    @Published private(set) var cpuPercent: Double = 0
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var autoTripped = false
    @Published var mode: Mode = Mode(rawValue: AppDefaults.store.string(forKey: "efficiencyMode") ?? "") ?? .automatic {
        didSet { AppDefaults.store.set(mode.rawValue, forKey: "efficiencyMode") }
    }

    /// When true, periodic work runs at half rate and optional animations are skipped.
    var isActive: Bool {
        switch mode {
        case .on: true
        case .off: false
        case .automatic: autoTripped || ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    static let cpuLimit: Double = 10
    private var trip = CPUTrip()
    private var lastUsage: (cpu: Double, wall: Date)?
    private var monitor: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    /// A test run stays awake: whether the Mac running the tests is locked or asleep must never change a test's result.
    private static let followsTheMac = !ScreenTimeTracker.isTestProcess(ProcessInfo.processInfo)
    private var awake = AwakeState(lockedNow: followsTheMac ? AwakeState.screenLockedNow() : nil)
    private init() {
        isAwake = awake.isAwake
        if Self.followsTheMac {
            observers = AwakeState.observe { [weak self] event in
                guard let self else { return }
                self.awake.handle(event, lockedNow: AwakeState.screenLockedNow())
                if self.isAwake != self.awake.isAwake { self.isAwake = self.awake.isAwake }
            }
        }
        let center = NotificationCenter.default
        observers.append((center, center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.objectWillChange.send()
        }))
        lastUsage = (Self.processCPUSeconds(), Date())
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.sampleCPU() }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        monitor = t
    }

    // MARK: CPU self-monitoring

    private func sampleCPU() {
        let now = Date(), cpu = Self.processCPUSeconds()
        defer { lastUsage = (cpu, now) }
        guard let last = lastUsage, isAwake else {
            // The display is off: no samples meanwhile, so the ones either side aren't one stretch of busy (or calm) time.
            trip.gap()
            return
        }
        let wall = now.timeIntervalSince(last.wall)
        guard wall > 1 else { return }
        let pct = max(0, (cpu - last.cpu) / wall * 100)
        cpuPercent = pct
        cpuHistory.append(pct)
        if cpuHistory.count > 20 { cpuHistory.removeFirst(cpuHistory.count - 20) }
        let tripped = trip.add(pct, limit: Self.cpuLimit)
        guard tripped != autoTripped else { return }
        autoTripped = tripped
        if tripped { NotchViewModel.log.notice("Efficiency mode on: CPU averaged \(pct, format: .fixed(precision: 1))%") }
    }

    /// Total user + system CPU time used by this process, in seconds.
    static func processCPUSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func secs(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        return secs(usage.ru_utime) + secs(usage.ru_stime)
    }

    // MARK: Diagnostics

    /// Anonymous report for bug reports: hardware, displays, which features are on, CPU history. No personal data.
    func diagnostics(vm: NotchViewModel) -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let screens = NSScreen.screens.enumerated().map { i, s in
            "  display \(i + 1): \(Int(s.frame.width))×\(Int(s.frame.height)) @\(s.maximumFramesPerSecond)Hz, notch: \(s.safeAreaInsets.top > 0 ? "yes" : "no")"
        }
        let history = cpuHistory.map { String(format: "%.1f", $0) }.joined(separator: ", ")
        return """
        Notchy \(vm.updater.currentVersion) diagnostics
        Mac: \(String(cString: model)), macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion), \(ProcessInfo.processInfo.activeProcessorCount) cores
        \(screens.joined(separator: "\n"))
        CPU now: \(String(format: "%.1f", cpuPercent))%  (last \(cpuHistory.count) × 30s: \(history))
        Efficiency mode: \(mode.rawValue), active: \(isActive), auto-tripped: \(autoTripped), Low Power Mode: \(ProcessInfo.processInfo.isLowPowerModeEnabled)
        Tabs on: \(vm.tabs.map(\.rawValue).joined(separator: ", "))
        HUD replacement: \(vm.replaceSystemHUD) (in use: \(vm.usesHUDReplacement), key tap active: \(vm.keyTapActive))
        \(DynamicIsland.diagnostics())
        Island gap: \(Int(vm.islandGap)) pt, notch \(Int(vm.notchSize.width))×\(Int(vm.notchSize.height))
        Notification previews: \(vm.notifications.enabled) (access: \(vm.notifications.hasAccess))
        Lyrics under notch: \(vm.lyricsInNotch), drop actions: \(vm.dropActionsEnabled)
        Music: \(vm.music.player?.name ?? "none"), playing: \(vm.music.isPlaying)
        T3 Code: installed \(vm.agents.isInstalled), projects \(vm.agents.projects.count), threads \(vm.agents.threads.count), running \(vm.agents.runningCount)
        Sports: following \(vm.sports.followed.count), live \(vm.sports.games.filter { $0.state == .live }.count), running \(vm.sports.isRunning)
        Live activity: \(String(describing: vm.activity).prefix(40)), expanded: \(vm.isExpanded)
        """
    }
}

/// When automatic Efficiency mode switches on and off, from Notchy's 30-second CPU samples: on after a full minute
/// above the limit (two samples in a row), off after two minutes comfortably under it (four samples below half the
/// limit). Only samples next to each other count: a stretch with the display off breaks the run.
struct CPUTrip: Equatable {
    static let tripSamples = 2
    static let calmSamples = 4
    private(set) var tripped = false
    private var over = 0
    private var calm = 0

    /// One sample (percent of one core). Returns whether Efficiency mode is on now.
    mutating func add(_ percent: Double, limit: Double) -> Bool {
        over = percent > limit ? over + 1 : 0
        calm = percent < limit / 2 ? calm + 1 : 0
        if !tripped, over >= Self.tripSamples {
            tripped = true
        } else if tripped, calm >= Self.calmSamples {
            tripped = false
        }
        return tripped
    }

    /// No samples for a while (the display slept): the samples before and after aren't in a row.
    mutating func gap() {
        over = 0
        calm = 0
    }
}

/// Whether the person can be using the Mac: the display on, the Mac not asleep, their session the active one and the
/// screen not locked. Each is tracked on its own, so waking the display on the lock screen (moving the mouse, a
/// notification) isn't "awake" until the Mac is unlocked. It once was, and paused work resumed on the lock screen.
struct AwakeState: Equatable {
    enum Event: CaseIterable {
        case displaySlept, displayWoke, macWillSleep, macWoke, sessionInactive, sessionActive, locked, unlocked
    }

    private(set) var displayAsleep = false
    private(set) var macAsleep = false
    private(set) var sessionInactive = false
    private(set) var locked = false

    var isAwake: Bool { !displayAsleep && !macAsleep && !sessionInactive && !locked }

    /// `lockedNow`: whether macOS says the screen is locked right now (nil if it can't tell). The lock notifications
    /// can come late or not at all (an app that isn't active, a switch between users), so every wake-up asks macOS
    /// instead of trusting the last one: Notchy is never stuck paused on an unlocked Mac.
    init(lockedNow: Bool? = nil) {
        locked = lockedNow ?? false
    }

    mutating func handle(_ event: Event, lockedNow: Bool? = nil) {
        switch event {
        case .displaySlept: displayAsleep = true
        // A lit display means the Mac is awake too (a sleep that was called off sends no wake).
        case .displayWoke: displayAsleep = false; macAsleep = false
        case .macWillSleep: macAsleep = true
        // A Mac that wakes all the way has its display on (macOS doesn't always say so separately after sleep).
        case .macWoke: macAsleep = false; displayAsleep = false
        case .sessionInactive: sessionInactive = true
        case .sessionActive: sessionInactive = false
        case .locked: locked = true
        case .unlocked: locked = false
        }
        if [.displayWoke, .macWoke, .sessionActive].contains(event), let lockedNow { locked = lockedNow }
    }

    /// Whether macOS says this session's screen is locked right now (nil if it doesn't say).
    static func screenLockedNow() -> Bool? {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        return (info["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// Listens for every event on the main queue. Returns each observer with the center it's in (remove it from there).
    static func observe(_ handle: @escaping (Event) -> Void) -> [(NotificationCenter, NSObjectProtocol)] {
        let ws = NSWorkspace.shared.notificationCenter
        let workspace: [(Notification.Name, Event)] = [
            (NSWorkspace.screensDidSleepNotification, .displaySlept), (NSWorkspace.screensDidWakeNotification, .displayWoke),
            (NSWorkspace.willSleepNotification, .macWillSleep), (NSWorkspace.didWakeNotification, .macWoke),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionInactive),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionActive),
        ]
        var out: [(NotificationCenter, NSObjectProtocol)] = workspace.map { name, event in
            (ws, ws.addObserver(forName: name, object: nil, queue: .main) { _ in handle(event) })
        }
        let dnc = DistributedNotificationCenter.default()
        for (name, event) in [("com.apple.screenIsLocked", Event.locked), ("com.apple.screenIsUnlocked", .unlocked)] {
            out.append((dnc, dnc.addObserver(forName: .init(name), object: nil, queue: .main) { _ in handle(event) }))
        }
        return out
    }
}

extension Timer {
    /// Whether a background timer's tick does its work: never while the display is off (the tick isn't counted), and
    /// every other counted tick in Efficiency mode. `tick` counts the ticks that came while awake, from 1.
    static func runsTick(_ tick: Int, awake: Bool, efficient: Bool) -> Bool {
        awake && !(efficient && tick % 2 == 0)
    }

    /// A repeating main-thread timer for background work: lets macOS coalesce wake-ups (20% tolerance),
    /// skips ticks while the display is off, and runs at half rate in efficiency mode.
    @discardableResult
    static func every(_ interval: TimeInterval, _ block: @escaping (Timer) -> Void) -> Timer {
        var tick = 0
        let t = Timer(timeInterval: interval, repeats: true) { timer in
            let eff = Efficiency.shared
            guard eff.isAwake else { return }
            tick &+= 1
            guard runsTick(tick, awake: true, efficient: eff.isActive) else { return }
            block(timer)
        }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        RepeatingTimers.track(t)
        return t
    }
}
