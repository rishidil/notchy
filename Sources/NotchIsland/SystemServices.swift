import AppKit
import EventKit
import IOKit.ps
import IOKit.pwr_mgt
import UniformTypeIdentifiers

// MARK: - Battery

final class BatteryMonitor: ObservableObject {
    @Published private(set) var level = 100
    @Published private(set) var isCharging = false
    @Published private(set) var onAC = false
    @Published private(set) var hasBattery = false
    /// Fired when the charger is plugged in or unplugged.
    var onPowerSourceChange: (() -> Void)?
    /// Fired when the level or the power source really changed (IOKit reports often; most of it is the same reading).
    var onReading: (() -> Void)?
    private var source: CFRunLoopSource?
    private let readsMac: Bool

    /// The demo's fixed reading (`readsMac: false`): the demo and test fixtures never show the Mac's real battery.
    static let sample = (level: 82, charging: false, onAC: false)

    /// `readsMac: false` (demo mode, test fixtures): a fixed sample reading, and no power-source notifications.
    init(readsMac: Bool = true) {
        self.readsMac = readsMac
        guard readsMac else {
            (level, isCharging, onAC, hasBattery) = (Self.sample.level, Self.sample.charging, Self.sample.onAC, true)
            return
        }
        update(initial: true)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue().update(initial: false)
        }, ctx)?.takeRetainedValue() {
            source = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
    }

    /// The power-source callback holds this object unretained: take it off the run loop before the object goes, so a late
    /// reading never reaches freed memory (it happens when a model is created and dropped, as tests do).
    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }

    private func update(initial: Bool) {
        guard let infoRef = IOPSCopyPowerSourcesInfo() else { return }
        let info = infoRef.takeRetainedValue()
        guard let listRef = IOPSCopyPowerSourcesList(info) else { return }
        let list = listRef.takeRetainedValue() as [CFTypeRef]
        for ps in list {
            guard let descRef = IOPSGetPowerSourceDescription(info, ps),
                  let desc = descRef.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let cur = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let ac = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let newLevel = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            let charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            apply(level: newLevel, charging: charging, onAC: ac, initial: initial)
            return
        }
    }

    private func apply(level newLevel: Int, charging: Bool, onAC ac: Bool, initial: Bool) {
        let wasAC = onAC
        // Publish only real changes, so a repeated reading doesn't redraw the island.
        let changed = !hasBattery || level != newLevel || isCharging != charging || onAC != ac
        guard changed else { return }
        if !hasBattery { hasBattery = true }
        if level != newLevel { level = newLevel }
        if isCharging != charging { isCharging = charging }
        if onAC != ac { onAC = ac }
        if !initial && wasAC != ac { onPowerSourceChange?() }
        if !initial { onReading?() }
    }

    /// Demo and tests only (a monitor that doesn't read the Mac): plugs the charger in or out through the same path a
    /// real IOKit reading takes, so `scripts/motion-check.sh --events` can play what macOS does when you plug in.
    func demoPowerSource(onAC ac: Bool) {
        guard !readsMac else { return }
        apply(level: level, charging: ac && level < 100, onAC: ac, initial: false)
    }
}

// MARK: - Calendar (EventKit: iCloud, Google, Exchange… anything added in Internet Accounts)

/// The kinds of calendar account Notchy names in Settings. Everything else (iCloud, CalDAV…) is `.other`.
enum CalendarAccountKind: Equatable {
    case google, microsoft, other
}

