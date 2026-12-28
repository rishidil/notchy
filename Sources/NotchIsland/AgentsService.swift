import AppKit
import os
import SQLite3

/// Shows and prompts T3 Code agents. Everything goes through T3 Code's own `t3 thread` CLI
/// (list / show / send / start); the project list is read from T3 Code's local database (read-only),
/// with extra folders addable in Settings. To stay light, the CLI only runs when T3 Code's data has changed.
final class AgentsService: ObservableObject {
    struct Project: Identifiable, Hashable {
        let id: String
        let title: String
        let path: String
    }

    struct AgentThread: Identifiable, Equatable {
        let id: String
        let projectID: String
        let projectTitle: String
        let projectPath: String
        let title: String
        var status: String
        let model: String
        let updatedAt: Date
        /// T3 Code marks a finished thread "settled" once you've reviewed it.
        var settled: Bool
        /// Open requests waiting on the user (tool approvals / questions).
        var pendingRequests: Int = 0
        /// How many of those are questions (the rest are approvals).
        var pendingQuestions: Int = 0
        /// Identity of what the thread is waiting on (its open request ids) and of its latest run, from T3 Code's database.
        /// Pop-ups use them to tell a flicker of the same event from a new one. Empty when unknown.
        var requestKey = ""
        var runKey = ""
        /// The open request ids (the same as `requestKey`, split).
        var requestIDs: [String] { requestKey.isEmpty ? [] : requestKey.split(separator: ",").map(String.init) }
        var isWaitingOnQuestion: Bool { pendingRequests > 0 && pendingQuestions == pendingRequests }
        /// Set for a sub-agent (a helper thread another agent started): the title of the thread that started it.
        var parentTitle: String?
        var isSubagent: Bool { parentTitle != nil }
        /// Where the thread lives, as shown under its title: the project, plus "sub-agent" for a helper thread.
        var placeLabel: String { isSubagent ? "\(projectTitle) · sub-agent" : projectTitle }

        /// Working, and not blocked on the user.
        var isRunning: Bool { pendingRequests == 0 && ["running", "starting", "queued", "in_progress"].contains(status) }
        var isDone: Bool { status == "completed" }
        /// Idle but still watching something in the background (a pull request, a long command): not finished yet,
        /// and nothing for the user to do.
        var isWatching: Bool { pendingRequests == 0 && status.lowercased() == "waiting" }
        var isFailed: Bool { ["failed", "error", "errored", "interrupted", "cancelled", "canceled"].contains(status) }
        /// Waiting on the user (an answer or an approval). A plain "waiting" status isn't that: T3 Code uses it while
        /// an agent is idle but watching something in the background (a pull request, a long command), and counts it
        /// as still running. Those stay quiet in the notch.
        var needsAttention: Bool {
            if pendingRequests > 0 { return true }
            let s = status.lowercased()
            return ["approval", "input", "requires_action"].contains { s.contains($0) }
        }
        /// Finished but not yet reviewed in T3 Code.
        var isUnreadDone: Bool { isDone && !settled }
    }

    /// Something an agent is waiting on: a tool approval, or questions to answer.
    struct PendingRequest: Identifiable, Equatable {
        struct ApprovalOption: Equatable, Hashable {
            let decision: String
            let label: String
            var warning: String?
        }
        struct Question: Identifiable, Equatable {
            struct Option: Equatable, Hashable { let label: String; let description: String; var value: String? }
            let id: String
            let header: String
            let question: String
            let options: [Option]
            var multiSelect = false
            var allowCustom = true
        }
        enum Kind: Equatable {
            case approval(requestKind: String, prompt: String?, reason: String?, options: [ApprovalOption])
            case questions([Question])
        }
        let id: String
        let threadID: String
        let kind: Kind

        var isApproval: Bool { if case .approval = kind { true } else { false } }

        static let defaultApprovalOptions = [
            ApprovalOption(decision: "accept", label: "Approve"),
            ApprovalOption(decision: "acceptForSession", label: "Approve for this session"),
            ApprovalOption(decision: "decline", label: "Decline"),
        ]

