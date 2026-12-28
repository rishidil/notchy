import ServiceManagement
import Foundation
import SQLite3
import Testing
@testable import NotchIsland

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

// `#expect` can't call a mutating method directly, so each state-changing call goes through one of these.
private func pass(_ g: inout RepeatGate, _ key: String, cooldown: TimeInterval? = nil, now: Date) -> Bool {
    g.pass(key, cooldown: cooldown, now: now)
}
private func remind(_ p: inout BatteryReminderPolicy, _ level: Int, ac: Bool = false, now: Date) -> BatteryReminderState.Reminder? {
    guard let r = p.update(level: level, onAC: ac, hasBattery: true, lowPowerModeOn: false, now: now) else { return nil }
    p.displayed(r, now: now) // shown straight away, as the island does when nothing is in the way
    return r
}

@Suite("Pop-ups: repeat gate")
struct RepeatGateTests {
    @Test func theSameKeyPopsUpOnceThenAgainAfterTheCooldown() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(!pass(&gate, "a", now: at(30)))
        #expect(!pass(&gate, "a", now: at(59)))
        #expect(pass(&gate, "a", now: at(60)))
    }

    @Test func aSuppressedSightingDoesNotExtendAPlainCooldown() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(!pass(&gate, "a", now: at(50)))
        #expect(pass(&gate, "a", now: at(61))) // counted from the pop-up at 0, not from the sighting at 50
    }

    @Test func aRenewingGateStaysQuietWhileSomethingKeepsFlapping() {
        var gate = RepeatGate(cooldown: 60, renewOnRepeat: true)
        #expect(pass(&gate, "a", now: at(0)))
        for t in stride(from: 50.0, through: 500, by: 50) { #expect(!pass(&gate, "a", now: at(t))) }
        #expect(pass(&gate, "a", now: at(500 + 61)))
    }

    @Test func differentKeysAreIndependent() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(pass(&gate, "b", now: at(1)))
        #expect(!pass(&gate, "a", now: at(2)))
    }

    @Test func aClockSetBackNeverSilencesAKeyForGood() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(1000)))
        #expect(pass(&gate, "a", now: at(0))) // the clock went back: treated as long ago
    }

    @Test func aPerKeyCooldownOverridesTheDefault() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(pass(&gate, "a", cooldown: 10, now: at(10)))
    }

    @Test func theTableStaysBounded() {
        var gate = RepeatGate(cooldown: 60, maxEntries: 50)
        for i in 0..<2000 { _ = pass(&gate, "k\(i)", now: at(Double(i))) }
        #expect(gate.count <= 50)
        // The newest keys are the ones remembered.
        #expect(!pass(&gate, "k1999", now: at(2000)))
    }
}

/// Plays Bluetooth events through `DeviceAnnouncer` the way `BluetoothService` does and counts the pop-ups.
private struct BluetoothScript {
    var announcer = DeviceAnnouncer()
    var popUps: [(id: String, at: TimeInterval)] = []
    var launchedAt = 0.0

    /// A connect notification; the battery check ends 2.5 s later and finds the device connected (or not).
    mutating func connect(_ id: String, at t: TimeInterval, stillThereAfterWait: Bool = true, canShow: Bool = true) {
        guard announcer.connected(id, sinceLaunch: t - launchedAt, now: at(t)) == .verify else { return }
        if announcer.verified(id, stillConnected: stillThereAfterWait), canShow {
            announcer.shown(id, now: at(t + 2.5))
            popUps.append((id, t + 2.5))
        }
    }

    /// A connect whose check is still waiting while other events arrive.
    mutating func startCheck(_ id: String, at t: TimeInterval) -> Bool {
        announcer.connected(id, sinceLaunch: t - launchedAt, now: at(t)) == .verify
    }

    mutating func finishCheck(_ id: String, at t: TimeInterval, stillThere: Bool) {
        if announcer.verified(id, stillConnected: stillThere) {
            announcer.shown(id, now: at(t))
            popUps.append((id, t))
        }
    }

    mutating func disconnect(_ id: String, at t: TimeInterval) { announcer.disconnected(id, now: at(t)) }
}

@Suite("Pop-ups: Bluetooth devices")
struct DeviceAnnouncerTests {
    private let iPhone = "aa-bb-cc-dd-ee-01"
    private let airpods = "aa-bb-cc-dd-ee-02"

