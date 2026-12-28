import AppKit
import CoreGraphics

/// Tracks how long each app is frontmost, entirely on this Mac. Pauses while the Mac is idle, asleep or locked.
/// (macOS doesn't offer a public Screen Time API, so Notchy keeps its own tally from the moment it's enabled.)
final class ScreenTimeTracker: ObservableObject {
    struct Usage: Identifiable {
        let bundleID: String
        let seconds: Double
        var id: String { bundleID }
        /// The demo's sample app, with a fixed name and symbol. Never looked up on this Mac.
        var sample: SampleApps.App? { ScreenTimeTracker.sampleApps[bundleID] }
        var appURL: URL? { sample == nil ? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) : nil }
        var name: String {
            if let sample { return sample.name }
            return appURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
        }
        var icon: NSImage? { appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } }
        /// Shown when there's no app icon: the sample's symbol, or a plain app.
        var symbol: String { sample?.symbol ?? "app.fill" }
    }

    /// The demo's apps (`SampleApps`). Their IDs aren't real bundle IDs, so no installed app can stand in for them: the
    /// demo shows the same names and icons on every Mac (it once showed whatever app this Mac had registered for a real ID).
    static var sampleApps: [String: SampleApps.App] { SampleApps.all }

    /// "yyyy-MM-dd" → bundle ID → seconds. Not `@Published`: the tally grows every 30 s while you're active, but what
    /// the Screen Time tab shows (whole minutes) changes far less often, so it announces only those changes.
    private(set) var days: [String: [String: Double]] = [:] { didSet { publishIfShownChanged() } }
    @Published private(set) var since: Date?
    private(set) var isRunning = false

    private var currentApp: String?
    private var segmentStart: Date?
    private var paused = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var dirty = false
    private var lastSave = Date()
    private static let ignored: Set<String> = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "dev.notchisland.app"]
    private static let idleLimit: TimeInterval = 120

    /// Where the tally is kept (tests pass a file of their own, so they never touch yours).
    private let fileURL: URL

    init(fileURL: URL = ScreenTimeTracker.defaultFileURL) {
        self.fileURL = fileURL
    }

    /// Inside a test run, a file of the run's own: a test that forgets to pass one must never overwrite your history.
    static let defaultFileURL: URL = {
        if isTestProcess(ProcessInfo.processInfo) {
            return FileManager.default.temporaryDirectory.appendingPathComponent("notchy-tests-screentime-\(getpid()).json")
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("screentime.json")
    }()

    /// Whether this process runs Notchy's tests (`swift test`, Xcode) rather than Notchy itself.
    static func isTestProcess(_ info: ProcessInfo) -> Bool {
        info.processName == "xctest" || info.processName.hasPrefix("swiftpm-testing-helper")
            || info.environment["XCTestConfigurationFilePath"] != nil || info.environment["XCTestSessionIdentifier"] != nil
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func key(for date: Date) -> String { dayFormatter.string(from: date) }

    // MARK: Lifecycle

    func start() {
        guard !isRunning, !isDemoMode else { return }
        isRunning = true
        load()
        if since == nil { since = Date(); dirty = true }

        let ws = NSWorkspace.shared.notificationCenter
        observe(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.switchTo(app?.bundleIdentifier)
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observe(ws, name) { [weak self] _ in self?.setPaused(true) }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observe(ws, name) { [weak self] _ in self?.setPaused(false) }
        }
        let dnc = DistributedNotificationCenter.default()
        observe(dnc, .init("com.apple.screenIsLocked")) { [weak self] _ in self?.setPaused(true) }
        observe(dnc, .init("com.apple.screenIsUnlocked")) { [weak self] _ in self?.setPaused(false) }

        currentApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        segmentStart = Date()
        timer = Timer.every(30) { [weak self] _ in self?.checkpoint() }
    }

    func stop() {
        guard isRunning else { return }
        checkpoint()
        save()
        for (center, o) in observers { center.removeObserver(o) }
        observers = []
        timer?.invalidate()
        timer = nil
        isRunning = false
    }

    func saveNow() { if isRunning { checkpoint(); save() } }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ block: @escaping (Notification) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: block)))
    }

    // MARK: Tracking

    private func switchTo(_ bundleID: String?) {
        commit(until: Date())
        currentApp = bundleID
        segmentStart = Date()
    }

    private func setPaused(_ p: Bool) {
        guard p != paused else { return }
        commit(until: Date())
        paused = p
        segmentStart = Date()
        if p { save() }
    }

    private func checkpoint() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let now = Date()
        if idle > Self.idleLimit {
            // Count up to the last input, then wait for activity.
            commit(until: now.addingTimeInterval(-idle))
        } else {
            commit(until: now)
        }
        segmentStart = now
        if dirty && now.timeIntervalSince(lastSave) > 120 { save() }
    }

    private func commit(until end: Date) {
        defer { segmentStart = end }
        guard !paused, let app = currentApp, !Self.ignored.contains(app), let start = segmentStart, end > start else { return }
        let seconds = min(end.timeIntervalSince(start), 600) // never more than one sample's worth at once
        record(seconds, app: app, at: start)
    }

    /// Adds time to an app's tally for the day of `date`.
    func record(_ seconds: Double, app: String, at date: Date) {
        days[Self.key(for: date), default: [:]][app, default: 0] += seconds
        dirty = true
    }

    // MARK: Publishing

    /// Everything the Screen Time tab draws, at the precision it draws it: each row's name and time, and the week's
    /// bars by the minute. Equal values look the same on screen.
    struct Shown: Equatable {
        let rows: [String]
        let week: [Int]
    }

    var shown: Shown {
        Shown(rows: usage().map { "\($0.bundleID) \(Self.format($0.seconds))" },
              week: week.map { Int($0.seconds / 60) })
    }

    private var lastShown: Shown?

    /// Tells views about a change only when it changes what they show.
    private func publishIfShownChanged() {
        let now = shown
        guard now != lastShown else { return }
        lastShown = now
        objectWillChange.send()
    }

    // MARK: Queries

    func usage(for date: Date = Date()) -> [Usage] {
        (days[Self.key(for: date)] ?? [:]).map { Usage(bundleID: $0.key, seconds: $0.value) }
            .filter { $0.seconds >= 30 }
            .sorted { $0.seconds > $1.seconds }
    }

    func total(for date: Date = Date()) -> Double {
        (days[Self.key(for: date)] ?? [:]).values.reduce(0, +)
    }

    /// Totals for the last 7 days, oldest first.
    var week: [(date: Date, seconds: Double)] {
        let today = Calendar.current.startOfDay(for: Date())
        return (0..<7).reversed().map { offset in
            let d = Calendar.current.date(byAdding: .day, value: -offset, to: today)!
            return (d, total(for: d))
        }
    }

    static func format(_ s: Double) -> String {
        let m = Int(s / 60)
        if m < 1 { return "<1m" }
        if m < 60 { return "\(m)m" }
        return "\(m / 60)h \(m % 60)m"
    }

    // MARK: Persistence

    private struct Stored: Codable { var since: Date?; var days: [String: [String: Double]] }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let s = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        days = s.days
        since = s.since
    }

    private func save() {
        guard !isDemoMode else { return }
        // Keep 30 days.
        let cutoff = Self.key(for: Date().addingTimeInterval(-30 * 86400))
        days = days.filter { $0.key >= cutoff }
        if let data = try? JSONEncoder().encode(Stored(since: since, days: days)) {
            try? data.write(to: fileURL, options: .atomic)
        }
        dirty = false
        lastSave = Date()
    }

    func reset() {
        days = [:]
        since = Date()
        segmentStart = Date()
        save()
    }

    func applyDemo() {
        let today = Self.key(for: Date())
        days[today] = ["sample.notchy.editor": 9840, "sample.notchy.browser": 6120, "sample.notchy.chat": 3300,
                       "sample.notchy.music": 1500]
        let totals: [Double] = [6.1, 7.4, 5.2, 8.0, 6.6, 3.1]
        for (i, h) in totals.enumerated() {
            let d = Calendar.current.date(byAdding: .day, value: -(6 - i), to: Date())!
            days[Self.key(for: d)] = ["sample.notchy.browser": h * 3600]
        }
        since = Date().addingTimeInterval(-14 * 86400)
    }
}