        /// Builds a request from a T3 Code turn item (`approval_request` / `user_input_request`).
        static func parse(_ item: [String: Any], threadID: String) -> PendingRequest? {
            guard let id = item["requestId"] as? String else { return nil }
            switch item["type"] as? String {
            case "approval_request":
                let opts = (item["options"] as? [[String: Any]] ?? []).compactMap { o -> ApprovalOption? in
                    guard let d = o["decision"] as? String, let l = o["label"] as? String else { return nil }
                    return ApprovalOption(decision: d, label: l, warning: o["warning"] as? String)
                }
                return PendingRequest(id: id, threadID: threadID,
                                      kind: .approval(requestKind: item["requestKind"] as? String ?? "permission",
                                                      prompt: (item["prompt"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                                      reason: (item["reason"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                                      options: opts.isEmpty ? defaultApprovalOptions : opts))
            case "user_input_request":
                let qs = (item["questions"] as? [[String: Any]] ?? []).compactMap { q -> Question? in
                    guard let qid = q["id"] as? String else { return nil }
                    let options = (q["options"] as? [[String: Any]] ?? []).compactMap { o -> Question.Option? in
                        guard let l = o["label"] as? String else { return nil }
                        return Question.Option(label: l, description: o["description"] as? String ?? "", value: o["value"] as? String)
                    }
                    return Question(id: qid, header: q["header"] as? String ?? "Question", question: q["question"] as? String ?? qid,
                                    options: options, multiSelect: q["multiSelect"] as? Bool ?? false,
                                    allowCustom: q["allowCustomAnswer"] as? Bool ?? true)
                }
                return qs.isEmpty ? nil : PendingRequest(id: id, threadID: threadID, kind: .questions(qs))
            default:
                return nil
            }
        }
    }

    struct Message: Identifiable, Equatable {
        let id: Int
        let role: String
        let text: String
        var isUser: Bool { role == "user" }
    }

    @Published private(set) var cliPath: String?
    @Published private(set) var projects: [Project] = []
    @Published private(set) var threads: [AgentThread] = []
    @Published private(set) var loaded = false
    @Published var selectedID: String? {
        didSet {
            guard selectedID != oldValue, !isDemoMode else { return }
            messages = []
            pending = []
            if visible { loadMessagesIfChanged(force: true) }
            loadPending()
        }
    }
    @Published private(set) var messages: [Message] = []
    @Published private(set) var pendingRequests = 0
    @Published private(set) var sending = false
    @Published private(set) var lastError: String?
    /// Pending approvals/questions of the selected thread (read from T3 Code's database).
    @Published private(set) var pending: [PendingRequest] = []
    /// The request being answered right now.
    @Published private(set) var responding: String?
    /// Whether Notchy has a T3 Code access token saved. Starts false and is read off the main thread (it's a Keychain
    /// read, which can be slow), when the service starts, when Settings shows it, and after answering or disconnecting.
    @Published private(set) var remoteConnected = false
    /// Reads whether a T3 Code session is saved. Replaceable in tests, so they never touch the real Keychain.
    var remoteSessionSaved: @Sendable () -> Bool = { T3Remote.shared.isConnected }
    @Published private(set) var extraFolders: [String] = AppDefaults.store.stringArray(forKey: "t3ExtraFolders") ?? []

    /// Fired when a thread stops running, or starts needing input.
    var onFinished: ((AgentThread) -> Void)?
    var onNeedsInput: ((AgentThread) -> Void)?
    /// Fired when the person answers, approves or denies a thread's request (before T3 Code's list shows it). A plain
    /// message does not fire it: it answers nothing.
    /// The person answered a request on this thread. The second value says whether other requests on the same thread are
    /// still waiting on them (so a held "needs you" alert for it still has something to announce).
    var onUserResponded: ((_ threadID: String, _ othersStillPending: Bool) -> Void)?

    var runningCount: Int { threads.filter(\.isRunning).count }
    var runningThreads: [AgentThread] { threads.filter(\.isRunning) }
    var waitingThreads: [AgentThread] { threads.filter(\.needsAttention) }
    /// When each thread was first seen running (for "Working · 3m").
    private(set) var runningSince: [String: Date] = [:]
    /// Threads the CLI called running after their run had stopped, waiting for a second CLI read to confirm.
    private var stopsSeen: [String: Date] = [:]
    /// Top-level threads the database had at the last CLI read that the CLI didn't list (forks, threads of folders
    /// Notchy doesn't follow). Counted as known so they can't set off a full CLI read on every database change.
    private var unlistedIDs: Set<String> = []
    private var confirmCheck: DispatchWorkItem?
    /// The re-check came due while the display slept; do it on the first awake tick.
    private var checkSkippedAsleep = false
    /// Bumped by `stop()`, so a refresh still in flight from before can't bring back old half-checked stops.
    private var generation = 0
    var attentionCount: Int { threads.filter(\.needsAttention).count }
    var selected: AgentThread? { threads.first { $0.id == selectedID } }
    var isInstalled: Bool { cliPath != nil }

    private let queue = DispatchQueue(label: "notchy.agents", qos: .utility)
    private var timer: Timer?
    private var lastStamp: Date?
    private var lastRefresh = Date.distantPast
    private var refreshing = false
    private var visible = false
    private(set) var isRunning = false

    static let home = NSHomeDirectory() + "/.t3"
    static let dbPath = home + "/userdata/statev2.sqlite"

    /// Finds T3 Code's `t3` command (tests swap it for a fake).
    var locateCLI: () -> String? = { AgentsService.findCLI() }

    init() { cliPath = Self.findCLI() }

    /// Uses a specific `t3` executable (tests).
    func overrideCLI(_ path: String?) { cliPath = path }

    // MARK: Lifecycle

    /// Whether it keeps checking T3 Code by itself. Off (an Agents tile on Home with the Agents tab off): it reads once,
    /// then checks only while Home is open, so nothing runs while the island is closed.
    private(set) var polls = true

    func start(polls: Bool = true) {
        guard !isDemoMode else { return }
        guard !isRunning else {
            // Started for a Home tile before T3 Code was installed: look again now (its tab turned on, or Home opened).
            if cliPath == nil, let found = locateCLI() {
                cliPath = found
                refresh(force: true)
            }
            setPolls(polls)
            return
        }
        isRunning = true
        self.polls = polls
        cliPath = locateCLI()
        refresh(force: true)
        refreshRemoteConnected()
        // A cheap file-timestamp check every 2s; the CLI only runs when T3 Code's data actually changed.
        if polls { timer = Timer.every(3) { [weak self] _ in self?.tick() } }
    }

    /// Turns the regular checks on (catching up first if the list is old) or off. Only while started.
    func setPolls(_ on: Bool) {
        guard isRunning, on != polls else { return }
        polls = on
        timer?.invalidate()
        timer = nil
        // Home closed: a pending re-check would read T3 Code again with nothing on screen. The next read after Home
        // opens (or the tab turns on) confirms the stop instead.
        confirmCheck?.cancel()
        confirmCheck = nil
        guard on else { return }
        if Date().timeIntervalSince(lastRefresh) > 30 { refresh(force: true) }
        timer = Timer.every(3) { [weak self] _ in self?.tick() }
    }

    func stop() {
        isRunning = false
        polls = true
        timer?.invalidate()
        timer = nil
        confirmCheck?.cancel()
        confirmCheck = nil
        checkSkippedAsleep = false
        stopsSeen = [:] // a stale first sighting must not count as the confirming one after restarting
        generation += 1
    }

    /// Faster updates while the Agents tab is on screen.
    func setVisible(_ v: Bool) {
        guard !isDemoMode else { return }
        visible = v
        guard v else { return }
        if Date().timeIntervalSince(lastRefresh) > 30 { refresh(force: true) }
        loadMessagesIfChanged(force: messagesLoadedFor != selectedID)
    }

    // Messages come from the CLI (≈0.4s CPU per call), so only reload when the selected thread really has
    // something new (checked in T3 Code's database) and at most every 10s (20s in efficiency mode).
    private var messagesLoadedFor: String?
    private var messagesStamp: String?
    private var lastMessagesLoad = Date.distantPast

    private func loadMessagesIfChanged(force: Bool = false) {
        guard let id = selectedID else { return }
        queue.async { [weak self] in
            let stamp = Self.messageStamp(threadID: id)
            DispatchQueue.main.async {
                guard let self, self.selectedID == id else { return }
                let changed = stamp == nil || stamp != self.messagesStamp
                let gap: TimeInterval = Efficiency.shared.isActive ? 20 : 10
                guard force || (changed && Date().timeIntervalSince(self.lastMessagesLoad) >= gap) else { return }
                self.messagesStamp = stamp
                self.loadMessages()
            }
        }
    }

    /// Latest message update for a thread, from T3 Code's database (read-only). nil if unavailable.
    private static func messageStamp(threadID: String) -> String? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        var stmt: OpaquePointer?
        let sql = "SELECT MAX(updated_at) || ':' || COUNT(*) FROM orchestration_v2_projection_messages WHERE thread_id = ?"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, threadID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_text(stmt, 0).map { String(cString: $0) }
    }

    /// Every 2s: if T3 Code's data changed, read thread status straight from its database (read-only, <1ms).
    /// The CLI (≈0.4s of CPU per call) only runs for new threads, details, or every minute or so.
    private func tick() {
        let stamp = Self.dataStamp()
        let changed = stamp != lastStamp
        let sinceCLI = Date().timeIntervalSince(lastRefresh)
        // A re-check skipped while the display slept is done on the first awake tick (once).
        if checkSkippedAsleep, Efficiency.shared.isAwake, !refreshing { // busy: try again next tick
            checkSkippedAsleep = false
            refresh(force: false)
            return
        }
        guard changed || sinceCLI > 90 else { return }
        lastStamp = stamp
        let generation = self.generation
        queue.async { [weak self] in
            let fast = Self.fastStatus()
            DispatchQueue.main.async {
                // Stopped (or stopped and restarted) meanwhile: drop this tick.
                guard let self, self.isRunning, generation == self.generation else { return }
                guard let fast else {
                    // Database layout unknown (T3 Code changed it): fall back to the CLI, less often.
                    if sinceCLI >= (self.visible ? 15 : 60) { self.refresh(force: false) }
                    return
                }
                let hasNew = Self.hasNewThreads(fast, known: Set(self.threads.map(\.id)).union(self.unlistedIDs))
                // A run just stopped: ask the CLI whether it finished or is now waiting in the background
                // (watching a PR or a long command) instead of guessing, so "Agent finished" isn't announced early.
                let stopped = Self.runStopped(fast, in: self.threads)
                if hasNew || sinceCLI > (self.visible ? 60 : 180) {
                    self.refresh(force: false)
                } else {
                    // Always publish fresh approval/question counts; a stopped run keeps "running" until the CLI says more.
                    self.publish(Self.overlay(fast, on: Self.droppingGoneSubagents(self.threads, fast: fast), guessFinished: false))
                    if stopped { self.refresh(force: false) }
                }
                if self.visible { self.loadMessagesIfChanged() }
                if self.selected?.pendingRequests ?? 0 > 0 || !self.pending.isEmpty { self.loadPending() }
            }
        }
    }

    struct FastStatus {
        var running: Bool
        var pending: Int
        var questions: Int
        /// The open requests' ids (sorted, joined), and the latest started run's id plus when it completed.
        /// Never truncated: real ids are long and differ only at the end (`…:ordinal:2`).
        var requestIDs = ""
        var runID = ""
        /// The latest executed run's status ("running", "completed", "cancelled", …), empty when none ran.
        var runStatus = ""
        /// Set when the thread is a sub-agent. T3 Code's CLI doesn't list these, so they're built from the database.
        var subagent: Subagent?
    }

    /// A sub-agent thread as T3 Code's database describes it.
    struct Subagent: Equatable {
        var parentID: String
        var rootID: String
        var title: String
        var model: String
        var updatedAt: Date?
        var settled: Bool
    }

    /// Thread status from T3 Code's database: is the latest run going, and are requests waiting on the user?
    private static func fastStatus() -> [String: FastStatus]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        return fastStatus(in: db)
    }

    /// Runs that really executed: not queued, and not cancelled before they ever started (T3 cancels stale queued
    /// wakes that way). This is the same rule as T3 Code's own "last executed" index.
    private static let executed = "r.status <> 'queued' AND NOT (r.status = 'cancelled' AND json_extract(r.payload_json, '$.startedAt') IS NULL)"

    /// The status query on an open database. A run that never started (queued, or cancelled before it began) never
    /// counts as the latest run, or a thread that is still working would read as finished. The run key is the run's id plus its completion
    /// time: the same completion read twice matches, a retry or a new run doesn't.
    static func fastStatus(in db: OpaquePointer?) -> [String: FastStatus]? {
        // Also reads which threads are sub-agents (in the same query). T3 Code's layout isn't a public API: if those
        // columns change, read status alone, as before, and sub-agents just don't show.
        statusQuery(in: db, lineage: true) ?? statusQuery(in: db, lineage: false)
    }

    /// Sub-agent columns: the lineage T3 Code keeps in each thread's JSON (only for helper threads), title, model,
    /// update time and whether it was reviewed ("settled").
    private static let lineageColumns = """
        ,
               (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json, '$.lineage.relationshipToParent') END),
               (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json, '$.lineage.parentThreadId') END),
               (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json, '$.lineage.rootThreadId') END),
               t.title, t.updated_at,
               (CASE WHEN json_valid(t.payload_json) THEN json_extract(t.payload_json, '$.modelSelection.model') END),
               (CASE WHEN json_valid(t.payload_json) THEN
                    json_extract(t.payload_json, '$.settledOverride') = 'settled'
                    OR (json_extract(t.payload_json, '$.settledAt') IS NOT NULL
                        AND COALESCE(json_extract(t.payload_json, '$.unsettledAt') < json_extract(t.payload_json, '$.settledAt'), 1)) END)
        """

    private static func text(_ stmt: OpaquePointer?, _ col: Int32) -> String? {
        sqlite3_column_text(stmt, col).map { String(cString: $0) }
    }

    private static func statusQuery(in db: OpaquePointer?, lineage: Bool) -> [String: FastStatus]? {
        let sql = """
        SELECT t.thread_id,
               (SELECT r.status FROM orchestration_v2_projection_runs r
                    WHERE r.thread_id = t.thread_id AND \(executed) ORDER BY r.ordinal DESC LIMIT 1),
               (SELECT COUNT(*) FROM orchestration_v2_projection_runtime_requests q WHERE q.thread_id = t.thread_id AND q.status = 'pending'),
               (SELECT COUNT(*) FROM orchestration_v2_projection_runtime_requests q WHERE q.thread_id = t.thread_id AND q.status = 'pending' AND q.kind = 'user_input'),
               (SELECT group_concat(runtime_request_id, ',') FROM (SELECT q.runtime_request_id FROM orchestration_v2_projection_runtime_requests q
                    WHERE q.thread_id = t.thread_id AND q.status = 'pending' ORDER BY q.runtime_request_id)),
               (SELECT r.run_id || '@' || COALESCE(r.completed_at, '') FROM orchestration_v2_projection_runs r
                    WHERE r.thread_id = t.thread_id AND \(executed) ORDER BY r.ordinal DESC LIMIT 1)\(lineage ? lineageColumns : "")
        FROM orchestration_v2_projection_threads t
        WHERE t.deleted_at IS NULL AND t.archived_at IS NULL
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        var result: [String: FastStatus] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let id = sqlite3_column_text(stmt, 0).map({ String(cString: $0) }) else { continue }
            let run = text(stmt, 1) ?? ""
            var status = FastStatus(running: run == "running", pending: Int(sqlite3_column_int(stmt, 2)),
                                    questions: Int(sqlite3_column_int(stmt, 3)),
                                    requestIDs: text(stmt, 4) ?? "", runID: text(stmt, 5) ?? "", runStatus: run)
            if lineage, text(stmt, 6) == "subagent", let parent = text(stmt, 7), !parent.isEmpty {
                status.subagent = Subagent(parentID: parent, rootID: text(stmt, 8) ?? parent, title: text(stmt, 9) ?? "",
                                           model: text(stmt, 11) ?? "", updatedAt: date(text(stmt, 10)),
                                           settled: sqlite3_column_int(stmt, 12) != 0)
            }
            result[id] = status
        }
        return result
    }

    /// Adds sub-agents (which T3 Code's CLI doesn't list) under the project of the thread that started them, so they show
    /// and count like any other thread. Only sub-agents whose parent (or top-level thread) is in the list are added, and
    /// only ones T3 Code actually ran or that are waiting on the person; helpers that never ran there have nothing to show.
    static func attachSubagents(_ fast: [String: FastStatus]?, to list: [AgentThread]) -> [AgentThread] {
        guard let fast else { return list }
        var byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out = list
        // Sub-agents can start sub-agents: a few passes attach those to their (just added) parent.
        var waiting = fast.filter { id, f in byID[id] == nil && isShowableSubagent(f) }.sorted { $0.key < $1.key }
        for _ in 0..<4 where !waiting.isEmpty {
            var left: [(key: String, value: FastStatus)] = []
            for (id, f) in waiting {
                guard let sub = f.subagent, let parent = byID[sub.parentID] ?? byID[sub.rootID] else { left.append((id, f)); continue }
                let status = f.runStatus.isEmpty ? "idle" : f.runStatus
                let t = AgentThread(id: id, projectID: parent.projectID, projectTitle: parent.projectTitle,
                                    projectPath: parent.projectPath, title: sub.title.isEmpty ? "Untitled" : sub.title,
                                    status: status, model: sub.model, updatedAt: sub.updatedAt ?? .distantPast,
                                    settled: sub.settled,
                                    parentTitle: parent.title)
                byID[id] = t
                out.append(t)
            }
            if left.count == waiting.count { break }
            waiting = left
        }
        return out
    }

    /// Between CLI reads: a sub-agent the database no longer lists (deleted or archived) goes at once, so it can't keep
    /// the notch orange until the next CLI read. Other threads wait for the CLI, as before.
    static func droppingGoneSubagents(_ list: [AgentThread], fast: [String: FastStatus]) -> [AgentThread] {
        list.filter { !$0.isSubagent || fast[$0.id] != nil }
    }

    /// A sub-agent worth showing: T3 Code ran it, or it's waiting on the person.
    static func isShowableSubagent(_ f: FastStatus) -> Bool {
        f.subagent != nil && (!f.runStatus.isEmpty || f.pending > 0)
    }

    /// True when the database lists a thread the list doesn't have yet. A sub-agent counts only when `attachSubagents`
    /// would show it (it ran or needs you, and its parent is shown); others never appear, so they mustn't set off a full
    /// CLI read on every database change.
    static func hasNewThreads(_ fast: [String: FastStatus], known: Set<String>) -> Bool {
        fast.contains { id, f in
            guard !known.contains(id) else { return false }
            guard let sub = f.subagent else { return true }
            return isShowableSubagent(f) && (known.contains(sub.parentID) || known.contains(sub.rootID))
        }
    }

    /// Top-level threads in the database that a CLI read left out. T3 Code's CLI doesn't list every thread (forks, for
    /// one), so without this they would stay "new" forever and every database change would cost a full CLI read.
    /// Sub-agents aren't included: `hasNewThreads` has its own rules for them, so one that starts running still shows.
    static func unlistedThreads(_ fast: [String: FastStatus]?, listed: [AgentThread]) -> Set<String> {
        guard let fast else { return [] }
        return Set(fast.compactMap { id, f in f.subagent == nil ? id : nil }).subtracting(listed.map(\.id))
    }

    /// True when the database says a thread's run stopped but the list still shows it running. Only the CLI knows
    /// whether that means finished or waiting in the background.
    static func runStopped(_ fast: [String: FastStatus], in list: [AgentThread]) -> Bool {
        list.contains { $0.status == "running" && fast[$0.id].map { !$0.running } == true }
    }

    /// How long a stop must be seen before it counts as finished.
    static let confirmDelay: TimeInterval = 3

    /// Whether a read that saw runs stop schedules the re-check. Not while it isn't polling (a Home tile with the tab
    /// off and Home closed): a read already started finishes, but it starts no new one; the next read confirms.
    static func schedulesConfirmCheck(newlySeen: Bool, polls: Bool) -> Bool { newlySeen && polls }

    /// Whether a re-check is waiting (tests).
    var hasPendingConfirmCheck: Bool { confirmCheck != nil }

    /// One-off re-check of runs that just stopped; skipped if the tab was turned off or the display went to sleep
    /// meanwhile (the next tick after waking picks it up).
    func scheduleConfirmCheck() {
        confirmCheck?.cancel()
        checkSkippedAsleep = false // a new stop gets its own full 3 s wait
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            self.confirmCheck = nil
            guard Efficiency.shared.isAwake else { self.checkSkippedAsleep = true; return } // after waking
            self.refresh(force: false)
        }
        confirmCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.confirmDelay, execute: check)
    }

    /// Threads still "running" in the list while the database says their run stopped: the first time, keep them
    /// running and ask for a re-check (`newlySeen`); if a CLI read at least `confirmDelay` later still says so, they
    /// really finished, and stay finished for as long as the mismatch lasts (`seen` keeps them), so it's announced
    /// once. An earlier read (the database changed meanwhile) waits.
    static func confirmStops(_ list: [AgentThread], fast: [String: FastStatus]?, seen: [String: Date], now: Date = Date())
        -> (list: [AgentThread], seen: [String: Date], newlySeen: Set<String>) {
        guard let fast else { return (list, [:], []) }
        var nowSeen: [String: Date] = [:], newlySeen: Set<String> = []
        let out = list.map { t -> AgentThread in
            guard t.status == "running", fast[t.id].map({ !$0.running }) == true else { return t }
            guard let since = seen[t.id] else { nowSeen[t.id] = now; newlySeen.insert(t.id); return t }
            nowSeen[t.id] = since
            guard now.timeIntervalSince(since) >= confirmDelay else { return t } // too soon: keep waiting
            var t = t
            t.status = "completed"; t.settled = false
            return t
        }
        return (out, nowSeen, newlySeen)
    }

    /// Applies database status on top of the CLI's thread list (the CLI reports "running" even while blocked on an approval).
    /// Used right after a CLI read, so a "running" CLI status the database contradicts means it has just finished.
    /// `guessFinished: false` (between CLI reads) leaves a stopped run as "running" instead of guessing "completed".
    static func overlay(_ fast: [String: FastStatus]?, on list: [AgentThread], guessFinished: Bool = true) -> [AgentThread] {
        guard let fast else { return list }
        return list.map { t in
            guard let f = fast[t.id] else { return t }
            var t = t
            t.pendingRequests = f.pending
            t.pendingQuestions = f.questions
            t.requestKey = f.requestIDs
            t.runKey = f.runID
            if f.running { t.status = "running" }
            else if guessFinished && t.status == "running" { t.status = "completed"; t.settled = false } // just finished
            return t
        }
    }

    private static func rank(_ t: AgentThread) -> Int {
        t.needsAttention ? 0 : t.isRunning ? 1 : (t.isUnreadDone || t.isFailed && !t.settled) ? 2 : 3
    }

    /// Publishes a new thread list: announces transitions, tracks run times, keeps the selection valid.
    /// Unchanged values aren't written again: this runs on every check while T3 Code is idle, and each publish redraws
    /// the island. (Internal for tests.)
    func publish(_ list: [AgentThread]) {
        let all = list.sorted { Self.rank($0) != Self.rank($1) ? Self.rank($0) < Self.rank($1) : $0.updatedAt > $1.updatedAt }
        detectTransitions(from: threads, to: all)
        for t in all where t.isRunning && runningSince[t.id] == nil {
            runningSince[t.id] = loaded ? Date() : min(Date(), t.updatedAt)
        }
        runningSince = runningSince.filter { id, _ in all.contains { $0.id == id && ($0.isRunning || $0.needsAttention) } }
        if threads != all { threads = all }
        if !loaded { loaded = true }
        if selectedID == nil || !all.contains(where: { $0.id == selectedID }), selectedID != all.first?.id { selectedID = all.first?.id }
    }

    /// Latest modification time of T3 Code's database files (the write-ahead log changes while agents work).
    private static func dataStamp() -> Date? {
        [dbPath, dbPath + "-wal"].compactMap {
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date
        }.max()
    }

    // MARK: Reading

    func refresh(force: Bool) {
        guard !isDemoMode else { return }
        // Started before T3 Code was installed: look for it again (a few file checks), so it shows up once installed.
        // Only real changes publish: without T3 Code this runs every few seconds, and each publish redraws the island.
        if cliPath == nil, isRunning, let found = locateCLI() { cliPath = found }
        guard let cli = cliPath, !refreshing else { if cliPath == nil, !loaded { loaded = true }; return }
        refreshing = true
        lastRefresh = Date()
        let extras = extraFolders
        let generation = self.generation
        queue.async { [weak self] in
            let projects = Self.discoverProjects(extraFolders: extras)
            var all: [AgentThread] = []
            for p in projects {
                guard let data = Self.run(cli, ["thread", "list", "--json", "--project", p.path]),
                      let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
                for t in list {
                    guard let id = t["threadId"] as? String else { continue }
                    all.append(AgentThread(id: id, projectID: t["projectId"] as? String ?? p.id, projectTitle: p.title,
                                           projectPath: p.path, title: (t["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled",
                                           status: t["status"] as? String ?? "idle", model: t["model"] as? String ?? "",
                                           updatedAt: Self.date(t["updatedAt"]) ?? .distantPast,
                                           settled: t["settled"] as? Bool ?? true))
                }
            }
            let fast = Self.fastStatus()
            let merged = Self.overlay(fast, on: Self.attachSubagents(fast, to: all), guessFinished: false)
            let unlisted = Self.unlistedThreads(fast, listed: merged)
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshing = false
                // Started before the Agents tab was turned off: drop it (it may hold old counts), and if the tab is
                // back on, read again now (its own refresh was skipped while this one was running).
                guard generation == self.generation, self.isRunning else {
                    if self.isRunning { self.refresh(force: true) }
                    return
                }
                if self.projects != projects { self.projects = projects }
                self.unlistedIDs = unlisted
                // The CLI said "running" but the run had already stopped: it may have finished or gone on to wait in
                // the background. Only call it finished if the next CLI read still says "running" (checked in a few
                // seconds), so a brief mismatch never announces "Agent finished" early.
                let (list, seen, newlySeen) = Self.confirmStops(merged, fast: fast, seen: self.stopsSeen)
                self.stopsSeen = seen
                self.publish(list)
                if Self.schedulesConfirmCheck(newlySeen: !newlySeen.isEmpty, polls: self.polls) { self.scheduleConfirmCheck() }
            }
        }
    }

    /// A thread whose status flickers announces the same request or run once, not every flicker.
    private var announcer = AgentAnnouncer()

    private func detectTransitions(from old: [AgentThread], to new: [AgentThread]) {
        guard loaded else { return } // don't announce what was already going on at launch
        for (transition, t) in announcer.announcements(from: old, to: new) {
            switch transition {
            case .needsInput: onNeedsInput?(t)
            case .finished: onFinished?(t)
            }
        }
    }

    enum Transition: Equatable { case needsInput, finished }

    /// What to announce when a thread changes. Going idle while still watching in the background isn't finishing;
    /// "finished" comes once that background work ends too. A sub-agent finishing isn't announced: an agent running
    /// several helpers would fill the notch, and its own finish is what matters. Sub-agents still announce needing you.
    static func transition(from prev: AgentThread, to t: AgentThread) -> Transition? {
        if t.needsAttention && !prev.needsAttention { return .needsInput }
        if t.isSubagent { return nil }
        if (prev.isRunning || prev.isWatching) && !t.isRunning && !t.isWatching && !t.needsAttention { return .finished }
        return nil
    }

    func loadMessages() {
        guard !isDemoMode else { return }
        guard let cli = cliPath, let id = selectedID else { return }
        lastMessagesLoad = Date()
        messagesLoadedFor = id
        queue.async { [weak self] in
            guard let data = Self.run(cli, ["thread", "show", id, "--json", "--messages", "6"]),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let msgs = (obj["messages"] as? [[String: Any]] ?? []).enumerated().compactMap { i, m -> Message? in
                guard let text = m["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return Message(id: i, role: m["role"] as? String ?? "assistant", text: text)
            }
            let pending = (obj["thread"] as? [String: Any])?["pendingRequestCount"] as? Int ?? 0
            DispatchQueue.main.async {
                guard let self, self.selectedID == id else { return }
                if self.messages != msgs { self.messages = msgs }
                if self.pendingRequests != pending { self.pendingRequests = pending }
            }
        }
    }

    // MARK: Actions

    /// Sends a message to a thread. A busy agent gets it as its next turn (nothing is interrupted).
    /// `completion` says whether it went through, so the caller can give the text back to the person when it didn't.
    /// `unconfirmed` is called (just after `completion(false)`) when the outcome is unknown: the command had the text and
    /// ended without a clear answer, so T3 Code may have taken it.
    func send(_ text: String, to threadID: String, completion: ((Bool) -> Void)? = nil, unconfirmed: (() -> Void)? = nil) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isDemoMode else { completion?(!message.isEmpty); return } // the demo never reaches T3 Code
        guard let cli = cliPath, !message.isEmpty else { completion?(false); return }
        sending = true
        lastError = nil
        queue.async { [weak self] in
            let result = Self.runDetailed(cli, ["thread", "send", threadID, "-"], stdin: message)
            let ok = result.output != nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.sending = false
                // A plain message answers no request, so it never counts as handling the thread (that is `respond`'s job).
                let unknown = result.delivery == .unconfirmed
                if !ok { self.lastError = unknown ? Self.unconfirmedSendMessage : "Couldn't send. Open T3 Code, then try again." }
                completion?(ok)
                if unknown { unconfirmed?() }
                self.refresh(force: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.loadMessages() }
            }
        }
    }

    /// A new thread being started in a project, until T3 Code answers (up to 30 s). It lives here, not in the Agents tab,
    /// so it survives the tab being rebuilt (a tab switch, the panel closing and opening): the composer stays on
    /// "Starting…" and nothing typed meanwhile can land on the thread behind it.
    struct Starting: Equatable {
        let projectID: String
        /// Tells this start from a later one in the same project.
        let token: Int
        /// `selectionPicks` when it began.
        let picks: Int
    }

    @Published private(set) var starting: Starting?
    private var startCount = 0

    /// Counts the person's own choices of what the Agents tab shows: a thread picked (even the one already selected),
    /// a new-thread composer opened or cancelled. A thread that was just started takes the selection only if this didn't
    /// change meanwhile. Published so a pinned "Starting…" screen ends when they choose something else.
    @Published private(set) var selectionPicks = 0

    func notePicked() { selectionPicks += 1 }

    /// The Agents tab is showing a new-thread composer, which takes the place of the selected thread's detail. Set by the
    /// tab, so a "needs you" alert for the selected thread isn't treated as seen while the composer covers it.
    @Published var showsComposer = false

    /// Publishes only a real change (the tab calls this on every appear and composer switch).
    func setShowsComposer(_ showing: Bool) { if showsComposer != showing { showsComposer = showing } }

    /// Counts only the new-thread composers the person opens or closes (not a thread picked from a pop-up). A failed
    /// start gives its text back to the composer it was made from, or to the project's draft once that composer is closed,
    /// and never to a different composer opened since: that is what this tells apart. (Picks also count, but a pick alone
    /// doesn't change which composer is on screen.)
    @Published private(set) var composerSession = 0

    /// A composer was opened or closed (also counts as a pick).
    func noteComposerChanged() {
        composerSession += 1
        notePicked()
    }

    // MARK: Text that came back after a failed send

    /// What a failed send, answer or start gives back. It lives here, not in the Agents tab, so it survives the tab being
    /// rebuilt (a tab switch, the panel closing) while the command was still running; the tab takes it into its drafts.
    struct FailedText: Equatable {
        let key: AgentDrafts.Key
        let text: String
        /// The draft's tag when it was submitted, so the text comes back with the tag it had.
        let tag: DraftRequestTags.Saved
        /// `composerSession` when it was submitted.
        let session: Int
        /// Tells this attempt from a later one for the same draft.
        let attempt: Int
        /// The outcome is unknown (T3 Code may have taken it): the next Return holds once.
        var unconfirmed = false
        /// A new-thread start that failed after its composer had gone from the screen (closed, replaced by a pick or a tab
        /// change): it goes to the project's saved draft the next time a composer for that project shows with an empty draft.
        var toProjectDraft = false
    }

    /// Custom answers typed for the pending questions, kept here (not in the tab) until the whole set has gone through, so
    /// a failed set gives them back even if the tab was rebuilt while it was sending. Bounded, and one request at a time.
    var typedAnswers = TypedAnswers()

    @Published private(set) var failedTexts: [AgentDrafts.Key: FailedText] = [:]
    private var latestAttempt: [AgentDrafts.Key: Int] = [:]
    private var attemptCount = 0

    /// A new send, answer or start begins for this draft. Only the newest attempt for a draft gives its text back, so an
    /// older failure can't claim the draft over it; one still waiting to be taken is replaced.
    func beginAttempt(for key: AgentDrafts.Key) -> Int {
        attemptCount += 1
        latestAttempt[key] = attemptCount
        if failedTexts[key] != nil { failedTexts[key] = nil }
        return attemptCount
    }

    /// An attempt failed. Ignored when a newer attempt for the same draft began since.
    func parkFailed(_ failed: FailedText) {
        guard latestAttempt[failed.key] == failed.attempt else { return }
        failedTexts[failed.key] = failed
    }

    /// The failed attempt's outcome is unknown (call it right after `parkFailed`).
    func markUnconfirmed(_ key: AgentDrafts.Key, attempt: Int) {
        guard latestAttempt[key] == attempt, var failed = failedTexts[key], failed.attempt == attempt, !failed.unconfirmed else { return }
        failed.unconfirmed = true
        failedTexts[key] = failed
    }

    /// The tab took (or dropped) a failed text.
    func discardFailed(_ key: AgentDrafts.Key) {
        if failedTexts[key] != nil { failedTexts[key] = nil }
    }

    /// A thread that needs the person is selected by the notch itself (nothing was open). Unlike `pickThread`, it isn't
    /// the person choosing, so a thread being started keeps its composer pin and can still take the selection.
    func selectWaiting(_ id: String) {
        if selectedID != id { selectedID = id }
    }

    /// The person picked a thread (the same one again counts).
    func pickThread(_ id: String) {
        notePicked()
        selectedID = id
    }

    /// The project whose new-thread composer must stay on "Starting…": only while the person hasn't chosen anything else.
    static func pinnedProject(starting: Starting?, picksNow: Int) -> String? {
        guard let starting, starting.picks == picksNow else { return nil }
        return starting.projectID
    }

    var startingProjectID: String? { Self.pinnedProject(starting: starting, picksNow: selectionPicks) }

    /// Stops waiting for a thread being started. T3 Code still starts it; it just doesn't take the selection.
    func cancelStarting() {
        notePicked()
        starting = nil
    }

    /// Whether a thread that was just started takes the selection: only if the person chose nothing else since
    /// (no thread picked, no composer opened or cancelled), and the selection is where it was.
    static func selectsStartedThread(picksAtStart: Int, picksNow: Int, selectedAtStart: String?, selectedNow: String?) -> Bool {
        picksAtStart == picksNow && selectedAtStart == selectedNow
    }

    /// Starts a new thread in a project and selects it (unless the person chose something else meanwhile).
    /// `unconfirmed` works as in `send`.
    func startThread(_ text: String, in project: Project, completion: ((Bool) -> Void)? = nil, unconfirmed: (() -> Void)? = nil) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isDemoMode else { completion?(!message.isEmpty); return }
        guard let cli = cliPath, !message.isEmpty else { completion?(false); return }
        let picks = selectionPicks
        let selectedAtStart = selectedID
        startCount += 1
        let mine = Starting(projectID: project.id, token: startCount, picks: picks)
        starting = mine
        lastError = nil
        queue.async { [weak self] in
            let result = Self.runDetailed(cli, ["thread", "start", "--json", project.path, "-"], stdin: message)
            let out = result.output
            var newID: String?
            if let out {
                if let obj = try? JSONSerialization.jsonObject(with: out) as? [String: Any] {
                    newID = obj["threadId"] as? String ?? (obj["thread"] as? [String: Any])?["threadId"] as? String
                } else {
                    newID = String(data: out, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if self.starting?.token == mine.token { self.starting = nil }
                let unknown = result.delivery == .unconfirmed
                if out == nil { self.lastError = unknown ? Self.unconfirmedStartMessage : "Couldn't start a thread. Open T3 Code, then try again." }
                completion?(out != nil)
                if unknown { unconfirmed?() }
                self.refresh(force: true)
                if let newID, !newID.isEmpty,
                   Self.selectsStartedThread(picksAtStart: picks, picksNow: self.selectionPicks,
                                             selectedAtStart: selectedAtStart, selectedNow: self.selectedID) { self.selectedID = newID }
            }
        }
    }

    /// Opens the thread's project in the T3 Code desktop app.
    func openInT3(_ thread: AgentThread?) {
        guard !isDemoMode else { return }
        if let cli = cliPath, let path = thread?.projectPath {
            queue.async { _ = Self.run(cli, ["app", path]) }
        } else if let app = Self.appURL() {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    // MARK: Approvals & questions

    /// Reads the selected thread's pending requests from T3 Code's database (read-only).
    /// Reads a thread's pending requests from T3 Code's database (tests swap it so they never open the real one).
    var pendingReader: @Sendable (String) -> [PendingRequest]? = { AgentsService.readPending(threadID: $0) }

    func loadPending() {
        guard !isDemoMode, let id = selectedID else { return }
        let read = pendingReader
        queue.async { [weak self] in
            guard let list = read(id) else { return } // a failed read says nothing about the requests
            DispatchQueue.main.async {
                guard let self, self.selectedID == id else { return }
                self.typedAnswers.prune(thread: id, live: Set(list.map(\.id)))
                guard self.pending != list else { return }
                self.pending = list
            }
        }
    }

    /// The thread's pending requests, or nothing when T3 Code's database can't be read (see `readPending`).
    static func pendingRequests(threadID: String, databasePath: String = dbPath) -> [PendingRequest] {
        readPending(threadID: threadID, databasePath: databasePath) ?? []
    }

    /// The thread's pending requests in the order T3 Code shows them. `nil` means the database couldn't be read (it
    /// won't open, T3 Code changed its tables, or it stayed busy): that is not the same as "nothing is pending".
    static func readPending(threadID: String, databasePath: String = dbPath) -> [PendingRequest]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(databasePath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        let sql = """
        SELECT ti.payload_json FROM orchestration_v2_projection_turn_items ti
        JOIN orchestration_v2_projection_runtime_requests r ON r.runtime_request_id = json_extract(ti.payload_json, '$.requestId')
        WHERE ti.thread_id = ? AND ti.type IN ('approval_request', 'user_input_request') AND r.status = 'pending'
        ORDER BY ti.ordinal
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, threadID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        var result: [PendingRequest] = []
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW {
            if let text = sqlite3_column_text(stmt, 0).map({ String(cString: $0) }),
               let obj = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
               let req = PendingRequest.parse(obj, threadID: threadID),
               !result.contains(where: { $0.id == req.id }) {
                result.append(req)
            }
            rc = sqlite3_step(stmt)
        }
        return rc == SQLITE_DONE ? result : nil
    }

    /// Sends one answer to T3 Code (the real thing unless a test swaps it, so a check that refused everything is caught).
    var sendAnswer: (_ cli: String, _ request: PendingRequest, _ decision: String?, _ answers: [String: Any]?) throws -> Void = {
        cli, request, decision, answers in
        try T3Remote.shared.respond(cli: cli, threadID: request.threadID, requestID: request.id, decision: decision, answers: answers)
    }

    /// Approves/declines an approval (`decision`) or answers questions (`answers`: question id → label, labels or text).
    /// Only the thread's first pending request, as T3 Code has it right now, is ever answered (checked in its database
    /// just before sending, for any thread): a click meant for one request never lands on its replacement.
    /// `onFailure` gets the reason a try fails (instead of `lastError`, which belongs to the Agents tab), so a card
    /// elsewhere shows only its own errors.
    func respond(to request: PendingRequest, decision: String? = nil, answers: [String: Any]? = nil,
                 databasePath: String = dbPath, completion: ((Bool) -> Void)? = nil, onFailure: ((String) -> Void)? = nil) {
        guard let cli = cliPath, responding == nil else { completion?(false); return }
        let send = sendAnswer, sessionSaved = remoteSessionSaved
        if isDemoMode {
            let current = pending.first { $0.threadID == request.threadID }?.id
            guard ApprovalArming.acceptsAction(displayedID: request.id, currentID: current) else { completion?(false); return }
            let others = pending.contains { $0.threadID == request.threadID && $0.id != request.id }
            onUserResponded?(request.threadID, others); pending.removeAll { $0.id == request.id }; completion?(true); return
        }
        responding = request.id
        if onFailure == nil { lastError = nil }
        queue.async { [weak self] in
            var failure: String?
            // Fails closed both ways: nothing is sent when the request is gone, and nothing when T3 Code can't be read.
            let ids = Self.readPending(threadID: request.threadID, databasePath: databasePath)?.map(\.id)
            let othersStillPending = ids?.contains { $0 != request.id } ?? false
            if let refusal = ApprovalArming.refusal(requestID: request.id, pendingIDs: ids) {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.responding = nil
                    let message = ApprovalArming.message(for: refusal)
                    if let onFailure { onFailure(message) } else { self.lastError = message }
                    if ids != nil { self.loadPending() }
                    completion?(false)
                }
                return
            }
            do {
                try send(cli, request, decision, answers)
            } catch {
                failure = error.localizedDescription
            }
            let connected = sessionSaved() // a Keychain read: here, not on the main thread
            DispatchQueue.main.async {
                guard let self else { return }
                self.responding = nil
                if self.remoteConnected != connected { self.remoteConnected = connected }
                if let failure {
                    if let onFailure { onFailure(failure) } else { self.lastError = failure }
                    completion?(false)
                    return
                }
                self.onUserResponded?(request.threadID, othersStillPending)
                // Gone from the list before the caller hears of it, so it sees the request that comes next (or none).
                self.pending.removeAll { $0.id == request.id }
                completion?(true)
                self.refresh(force: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.loadPending(); self.loadMessages() }
            }
        }
    }