    @Test func sixReconnectsInTwoMinutesPopUpOnce() {
        // The reported bug: an iPhone drops and rejoins Bluetooth every ~20 seconds for Handoff.
        var s = BluetoothScript()
        for i in 0..<6 {
            s.connect(iPhone, at: 100 + Double(i) * 20)
            s.disconnect(iPhone, at: 100 + Double(i) * 20 + 10)
        }
        #expect(s.popUps.count == 1)
    }

    @Test func aDeviceThatLeavesDuringTheBatteryWaitStillAnnouncesWhenItComesBack() {
        // AirPods out of the case: connect, drop a second later, the check at +2.5 s finds them gone, they rejoin.
        var s = BluetoothScript()
        s.launchedAt = -100
        let started = s.startCheck(airpods, at: 0)
        #expect(started)
        s.disconnect(airpods, at: 1)
        s.finishCheck(airpods, at: 2.5, stillThere: false)
        #expect(s.popUps.isEmpty)
        s.connect(airpods, at: 3)
        #expect(s.popUps.count == 1)
        // From here on it's announced, so flapping stays quiet.
        s.disconnect(airpods, at: 20)
        s.connect(airpods, at: 25)
        #expect(s.popUps.count == 1)
    }

    @Test func aFlapDuringTheWaitThatSettlesConnectedAnnouncesOnce() {
        var s = BluetoothScript()
        s.launchedAt = -100
        let started = s.startCheck(airpods, at: 0)
        #expect(started)
        s.disconnect(airpods, at: 0.5)
        let again = s.startCheck(airpods, at: 1) // macOS reports the rejoin; the check is already running
        #expect(!again)
        s.finishCheck(airpods, at: 2.5, stillThere: true)
        #expect(s.popUps.count == 1)
    }

    @Test func aDeviceAlreadyConnectedAtLaunchIsNeverAnnounced() {
        var s = BluetoothScript()
        s.connect(iPhone, at: 1)   // inside the 4 s launch sweep
        s.connect(airpods, at: 3.9)
        #expect(s.popUps.isEmpty)
        s.disconnect(iPhone, at: 40)
        s.connect(iPhone, at: 45)  // dropped and rejoined
        #expect(s.popUps.isEmpty)
        s.connect("aa-bb-cc-dd-ee-03", at: 50) // a device that wasn't there pops up
        #expect(s.popUps.count == 1)
    }

    @Test func anOpenIslandRefusesTheScorePopupOnAnyTab() {
        #expect(!NotchViewModel.canShowScorePopup(isExpanded: true))
        #expect(NotchViewModel.canShowScorePopup(isExpanded: false))
    }

    @Test func aConnectionWhileTheIslandIsOpenDoesNotUseUpTheNextOne() {
        // The open island has no device pop-up, so nothing was shown: the reconnect after it closes must announce.
        #expect(!NotchViewModel.canShowDevicePopup(isExpanded: true))
        #expect(NotchViewModel.canShowDevicePopup(isExpanded: false))
        var s = BluetoothScript()
        s.launchedAt = -100
        s.connect(iPhone, at: 0, canShow: false)
        #expect(s.popUps.isEmpty)
        s.connect(iPhone, at: 30)
        #expect(s.popUps.count == 1)
        s.connect(iPhone, at: 60) // now it has been shown: quiet
        #expect(s.popUps.count == 1)
    }

    @Test func theLaunchSweepEndsAfterFourSeconds() {
        var s = BluetoothScript()
        s.connect(iPhone, at: 4.5)
        #expect(s.popUps.count == 1)
    }

    @Test func aDifferentDeviceStillPopsUp() {
        var s = BluetoothScript()
        s.launchedAt = -100
        s.connect(iPhone, at: 0)
        s.connect(airpods, at: 5)
        s.connect(iPhone, at: 30)
        s.connect(airpods, at: 30)
        #expect(s.popUps.map(\.id) == [iPhone, airpods])
    }

    @Test func itPopsUpAgainOnceTheCooldownHasPassed() {
        var s = BluetoothScript()
        s.launchedAt = -100
        s.connect(iPhone, at: 0)
        s.disconnect(iPhone, at: 60)
        s.connect(iPhone, at: 90)
        #expect(s.popUps.count == 1)
        // Away for a while (ten quiet minutes after the last sighting), then back: a real new connection.
        s.connect(iPhone, at: 90 + DeviceAnnouncer.cooldown + 1)
        #expect(s.popUps.count == 2)
    }

