import AppKit
import Foundation

/// Keeps the To-Do tab and one Google Tasks list in step. Owns the sign-in state, the list choice and when to sync.
///
/// Idle means idle: nothing runs unless the person is signed in. Then it syncs when the To-Do tab opens, a few seconds
/// after a change here, after the Mac wakes, and every 15 minutes (a coalesced timer that skips ticks while the display
/// sleeps). Network work happens off the main thread; this class only touches the to-dos on the main thread.
final class GoogleTasksSync: ObservableObject {
    enum Connection: Equatable { case off, connecting, connected }
    /// `scheduled` is a sync that was already waited for (after a change here, or after waking).
    enum Reason { case manual, tabOpened, localChange, timer, wake, scheduled }

    @Published private(set) var connection: Connection = .off
    @Published private(set) var lists: [GoogleTaskList] = []
    @Published private(set) var listID: String?
    /// A plain-language problem to show, or nil when all is well.
    @Published private(set) var message: String?
    @Published private(set) var lastSynced: Date?
    @Published private(set) var isSyncing = false

    let config: GoogleConfig
    private let todos: TodoStore
    private let auth: GoogleAuth
    private let client: GoogleTasksClient
    private let defaults: UserDefaults
    private let openURL: @Sendable (URL) -> Void

    static let interval: TimeInterval = 15 * 60
    /// How long to wait after a change here before syncing (a burst of changes becomes one sync). Tests shorten or lengthen it.
    var debounce: TimeInterval = 3
    private static let connectedKey = "googleTasksConnected"
    private static let listKey = "googleTasksList"

    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var pendingSync: DispatchWorkItem?
    private var syncAgain = false
    private var lastAttempt: Date?
    private var retryNotBefore: Date?
    private var failures = 0
    /// Bumped when the account or list changes, so a sync that was already running doesn't write into the new setup.
    private var generation = 0

    /// `session` and `store` are replaceable so tests can answer instead of Google and keep tokens out of the Keychain.
    init(config: GoogleConfig = .current, todos: TodoStore, session: URLSession = .shared,
         store: GoogleTokenStore = KeychainTokenStore(), defaults: UserDefaults = .standard,
         openURL: @escaping @Sendable (URL) -> Void = { url in DispatchQueue.main.async { NSWorkspace.shared.open(url) } }) {
        self.config = config
        self.todos = todos
        self.defaults = defaults
        self.openURL = openURL
        auth = GoogleAuth(config: config, store: store, session: session)
        client = GoogleTasksClient(auth: auth, session: session)
        listID = defaults.string(forKey: Self.listKey)
        if isAvailable, defaults.bool(forKey: Self.connectedKey) { connection = .connected }
        todos.onUserChange = { [weak self] in Task { @MainActor in self?.sync(.localChange) } }
    }

    /// False without a Google client ID (and in demo mode): the Google Tasks settings and status stay hidden.
    var isAvailable: Bool { config.isConfigured && !isDemoMode }
    var isConnected: Bool { connection == .connected }
    var listTitle: String? { lists.first { $0.id == listID }?.title }

    /// Starts the background sync after launch if the person is already signed in. Reads nothing from the Keychain yet.
    @MainActor func resume() {
        guard isAvailable, connection == .connected else { return }
        startBackground()
        schedule(after: 10)
    }

    // MARK: Connect and disconnect

    @MainActor func connect() {
        guard isAvailable, connection == .off else { return }
        connection = .connecting
        message = nil
        let open = openURL
        Task { @MainActor in
            do {
                try await auth.signIn(open: open)
                let all = try await client.lists()
                guard !all.isEmpty else { throw GoogleError.badResponse }
                generation += 1
                lists = all
                listID = (all.first { $0.title == "My Tasks" } ?? all[0]).id
                defaults.set(listID, forKey: Self.listKey)
                defaults.set(true, forKey: Self.connectedKey)
                todos.clearGoogleLinks()
                connection = .connected
                startBackground()
                sync(.manual)
            } catch {
                await auth.signOut()
                connection = .off
                message = (error as? GoogleError)?.message ?? GoogleError.badResponse.message
                if (error as? GoogleError) == .cancelled { message = nil }
            }
        }
    }

    /// Stops waiting for the browser.
    func cancelConnect() { Task { await auth.cancelSignIn() } }

    /// Signs out right away. To-dos stay on this Mac and in Google Tasks; they just stop being linked.
    @MainActor func disconnect() {
        generation += 1
        stopBackground()
        connection = .off
        lists = []
        listID = nil
        message = nil
        lastSynced = nil
        failures = 0
        retryNotBefore = nil
        defaults.set(false, forKey: Self.connectedKey)
        defaults.removeObject(forKey: Self.listKey)
        todos.clearGoogleLinks()
        Task { await auth.signOut() }
    }

    @MainActor func selectList(_ id: String) {
        guard isConnected, id != listID, lists.contains(where: { $0.id == id }) else { return }
        generation += 1
        listID = id
        defaults.set(id, forKey: Self.listKey)
        // To-dos stay; they're added to the new list, and its tasks come in.
        todos.clearGoogleLinks()
        message = nil
        sync(.manual)
    }