    /// Revokes the token Notchy uses to answer requests.
    func disconnectRemote() {
        let cli = cliPath
        let saved = remoteSessionSaved
        queue.async { [weak self] in
            T3Remote.shared.disconnect(cli: cli)
            // A chat may have saved a fresh session while this one was revoked; that one is kept, so show it.
            let stillConnected = saved()
            DispatchQueue.main.async { self?.publishRemoteConnected(stillConnected) }
        }
    }

    /// Reads whether a T3 Code token is saved, on the service's serial queue (it's a Keychain read, which can stall when
    /// the keychain is locked or busy), then publishes it on the main thread. Reads and disconnects share that queue, so
    /// their results arrive in the order they were asked for. Called on demand only, never on a timer.
    func refreshRemoteConnected() {
        guard !isDemoMode else { return }
        let saved = remoteSessionSaved
        queue.async { [weak self] in
            let connected = saved()
            DispatchQueue.main.async { self?.publishRemoteConnected(connected) }
        }
    }

    private func publishRemoteConnected(_ connected: Bool) {
        if remoteConnected != connected { remoteConnected = connected }
    }

    // MARK: Settings

    func addFolder() {
        guard !isDemoMode else { return } // the picker would show this Mac's folders
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose T3 Code project folders to show in Notchy"
        AppFocus.shared.activate()
        let response = panel.runModal()
        AppFocus.shared.returnFocusIfIdle() // opened from the island rather than Settings: give the keyboard back
        guard response == .OK else { return }
        extraFolders = Array(Set(extraFolders + panel.urls.map(\.path))).sorted()
        AppDefaults.store.set(extraFolders, forKey: "t3ExtraFolders")
        refresh(force: true)
    }

