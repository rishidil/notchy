import Foundation
import SQLite3
import Testing
@testable import NotchIsland

/// Sub-agents (threads another agent started with T3 Code's delegate tool) aren't in `t3 thread list`; Notchy reads them
/// from T3 Code's database and shows them under their parent's project.
@Suite("Agents: sub-agents")
struct SubagentTests {
    struct Row {
        var id: String
        var payload: String
        var title = "Thread"
        var archived = false
        var deleted = false
        var runStatus: String?
    }

    static func lineage(parent: String, root: String? = nil, settled: Bool = false) -> String {
        """
        {"lineage":{"parentThreadId":"\(parent)","relationshipToParent":"subagent","rootThreadId":"\(root ?? parent)"},\
        "modelSelection":{"model":"claude-opus-5-5"},"settledOverride":\(settled ? "\"settled\"" : "null"),"settledAt":null}
        """
    }

    /// A throwaway in-memory database shaped like T3 Code's (only the columns Notchy reads), queried with Notchy's query.
    private func fast(_ rows: [Row], pending: [(id: String, thread: String)] = []) throws -> [String: AgentsService.FastStatus] {
        var db: OpaquePointer?
        #expect(sqlite3_open_v2(":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        #expect(sqlite3_exec(db, """
        CREATE TABLE orchestration_v2_projection_threads (thread_id TEXT PRIMARY KEY, project_id TEXT NOT NULL, title TEXT NOT NULL,
            updated_at TEXT NOT NULL, archived_at TEXT, deleted_at TEXT, payload_json TEXT NOT NULL);
        CREATE TABLE orchestration_v2_projection_runs (run_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, ordinal INTEGER NOT NULL,
            status TEXT NOT NULL, completed_at TEXT, payload_json TEXT NOT NULL);
        CREATE TABLE orchestration_v2_projection_runtime_requests (runtime_request_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL,
            kind TEXT, status TEXT NOT NULL);
        """, nil, nil, nil) == SQLITE_OK)
        func exec(_ sql: String, _ values: [String?]) {
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK)
            defer { sqlite3_finalize(stmt) }
            for (i, v) in values.enumerated() {
                if let v { sqlite3_bind_text(stmt, Int32(i + 1), v, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
                else { sqlite3_bind_null(stmt, Int32(i + 1)) }
            }
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
        }
        for r in rows {
            exec("INSERT INTO orchestration_v2_projection_threads VALUES (?, 'p', ?, '2026-12-20T10:00:00.000Z', ?, ?, ?)",
                 [r.id, r.title, r.archived ? "2026-12-20" : nil, r.deleted ? "2026-12-20" : nil, r.payload])
            if let s = r.runStatus {
                exec("INSERT INTO orchestration_v2_projection_runs VALUES (?, ?, 1, ?, NULL, '{\"startedAt\":\"2026-12-20\"}')",
                     ["run:\(r.id)", r.id, s])
            }
        }
        for q in pending {
            exec("INSERT INTO orchestration_v2_projection_runtime_requests VALUES (?, ?, 'command', 'pending')", [q.id, q.thread])
        }
        return try #require(AgentsService.fastStatus(in: db))
    }

    private let parent = AgentsService.AgentThread(id: "parent", projectID: "p", projectTitle: "notchy", projectPath: "/notchy",
                                                   title: "Main", status: "waiting", model: "", updatedAt: .distantPast, settled: true)

    private func shown(_ fast: [String: AgentsService.FastStatus]) -> [AgentsService.AgentThread] {
        AgentsService.overlay(fast, on: AgentsService.attachSubagents(fast, to: [parent]), guessFinished: false)
    }

    @Test func aRunningSubagentShowsUnderItsParentsProject() throws {
        let f = try fast([Row(id: "parent", payload: "{}", runStatus: "completed"),
                          Row(id: "child", payload: Self.lineage(parent: "parent"), title: "Review PR", runStatus: "running")])
        #expect(f["child"]?.subagent?.parentID == "parent")
        #expect(f["parent"]?.subagent == nil)
        let list = shown(f)
        let child = try #require(list.first { $0.id == "child" })
        #expect(child.isRunning)
        #expect(child.title == "Review PR")
        #expect(child.projectID == "p" && child.projectPath == "/notchy" && child.projectTitle == "notchy")
        #expect(child.isSubagent && child.parentTitle == "Main")
        #expect(child.placeLabel == "notchy · sub-agent")
        #expect(child.model == "claude-opus-5-5")
        // Counted once; the parent only watching its helper isn't running too.
        #expect(list.filter(\.isRunning).count == 1)
        #expect(list.filter(\.isWatching).map(\.id) == ["parent"])
    }

    @Test func aSubagentWaitingOnTheUserNeedsAttention() throws {
        let f = try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running")],
                         pending: [("req-1", "child")])
        let child = try #require(shown(f).first { $0.id == "child" })
        #expect(child.needsAttention && !child.isRunning)
        #expect(child.requestIDs == ["req-1"])
    }

    @Test func aSubagentNeedingYouIsAnnounced() throws {
        let running = try #require(shown(try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running")]))
            .first { $0.id == "child" })
        let asking = try #require(shown(try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running")],
                                                 pending: [("req-1", "child")])).first { $0.id == "child" })
        #expect(AgentsService.transition(from: running, to: asking) == .needsInput)
        var announcer = AgentAnnouncer()
        #expect(announcer.announcements(from: [running], to: [asking]).map(\.0) == [.needsInput])
    }

    @Test func aFinishedSubagentIsQuietAndUnreadUntilSettled() throws {
        let running = try #require(shown(try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running")]))
            .first { $0.id == "child" })
        let done = try #require(shown(try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "completed")]))
            .first { $0.id == "child" })
        #expect(done.isUnreadDone)
        // Listed as done, but not announced: the agent that started it announces its own finish.
        #expect(AgentsService.transition(from: running, to: done) == nil)
        var announcer = AgentAnnouncer()
        #expect(announcer.announcements(from: [running], to: [done]).isEmpty)
        let settled = try #require(shown(try fast([Row(id: "child", payload: Self.lineage(parent: "parent", settled: true),
                                                       runStatus: "completed")])).first { $0.id == "child" })
        #expect(settled.isDone && !settled.isUnreadDone)
    }

    @Test func archivedDeletedOrNeverRunSubagentsAreLeftOut() throws {
        let f = try fast([Row(id: "archived", payload: Self.lineage(parent: "parent"), archived: true, runStatus: "running"),
                          Row(id: "deleted", payload: Self.lineage(parent: "parent"), deleted: true, runStatus: "running"),
                          Row(id: "never-ran", payload: Self.lineage(parent: "parent"))])
        #expect(shown(f).map(\.id) == ["parent"])
    }

    @Test func aSubagentOfAnUnlistedThreadIsLeftOutAndDoesNotTriggerReads() throws {
        let f = try fast([Row(id: "orphan", payload: Self.lineage(parent: "elsewhere"), runStatus: "running")])
        #expect(shown(f).map(\.id) == ["parent"])
        #expect(!AgentsService.hasNewThreads(f, known: ["parent"]))
        // A new helper of a shown thread is new; a plain unknown thread still is too.
        let g = try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running"),
                          Row(id: "other", payload: "{}")])
        #expect(AgentsService.hasNewThreads(g, known: ["parent", "other"]))
        #expect(AgentsService.hasNewThreads(g, known: ["parent", "child"]))
        #expect(!AgentsService.hasNewThreads(g, known: ["parent", "child", "other"]))
    }

    @Test func aNeverRunHelperOfAShownThreadDoesNotTriggerReads() throws {
        // T3 Code keeps helpers that never ran. They aren't shown, so they must not set off a full CLI read
        // (~0.4 s of CPU) on every database change.
        let f = try fast([Row(id: "never-ran", payload: Self.lineage(parent: "parent"))])
        #expect(shown(f).map(\.id) == ["parent"])
        #expect(!AgentsService.hasNewThreads(f, known: ["parent"]))
        // Once it asks for something, it shows and is new.
        let g = try fast([Row(id: "asking", payload: Self.lineage(parent: "parent"))], pending: [("req-1", "asking")])
        #expect(AgentsService.hasNewThreads(g, known: ["parent"]))
        let asking = try #require(shown(g).first { $0.id == "asking" })
        #expect(asking.needsAttention && asking.status == "idle")
    }

    @Test func everyThreadAttachSubagentsAddsIsNoLongerNew() throws {
        // After a full read the list has every helper it can show, so the next tick doesn't read again.
        let f = try fast([Row(id: "parent", payload: "{}", runStatus: "completed"),
                          Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running"),
                          Row(id: "grandchild", payload: Self.lineage(parent: "child", root: "parent"), runStatus: "completed"),
                          Row(id: "idle", payload: Self.lineage(parent: "parent")),
                          Row(id: "orphan", payload: Self.lineage(parent: "gone"), runStatus: "running")])
        let known = Set(shown(f).map(\.id))
        #expect(known == ["parent", "child", "grandchild"])
        #expect(!AgentsService.hasNewThreads(f, known: known))
    }

    @Test func aThreadTheCLILeavesOutStopsTriggeringReadsAfterOneRead() throws {
        // T3 Code's CLI doesn't list forks. Before, a fork stayed "new" forever and every database change cost a full
        // CLI read (~0.4 s of CPU per project). After one read it counts as known.
        let fork = """
        {"lineage":{"parentThreadId":"parent","relationshipToParent":"fork","rootThreadId":"parent"}}
        """
        let f = try fast([Row(id: "parent", payload: "{}", runStatus: "completed"),
                          Row(id: "fork", payload: fork, runStatus: "running"),
                          Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running"),
                          Row(id: "idle", payload: Self.lineage(parent: "parent"))])
        #expect(AgentsService.hasNewThreads(f, known: ["parent", "child"])) // the first read is still made
        let listed = shown(f)
        let unlisted = AgentsService.unlistedThreads(f, listed: listed)
        #expect(unlisted == ["fork"]) // sub-agents keep their own rules
        #expect(!AgentsService.hasNewThreads(f, known: Set(listed.map(\.id)).union(unlisted)))
        // A helper that starts running later is still new.
        let g = try fast([Row(id: "parent", payload: "{}", runStatus: "completed"),
                          Row(id: "fork", payload: fork, runStatus: "running"),
                          Row(id: "idle", payload: Self.lineage(parent: "parent"), runStatus: "running")])
        #expect(AgentsService.hasNewThreads(g, known: Set(listed.map(\.id)).union(unlisted)))
        // A thread created after the read is new, once.
        let h = try fast([Row(id: "parent", payload: "{}"), Row(id: "fork", payload: fork), Row(id: "fresh", payload: "{}")])
        #expect(AgentsService.hasNewThreads(h, known: Set(listed.map(\.id)).union(unlisted)))
        #expect(AgentsService.unlistedThreads(nil, listed: listed).isEmpty)
    }

    @Test func loopingLineageNeverAttaches() throws {
        // T3 Code data is untrusted: a helper that is its own parent, or two that point at each other, are skipped.
        let f = try fast([Row(id: "self", payload: Self.lineage(parent: "self"), runStatus: "running"),
                          Row(id: "a", payload: Self.lineage(parent: "b"), runStatus: "running"),
                          Row(id: "b", payload: Self.lineage(parent: "a"), runStatus: "running")])
        #expect(shown(f).map(\.id) == ["parent"])
        #expect(!AgentsService.hasNewThreads(f, known: ["parent"]))
    }

    @Test func reopenedAfterReviewIsUnreadAgain() throws {
        func payload(settledAt: String?, unsettledAt: String?) -> String {
            """
            {"lineage":{"parentThreadId":"parent","relationshipToParent":"subagent","rootThreadId":"parent"},\
            "settledAt":\(settledAt.map { "\"\($0)\"" } ?? "null"),"unsettledAt":\(unsettledAt.map { "\"\($0)\"" } ?? "null")}
            """
        }
        let reviewed = try fast([Row(id: "c", payload: payload(settledAt: "2026-12-20T10:00:00Z", unsettledAt: nil), runStatus: "completed")])
        #expect(reviewed["c"]?.subagent?.settled == true)
        let reviewedAfterReopen = try fast([Row(id: "c", payload: payload(settledAt: "2026-12-20T11:00:00Z",
                                                                          unsettledAt: "2026-12-20T10:00:00Z"), runStatus: "completed")])
        #expect(reviewedAfterReopen["c"]?.subagent?.settled == true)
        let reopened = try fast([Row(id: "c", payload: payload(settledAt: "2026-12-20T10:00:00Z",
                                                               unsettledAt: "2026-12-20T11:00:00Z"), runStatus: "completed")])
        #expect(reopened["c"]?.subagent?.settled == false)
        #expect(try #require(shown(reopened).first { $0.id == "c" }).isUnreadDone)
    }

    @Test func aFailedSubagentIsQuietButMarked() throws {
        let running = try #require(shown(try fast([Row(id: "c", payload: Self.lineage(parent: "parent"), runStatus: "running")]))
            .first { $0.id == "c" })
        let failed = try #require(shown(try fast([Row(id: "c", payload: Self.lineage(parent: "parent"), runStatus: "interrupted")]))
            .first { $0.id == "c" })
        #expect(failed.isFailed && !failed.isRunning)
        #expect(AgentsService.transition(from: running, to: failed) == nil)
    }

    @Test func untitledSubagentGetsAPlaceholder() throws {
        let f = try fast([Row(id: "c", payload: Self.lineage(parent: "parent"), title: "", runStatus: "running")])
        #expect(shown(f).first { $0.id == "c" }?.title == "Untitled")
        #expect(parent.placeLabel == "notchy")
    }

    @Test func aSubagentThatFirstAppearsWaitingIsAnnouncedOnce() throws {
        // Never-run helpers aren't shown, so one can appear already asking: that still pops up, once per request.
        let g = try fast([Row(id: "asking", payload: Self.lineage(parent: "parent"))], pending: [("req-1", "asking")])
        let after = shown(g)
        var announcer = AgentAnnouncer()
        let first = announcer.announcements(from: [parent], to: after)
        #expect(first.map(\.0) == [.needsInput] && first.map(\.1.id) == ["asking"])
        #expect(announcer.announcements(from: [parent], to: after).isEmpty) // same request again: quiet
        // A new top-level thread, or a new helper that isn't waiting, still isn't announced on first sight.
        var fresh = AgentAnnouncer()
        var top = AgentsService.AgentThread(id: "new-top", projectID: "p", projectTitle: "notchy", projectPath: "/notchy",
                                            title: "Top", status: "running", model: "", updatedAt: .distantPast, settled: true)
        top.pendingRequests = 1; top.requestKey = "req-2"
        let running = try fast([Row(id: "busy", payload: Self.lineage(parent: "parent"), runStatus: "running")])
        #expect(fresh.announcements(from: [parent], to: [parent, top] + shown(running).filter { $0.id == "busy" }).isEmpty)
    }

    @Test func aDeletedOrArchivedSubagentGoesBetweenCLIReads() throws {
        let before = shown(try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running")],
                                    pending: [("req-1", "child")]))
        #expect(before.contains { $0.id == "child" && $0.needsAttention })
        // Archived meanwhile: the database no longer lists it, so the tick drops it; the CLI-listed parent stays.
        let now = try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), archived: true, runStatus: "running")])
        let after = AgentsService.overlay(now, on: AgentsService.droppingGoneSubagents(before, fast: now), guessFinished: false)
        #expect(after.map(\.id) == ["parent"])
        // Still listed: kept.
        let still = try fast([Row(id: "child", payload: Self.lineage(parent: "parent"), runStatus: "running")])
        #expect(AgentsService.droppingGoneSubagents(before, fast: still).map(\.id) == ["parent", "child"])
    }

    @Test func helpersLeaveTheBriefsFinishedAndFailedCounts() throws {
        let now = Date()
        func thread(_ id: String, _ status: String, sub: Bool, pending: Int = 0) -> AgentsService.AgentThread {
            var t = AgentsService.AgentThread(id: id, projectID: "p", projectTitle: "notchy", projectPath: "/n", title: id,
                                              status: status, model: "", updatedAt: now, settled: false,
                                              parentTitle: sub ? "Main" : nil)
            t.pendingRequests = pending; t.requestKey = pending > 0 ? "r-\(id)" : ""
            return t
        }
        func agentsLine(_ threads: [AgentsService.AgentThread]) -> String? {
            BriefService.build(BriefService.Inputs(now: now, calendarAuthorized: false, threads: threads))
                .items.first { $0.kind == .agents }?.text
        }
        #expect(agentsLine([thread("a", "completed", sub: false), thread("h1", "completed", sub: true),
                            thread("h2", "failed", sub: true), thread("h3", "running", sub: true, pending: 1)])
                == "Agents: 1 waiting for you, 1 finished")
        // Only helpers finished: no agents line at all (never a bare "Agents:").
        #expect(agentsLine([thread("h1", "completed", sub: true), thread("h2", "failed", sub: true)]) == nil)
    }

    @Test func subagentsGetNoMessageBoxButCanTypeAnAnswer() {
        #expect(AgentsTab.showsComposer(newThread: false, subagent: false, typedAnswer: false))
        #expect(!AgentsTab.showsComposer(newThread: false, subagent: true, typedAnswer: false))
        #expect(AgentsTab.showsComposer(newThread: false, subagent: true, typedAnswer: true))
        #expect(AgentsTab.showsComposer(newThread: true, subagent: true, typedAnswer: false))
    }

    @Test func aSubagentsOwnSubagentAttachesThroughIt() throws {
        let f = try fast([Row(id: "grandchild", payload: Self.lineage(parent: "child", root: "parent"), title: "Fetch", runStatus: "running"),
                          Row(id: "child", payload: Self.lineage(parent: "parent"), title: "Helper", runStatus: "running")])
        let list = shown(f)
        #expect(list.first { $0.id == "grandchild" }?.parentTitle == "Helper")
        #expect(list.filter(\.isRunning).count == 2)
        // Its direct parent isn't shown, but the top-level thread is: it still shows, under that thread.
        let g = try fast([Row(id: "grandchild", payload: Self.lineage(parent: "hidden", root: "parent"), runStatus: "running")])
        #expect(shown(g).first { $0.id == "grandchild" }?.parentTitle == "Main")
    }

    @Test func aListedThreadIsNeverDuplicated() throws {
        let f = try fast([Row(id: "parent", payload: Self.lineage(parent: "x"), runStatus: "running")])
        #expect(AgentsService.attachSubagents(f, to: [parent]).map(\.id) == ["parent"])
    }

    @Test func invalidJSONIsNotASubagent() throws {
        let f = try fast([Row(id: "child", payload: "not json", runStatus: "running")])
        #expect(f["child"]?.running == true)
        #expect(f["child"]?.subagent == nil)
    }

    @Test func withoutTheLineageColumnsStatusStillReads() throws {
        // An older or newer T3 Code layout without title/payload columns: status reads as before, and no sub-agents.
        var db: OpaquePointer?
        #expect(sqlite3_open_v2(":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        #expect(sqlite3_exec(db, """
        CREATE TABLE orchestration_v2_projection_threads (thread_id TEXT PRIMARY KEY, deleted_at TEXT, archived_at TEXT);
        CREATE TABLE orchestration_v2_projection_runs (run_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, ordinal INTEGER NOT NULL,
            status TEXT NOT NULL, completed_at TEXT, payload_json TEXT NOT NULL);
        CREATE TABLE orchestration_v2_projection_runtime_requests (runtime_request_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL,
            kind TEXT, status TEXT NOT NULL);
        INSERT INTO orchestration_v2_projection_threads VALUES ('t', NULL, NULL);
        INSERT INTO orchestration_v2_projection_runs VALUES ('r', 't', 1, 'running', NULL, '{"startedAt":"x"}');
        """, nil, nil, nil) == SQLITE_OK)
        let f = try #require(AgentsService.fastStatus(in: db))
        #expect(f["t"]?.running == true)
        #expect(f["t"]?.subagent == nil)
        #expect(AgentsService.attachSubagents(f, to: [parent]).map(\.id) == ["parent"])
    }
}
