import AppKit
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

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    var appName: String {
        appURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
    }
    var icon: NSImage? { appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } }
}

/// Mirrors new macOS notifications by watching Notification Center's local database.
/// There's no public API for this; it requires Full Disk Access. Nothing leaves the Mac.
final class NotificationWatcher: ObservableObject {
    @Published private(set) var hasAccess = false
    @Published private(set) var enabled: Bool
    @Published private(set) var mutedApps: Set<String>
    /// Recent notifications, newest first (for the Notifications tab).
    @Published private(set) var history: [NotificationItem] = []
    /// Keep reading the database for the Notifications tab even if previews are off.
    private(set) var historyEnabled = false
    /// Whether the size that's on can show a notification pop-up. At Medium and Small it is a choice in Settings.
    private(set) var previewsAllowed = true
    var onNotification: ((NotificationItem) -> Void)?

    private static let dbPath = NSHomeDirectory() + "/Library/Group Containers/group.com.apple.usernoted/db2/db"
    private let queue = DispatchQueue(label: "notchisland.notifications")
    private var db: OpaquePointer? // only touched on `queue`
    private var lastID: Int64 = -1
    private var timer: Timer?
    private var tick = 0
    private var deduper = NotificationDeduper()

    init() {
        enabled = UserDefaults.standard.object(forKey: "notificationPreviews") as? Bool ?? true
        mutedApps = Set(UserDefaults.standard.stringArray(forKey: "mutedNotificationApps") ?? [])
        // Nothing is read until `configure` says something needs it (idle means idle).
    }

    /// Whether anything needs the database read: a pop-up that can show (previews on and allowed at this size), or the
    /// Notifications tab's history.
    static func shouldPoll(previews: Bool, allowed: Bool, history: Bool) -> Bool {
        (previews && allowed) || history
    }

    var isPolling: Bool { timer != nil }

    /// Says what the notch needs now. Reads every 3 s while something does, and not at all (no timer) otherwise.
    func configure(previewsAllowed: Bool, historyEnabled: Bool) {
        self.previewsAllowed = previewsAllowed
        self.historyEnabled = historyEnabled
        updatePolling()
    }

    private func updatePolling() {
        guard !isDemoMode else { return }
        let want = Self.shouldPoll(previews: enabled, allowed: previewsAllowed, history: historyEnabled)
        if want && timer == nil {
            // Starting again after a pause: what arrived meanwhile is read as old news, not popped up.
            lastID = -1
            timer = Timer.every(3) { [weak self] _ in self?.poll() }
            poll()
        } else if !want, let t = timer {
            t.invalidate()
            timer = nil
        }
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: "notificationPreviews")
        if on { lastID = -1 }
        let wasPolling = timer != nil
        updatePolling()
        if on && wasPolling { poll() } // already running: read now, so the first look isn't up to 3 s away
    }

    func mute(_ bundleID: String) {
        mutedApps.insert(bundleID)
        UserDefaults.standard.set(Array(mutedApps), forKey: "mutedNotificationApps")
    }

    func clearHistory() { history = [] }

    func applyDemo(_ items: [NotificationItem]) {
        hasAccess = true
        history = items
    }

    func unmuteAll() {
        mutedApps = []
        UserDefaults.standard.removeObject(forKey: "mutedNotificationApps")
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func poll() {
        guard timer != nil, !isDemoMode else { return }
        tick += 1
        if !hasAccess && tick % 6 != 1 { return } // back off to ~9s while we lack permission
        let last = lastID
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.fetch(after: last)
            DispatchQueue.main.async {
                if self.hasAccess != result.ok { self.hasAccess = result.ok }
                guard result.ok else { return }
                if self.lastID < 0 { // first read: don't pop up old notifications, just list them
                    self.lastID = result.maxID
                    // Remember these (by when they were posted) so a re-post doesn't pop up, and list each once.
                    for item in result.items { self.deduper.remember(item, at: item.date) }
                    self.history = NotificationDeduper.unique(result.items).reversed()
                    return
                }
                self.lastID = max(self.lastID, result.maxID)
                let incoming = result.items.filter { !self.mutedApps.contains($0.bundleID) }
                // An app that re-posts the same notification shows up as a new record each time; treat it as one.
                var fresh: [NotificationItem] = []
                // Each record is judged by when it was posted, so one that arrives late can't silence newer ones.
                let now = Date()
                for item in incoming where self.deduper.isNew(item, now: min(item.date, now)) { fresh.append(item) }
                if !fresh.isEmpty {
                    self.history = Array((fresh.reversed() + self.history).prefix(60))
                }
                if self.enabled && self.previewsAllowed, let item = fresh.last(where: { Date().timeIntervalSince($0.date) < 60 }) {
                    self.onNotification?(item)
                }
            }
        }
    }

    private func fetch(after last: Int64) -> (ok: Bool, items: [NotificationItem], maxID: Int64) {
        let fail = (ok: false, items: [NotificationItem](), maxID: last)
        if db == nil {
            var handle: OpaquePointer?
            guard sqlite3_open_v2(Self.dbPath, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                sqlite3_close(handle)
                return fail
            }
            db = handle
        }
        // First read: the 40 most recent records (for history); afterwards only new ones.
        let sql = last < 0
            ? "SELECT * FROM (SELECT r.rec_id, a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id ORDER BY r.rec_id DESC LIMIT 40) ORDER BY rec_id"
            : "SELECT r.rec_id, a.identifier, r.data FROM record r JOIN app a ON a.app_id = r.app_id WHERE r.rec_id > ? ORDER BY r.rec_id LIMIT 20"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            sqlite3_close(db)
            db = nil
            return fail
        }
        defer { sqlite3_finalize(stmt) }

        if last >= 0 { sqlite3_bind_int64(stmt, 1, last) }
        var items: [NotificationItem] = []
        var maxID = max(last, 0)
        let now = Date().timeIntervalSinceReferenceDate
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { sqlite3_close(db); db = nil; return fail }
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
        return (true, items, maxID)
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