    func removeFolder(_ path: String) {
        extraFolders.removeAll { $0 == path }
        AppDefaults.store.set(extraFolders, forKey: "t3ExtraFolders")
        refresh(force: true)
    }

    func applyDemo() {
        cliPath = "/demo"
        let now = Date()
        projects = [Project(id: "p1", title: "webapp", path: "/demo/webapp"), Project(id: "p2", title: "api", path: "/demo/api")]
        threads = [
            AgentThread(id: "t1", projectID: "p1", projectTitle: "webapp", projectPath: "/demo/webapp", title: "Fix the checkout flow bug",
                        status: "running", model: "claude-opus-5-5", updatedAt: now, settled: false),
            AgentThread(id: "t2", projectID: "p2", projectTitle: "api", projectPath: "/demo/api", title: "Add rate limiting to /login",
                        status: "completed", model: "claude-sonnet-5-5", updatedAt: now.addingTimeInterval(-600), settled: false),
            AgentThread(id: "t3", projectID: "p1", projectTitle: "webapp", projectPath: "/demo/webapp", title: "Write tests for the cart",
                        status: "idle", model: "claude-opus-5-5", updatedAt: now.addingTimeInterval(-86400), settled: true,
                        parentTitle: "Fix the checkout flow bug"), // a sub-agent, so demo shots show the label
        ]
        runningSince = ["t1": now.addingTimeInterval(-4 * 60)]
        selectedID = "t1"
        messages = Self.demoCheckoutMessages
        loaded = true
    }

