import AppKit
import Combine
import SQLite3

struct NotificationItem: Equatable, Identifiable {
    let id: Int64
    let bundleID: String
    let title: String
    let subtitle: String
    let body: String
    var date = Date()
    /// The app's own id for this notification (`iden` in Notification Center's record). Apps that update or re-post a
    /// notification (FaceTime's "move this call" banner, for example) keep the same one.
    var requestID = ""

    /// The app that posted it. Nil for the demo's sample apps (`SampleApps`), which are never looked up on this Mac.
    var appURL: URL? { SampleApps.app(bundleID) == nil ? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) : nil }
    var appName: String {
        if let sample = SampleApps.app(bundleID) { return sample.name }
        return appURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
    }
    var icon: NSImage? { SampleApps.icon(bundleID) ?? appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } }
}

/// Mirrors new macOS notifications by watching Notification Center's local database.
/// There's no public API for this; it requires Full Disk Access. Nothing leaves the Mac.
///
/// Event-driven: a file-system event source on the database, its write-ahead log and their folder wakes Notchy when
/// Notification Center writes, and only then is the database read (read-only). Nothing runs while the feature is off or
/// while the display sleeps; waking up reads once to catch up. Without Full Disk Access there's nothing to watch, so it
/// checks for access every `accessRetry` seconds (coalesced) while the feature is on and the display is awake, and
/// whenever the feature or the Notifications tab is switched on.
final class NotificationWatcher: ObservableObject {
    @Published private(set) var hasAccess = false
    @Published private(set) var enabled: Bool
    @Published private(set) var mutedApps: Set<String>
    /// Recent notifications, newest first (for the Notifications tab).
    @Published private(set) var history: [NotificationItem] = []
    /// Keep reading the database for the Notifications tab even if previews are off.
    var historyEnabled = false { didSet { if historyEnabled != oldValue { update() } } }
    var onNotification: ((NotificationItem) -> Void)?

    private static let defaultPath = databasePath(macOSMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                                                  home: NSHomeDirectory(), userDir: darwinUserDir())
    /// How often to check for Full Disk Access while it's missing (and the feature is on).
    static let accessRetry: TimeInterval = 30
    /// A read that failed for another reason (Notification Center busy checkpointing, say) is tried again this soon, at
    /// most `transientRetries` times in a row; after that the next file event tries again.
    static let transientRetry: TimeInterval = 1
    static let transientRetries = 3
    /// Notification Center writes a record in several steps; one read after they settle.
    static let coalesce: TimeInterval = 0.25

    /// Where Notification Center keeps its database. macOS 15 moved it into a group container; on macOS 14 it's in the
    /// per-user folder under /var/folders. (Notifications never worked on macOS 14: Notchy only looked in the new place,
    /// so it reported no Full Disk Access even with it on.) Chosen by version, not by which file exists: a Mac that was
    /// upgraded can keep the old, no longer updated file.
    static func databasePath(macOSMajor: Int, home: String, userDir: String) -> String {
        if macOSMajor >= 15 { return home + "/Library/Group Containers/group.com.apple.usernoted/db2/db" }
        let dir = userDir.hasSuffix("/") ? userDir : userDir + "/"
        return dir + "com.apple.notificationcenter/db2/db"
    }