final class CalendarService: ObservableObject {
    struct EventInfo: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let color: NSColor?
        let location: String?
        let meetingURL: URL?
    }

    struct CalendarInfo: Identifiable, Equatable {
        let id: String
        let title: String
        let source: String
        let color: NSColor?
        /// Which kind of account the calendar comes from, worked out on the fetch queue (see `accountKind`).
        var kind: CalendarAccountKind = .other
    }

    @Published private(set) var nextEvent: EventInfo?
    @Published private(set) var agenda: [EventInfo] = [] // rest of today + tomorrow
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var excluded: Set<String>
    @Published private(set) var authorized = false
    @Published private(set) var denied = false

    // The Calendar tab's own view: which day, week or month is showing, and its events (see `CalendarNavigation.swift`).
    // (Only `CalendarNavigation.swift` changes these; Swift can't hide a setter from the rest of the module.)
    @Published var viewMode: CalendarViewMode = .restore()
    @Published var anchor = Calendar.current.startOfDay(for: Date())
    @Published var visible = VisibleEvents()
    var rangeCache: [DateInterval: [EventInfo]] = [:]
    var rangeEpoch = 0 // bumped when calendars change, so a fetch that was already running isn't cached
    var pending: Set<PendingFetch> = [] // fetches already running, so the same range isn't fetched twice
    var tabIsOpen = false
    var demoEvents: [EventInfo] = []

    let store = EKEventStore()
    /// For adding events the user (or the AI, with the user's settings) asked for.
    var eventStoreForWriting: EKEventStore { store }
    let fetchQueue = DispatchQueue(label: "notchy.calendar", qos: .userInitiated)
    private var observer: NSObjectProtocol?
    private var timer: Timer?
    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let meetingHosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com",
                                       "webex.com", "facetime.apple.com", "whereby.com", "around.co"]

    /// True if a calendar account looks like Google (Gmail / Google account in Internet Accounts).
    var hasGoogle: Bool { Self.hasAccount(.google, in: calendars) }
    /// True if a calendar account looks like Microsoft (Outlook.com, Microsoft 365, Exchange).
    var hasMicrosoft: Bool { Self.hasAccount(.microsoft, in: calendars) }

    static func hasAccount(_ kind: CalendarAccountKind, in calendars: [CalendarInfo]) -> Bool {
        calendars.contains { $0.kind == kind }
    }

    /// Works out the account kind from what macOS says about a calendar's account: its name (often the email
    /// address or "Google", "Outlook", "Exchange") and whether it is an Exchange account. Pure, so it's testable
    /// without EventKit. The name is untrusted text: it only picks a label, it never acts.
    static func accountKind(sourceTitle: String, isExchange: Bool) -> CalendarAccountKind {
        if isExchange { return .microsoft } // what macOS says beats any name
        let s = sourceTitle.lowercased()
        // Whole words and whole email domains only, so "Olive", "Book Exchange" or olive.com aren't Microsoft.
        let words = Set(s.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let domain = s.split(separator: "@").dropFirst().last.map { $0.split(separator: ".").first.map(String.init) ?? "" } ?? ""
        if words.contains("google") || words.contains("gmail") || ["gmail", "googlemail"].contains(domain) { return .google }
        if ["outlook", "hotmail", "live", "msn"].contains(domain) { return .microsoft }
        if !words.isDisjoint(with: ["outlook", "microsoft", "hotmail", "office365"]) || s.contains("office 365") { return .microsoft }
        return .other
    }

    init() {
        excluded = Set(AppDefaults.store.stringArray(forKey: "excludedCalendars") ?? [])
        if isDemoMode { viewMode = .standard } // demo mode shows the same thing every time and saves nothing
        updateStatus()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.invalidateRanges()
            self?.refresh()
        }
        timer = Timer.every(30) { [weak self] _ in self?.refresh() }
        if isDemoMode { return }
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            requestAccess()
        } else {
            refresh()
        }
    }

    func requestAccess() {
        guard !isDemoMode else { return } // the demo asks for nothing
        if denied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.updateStatus()
                self?.refresh()
            }
        }
    }

    private func updateStatus() {
        let s = EKEventStore.authorizationStatus(for: .event)
        let a = s == .fullAccess, d = s == .denied || s == .restricted
        if authorized != a { authorized = a }
        if denied != d { denied = d }
    }

    func applyDemo(_ events: [EventInfo]) {
        authorized = true
        denied = false
        calendars = [CalendarInfo(id: "demo", title: "Work", source: "Google", color: .systemBlue, kind: .google)]
        demoEvents = events
        let now = Date()
        let startOfToday = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 2, to: startOfToday) ?? now.addingTimeInterval(48 * 3600)
        agenda = events.filter { $0.start < end && $0.end > now }.sorted { $0.start < $1.start }
        nextEvent = agenda.first { !$0.isAllDay }
        rangeCache = [:]
        loadVisible()
    }

    func refresh() {
        guard !isDemoMode else { return }
        updateStatus()
        guard authorized else {
            // Only real changes publish: this runs every 30 s while access is off, and each publish redraws the island.
            if nextEvent != nil { nextEvent = nil }
            if !agenda.isEmpty { agenda = [] }
            if visible != VisibleEvents() { visible = VisibleEvents() }
            if !rangeCache.isEmpty || !pending.isEmpty { rangeEpoch += 1; rangeCache = [:] } // nothing read before survives
            return
        }

        // Fetch off the main thread (EventKit queries and link detection in event notes are slow),
        // and only publish real changes so the island doesn't redraw for nothing.
        let excludedNow = excluded
        fetchQueue.async { [weak self] in
            guard let self else { return }
            let all = self.store.calendars(for: .event)
            let infos = all.map { c in
                let source = c.source?.title ?? "Other"
                return CalendarInfo(id: c.calendarIdentifier, title: c.title, source: source, color: c.color,
                                    kind: Self.accountKind(sourceTitle: source, isExchange: c.source?.sourceType == .exchange))
            }
                .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
            let included = all.filter { !excludedNow.contains($0.calendarIdentifier) }
            var events: [EventInfo] = []
            if !included.isEmpty {
                let now = Date()
                let startOfToday = Calendar.current.startOfDay(for: now)
                let end = Calendar.current.date(byAdding: .day, value: 2, to: startOfToday) ?? now.addingTimeInterval(48 * 3600)
                let predicate = self.store.predicateForEvents(withStart: startOfToday, end: end, calendars: included)
                events = self.store.events(matching: predicate)
                    .filter { $0.endDate > now }
                    .sorted { $0.startDate < $1.startDate }
                    .map(Self.info)
            }
            let next = events.first { !$0.isAllDay }
            DispatchQueue.main.async {
                if self.calendars != infos { self.calendars = infos }
                if self.agenda != events { self.agenda = events }
                if self.nextEvent != next { self.nextEvent = next }
                if self.tabIsOpen { self.loadVisible() }
            }
        }
    }

    /// The next timed event to start (or in its first minute), for the "meeting soon" live activity. An event already
    /// under way doesn't count: a long one (a focus block, a timed "Out of office") would otherwise hide the meeting
    /// that starts in five minutes. `agenda` is sorted by start.
    static func nextToStart(_ agenda: [EventInfo], now: Date) -> EventInfo? {
        agenda.first { !$0.isAllDay && minutes(until: $0, from: now) >= 0 }
    }

    /// Minutes until the next timed event starts (0 in its first minute).
    static func minutesToNextStart(_ agenda: [EventInfo], now: Date) -> Int? {
        nextToStart(agenda, now: now).map { minutes(until: $0, from: now) }
    }

    private static func minutes(until e: EventInfo, from now: Date) -> Int { Int(ceil(e.start.timeIntervalSince(now) / 60)) }

    /// The event "meeting soon" counts down to, so the island tints the countdown with its color.
    var startingNext: EventInfo? { Self.nextToStart(agenda, now: Date()) }

    static func info(_ e: EKEvent) -> EventInfo {
        EventInfo(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                  title: e.title ?? "Untitled", start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                  color: e.calendar?.color, location: e.location?.isEmpty == false ? e.location : nil,
                  meetingURL: meetingURL(e))
    }

    func setCalendar(_ id: String, included: Bool) {
        if included { excluded.remove(id) } else { excluded.insert(id) }
        AppDefaults.store.set(Array(excluded), forKey: "excludedCalendars")
        invalidateRanges()
        refresh()
    }

    func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    /// Opens System Settings › Internet Accounts, where a Google, Microsoft or other account can be added.
    func openInternetAccounts() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens an event's video call. Not in the demo: its sample links could be someone's real room.
    static func join(_ url: URL) {
        guard !isDemoMode else { return }
        NSWorkspace.shared.open(url)
    }

    /// Finds a Meet / Zoom / Teams link in the event's URL, location or notes.
    static func meetingURL(_ e: EKEvent) -> URL? {
        meetingURL(in: [e.url?.absoluteString, e.location, e.notes].compactMap { $0 })
    }

    static func meetingURL(in texts: [String]) -> URL? {
        for text in texts {
            let matches = linkDetector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
            for m in matches {
                // Invite text is untrusted: only an https link to a known meeting service is ever opened.
                guard let url = m.url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { continue }
                if meetingHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }
}

// MARK: - Quick toggles

/// What Keep Awake runs on: Amphetamine (by AppleScript) when it's installed, otherwise a built-in power assertion.
/// Injected so tests can drive both without touching the real Mac.
struct KeepAwakeBackend {
    var amphetamineInstalled: () -> Bool
    var amphetamineRunning: () -> Bool
    /// Runs an AppleScript; the completion gets its result as a Bool (nil when it failed), on the main queue.
    var runScript: (String, ((Bool?) -> Void)?) -> Void
    /// Creates the "prevent idle display sleep" assertion; nil when macOS refuses.
    var createAssertion: () -> IOPMAssertionID?
    var releaseAssertion: (IOPMAssertionID) -> Void

    static let amphetamineID = "com.if.Amphetamine"

    static let live = KeepAwakeBackend(
        amphetamineInstalled: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: amphetamineID) != nil },
        amphetamineRunning: { !NSRunningApplication.runningApplications(withBundleIdentifier: amphetamineID).isEmpty },
        runScript: { source, done in
            AppleScript.run(source) { d in done?(d?.booleanValue) }
        },
        createAssertion: {
            var id: IOPMAssertionID = 0
            let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                "Notchy: Keep Awake" as CFString, &id)
            return r == kIOReturnSuccess ? id : nil
        },
        releaseAssertion: { IOPMAssertionRelease($0) })
}