    private static let demoCheckoutMessages = [
        Message(id: 0, role: "user", text: "Checkout fails when a coupon is applied twice. Can you fix it?"),
        Message(id: 1, role: "assistant", text: "Found it: the discount is applied before the cart is re-validated. Patching CartService and adding a regression test now."),
    ]

    /// Demo: back to threads that are only working (nobody waiting on you). Selecting a thread doesn't reload its
    /// messages in demo mode, so the conversation is put back with it.
    func demoClearWaiting() {
        threads.removeAll { $0.id == "t0" }
        pending = []
        selectedID = "t1"
        messages = Self.demoCheckoutMessages
    }

    /// Demo: a thread waiting for approval (or with a question), selected.
    /// `longOptions`: a question with many long answers (`question-long`), the most a card has to fit.
    func applyDemoWaiting(question: Bool, longOptions: Bool = false) {
        let now = Date()
        var t = AgentThread(id: "t0", projectID: "p2", projectTitle: "api", projectPath: "/demo/api",
                            title: question ? "Migrate the users table" : "Upgrade to Postgres 17",
                            status: "running", model: "claude-opus-5-5", updatedAt: now, settled: false)
        t.pendingRequests = 1
        t.pendingQuestions = question ? 1 : 0
        threads.removeAll { $0.id == "t0" }
        threads.insert(t, at: 0)
        runningSince["t0"] = now.addingTimeInterval(-6 * 60)
        selectedID = "t0"
        messages = [Message(id: 0, role: "user", text: question ? "Add a migration for the new users.plan column." : "Upgrade the dev database to Postgres 17."),
                    Message(id: 1, role: "assistant", text: question ? "The migration is ready. One decision before I run it:"
                                : "Docker Compose is updated. I need to recreate the database container to finish.")]
        pending = [question
            ? PendingRequest(id: "r1", threadID: "t0", kind: .questions([
                .init(id: "q1", header: "Backfill", question: "What should existing users get for plan?",
                      options: longOptions ? Self.demoLongOptions
                        : [.init(label: "free", description: "Everyone starts on the free plan"),
                           .init(label: "pro", description: "Grandfather current users into pro"),
                           .init(label: "null", description: "Leave it empty and decide later")])]))
            : PendingRequest(id: "r1", threadID: "t0", kind: .approval(requestKind: "command",
                prompt: "docker compose up -d --force-recreate db", reason: "Recreate the database container",
                options: PendingRequest.defaultApprovalOptions))]
    }