    /// The per-user folder under /var/folders (`getconf DARWIN_USER_DIR`), ending in "/".
    private static func darwinUserDir() -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_DIR, &buffer, buffer.count) > 0 else { return NSTemporaryDirectory() + "../0/" }
        return String(cString: buffer)
    }
    private let dbPath: String
    private let demo: Bool
    private let queue = DispatchQueue(label: "notchisland.notifications")
    private var db: OpaquePointer? // only touched on `queue`
    private var lastID: Int64 = -1
    private var deduper = NotificationDeduper()
    private var awake = true
    private var awakeObserver: AnyCancellable?
    /// While watching: one event source per watched file (main thread owns the array; events arrive on `queue`).
    private var sources: [DispatchSourceFileSystemObject] = []
    private var retryTimer: Timer?
    /// A read is already scheduled for a burst of events (only touched on `queue`).
    private var readPending = false
    private var pendingRearm = false
    /// Bumped whenever watching stops or restarts, so a read already on its way from an older run is dropped.
    private var generation = 0
    private var transientFailures = 0

    /// Whether anything is running: event sources on the database, or the access check. False while off or asleep.
    var isWatching: Bool { !sources.isEmpty }
    var isCheckingAccess: Bool { retryTimer != nil }
    /// Reads finished (for tests: how many times the database was actually read).
    private(set) var reads = 0

    init(path: String? = nil, awake: AnyPublisher<Bool, Never> = Efficiency.shared.$isAwake.eraseToAnyPublisher(),
         demo: Bool = isDemoMode, previews: Bool? = nil) {
        dbPath = path ?? Self.defaultPath
        self.demo = demo
        enabled = previews ?? AppDefaults.store.object(forKey: "notificationPreviews") as? Bool ?? true
        mutedApps = Set(AppDefaults.store.stringArray(forKey: "mutedNotificationApps") ?? [])
        awakeObserver = awake.removeDuplicates().sink { [weak self] isAwake in
            guard let self else { return }
            self.awake = isAwake
            self.update()
        }
        update()
    }

    deinit {
        sources.forEach { $0.cancel() }
        retryTimer?.invalidate()
    }

    private var wanted: Bool { (enabled || historyEnabled) && !demo && awake }

    /// Starts or stops watching to match the settings and the display. Always reads once on (re)start: notifications
    /// that arrived while asleep or switched off are caught up (new ones pop up only if they're under a minute old).
    private func update() {
        stopWatching()
        guard wanted else { return }
        watchThenRead()
    }

    /// Opens the event sources before reading, so a write that lands just after the read still wakes Notchy.
    private func watchThenRead() {
        if sources.isEmpty { _ = startSources() }
        read()
    }

    private func stopWatching() {
        generation &+= 1
        sources.forEach { $0.cancel() }
        sources = []
        retryTimer?.invalidate()
        retryTimer = nil
    }

    /// Watches the database, its write-ahead log and their folder (which sees the log being created or replaced).
    /// Returns false if they can't be opened (no Full Disk Access).
    private func startSources() -> Bool {
        let dir = (dbPath as NSString).deletingLastPathComponent
        var opened: [DispatchSourceFileSystemObject] = []
        for (path, required) in [(dir, true), (dbPath, true), (dbPath + "-wal", false)] {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else {
                if required { opened.forEach { $0.cancel() }; return false }
                continue
            }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                                   eventMask: [.write, .extend, .delete, .rename], queue: queue)
            let run = generation
            source.setEventHandler { [weak self, weak source] in
                guard let self else { return }
                let replaced = !(source?.data.intersection([.delete, .rename]).isEmpty ?? true)
                self.changed(run: run, rearm: replaced || path == dir)
            }
            source.setCancelHandler { close(fd) }
            source.resume()
            opened.append(source)
        }
        sources = opened
        return true
    }

    /// Called on `queue` for each file event: one read per burst, `coalesce` seconds after the first.
    private func changed(run: Int, rearm: Bool) {
        pendingRearm = pendingRearm || rearm
        guard !readPending else { return }
        readPending = true
        queue.asyncAfter(deadline: .now() + Self.coalesce) { [weak self] in
            guard let self else { return }
            self.readPending = false
            let rearm = self.pendingRearm
            self.pendingRearm = false
            // A replaced file: reopen the database on the next read rather than keep reading the old one.
            if rearm, self.db != nil { sqlite3_close(self.db); self.db = nil }
            DispatchQueue.main.async {
                guard run == self.generation, self.wanted else { return }
                // The log was created, deleted or replaced: watch the new file (and keep watching the folder).
                if rearm { self.stopWatching() }
                self.watchThenRead()
            }
        }
    }

    /// Reads new records, then makes sure the right thing is running: event sources with access, the access check
    /// without it.
    private func read() {
        let last = lastID
        let run = generation
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.fetch(after: last)
            DispatchQueue.main.async {
                guard run == self.generation, self.wanted else { return }
                self.reads += 1
                self.apply(result)
                if result.ok {
                    self.transientFailures = 0
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                    if self.sources.isEmpty, !self.startSources() { self.scheduleRetry() }
                } else if result.denied {
                    // No Full Disk Access (or no database): nothing to watch until it's granted.
                    self.transientFailures = 0
                    self.sources.forEach { $0.cancel() }
                    self.sources = []
                    self.scheduleRetry()
                } else if self.transientFailures < Self.transientRetries {
                    // Busy for a moment: keep watching, and try once more shortly.
                    self.transientFailures += 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.transientRetry) { [weak self] in
                        guard let self, run == self.generation, self.wanted else { return }
                        self.read()
                    }
                }
            }
        }
    }

    private func scheduleRetry() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.every(Self.accessRetry) { [weak self] _ in self?.watchThenRead() }
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        AppDefaults.store.set(on, forKey: "notificationPreviews")
        if on { lastID = -1 }
        update()
    }

    func mute(_ bundleID: String) {
        mutedApps.insert(bundleID)
        AppDefaults.store.set(Array(mutedApps), forKey: "mutedNotificationApps")
    }

    func clearHistory() { history = [] }

    func applyDemo(_ items: [NotificationItem]) {
        hasAccess = true
        history = items
    }

    func unmuteAll() {
        mutedApps = []
        AppDefaults.store.removeObject(forKey: "mutedNotificationApps")
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func apply(_ result: FetchResult) {
        // Only a database Notchy can't open means no access; a busy moment doesn't change what Settings shows.
        if result.ok || result.denied, hasAccess != result.ok { hasAccess = result.ok }
        guard result.ok else { return }
        if lastID < 0 { // first read: don't pop up old notifications, just list them
            lastID = result.maxID
            // Remember these (by when they were posted) so a re-post doesn't pop up, and list each once.
            for item in result.items { deduper.remember(item, at: item.date) }
            history = NotificationDeduper.unique(result.items).reversed()
            return
        }
        lastID = max(lastID, result.maxID)
        let incoming = result.items.filter { !mutedApps.contains($0.bundleID) }
        // An app that re-posts the same notification shows up as a new record each time; treat it as one.
        var fresh: [NotificationItem] = []
        // Each record is judged by when it was posted, so one that arrives late can't silence newer ones.
        let now = Date()
        for item in incoming where deduper.isNew(item, now: min(item.date, now)) { fresh.append(item) }
        if !fresh.isEmpty {
            history = Array((fresh.reversed() + history).prefix(60))
        }
        if enabled, let item = fresh.last(where: { Date().timeIntervalSince($0.date) < 60 }) {
            onNotification?(item)
        }
    }

    /// SQLite errors that pass on their own (Notification Center busy writing or checkpointing), as opposed to a
    /// database Notchy can't read at all (no Full Disk Access, not there, not Notification Center's).
    static func isMomentary(_ code: Int32) -> Bool {
        [SQLITE_BUSY, SQLITE_LOCKED, SQLITE_IOERR, SQLITE_PROTOCOL, SQLITE_SCHEMA].contains(code & 0xFF)
    }

    private typealias FetchResult = (ok: Bool, denied: Bool, items: [NotificationItem], maxID: Int64)

    private func fetch(after last: Int64) -> FetchResult {
        let fail: FetchResult = (ok: false, denied: false, items: [], maxID: last)
        let denied: FetchResult = (ok: false, denied: true, items: [], maxID: last)
        if db == nil {
            var handle: OpaquePointer?
            guard sqlite3_open_v2(dbPath, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                sqlite3_close(handle)
                return denied
            }
            db = handle
        }
        // First read: the 40 most recent records (for history); afterwards only new ones.
        let sql = last < 0
            ? "SELECT * FROM (SELECT r.rec_id, a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id ORDER BY r.rec_id DESC LIMIT 40) ORDER BY rec_id"
            : "SELECT r.rec_id, a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id WHERE r.rec_id > ? ORDER BY r.rec_id LIMIT 20"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            let code = sqlite3_errcode(db)
            sqlite3_close(db)
            db = nil
            return Self.isMomentary(code) ? fail : denied
        }
        defer { sqlite3_finalize(stmt) }

        if last >= 0 { sqlite3_bind_int64(stmt, 1, last) }
        var items: [NotificationItem] = []
        var maxID = max(last, 0)
        let now = Date().timeIntervalSinceReferenceDate
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { sqlite3_close(db); db = nil; return Self.isMomentary(rc) ? fail : denied }
            let id = sqlite3_column_int64(stmt, 0)
            maxID = max(maxID, id)
            let bundle = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            guard let bytes = sqlite3_column_blob(stmt, 2) else { continue }
            let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 2)))
            guard let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                  let req = plist["req"] as? [String: Any] else { continue }
            let date = plist["date"] as? Double ?? now
            if now - date > 3 * 86400 { continue } // older than 3 days
            let title = req["titl"] as? String ?? ""
            let subtitle = req["subt"] as? String ?? ""
            let body = req["body"] as? String ?? ""
            if title.isEmpty && body.isEmpty { continue }
            if bundle.caseInsensitiveCompare(Bundle.main.bundleIdentifier ?? "") == .orderedSame { continue }
            items.append(NotificationItem(id: id, bundleID: bundle, title: title, subtitle: subtitle, body: body,
                                          date: Date(timeIntervalSinceReferenceDate: date),
                                          requestID: req["iden"] as? String ?? ""))
        }
        return (true, false, items, maxID)
    }
}