final class SystemToggles: ObservableObject {
    @Published private(set) var darkMode = false
    @Published private(set) var keepAwake = false {
        didSet { if !keepAwake { setKeepAwakeUntil(nil) } }
    }
    /// When a Keep Awake started for a duration ends (nil: indefinitely, Amphetamine's own default, or not on). Home's
    /// Keep Awake switch shows the time left from it.
    @Published private(set) var keepAwakeUntil: Date?
    /// Fires once when a duration runs out (no timer otherwise).
    private var keepAwakeEnd: Timer?
    /// The built-in assertion Notchy holds, if any. Whatever holds it is released by Notchy, even if Amphetamine has been
    /// installed since (Keep Awake follows the backend that started it, not the one that would start one now).
    private(set) var assertionID: IOPMAssertionID?
    /// Bumped by every start and stop, so an Amphetamine read-back that started before one can't undo it (a stale
    /// "not active" would turn Keep Awake off and drop the new session's time left).
    private var keepAwakeGeneration = 0
    private var observers: [NSObjectProtocol] = []
    private var keepAwakeTimer: Timer?
    private let backend: KeepAwakeBackend
    /// `readsMac: false` (demo mode, test fixtures): Dark Mode and Keep Awake start at the sample values below and their
    /// switches change only those. Nothing reads or changes the Mac's appearance, sleep or Amphetamine, and the Sleep
    /// display and Screenshot buttons do nothing.
    let readsMac: Bool
    static let sample = (darkMode: false, keepAwake: false)