    /// Reloads the person's lists (when Settings opens).
    @MainActor func refreshLists() {
        guard isConnected else { return }
        Task { @MainActor in
            do {
                let all = try await client.lists()
                if lists != all { lists = all }
                // The chosen list was deleted in Google: ask for another instead of syncing into the void.
                if let id = listID, !all.contains(where: { $0.id == id }) {
                    listID = nil
                    defaults.removeObject(forKey: Self.listKey)
                    message = GoogleError.listGone.message
                }
            } catch {
                report(error)
            }
        }
    }

    // MARK: When to sync

    /// The To-Do tab came on screen.
    @MainActor func tabOpened() { sync(.tabOpened) }

    @MainActor private func startBackground() {
        stopBackground()
        timer = Timer.every(Self.interval) { [weak self] _ in MainActor.assumeIsolated { self?.sync(.timer) } }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // The network takes a moment to come back after waking.
            MainActor.assumeIsolated { self?.schedule(after: 8) }
        }
        if lists.isEmpty { refreshLists() }
    }

    @MainActor private func stopBackground() {
        timer?.invalidate()
        timer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        pendingSync?.cancel()
        pendingSync = nil
    }

    @MainActor private func schedule(after delay: TimeInterval) {
        pendingSync?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sync(.scheduled) } }
        pendingSync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Asks for a sync. Several requests close together become one.
    @MainActor func sync(_ reason: Reason) {
        guard isAvailable, isConnected, listID != nil else { return }
        let now = Date()
        if reason != .manual, let retry = retryNotBefore, now < retry { return }
        switch reason {
        case .localChange:
            schedule(after: debounce)
            return
        case .tabOpened, .timer, .wake:
            if let last = lastAttempt, now.timeIntervalSince(last) < 30 { return }
        case .manual, .scheduled:
            break
        }
        if isSyncing { syncAgain = true; return }
        Task { @MainActor in await run() }
    }

    // MARK: One sync

    /// Reads the Google list, works out the differences and applies them in both directions.
    @MainActor func run() async {
        guard isAvailable, isConnected, let list = listID, !isSyncing else { return }
        isSyncing = true
        lastAttempt = Date()
        let started = generation
        var changes = TodoStore.SyncChanges()
        var failure: Error?
        do {
            let remote = try await client.tasks(in: list)
            guard started == generation else { isSyncing = false; return }
            let local = todos.items
            let byID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let plan = TodoSyncPlan.make(local: local, remote: remote, pendingDeletes: todos.pendingGoogleDeletes)

            // What needs no network is ready right away, so a failure later doesn't lose it.
            changes.linked = plan.links
            changes.settledDeletes = plan.settledDeletes
            changes.synced = plan.inSync
            for (id, task) in plan.pulls { changes.pulled[id] = (task.fields, task.updated, byID[id]?.updated ?? .distantPast) }
            for id in plan.removals { if let item = byID[id] { changes.removed[id] = item.updated } }
            changes.imported = plan.imports.map {
                TodoStore.Item(title: $0.title, done: $0.done, created: $0.updated, due: $0.due, notes: $0.notes, updated: $0.updated,
                               googleID: $0.id, fromGoogle: true, synced: $0.fields)
            }

            for id in plan.deletes {
                try await client.delete(id, in: list)
                changes.settledDeletes.insert(id)
            }
            for id in plan.inserts {
                guard let item = byID[id] else { continue }
                let created = try await client.insert(item.fields, in: list)
                changes.linked[id] = created.id
                changes.synced[id] = item.fields
            }
            for (id, remoteID) in plan.pushes {
                guard let item = byID[id] else { continue }
                do {
                    _ = try await client.patch(remoteID, item.fields, in: list)
                    changes.synced[id] = item.fields
                } catch GoogleError.taskGone {
                    continue // deleted in Google a moment ago; the next sync sees it
                }
            }
        } catch {
            failure = error
        }
        if started == generation {
            todos.applySync(changes)
            if let failure { report(failure) } else { succeeded() }
        }
        isSyncing = false
        if syncAgain, failure == nil {
            syncAgain = false
            sync(.scheduled)
        } else {
            syncAgain = false
        }
    }

    @MainActor private func succeeded() {
        failures = 0
        retryNotBefore = nil
        if message != nil { message = nil }
        lastSynced = Date()
    }

    @MainActor private func report(_ error: Error) {
        let e = (error as? GoogleError) ?? .badResponse
        message = e.message
        switch e {
        case .needsReconnect, .notSignedIn, .denied:
            // Signed out for good (the tokens are already deleted): back to "Connect".
            generation += 1
            stopBackground()
            connection = .off
            defaults.set(false, forKey: Self.connectedKey)
        case .listGone:
            listID = nil
            defaults.removeObject(forKey: Self.listKey)
        default:
            // Wait longer after each failure (2, 4, 8 … up to 15 minutes), or as long as Google asks.
            failures += 1
            var wait = min(60 * pow(2, Double(failures)), Self.interval)
            if case .rateLimited(let after?) = e { wait = max(wait, min(after, 3600)) }
            retryNotBefore = Date().addingTimeInterval(wait)
        }
    }
}