    @Test func aDeviceThatFlapsForAnHourNeverRepeats() {
        var s = BluetoothScript()
        s.launchedAt = -100
        for minute in 0..<60 {
            s.connect(iPhone, at: Double(minute) * 60)
            s.disconnect(iPhone, at: Double(minute) * 60 + 20)
        }
        #expect(s.popUps.count == 1)
    }

    @Test func aCheckThatNeverReportsBackDoesNotBlockForever() {
        var a = DeviceAnnouncer()
        let first = a.connected(iPhone, now: at(0))
        let during = a.connected(iPhone, now: at(10))
        let after = a.connected(iPhone, now: at(DeviceAnnouncer.pendingTimeout + 1))
        #expect(first == .verify)
        #expect(during == .quiet)
        #expect(after == .verify)
    }

    @Test func stoppingMonitoringDropsChecksInFlight() {
        var a = DeviceAnnouncer()
        let first = a.connected(iPhone, now: at(0))
        a.cancelChecks()
        let late = a.verified(iPhone, stillConnected: true)
        let next = a.connected(iPhone, now: at(3))
        #expect(first == .verify)
        #expect(!late)
        #expect(next == .verify)
    }
}

// MARK: Agents, through the same transition detection the service uses

private func thread(_ status: String, id: String = "t1") -> AgentsService.AgentThread {
    AgentsService.AgentThread(id: id, projectID: "p", projectTitle: "p", projectPath: "/p", title: "T", status: status,
                              model: "", updatedAt: at(0), settled: false)
}

/// One refresh as the service builds it: the CLI's status with T3 Code's database on top.
private func snapshot(_ cli: String, running: Bool = true, requests: [String] = [], run: String = "r1",
                      questions: Int = 0, id: String = "t1") -> [AgentsService.AgentThread] {
    let fast = [id: AgentsService.FastStatus(running: running, pending: requests.count, questions: questions,
                                             requestIDs: requests.sorted().joined(separator: ","), runID: run)]
    return AgentsService.overlay(fast, on: [thread(cli, id: id)], guessFinished: false)
}

private func announce(_ a: inout AgentAnnouncer, _ old: [AgentsService.AgentThread], _ new: [AgentsService.AgentThread],
                      now: Date) -> [AgentsService.Transition] {
    a.announcements(from: old, to: new, now: now).map(\.0)
}

@Suite("Pop-ups: agents")
struct AgentAnnouncerTests {
    @Test func aSecondRealApprovalOnTheSameThreadAnnouncesEvenSecondsLater() {
        var a = AgentAnnouncer()
        let working = snapshot("running")
        let askA = snapshot("running", requests: ["A"])
        let answered = snapshot("running")
        let askB = snapshot("running", requests: ["B"])
        #expect(announce(&a, working, askA, now: at(0)) == [.needsInput])
        #expect(announce(&a, askA, answered, now: at(4)).isEmpty)   // approved
        #expect(announce(&a, answered, askB, now: at(8)) == [.needsInput]) // the agent asks again
    }

    @Test func aNewRequestAnnouncesEvenWhenTheThreadNeverStoppedNeedingYou() {
        // A is answered and B asked between two reads: needs-attention stays true, only the open request changes.
        var a = AgentAnnouncer()
        let working = snapshot("running")
        let askA = snapshot("running", requests: ["A"])
        let askB = snapshot("running", requests: ["B"])
        #expect(announce(&a, working, askA, now: at(0)) == [.needsInput])
        #expect(announce(&a, askA, askB, now: at(4)) == [.needsInput])
        #expect(announce(&a, askB, askB, now: at(5)).isEmpty) // unchanged
    }

    @Test func aSecondRequestAddedToAnOpenOneAnnouncesOnce() {
        var a = AgentAnnouncer()
        let askA = snapshot("running", requests: ["A"])
        let askAB = snapshot("running", requests: ["A", "B"])
        #expect(announce(&a, snapshot("running"), askA, now: at(0)) == [.needsInput])
        #expect(announce(&a, askA, askAB, now: at(3)) == [.needsInput])
        #expect(announce(&a, askAB, askAB, now: at(4)).isEmpty)
        #expect(announce(&a, askAB, askA, now: at(5)).isEmpty) // B answered: removals stay quiet
    }

