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