    private static let amphetamineID = KeepAwakeBackend.amphetamineID
    /// Keep Awake drives Amphetamine when it's installed, otherwise a built-in power assertion.
    var usesAmphetamine: Bool { readsMac && backend.amphetamineInstalled() } // the demo never looks for it
    private var amphetamineRunning: Bool { backend.amphetamineRunning() }

    init(readsMac: Bool = true, backend: KeepAwakeBackend = .live) {
        self.backend = backend
        self.readsMac = readsMac
        guard readsMac else { darkMode = Self.sample.darkMode; keepAwake = Self.sample.keepAwake; return }
        readDarkMode()
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in self?.readDarkMode() })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == Self.amphetamineID, self?.assertionID == nil { self?.keepAwake = false }
        })
        // Pick up sessions started/ended from Amphetamine's own menu.
        keepAwakeTimer = Timer.every(60) { [weak self] _ in
            self?.refreshKeepAwake()
        }
        refreshKeepAwake()
    }

    func refreshKeepAwake() {
        // Notchy's own assertion is the session while it's held: Amphetamine knows nothing about it.
        guard readsMac, assertionID == nil, usesAmphetamine, amphetamineRunning else { return }
        let asked = keepAwakeGeneration
        backend.runScript("tell application id \"\(Self.amphetamineID)\" to session is active") { [weak self] active in
            guard let self, let active, asked == self.keepAwakeGeneration else { return } // a start or stop came since
            if self.keepAwake != active { self.keepAwake = active }
        }
    }

    /// Starts a keep-awake session. `minutes == nil` uses Amphetamine's default duration; 0 means indefinitely.
    /// A duration ends on its own (Amphetamine ends its session; the built-in one is released then).
    func startKeepAwake(minutes: Int? = nil, now: Date = Date()) {
        keepAwakeGeneration += 1
        guard readsMac else { // the sample only
            if !keepAwake { keepAwake = true }
            setKeepAwakeUntil(Self.keepAwakeEnd(minutes: minutes, now: now))
            return
        }
        guard assertionID == nil, usesAmphetamine else {
            if assertionID == nil { holdAssertion() }
            if keepAwake { setKeepAwakeUntil(Self.keepAwakeEnd(minutes: minutes, now: now)) }
            return
        }
        keepAwake = true
        setKeepAwakeUntil(Self.keepAwakeEnd(minutes: minutes, now: now))
        backend.runScript(Self.amphetamineStartScript(minutes: minutes)) { [weak self] _ in
            self?.refreshKeepAwake()
        }
    }

    /// When a session of `minutes` started at `now` ends: nil for indefinitely (0) or Amphetamine's default (nil).
    static func keepAwakeEnd(minutes: Int?, now: Date) -> Date? {
        guard let minutes, minutes > 0 else { return nil }
        return now.addingTimeInterval(TimeInterval(minutes) * 60)
    }

    private func setKeepAwakeUntil(_ until: Date?) {
        keepAwakeEnd?.invalidate()
        keepAwakeEnd = nil
        if keepAwakeUntil != until { keepAwakeUntil = until }
        guard let until else { return }
        let timer = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in self?.keepAwakeDurationEnded() }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        keepAwakeEnd = timer
    }

    /// A duration ran out: the built-in assertion is released here (whichever backend would start one now);
    /// Amphetamine ends its own session (read it back). Called by the session's one-shot timer.
    func keepAwakeDurationEnded() {
        keepAwakeEnd = nil
        if keepAwakeUntil != nil { keepAwakeUntil = nil }
        guard readsMac else { if keepAwake { keepAwake = false }; return }
        if assertionID != nil { releaseAssertion() } else if usesAmphetamine { refreshKeepAwake() }
    }

    /// The AppleScript that starts an Amphetamine session. Amphetamine's dictionary wants `duration:0, interval:0` for an
    /// indefinite session; `interval:minutes` with a 0 duration makes it show a "could not understand" alert.
    static func amphetamineStartScript(minutes: Int?) -> String {
        let options: String
        switch minutes {
        case nil: options = "" // Amphetamine's default duration
        case let m? where m <= 0: options = " with options {duration:0, interval:0, displaySleepAllowed:false}"
        case let m?: options = " with options {duration:\(m), interval:minutes, displaySleepAllowed:false}"
        }
        return "tell application id \"\(amphetamineID)\" to start new session\(options)"
    }

    func stopKeepAwake() {
        keepAwakeGeneration += 1
        guard readsMac else { if keepAwake { keepAwake = false }; return }
        if assertionID != nil { return releaseAssertion() }
        guard usesAmphetamine else { return }
        keepAwake = false
        guard amphetamineRunning else { return }
        backend.runScript("tell application id \"\(Self.amphetamineID)\" to end session") { [weak self] _ in
            self?.refreshKeepAwake()
        }
    }

    private func readDarkMode() {
        guard readsMac else { return }
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        let v = CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String
        darkMode = v == "Dark"
    }

    func toggleDarkMode() {
        darkMode.toggle() // optimistic (the demo's sample: only this)
        guard readsMac else { return }
        AppleScript.run("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode") { [weak self] _ in
            self?.readDarkMode()
        }
    }

    func toggleKeepAwake() {
        keepAwake ? stopKeepAwake() : startKeepAwake()
    }

    private func holdAssertion() {
        assertionID = backend.createAssertion()
        keepAwake = assertionID != nil
    }

    private func releaseAssertion() {
        if let id = assertionID { backend.releaseAssertion(id) }
        assertionID = nil
        keepAwake = false
    }

    func screenshot() {
        guard readsMac else { return }
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func sleepDisplay() {
        guard readsMac else { return }
        Shell.run("/usr/bin/pmset", ["displaysleepnow"])
    }
}