    @Test func aRemovedRequestStaysQuiet() {
        var a = AgentAnnouncer()
        let askAB = snapshot("running", requests: ["A", "B"])
        #expect(announce(&a, snapshot("running"), askAB, now: at(0)) == [.needsInput])
        #expect(announce(&a, askAB, snapshot("running", requests: ["A"]), now: at(3)).isEmpty)
    }

    @Test func eachAnnouncedRequestIsRememberedOnItsOwn() {
        var a = AgentAnnouncer()
        let working = snapshot("running")
        let askAB = snapshot("running", requests: ["A", "B"])
        let askB = snapshot("running", requests: ["B"])
        #expect(announce(&a, working, askAB, now: at(0)) == [.needsInput])
        #expect(announce(&a, askAB, askB, now: at(3)).isEmpty)       // A resolved
        #expect(announce(&a, askB, working, now: at(4)).isEmpty)     // B blinks away...
        #expect(announce(&a, working, askB, now: at(5)).isEmpty)     // ...and back: still the same request
        #expect(announce(&a, askB, snapshot("running", requests: ["C"]), now: at(6)) == [.needsInput]) // a new one
    }

    @Test func theRememberedRequestsStayBounded() {
        var a = AgentAnnouncer()
        var previous = snapshot("running")
        for i in 0..<(AgentAnnouncer.requestsPerThread * 3) {
            let next = snapshot("running", requests: ["r\(i)"])
            #expect(announce(&a, previous, next, now: at(Double(i))) == [.needsInput])
            previous = next
        }
        // The oldest were dropped; the latest are still remembered.
        let last = snapshot("running", requests: ["r\(AgentAnnouncer.requestsPerThread * 3 - 1)"])
        #expect(announce(&a, snapshot("running"), last, now: at(1000)).isEmpty)
    }

    @Test func aFlickerOfTheSameRequestAnnouncesOnce() {
        var a = AgentAnnouncer()
        let working = snapshot("running")
        let askA = snapshot("running", requests: ["A"])
        #expect(announce(&a, working, askA, now: at(0)) == [.needsInput])
        #expect(announce(&a, askA, working, now: at(2)).isEmpty)          // the database blinks
        #expect(announce(&a, working, askA, now: at(3)).isEmpty)          // the same request is back
        #expect(announce(&a, askA, working, now: at(30)).isEmpty)
        #expect(announce(&a, working, askA, now: at(31)).isEmpty)         // still the same request, however much later
    }

    @Test func aQuestionAndAnApprovalAtTheSameTimeAnnounceOnce() {
        var a = AgentAnnouncer()
        #expect(announce(&a, snapshot("running"), snapshot("running", requests: ["A", "B"], questions: 1), now: at(0)) == [.needsInput])
        // One answered, the other still open: no change to announce.
        #expect(announce(&a, snapshot("running", requests: ["A", "B"]), snapshot("running", requests: ["B"]), now: at(5)).isEmpty)
    }

    @Test func aFollowUpThatFinishesAgainWithinAMinuteAnnounces() {
        var a = AgentAnnouncer()
        let r1Running = snapshot("running", run: "r1")
        let r1Done = snapshot("completed", running: false, run: "r1")
        let r2Running = snapshot("running", run: "r2")
        let r2Done = snapshot("completed", running: false, run: "r2")
        #expect(announce(&a, r1Running, r1Done, now: at(0)) == [.finished])
        #expect(announce(&a, r1Done, r2Running, now: at(5)).isEmpty)
        #expect(announce(&a, r2Running, r2Done, now: at(30)) == [.finished])
    }

    @Test func theSameRunFlickeringFinishedAnnouncesOnce() {
        var a = AgentAnnouncer()
        let running = snapshot("running")
        let done = snapshot("completed", running: false)
        #expect(announce(&a, running, done, now: at(0)) == [.finished])
        #expect(announce(&a, done, running, now: at(10)).isEmpty)
        #expect(announce(&a, running, done, now: at(11)).isEmpty)
    }