/// Decides whether a notification record is really new. macOS writes a fresh record every time an app updates or
/// re-posts a notification, so without this the same banner (FaceTime's "move this call" offer, say) pops up again
/// every few minutes even though Notification Center shows it once.
struct NotificationDeduper {
    /// The same app + request id is the same notification for this long.
    static let sameRequestWindow: TimeInterval = 6 * 3600
    /// The same app + identical text is treated as a repeat for this long.
    static let sameTextWindow: TimeInterval = 15 * 60
    /// Expired entries are cleared at most this often, and the tables never grow past `maxEntries`.
    static let pruneInterval: TimeInterval = 60
    static let maxEntries = 1000

    private struct RequestKey: Hashable { let bundleID, requestID: String }
    private struct TextKey: Hashable { let bundleID, title, subtitle, body: String }
    private var seenRequests: [RequestKey: Date] = [:]
    private var seenText: [TextKey: Date] = [:]
    private var lastPrune = Date.distantPast

    /// True the first time a notification is seen; false for a re-post. Remembers it either way.
    mutating func isNew(_ item: NotificationItem, now: Date = Date()) -> Bool {
        prune(now: now)
        let (requestKey, textKey) = Self.keys(for: item)
        let sameRequest = requestKey.flatMap { seenRequests[$0] }.map { now.timeIntervalSince($0) < Self.sameRequestWindow } ?? false
        let sameText = seenText[textKey].map { now.timeIntervalSince($0) < Self.sameTextWindow } ?? false
        // Every sighting resets the clock, so a banner that keeps being re-posted stays quiet while it's around.
        remember(item, at: now)
        return !(sameRequest || sameText)
    }