// MARK: - App shelf

final class AppShelf: ObservableObject {
    struct ShelfApp: Identifiable, Equatable {
        let id: String // bundle identifier
        /// Where the app is installed. Nil for the demo's sample apps, which aren't apps on this Mac.
        let url: URL?
        let name: String
        let icon: NSImage
    }

    @Published private(set) var apps: [ShelfApp] = []
    @Published private(set) var running: Set<String> = []
    private let key = "shelfBundleIDs"
    private var observers: [NSObjectProtocol] = []
    /// Whether any change reaches disk. False in tests and the demo: every write (remove, add, reset, Settings → Home's
    /// Save) then stays in memory, so a demo-only list can never leak into the person's settings through a later write.
    let persists: Bool
    /// Showing the demo's sample apps (`applyDemo`): no app on this Mac is looked up, opened or added.
    private(set) var showsSamples = false

    static let defaultIDs = [
        "com.apple.finder", "com.google.Chrome", "com.spotify.client", "com.tinyspeck.slackmacgap",
        "com.hnc.Discord", "com.todesktop.230313mzl4w4u92", "notion.id", "com.apple.MobileSMS",
        "com.apple.Safari", "com.apple.Notes",
    ]

    /// `readsMac` false (the demo, test fixtures): the person's saved shelf isn't read and nothing watches which apps
    /// are running.
    init(persists: Bool = true, readsMac: Bool = true) {
        self.persists = persists
        guard readsMac else { return }
        load()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateRunning()
            })
        }
        updateRunning()
    }

    private func load() {
        if let ids = AppDefaults.store.stringArray(forKey: key) {
            apps = ids.compactMap(Self.makeApp)
        } else {
            apps = Array(Self.defaultIDs.compactMap(Self.makeApp).prefix(7))
        }
    }

    private func save() {
        guard persists else { return }
        AppDefaults.store.set(apps.map(\.id), forKey: key)
    }

    private func updateRunning() {
        running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    /// The demo's sample apps (`SampleApps`), with the same names and icons on every Mac. Nothing on this Mac is read
    /// from then on, and nothing the shelf does reaches it.
    func applyDemo() {
        showsSamples = true
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        apps = SampleApps.shelf.compactMap(Self.makeApp)
        running = SampleApps.running
    }

    /// An app by its bundle identifier: one of the demo's sample apps, or an installed app (nil when it isn't installed).
    static func makeApp(_ bundleID: String) -> ShelfApp? {
        if let sample = SampleApps.app(bundleID), let icon = SampleApps.icon(bundleID) {
            return ShelfApp(id: bundleID, url: nil, name: sample.name, icon: icon)
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return ShelfApp(id: bundleID, url: url, name: name, icon: NSWorkspace.shared.icon(forFile: url.path))
    }

    /// The app with this ID as this shelf may show it: only sample apps while it shows the demo's.
    private func resolve(_ bundleID: String) -> ShelfApp? {
        showsSamples && SampleApps.app(bundleID) == nil ? nil : Self.makeApp(bundleID)
    }

    func open(_ app: ShelfApp) {
        guard !showsSamples, let url = app.url else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func remove(_ app: ShelfApp) {
        apps.removeAll { $0.id == app.id }
        save()
    }

    func reset() {
        if showsSamples { apps = SampleApps.shelf.compactMap(Self.makeApp); return }
        guard persists else { apps = Array(Self.defaultIDs.compactMap(Self.makeApp).prefix(7)); return }
        AppDefaults.store.removeObject(forKey: key)
        load()
    }

    /// Uses these apps, in this order (Settings → Home's Save). Apps that aren't installed are left out, so it hands
    /// back the list the shelf actually kept, for the builder to show as saved. Saved only when `persists`.
    @discardableResult func setApps(_ ids: [String]) -> [String] {
        let new = HomeAppList.validated(ids).compactMap { id in apps.first { $0.id == id } ?? resolve(id) }
        if new != apps {
            apps = new
            save()
        }
        return apps.map(\.id)
    }

    /// The shelf holds `HomeAppList.maxApps` apps, as the apps tile and Settings → Home do.
    var isFull: Bool { apps.count >= HomeAppList.maxApps }

    /// Asks which apps to add and adds them, up to `HomeAppList.maxApps`. Apps that don't fit aren't dropped silently:
    /// a message says how many and what to do.
    func addApps() {
        guard !showsSamples else { return } // the picker would list this Mac's apps
        if isFull { Self.tellShelfIsFull(skipped: nil); return }
        Self.pickApps { [weak self] ids in
            guard let self else { return }
            let (fits, skipped) = HomeAppList.adding(ids, to: self.apps.map(\.id))
            let new = fits.filter { id in !self.apps.contains { $0.id == id } }.compactMap(Self.makeApp)
            if !new.isEmpty {
                self.apps += new
                self.save()
            }
            if skipped > 0 { Self.tellShelfIsFull(skipped: skipped) }
        }
    }

    /// Says the shelf is full (`skipped`: how many picked apps didn't fit), and what to do.
    private static func tellShelfIsFull(skipped: Int?) {
        AppFocus.shared.activate()
        let alert = NSAlert()
        alert.messageText = "The app shelf is full"
        let what = skipped.map { $0 == 1 ? "1 app wasn't added. " : "\($0) apps weren't added. " } ?? ""
        alert.informativeText = "It holds up to \(HomeAppList.maxApps) apps. \(what)Remove some (right-click an app) to make room, then add them again."
        alert.runModal()
        AppFocus.shared.returnFocusIfIdle()
    }

    /// Asks which apps to add (the standard Open panel, in /Applications) and hands back their bundle identifiers.
    static func pickApps(title: String = "Add apps to the Notch shelf", _ done: @escaping ([String]) -> Void) {
        AppFocus.shared.activate()
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.begin { response in
            DispatchQueue.main.async { AppFocus.shared.returnFocusIfIdle() } // the picker is gone: keyboard back
            guard response == .OK else { return }
            done(panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier })
        }
    }
}