    @Test func aThreadWithoutDatabaseIdsFallsBackToItsStatus() {
        // T3 Code changed its database layout: no ids, so the same thread stays quiet for a short while only.
        var a = AgentAnnouncer()
        let working = [thread("running")]
        let waiting = [thread("waiting_for_approval")]
        #expect(announce(&a, working, waiting, now: at(0)) == [.needsInput])
        #expect(announce(&a, waiting, working, now: at(5)).isEmpty)
        #expect(announce(&a, working, waiting, now: at(10)).isEmpty)
        #expect(announce(&a, waiting, working, now: at(11)).isEmpty)
        #expect(announce(&a, working, waiting, now: at(AgentAnnouncer.statusOnlyCooldown + 1)) == [.needsInput])
    }

    @Test func anotherThreadAnnouncesIndependently() {
        var a = AgentAnnouncer()
        let one = snapshot("running", requests: ["A"], id: "t1")
        let two = snapshot("running", requests: ["A"], id: "t2") // same request id text, other thread
        #expect(announce(&a, snapshot("running", id: "t1"), one, now: at(0)) == [.needsInput])
        #expect(announce(&a, snapshot("running", id: "t2"), two, now: at(1)) == [.needsInput])
    }

    @Test func theDatabaseIdentifiesRequestsAndRuns() throws {
        // The overlay carries ids from T3 Code's database into the thread the announcer looks at.
        let t = snapshot("running", requests: ["b", "a"], run: "r9")[0]
        #expect(t.requestKey == "a,b")
        #expect(t.runKey == "r9")
    }

    /// Real-shaped ids: a delegated-task thread id is ~180 characters, so the run id's distinguishing `:ordinal:N`
    /// and the request ids' differing tail sit far past any short prefix.
    private static let longThread = "thread:delegated-task:command%3Amcp%3A" + String(repeating: "x7f3a9c2e41b8", count: 14)
    private func longRun(_ n: Int) -> String { "run:thread:\(Self.longThread):ordinal:\(n)" }

    @Test func longRunIdsThatDifferOnlyAtTheEndAnnounceEachFinish() {
        var a = AgentAnnouncer()
        let r1Done = snapshot("completed", running: false, run: longRun(1))
        let r2Running = snapshot("running", run: longRun(2))
        let r2Done = snapshot("completed", running: false, run: longRun(2))
        #expect(longRun(1).count > 100)
        #expect(announce(&a, snapshot("running", run: longRun(1)), r1Done, now: at(0)) == [.finished])
        #expect(announce(&a, r1Done, r2Running, now: at(5)).isEmpty)
        #expect(announce(&a, r2Running, r2Done, now: at(30)) == [.finished])
    }

    @Test func longRequestIdsThatDifferAfterTheFirstThreeHundredCharactersAnnounceEach() {
        var a = AgentAnnouncer()
        let head = String(repeating: "r", count: 320)
        let first = [head + "-1"], second = [head + "-2"]
        let working = snapshot("running")
        let askA = snapshot("running", requests: first)
        let askB = snapshot("running", requests: second)
        #expect(announce(&a, working, askA, now: at(0)) == [.needsInput])
        #expect(announce(&a, askA, working, now: at(4)).isEmpty)
        #expect(announce(&a, working, askB, now: at(8)) == [.needsInput])
        // Two open at once: the second is part of the key too, not cut off.
        let both = snapshot("running", requests: [head + "-3", head + "-4"])
        let bothLater = snapshot("running", requests: [head + "-3", head + "-5"])
        #expect(announce(&a, working, both, now: at(12)) == [.needsInput])
        #expect(announce(&a, both, working, now: at(13)).isEmpty)
        #expect(announce(&a, working, bothLater, now: at(14)) == [.needsInput])
    }

    @Test func aRetryOfTheSameRunAnnouncesButTheSameCompletionDoesNot() throws {
        // run id + completion time: a failed attempt then a successful retry are different completions.
        var a = AgentAnnouncer()
        let running = snapshot("running", run: "r1@")
        let failed = snapshot("failed", running: false, run: "r1@2026-01-01T10:00:00.000Z")
        let retrying = snapshot("running", run: "r1@")
        let done = snapshot("completed", running: false, run: "r1@2026-01-01T10:05:00.000Z")
        #expect(announce(&a, running, failed, now: at(0)) == [.finished])
        #expect(announce(&a, failed, retrying, now: at(5)).isEmpty)
        #expect(announce(&a, retrying, done, now: at(300)) == [.finished])
        #expect(announce(&a, done, retrying, now: at(301)).isEmpty)
        #expect(announce(&a, retrying, done, now: at(302)).isEmpty) // the same completion again
    }