    /// Records a notification seen at `date` (e.g. one already listed when Notchy starts) without asking whether it's
    /// new. Never moves a newer sighting back in time.
    mutating func remember(_ item: NotificationItem, at date: Date) {
        let (requestKey, textKey) = Self.keys(for: item)
        if let requestKey { seenRequests[requestKey] = max(seenRequests[requestKey] ?? .distantPast, date) }
        seenText[textKey] = max(seenText[textKey] ?? .distantPast, date)
    }

    /// Drops repeats from a list in date order (each judged by when it was posted).
    static func unique(_ items: [NotificationItem]) -> [NotificationItem] {
        var d = NotificationDeduper()
        return items.filter { d.isNew($0, now: $0.date) }
    }

    private static func keys(for item: NotificationItem) -> (RequestKey?, TextKey) {
        (item.requestID.isEmpty ? nil : RequestKey(bundleID: item.bundleID, requestID: item.requestID),
         TextKey(bundleID: item.bundleID, title: item.title, subtitle: item.subtitle, body: item.body))
    }

    var count: Int { seenRequests.count + seenText.count }

    private mutating func prune(now: Date) {
        guard now.timeIntervalSince(lastPrune) >= Self.pruneInterval || count > 2 * Self.maxEntries else { return }
        lastPrune = now
        seenRequests = seenRequests.filter { now.timeIntervalSince($0.value) < Self.sameRequestWindow }
        seenText = seenText.filter { now.timeIntervalSince($0.value) < Self.sameTextWindow }
        // A flood of distinct notifications: keep only the newest.
        if seenRequests.count > Self.maxEntries {
            seenRequests = Dictionary(uniqueKeysWithValues: seenRequests.sorted { $0.value > $1.value }.prefix(Self.maxEntries).map { ($0.key, $0.value) })
        }
        if seenText.count > Self.maxEntries {
            seenText = Dictionary(uniqueKeysWithValues: seenText.sorted { $0.value > $1.value }.prefix(Self.maxEntries).map { ($0.key, $0.value) })
        }
    }
}