    static let demoLongOptions: [PendingRequest.Question.Option] = [
        .init(label: "Free plan for everyone", description: "Everyone starts on the free plan"),
        .init(label: "Pro for current users (grandfathered)", description: "Grandfather current users into pro"),
        .init(label: "Leave it empty for now", description: "Decide later"),
        .init(label: "Match their Stripe subscription", description: "Read each user's plan from Stripe"),
        .init(label: "Ask me again after the migration runs", description: "Run the migration first"),
    ]

    // MARK: Helpers

    static func appURL() -> URL? {
        let fm = FileManager.default
        for dir in ["/Applications", NSHomeDirectory() + "/Applications"] {
            if let name = (try? fm.contentsOfDirectory(atPath: dir))?.first(where: { $0.hasPrefix("T3 Code") && $0.hasSuffix(".app") }) {
                return URL(fileURLWithPath: dir).appendingPathComponent(name)
            }
        }
        return nil
    }

    private static func findCLI() -> String? {
        let candidates = [NSHomeDirectory() + "/.local/bin/t3", "/opt/homebrew/bin/t3", "/usr/local/bin/t3", home + "/bin/t3"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Projects from T3 Code's database (read-only: id, title and folder only), plus folders added in Settings.
    private static func discoverProjects(extraFolders: [String]) -> [Project] {
        var result: [Project] = []
        let sql = "SELECT project_id, title, workspace_root FROM projection_projects WHERE deleted_at IS NULL AND archived_at IS NULL ORDER BY pinned_at DESC, updated_at DESC;"
        if FileManager.default.fileExists(atPath: dbPath),
           let out = run("/usr/bin/sqlite3", ["-readonly", "-separator", "\u{1f}", dbPath, sql]),
           let text = String(data: out, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.components(separatedBy: "\u{1f}")
                // Notchy's own AI chats live in their own project; they're shown in the AI tab, not here.
                guard parts.count >= 3, !parts[2].isEmpty, parts[2] != T3ChatEngine.folder.path else { continue }
                result.append(Project(id: parts[0], title: parts[1].isEmpty ? URL(fileURLWithPath: parts[2]).lastPathComponent : parts[1], path: parts[2]))
            }
        }
        for folder in extraFolders where !result.contains(where: { $0.path == folder }) {
            result.append(Project(id: folder, title: URL(fileURLWithPath: folder).lastPathComponent, path: folder))
        }
        return result
    }

    /// Runs a command and returns stdout on success (exit 0), nil otherwise. Off the main thread only.
    @discardableResult
    static func run(_ path: String, _ args: [String], stdin input: String? = nil) -> Data? {
        runDetailed(path, args, stdin: input).output
    }

    /// How a command ended, told apart so a failed send is described truthfully.
    enum CLIExit: Equatable {
        /// The process never started.
        case launchFailed
        /// It ended by itself with this status (0 is success).
        case exited(Int32)
        /// It was ended by a signal it didn't handle (a crash, or someone else's kill).
        case signaled(Int32)
        /// Notchy stopped it after 30 seconds without an answer.
        case timedOut
    }

    /// Whether what was typed reached T3 Code, as far as Notchy can tell.
    enum Delivery: Equatable {
        case delivered
        /// Confirmed not sent: the command never started, or it ended with a clear error.
        case notSent
        /// The command had the text and then ended without a clear answer (a timeout, a signal): T3 Code may have taken it.
        case unconfirmed
    }

    /// Pure: from how the command ended, and whether the text was handed to it first.
    static func delivery(of exit: CLIExit, inputWritten: Bool) -> Delivery {
        switch exit {
        case .launchFailed: .notSent
        case .exited(0): .delivered
        case .exited: .notSent // a clear error exit
        case .signaled, .timedOut: inputWritten ? .unconfirmed : .notSent
        }
    }

    static let unconfirmedSendMessage = "Notchy couldn't confirm this was sent. Check the thread in T3 Code before sending it again."
    static let unconfirmedStartMessage = "Notchy couldn't confirm the thread started. Check T3 Code before starting it again."

    struct RunResult {
        let output: Data?
        let exit: CLIExit
        let inputWritten: Bool
        var delivery: Delivery { output != nil ? .delivered : AgentsService.delivery(of: exit, inputWritten: inputWritten) }
    }

    /// How long a command that ignores the polite stop gets before it is killed outright.
    static let killGrace: TimeInterval = 2

    /// Like `run`, but also says how the command ended. Off the main thread only.
    /// The time limit starts before any text is written, and the text is written on its own queue, so a command that never
    /// reads its input can't hold the caller past `timeout`. A command that ignores the stop is killed after `grace`.
    static func runDetailed(_ path: String, _ args: [String], stdin input: String? = nil, timeout: TimeInterval = 30,
                            grace: TimeInterval = killGrace) -> RunResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        let inPipe = Pipe()
        if input != nil { p.standardInput = inPipe }
        do { try p.run() } catch { return RunResult(output: nil, exit: .launchFailed, inputWritten: false) }
        // Don't hang forever if the server is unresponsive: armed first, before anything is written.
        // The watchdog and the writer each get their own thread. Dispatch's shared queues (and the pool the app and the tests
        // run on) can all be busy or blocked on other commands, and a stop that waits in line behind them arrives too late.
        let killedByTimeout = OSAllocatedUnfairLock(initialState: false)
        let finished = OSAllocatedUnfairLock(initialState: false)
        let finishedSignal = DispatchSemaphore(value: 0)
        let pid = p.processIdentifier
        /// Sends a signal only while the command is still running. `isRunning` turns false when Foundation reaps the child,
        /// which can be well before `finished` (a helper may hold the output open after the command exits), so a command
        /// that already exited is never reported as timed out and a reaped process number is never signalled.
        func signal(_ sig: Int32, markTimedOut: Bool = false) -> Bool {
            finished.withLock { done in
                guard !done, p.isRunning else { return false }
                if markTimedOut { killedByTimeout.withLock { $0 = true } }
                kill(pid, sig)
                return true
            }
        }
        let watchdog = Thread {
            guard finishedSignal.wait(timeout: .now() + timeout) == .timedOut else { return }
            guard signal(SIGTERM, markTimedOut: true) else { return }
            guard finishedSignal.wait(timeout: .now() + grace) == .timedOut else { return }
            _ = signal(SIGKILL) // it ignored the stop
        }
        watchdog.name = "Notchy command watchdog"
        watchdog.qualityOfService = .userInitiated
        watchdog.start()
        let textHandedOver = OSAllocatedUnfairLock(initialState: false)
        if let input {
            let writer = inPipe.fileHandleForWriting
            // A command that stops reading must not kill Notchy with SIGPIPE: the write fails instead.
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            let writerThread = Thread {
                do {
                    try writer.write(contentsOf: Data(input.utf8))
                    textHandedOver.withLock { $0 = true } // all of it is in the pipe; the command acts when it sees the end
                } catch {}
                try? writer.close()
            }
            writerThread.name = "Notchy command input"
            writerThread.start()
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        finished.withLock { $0 = true }
        finishedSignal.signal() // stands the watchdog down
        let status = p.terminationStatus
        let exit: CLIExit = killedByTimeout.withLock({ $0 }) ? .timedOut : p.terminationReason == .uncaughtSignal ? .signaled(status) : .exited(status)
        return RunResult(output: status == 0 && exit == .exited(0) ? data : nil, exit: exit,
                         inputWritten: input != nil && textHandedOver.withLock { $0 })
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func date(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return isoFormatter.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