    // MARK: the database query, on a throwaway in-memory database with T3 Code's table shapes

    private func statuses(_ rows: [(id: String, thread: String, ordinal: Int, status: String, completed: String?)],
                          startedAt: [String: String] = [:],
                          requests: [(id: String, thread: String, kind: String, status: String)] = [])
        throws -> [String: AgentsService.FastStatus] {
        var db: OpaquePointer?
        #expect(sqlite3_open_v2(":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        var sql = """
        CREATE TABLE orchestration_v2_projection_threads (thread_id TEXT PRIMARY KEY, deleted_at TEXT, archived_at TEXT);
        CREATE TABLE orchestration_v2_projection_runs (run_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL, ordinal INTEGER NOT NULL,
            status TEXT NOT NULL, completed_at TEXT, payload_json TEXT NOT NULL);
        CREATE TABLE orchestration_v2_projection_runtime_requests (runtime_request_id TEXT PRIMARY KEY, thread_id TEXT NOT NULL,
            kind TEXT, status TEXT NOT NULL);
        """
        for t in Set(rows.map(\.thread)).union(requests.map(\.thread)) {
            sql += "INSERT INTO orchestration_v2_projection_threads VALUES ('\(t)', NULL, NULL);"
        }
        for r in rows {
            sql += "INSERT INTO orchestration_v2_projection_runs VALUES ('\(r.id)', '\(r.thread)', \(r.ordinal), '\(r.status)', \(r.completed.map { "'\($0)'" } ?? "NULL"), '{\"startedAt\":\(startedAt[r.id].map { "\"\($0)\"" } ?? "null")}');"
        }
        for q in requests {
            sql += "INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('\(q.id)', '\(q.thread)', '\(q.kind)', '\(q.status)');"
        }
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        return try #require(AgentsService.fastStatus(in: db))
    }

    @Test func aQueuedFollowUpIsNeverTheLatestRun() throws {
        // Run A (ordinal 1) is running and B (ordinal 2) is queued behind it: the thread is running, and keyed on A.
        let running = try statuses([("A", "t", 1, "running", nil), ("B", "t", 2, "queued", nil)])
        #expect(running["t"]?.running == true)
        #expect(running["t"]?.runID == "A@")
        // A finishes, B still queued: keyed on A and its completion, not on B.
        let done = try statuses([("A", "t", 1, "completed", "2026-01-01T10:00:00.000Z"), ("B", "t", 2, "queued", nil)])
        #expect(done["t"]?.running == false)
        #expect(done["t"]?.runID == "A@2026-01-01T10:00:00.000Z")
        // B starts: now it's the latest.
        let next = try statuses([("A", "t", 1, "completed", "2026-01-01T10:00:00.000Z"), ("B", "t", 2, "running", nil)])
        #expect(next["t"]?.runID == "B@")
    }

    @Test func aRunCancelledBeforeItStartedIsNeverTheLatestRun() throws {
        // Run 5 is working; T3 cancels the queued run 6 without starting it: the thread is still running, keyed on 5.
        let working = try statuses([("r5", "t", 5, "running", nil), ("r6", "t", 6, "cancelled", "2026-01-01T10:00:00.000Z")])
        #expect(working["t"]?.running == true)
        #expect(working["t"]?.runID == "r5@")
        // A cancelled run that DID start is the latest: stopping an agent is a real finish.
        let stopped = try statuses([("r5", "t", 5, "completed", "2026-01-01T09:00:00.000Z"),
                                    ("r6", "t", 6, "cancelled", "2026-01-01T10:00:00.000Z")],
                                   startedAt: ["r6": "2026-01-01T09:30:00.000Z"])
        #expect(stopped["t"]?.running == false)
        #expect(stopped["t"]?.runID == "r6@2026-01-01T10:00:00.000Z")
    }

    @Test func theQueryKeepsFullLengthIdsAndOnlyPendingRequests() throws {
        let rows = [(longRun(1), "t", 1, "completed", "2026-01-01T10:00:00.000Z" as String?),
                    (longRun(2), "t", 2, "completed", "2026-01-01T11:00:00.000Z" as String?)]
        let head = String(repeating: "q", count: 320)
        let s = try statuses(rows.map { (id: $0.0, thread: $0.1, ordinal: $0.2, status: $0.3, completed: $0.4) },
                             requests: [(head + "-b", "t", "approval", "pending"), (head + "-a", "t", "user_input", "pending"),
                                        (head + "-c", "t", "approval", "resolved")])
        #expect(s["t"]?.runID == longRun(2) + "@2026-01-01T11:00:00.000Z")
        #expect(s["t"]?.requestIDs == head + "-a," + head + "-b")
        #expect(s["t"]?.pending == 2)
        #expect(s["t"]?.questions == 1)
    }
}

@Suite("Pop-ups: charger")
struct PowerPopupTests {
    private func change(_ p: inout PowerPopupPolicy, _ onAC: Bool, at t: TimeInterval, open: Bool = true) -> Bool {
        p.shouldShow(onAC: onAC, popUpOpen: open, now: at(t))
    }

    @Test func aLooseCableFlappingPopsUpOnce() {
        var p = PowerPopupPolicy()
        var popUps = 0
        for i in 0..<5 where change(&p, i % 2 == 0, at: Double(i) * 0.5) { popUps += 1 } // plug, unplug, plug... inside 3 s
        #expect(popUps == 1)
    }

    @Test func aDeliberateReplugAfterThePopUpClosedIsShown() {
        var p = PowerPopupPolicy()
        #expect(change(&p, true, at: 0))    // plugged in
        #expect(change(&p, false, at: 4))   // unplugged 4 s later (the first pop-up has closed)
        #expect(change(&p, true, at: 8))    // plugged into another charger
    }

    @Test func aBurstShowsTheFinalStateThenTheNextRealChangeStillShows() {
        var p = PowerPopupPolicy()
        #expect(change(&p, true, at: 0))
        #expect(!change(&p, false, at: 1))  // inside the open pop-up (it shows the live state)
        #expect(!change(&p, true, at: 2))
        #expect(!change(&p, true, at: 5))   // a duplicate of what's shown
        #expect(change(&p, false, at: 10))
    }

    @Test func aBurstThatEndsUnpluggedIsFollowedByAShownReplug() {
        var p = PowerPopupPolicy()
        #expect(change(&p, true, at: 0))
        #expect(!change(&p, false, at: 1))  // the open pop-up now shows "on battery"
        #expect(change(&p, true, at: 10))   // a real re-plug later is not mistaken for a duplicate
    }

    @Test func aChargerChangeIsShownWhenAnotherPopUpReplacedTheChargerOne() {
        var p = PowerPopupPolicy()
        #expect(change(&p, true, at: 0))
        // The volume HUD took over at 1 s: the charger pop-up is gone, so the unplug at 2 s must be shown.
        #expect(change(&p, false, at: 2, open: false))
        // Still combining while the charger pop-up really is on screen.
        #expect(!change(&p, true, at: 3, open: true))
    }

    @Test func aClockSetBackNeverHidesAChange() {
        var p = PowerPopupPolicy()
        #expect(change(&p, true, at: 1000))
        #expect(change(&p, false, at: 0))
    }
}

@Suite("Pop-ups: battery reminders")
struct BatteryReminderPolicyTests {
    @Test func aFlappingChargerAtNineteenPercentRemindsOnce() {
        var p = BatteryReminderPolicy()
        var reminders = 0
        for i in 0..<6 {
            let t = at(Double(i) * 30)
            if remind(&p, 19, now: t) != nil { reminders += 1 }
            _ = remind(&p, 19, ac: true, now: t.addingTimeInterval(10)) // plugged in: new discharge
        }
        #expect(reminders == 1)
    }

    @Test func aRealChargeAndLaterDischargeRemindsAgain() {
        var p = BatteryReminderPolicy()
        #expect(remind(&p, 19, now: at(0)) != nil)
        _ = remind(&p, 60, ac: true, now: at(3600))
        #expect(remind(&p, 20, now: at(3600 + 2 * 3600)) != nil)
    }

    @Test func aReminderThatWasNeverShownDoesNotSilenceTheNextOne() {
        var p = BatteryReminderPolicy()
        // Held while the island was open, then thrown away (plugged in): never displayed.
        let held = p.update(level: 19, onAC: false, hasBattery: true, lowPowerModeOn: false, now: at(0))
        #expect(held != nil)
        _ = remind(&p, 60, ac: true, now: at(60))
        #expect(remind(&p, 19, now: at(120)) != nil) // a real one, a minute later, still reminds
        _ = remind(&p, 60, ac: true, now: at(150))
        #expect(remind(&p, 19, now: at(180)) == nil) // that one was displayed: quiet for 30 minutes
    }

    @Test func theCriticalReminderIsSeparateFromTheLowOne() {
        var p = BatteryReminderPolicy()
        #expect(remind(&p, 20, now: at(0))?.severity == .low)
        #expect(remind(&p, 10, now: at(60))?.severity == .critical)
    }
}

@Suite("Pop-ups: sports scores")
struct SportsScorePopupTests {
    private func game(_ away: String, _ home: String, state: SportsGame.State = .live, id: String = "hockey/nhl:g1") -> SportsGame {
        SportsGame(id: id, leagueID: "hockey/nhl", state: state, start: t0,
                   away: .init(teamID: "bos", abbreviation: "BOS", name: "bos", score: away),
                   home: .init(teamID: "nyr", abbreviation: "NYR", name: "nyr", score: home), detail: "")
    }

    private func toast(_ old: SportsGame, _ new: SportsGame, gate: inout RepeatGate, now: Date) -> String? {
        SportsPlan.nextScoreToast(old: [old.id: old], new: [new.id: new], followed: ["hockey/nhl": ["bos"]], gate: &gate, now: now)
    }

    @Test func aCorrectedAndRestoredScoreAnnouncesTheGoalOnce() {
        var gate = RepeatGate(cooldown: 30 * 60)
        #expect(toast(game("2", "2"), game("3", "2"), gate: &gate, now: at(0)) == "BOS scores · BOS 3 – 2 NYR")
        // The feed takes the goal back, then puts it back again.
        #expect(toast(game("3", "2"), game("2", "2"), gate: &gate, now: at(60)) == nil)
        #expect(toast(game("2", "2"), game("3", "2"), gate: &gate, now: at(120)) == nil)
    }

    @Test func aToastTheAppRefusedIsNotCountedAsAnnounced() {
        var gate = RepeatGate(cooldown: 30 * 60)
        let old = game("2", "2"), new = game("3", "2")
        let refused = SportsPlan.nextScoreToast(old: [old.id: old], new: [new.id: new], followed: ["hockey/nhl": ["bos"]],
                                                gate: &gate, now: at(0), deliver: { _ in false })
        #expect(refused == nil)
        // The same score announces later, once there's room for it, and only then is it used up.
        #expect(toast(old, new, gate: &gate, now: at(60)) == "BOS scores · BOS 3 – 2 NYR")
        #expect(toast(old, new, gate: &gate, now: at(120)) == nil)
    }

    @Test func aNewGoalOrAnotherGameStillAnnounces() {
        var gate = RepeatGate(cooldown: 30 * 60)
        #expect(toast(game("2", "2"), game("3", "2"), gate: &gate, now: at(0)) != nil)
        #expect(toast(game("3", "2"), game("4", "2"), gate: &gate, now: at(300)) == "BOS scores · BOS 4 – 2 NYR")
        #expect(toast(game("0", "0", id: "hockey/nhl:g2"), game("1", "0", id: "hockey/nhl:g2"), gate: &gate, now: at(301)) != nil)
    }
}

@Suite("Launch at login")
struct LaunchAtLoginTests {
    /// Turning on Launch at login when macOS wanted approval (Notchy switched off in Login Items, or a profile) snapped
    /// the switch back with no word. Every status that leaves it off now says what to do, and a working one says nothing.
    @Test func launchAtLoginSaysWhatToDoWhenItCantTurnOn() {
        let statuses: [SMAppService.Status] = [.enabled, .notRegistered, .requiresApproval, .notFound]
        for status in statuses {
            for failed in [false, true] {
                let hint = NotchViewModel.launchAtLoginHint(status, failed: failed)
                switch status {
                case .enabled: #expect(hint == nil)
                case .requiresApproval: #expect(hint?.contains("System Settings → General → Login Items") == true)
                default: #expect((hint != nil) == failed, "\(status) failed \(failed)")
                }
                if let hint { #expect(hint.contains("Login Items"), "\(hint) doesn't say where to go") }
            }
        }
    }
}
