import Foundation
import SQLite3
import Testing
@testable import NotchIsland

@Suite("A click never lands on a request you didn't see")
struct ApprovalGuardTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func buttonsWaitAfterARequestAppears() {
        #expect(!ApprovalArming.isArmed(shownAt: nil, now: t0))
        #expect(!ApprovalArming.isArmed(shownAt: t0, now: t0))
        #expect(!ApprovalArming.isArmed(shownAt: t0, now: t0.addingTimeInterval(0.59)))
        #expect(ApprovalArming.isArmed(shownAt: t0, now: t0.addingTimeInterval(0.6)))
        #expect(ApprovalArming.isArmed(shownAt: t0, now: t0.addingTimeInterval(30)))
    }

    @Test func aSecondClickAfterTheCardSwapsIsIgnored() {
        var state = ApprovalArmingState()
        // Never shown yet (first render before it is marked): off.
        #expect(!state.isArmed(for: "A", now: t0.addingTimeInterval(5)))
        state.show("A", now: t0)
        #expect(!state.isArmed(for: "A", now: t0.addingTimeInterval(0.2)))
        #expect(state.isArmed(for: "A", now: t0.addingTimeInterval(1)))
        // A is answered and B takes its place: the double-click lands on a disarmed B.
        let swap = t0.addingTimeInterval(1.05)
        state.show("B", now: swap)
        #expect(!state.isArmed(for: "B", now: swap.addingTimeInterval(0.05)))
        #expect(!state.isArmed(for: "A", now: swap.addingTimeInterval(5)))
        #expect(state.isArmed(for: "B", now: swap.addingTimeInterval(0.7)))
    }

    @Test func appearingAgainDisarmsEvenForTheSameRequest() {
        // A tab switch or the panel opening shows the same request again under the pointer.
        var state = ApprovalArmingState()
        state.show("A", now: t0)
        #expect(state.isArmed(for: "A", now: t0.addingTimeInterval(10)))
        state.show("A", now: t0.addingTimeInterval(10))
        #expect(!state.isArmed(for: "A", now: t0.addingTimeInterval(10.1)))
        state.show(nil, now: t0.addingTimeInterval(11))
        #expect(!state.isArmed(for: "A", now: t0.addingTimeInterval(20)))
    }

    @Test func anActionOnlyAppliesToTheRequestItWasShownFor() {
        #expect(ApprovalArming.acceptsAction(displayedID: "A", currentID: "A"))
        #expect(!ApprovalArming.acceptsAction(displayedID: "A", currentID: "B"))
        #expect(!ApprovalArming.acceptsAction(displayedID: "A", currentID: nil))
    }

    // MARK: Which request an answer may go to

    @Test func onlyTheFirstPendingRequestIsAnswered() {
        #expect(ApprovalArming.isFirstPending(requestID: "A", pendingIDs: ["A", "B"]))
        #expect(!ApprovalArming.isFirstPending(requestID: "B", pendingIDs: ["A", "B"])) // not first
        #expect(!ApprovalArming.isFirstPending(requestID: "A", pendingIDs: ["C"])) // replaced
        #expect(!ApprovalArming.isFirstPending(requestID: "A", pendingIDs: [])) // no longer pending
        #expect(ApprovalArming.requestChangedMessage.contains("Check the new one"))
        #expect(!ApprovalArming.requestChangedMessage.contains("!"))
    }

    /// Adds a pending approval to the scratch database, the way T3 Code stores it.
    private func addPending(_ fake: FakeT3, thread: String, id: String, ordinal: Int) {
        var db: OpaquePointer?
        sqlite3_open(fake.db, &db)
        defer { sqlite3_close(db) }
        let payload = #"{"type":"approval_request","requestId":"\#(id)","requestKind":"command","prompt":"ls"}"#
        sqlite3_exec(db, """
        INSERT INTO orchestration_v2_projection_turn_items VALUES ('i-\(id)','\(thread)','r1',\(ordinal),'approval_request','pending','\(payload)');
        INSERT INTO orchestration_v2_projection_runtime_requests VALUES ('\(id)','\(thread)','approval','pending','{}');
        """, nil, nil, nil)
    }

    private func request(_ id: String, thread: String) -> AgentsService.PendingRequest {
        AgentsService.PendingRequest(id: id, threadID: thread, kind: .approval(
            requestKind: "command", prompt: "ls", reason: nil, options: AgentsService.PendingRequest.defaultApprovalOptions))
    }

    @Test func aRequestOnAnUnselectedThreadIsStillReadFromTheDatabase() {
        // The AI tab answers requests from Notchy's own chat thread, which is never the Agents tab's selection.
        let fake = FakeT3()
        addPending(fake, thread: "chat", id: "Q1", ordinal: 1)
        addPending(fake, thread: "chat", id: "Q2", ordinal: 2)
        let ids = AgentsService.pendingRequests(threadID: "chat", databasePath: fake.db).map(\.id)
        #expect(ids == ["Q1", "Q2"])
        #expect(ApprovalArming.isFirstPending(requestID: "Q1", pendingIDs: ids))
        #expect(!ApprovalArming.isFirstPending(requestID: "Q2", pendingIDs: ids))
    }

    @Test func theServiceRefusesARequestThatIsNoLongerCurrentAndSaysSo() async {
        let fake = FakeT3()
        addPending(fake, thread: "chat", id: "NEW", ordinal: 1)
        addPending(fake, thread: "chat", id: "OLD", ordinal: 2) // still waiting, but no longer first
        let agents = AgentsService()
        agents.overrideCLI("/usr/bin/true")
        let outcome: Bool = await withCheckedContinuation { cont in
            // The click was shown for "OLD"; T3 Code now has "NEW" in front: nothing is sent.
            agents.respond(to: request("OLD", thread: "chat"), decision: "accept", databasePath: fake.db) { cont.resume(returning: $0) }
        }
        #expect(outcome == false)
        #expect(agents.responding == nil)
        #expect(agents.lastError == ApprovalArming.requestChangedMessage)
    }

    @Test func aStartedThreadOnlyMovesTheSelectionWhenNothingChanged() {
        func selects(picks: Int = 1, A: String? = "A", now: String? = "A") -> Bool {
            AgentsService.selectsStartedThread(picksAtStart: 1, picksNow: picks, selectedAtStart: A, selectedNow: now)
        }
        #expect(selects())
        #expect(!selects(picks: 2)) // a thread picked (even the same one) or a composer opened or cancelled
        #expect(!selects(now: "X")) // the selection moved some other way
        #expect(!selects(now: nil))
        #expect(selects(A: nil, now: nil))
    }

    @Test func aStartedThreadTakesTheSelectionWhileThePanelIsOpen() {
        // Return in the new-thread composer keeps focus and the draft is cleared, yet the person is still on the
        // composer they started from: the new thread is selected (the focus no longer matters).
        #expect(AgentsService.selectsStartedThread(picksAtStart: 4, picksNow: 4, selectedAtStart: "A", selectedNow: "A"))
        // They picked another thread or reopened the composer: nothing moves.
        #expect(!AgentsService.selectsStartedThread(picksAtStart: 4, picksNow: 4, selectedAtStart: "A", selectedNow: "B"))
        #expect(!AgentsService.selectsStartedThread(picksAtStart: 4, picksNow: 5, selectedAtStart: "A", selectedNow: "A"))
    }

    // MARK: "Starting…" outlives the view

    /// A `t3` that answers only once the test lets it (`release(dir)`), as T3 Code takes a moment to start a thread.
    /// Waiting for a signal instead of a fixed delay keeps these tests reliable on a busy CI machine. It gives up after
    /// 10 s so a failed test can't leave it running.
    private func slowCLI(_ dir: TempDir) -> String {
        let path = dir.url.appendingPathComponent("t3").path
        let gate = dir.url.appendingPathComponent("release").path
        let script = "#!/bin/bash\ncat > /dev/null\nfor _ in $(seq 500); do [ -f '\(gate)' ] && break; sleep 0.02; done\n"
            + "echo '{\"threadId\":\"NEW\"}'\n"
        FileManager.default.createFile(atPath: path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755])
        return path
    }

    /// Lets the slow `t3` answer.
    private func release(_ dir: TempDir) {
        FileManager.default.createFile(atPath: dir.url.appendingPathComponent("release").path, contents: Data())
    }

    /// Waits (up to 5 s) until "Starting…" shows, instead of guessing how long that takes.
    private func waitUntilStarting(_ agents: AgentsService) async {
        for _ in 0..<250 where agents.starting == nil { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private let project = AgentsService.Project(id: "P", title: "Project", path: "/tmp/p")

    private func started(_ agents: AgentsService, inProject p: AgentsService.Project? = nil) async -> Bool {
        await withCheckedContinuation { cont in
            agents.startThread("hello", in: p ?? project) { cont.resume(returning: $0) }
        }
    }

    @Test func theStartingPinLivesInTheServiceAndEndsWhenAnythingElseIsChosen() {
        let s = AgentsService.Starting(projectID: "P", token: 1, picks: 3)
        #expect(AgentsService.pinnedProject(starting: s, picksNow: 3) == "P")
        #expect(AgentsService.pinnedProject(starting: s, picksNow: 4) == nil)
        #expect(AgentsService.pinnedProject(starting: nil, picksNow: 3) == nil)
    }

    @Test func aRebuiltTabStillShowsStartingAndTheStartedThreadTakesTheSelection() async {
        // Scenario A: started in P with X behind it, then the tab is rebuilt before T3 answers.
        let dir = TempDir()
        let agents = AgentsService()
        agents.overrideCLI(slowCLI(dir))
        agents.selectedID = "X"
        async let ok = started(agents)
        await waitUntilStarting(agents)
        // A new view reads this from the service, not from its own state.
        #expect(agents.starting?.projectID == "P")
        #expect(agents.startingProjectID == "P")
        release(dir)
        #expect(await ok)
        // The selection follows in the same step as the completion (on the main queue); give it a moment.
        for _ in 0..<50 where agents.selectedID != "NEW" { try? await Task.sleep(nanoseconds: 20_000_000) }
        #expect(agents.starting == nil)
        #expect(agents.selectedID == "NEW")
    }

    @Test func pickingTheSelectedThreadAgainKeepsItAfterTheStartedThreadComesBack() async {
        // Scenario B: while "Starting…" shows, the person picks X (already selected) from the thread menu.
        let dir = TempDir()
        let agents = AgentsService()
        agents.overrideCLI(slowCLI(dir))
        agents.selectedID = "X"
        async let ok = started(agents)
        await waitUntilStarting(agents)
        agents.pickThread("X") // selectedID doesn't change, the pick still counts
        #expect(agents.startingProjectID == nil) // the pinned screen ends with the pick
        release(dir)
        #expect(await ok)
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(agents.selectedID == "X")
    }

    @Test func cancelStoppingToWaitLeavesTheSelectionAloneAndTheThreadStillStarts() async {
        let dir = TempDir()
        let agents = AgentsService()
        agents.overrideCLI(slowCLI(dir))
        agents.selectedID = "X"
        async let ok = started(agents)
        await waitUntilStarting(agents)
        agents.cancelStarting()
        #expect(agents.starting == nil && agents.startingProjectID == nil)
        release(dir)
        #expect(await ok) // T3 Code still started it
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(agents.selectedID == "X")
    }

    @Test func openingOrCancellingAComposerCountsAsAChoice() {
        let agents = AgentsService()
        let before = agents.selectionPicks
        agents.notePicked()
        agents.pickThread("A")
        agents.pickThread("A")
        #expect(agents.selectionPicks == before + 3)
    }

    @Test func startingNeedsNoSendingFlagSoCancelLeavesTheComposerUsable() async {
        let dir = TempDir()
        let agents = AgentsService()
        agents.overrideCLI(slowCLI(dir))
        async let ok = started(agents)
        await waitUntilStarting(agents)
        #expect(!agents.sending)
        release(dir)
        _ = await ok
    }

    // MARK: A failed read is not "request gone"

    @Test func aDatabaseThatCantBeReadIsNotAnEmptyList() throws {
        let missing = TempDir().url.appendingPathComponent("none.sqlite").path
        #expect(AgentsService.readPending(threadID: "chat", databasePath: missing) == nil)

        // T3 Code renamed a table: the query can't run.
        let dir = TempDir()
        let path = dir.url.appendingPathComponent("statev3.sqlite").path
        var db: OpaquePointer?
        sqlite3_open(path, &db)
        sqlite3_exec(db, "CREATE TABLE something_else (id TEXT);", nil, nil, nil)
        sqlite3_close(db)
        #expect(AgentsService.readPending(threadID: "chat", databasePath: path) == nil)
        #expect(AgentsService.pendingRequests(threadID: "chat", databasePath: path).isEmpty) // callers that only look still get []

        // A readable database with nothing pending is an empty list, not a failure.
        let fake = FakeT3()
        #expect(AgentsService.readPending(threadID: "chat", databasePath: fake.db)?.isEmpty == true)
    }

    @Test func aFailedReadFailsClosedWithItsOwnMessage() async {
        let dir = TempDir()
        let path = dir.url.appendingPathComponent("statev3.sqlite").path
        var db: OpaquePointer?
        sqlite3_open(path, &db)
        sqlite3_exec(db, "CREATE TABLE something_else (id TEXT);", nil, nil, nil)
        sqlite3_close(db)
        let log = dir.url.appendingPathComponent("calls.log").path
        let cli = dir.url.appendingPathComponent("t3").path
        FileManager.default.createFile(atPath: cli, contents: Data("#!/bin/bash\necho \"$*\" >> '\(log)'\n".utf8),
                                       attributes: [.posixPermissions: 0o755])
        let agents = AgentsService()
        agents.overrideCLI(cli)
        nonisolated(unsafe) var own: String?
        let outcome: Bool = await withCheckedContinuation { cont in
            agents.respond(to: request("R", thread: "chat"), decision: "accept", databasePath: path,
                           completion: { cont.resume(returning: $0) }, onFailure: { own = $0 })
        }
        #expect(outcome == false)
        #expect(own == ApprovalArming.couldntCheckMessage)
        #expect(ApprovalArming.couldntCheckMessage == "Couldn't check this request. Review it in T3 Code.")
        #expect(agents.lastError == nil) // a card that asked for its own error doesn't touch the Agents tab's
        #expect(agents.responding == nil)
        #expect(!FileManager.default.fileExists(atPath: log)) // nothing was sent

        // Without its own handler the message lands in lastError, and it is not the "request changed" one.
        let outcome2: Bool = await withCheckedContinuation { cont in
            agents.respond(to: request("R", thread: "chat"), decision: "accept", databasePath: path) { cont.resume(returning: $0) }
        }
        #expect(outcome2 == false)
        #expect(agents.lastError == ApprovalArming.couldntCheckMessage)
        #expect(agents.lastError != ApprovalArming.requestChangedMessage)
    }

    @Test func aSetOfQuestionsReArmsForEachQuestion() {
        // Questions in one set share a request ID and show one at a time in the same card.
        let q1 = ApprovalArming.key(requestID: "R", questionID: "q1")
        let q2 = ApprovalArming.key(requestID: "R", questionID: "q2")
        #expect(q1 != q2)
        #expect(ApprovalArming.key(requestID: "R", questionID: nil) == "R")
        var state = ApprovalArmingState()
        state.show(q1, now: t0)
        #expect(state.isArmed(for: q1, now: t0.addingTimeInterval(1)))
        // Question 1 is answered and question 2 takes its place: a double-click (or Done) finds it disarmed.
        let answered = t0.addingTimeInterval(1.1)
        state.show(q2, now: answered)
        #expect(!state.isArmed(for: q2, now: answered.addingTimeInterval(0.1)))
        #expect(!state.isArmed(for: q1, now: answered.addingTimeInterval(5)))
        // A button shown for question 1 is not valid once question 2 is current.
        #expect(!ApprovalArming.acceptsAction(displayedID: q1, currentID: q2))
        #expect(state.isArmed(for: q2, now: answered.addingTimeInterval(0.7)))
    }

    @Test func theAssistantCardOnlyAnswersASingleQuestion() {
        func question(_ id: String, multi: Bool = false, options: [String] = ["Yes", "No"]) -> AgentsService.PendingRequest.Question {
            .init(id: id, header: "H", question: "Q \(id)", options: options.map { .init(label: $0, description: "") }, multiSelect: multi)
        }
        func request(_ qs: [AgentsService.PendingRequest.Question]) -> AgentsService.PendingRequest {
            .init(id: "R", threadID: "chat", kind: .questions(qs))
        }
        #expect(PendingCard.answerableQuestion(in: request([question("a")]))?.id == "a")
        // Several questions, a pick-many, or free text only: never answered from the AI tab (nothing is filled in).
        #expect(PendingCard.answerableQuestion(in: request([question("a"), question("b")])) == nil)
        #expect(PendingCard.answerableQuestion(in: request([question("a", multi: true)])) == nil)
        #expect(PendingCard.answerableQuestion(in: request([question("a", options: [])])) == nil)
        #expect(PendingCard.answerableQuestion(in: self.request("X", thread: "t")) == nil)
    }

    @Test func aLinkNeverMovesAnOpenPanelToAnotherTab() {
        #expect(NotchViewModel.urlMayChangeTab(isExpanded: false))
        #expect(!NotchViewModel.urlMayChangeTab(isExpanded: true))
    }

    // MARK: Return

    @Test func returnWaitsWhenTheRequestChangedWhileTyping() {
        typealias D = DraftSubmitDecision
        // Typed with no request; a question appeared: hold, and say what the next Return does.
        let appeared = D.decide(requestAtTyping: nil, hasTag: true, current: "Q", answersQuestion: true, armed: true)
        #expect(appeared == .holdRequestChanged(.question(takesText: true)))
        #expect(appeared.notice == "A question appeared above. Press Return again to answer it with your text.")
        // A question that takes no typed answer: the next Return sends the message.
        let noText = D.decide(requestAtTyping: nil, hasTag: true, current: "Q", answersQuestion: false, armed: true)
        #expect(noText.notice == "A question appeared above. Press Return again to send your message.")
        // An approval appeared.
        let approval = D.decide(requestAtTyping: nil, hasTag: true, current: "A", currentIsApproval: true, answersQuestion: false, armed: true)
        #expect(approval == .holdRequestChanged(.approval))
        #expect(approval.notice == "An approval is waiting above. Press Return again to send your message.")
        // Typed an answer to Q; it was handled elsewhere: don't send it as a message.
        let gone = D.decide(requestAtTyping: "Q", hasTag: true, current: nil, answersQuestion: false, armed: true)
        #expect(gone == .holdRequestChanged(.handled))
        // Another request replaced it.
        #expect(D.decide(requestAtTyping: "Q1", hasTag: true, current: "Q2", answersQuestion: true, armed: true)
                == .holdRequestChanged(.question(takesText: true)))
        // Plain cases still work.
        #expect(D.decide(requestAtTyping: nil, hasTag: true, current: nil, answersQuestion: false, armed: true) == .send)
        #expect(D.decide(requestAtTyping: "Q", hasTag: true, current: "Q", answersQuestion: true, armed: true) == .answer)
        #expect(D.decide(requestAtTyping: nil, hasTag: false, current: "Q", answersQuestion: false, armed: true) == .send)
        // Answering waits while the card has just appeared; a plain message doesn't.
        let waiting = D.decide(requestAtTyping: "Q", hasTag: true, current: "Q", answersQuestion: true, armed: false)
        #expect(waiting == .holdJustAppeared)
        #expect(waiting.notice == "Press Return again in a moment.")
        #expect(D.decide(requestAtTyping: "Q", hasTag: true, current: "Q", answersQuestion: false, armed: false) == .send)
        for held in [D.holdRequestChanged(.question(takesText: true)), .holdRequestChanged(.question(takesText: false)),
                     .holdRequestChanged(.approval), .holdRequestChanged(.handled), .holdRequestChanged(.reopened), .holdJustAppeared] {
            #expect(held.notice?.contains("!") == false)
        }
        #expect(D.send.notice == nil && D.answer.notice == nil)
    }

    @Test func aDraftFromBeforeTheViewAppearedIsHeldOnce() {
        typealias D = DraftSubmitDecision
        var tags = DraftRequestTags()
        let key = AgentDrafts.Key.thread("T")
        // Nothing to seed for an empty draft, or one that already has a tag.
        tags.seedUnknown(for: key, draftIsEmpty: true)
        #expect(!tags.hasTag(for: key))
        tags.seedUnknown(for: key, draftIsEmpty: false)
        #expect(tags.hasTag(for: key))
        tags.acknowledge(for: key, current: "Q")
        tags.seedUnknown(for: key, draftIsEmpty: false)
        #expect(tags.requestAtTyping(for: key) == "Q")
        tags.clear(for: key)

        // A question is on screen after the panel was closed: the first Return is held, the second goes through.
        tags.seedUnknown(for: key, draftIsEmpty: false)
        let first = D.decide(requestAtTyping: tags.requestAtTyping(for: key), hasTag: tags.hasTag(for: key), current: "Q",
                             answersQuestion: true, armed: true)
        #expect(first == .holdRequestChanged(.reopened))
        tags.acknowledge(for: key, current: "Q")
        #expect(D.decide(requestAtTyping: tags.requestAtTyping(for: key), hasTag: true, current: "Q", answersQuestion: true, armed: true) == .answer)

        // With no request showing, an unknown draft goes straight out: drafts belong to their thread, so it can't misroute.
        tags.clear(for: key)
        tags.seedUnknown(for: key, draftIsEmpty: false)
        let quiet = D.decide(requestAtTyping: tags.requestAtTyping(for: key), hasTag: true, current: nil, answersQuestion: false, armed: true)
        #expect(quiet == .send)

        // With an approval on screen it is held once, and the notice says what to do.
        let approval = D.decide(requestAtTyping: DraftRequestTags.unknownRequest, hasTag: true, current: "A", currentIsApproval: true,
                                answersQuestion: false, armed: true)
        #expect(approval == .holdRequestChanged(.reopened))
        #expect(approval.notice == "Check the request above, then press Return again.")
    }

    @Test func aDraftRemembersTheRequestItWasBegunUnder() {
        var tags = DraftRequestTags()
        let key = AgentDrafts.Key.thread("T")
        #expect(!tags.hasTag(for: key))
        tags.draftChanged(for: key, wasEmpty: true, isEmpty: false, current: nil)
        #expect(tags.hasTag(for: key) && tags.requestAtTyping(for: key) == nil)
        // More typing keeps the first request.
        tags.draftChanged(for: key, wasEmpty: false, isEmpty: false, current: "Q")
        #expect(tags.requestAtTyping(for: key) == nil)
        // After the notice, the next Return goes through.
        tags.acknowledge(for: key, current: "Q")
        #expect(tags.requestAtTyping(for: key) == "Q")
        // Emptying the draft forgets it, and another thread's draft is separate.
        tags.draftChanged(for: .thread("U"), wasEmpty: true, isEmpty: false, current: "Z")
        tags.draftChanged(for: key, wasEmpty: false, isEmpty: true, current: "Q")
        #expect(!tags.hasTag(for: key) && tags.requestAtTyping(for: .thread("U")) == "Z")
        tags.clear(for: .thread("U"))
        #expect(tags == DraftRequestTags())
    }

    @Test func theWaitIsAOneShotNotATimer() async throws {
        let timer = OneShotTimer()
        final class Count: @unchecked Sendable { var n = 0; var drained = 0 } // only touched on the main queue
        let count = Count()
        // Both the timer and these checks run on the main queue, which runs asyncAfter blocks in deadline order. So once
        // a block scheduled for later has run, anything due earlier that was going to fire has fired: no guessing how
        // long a busy runner takes. The 20 s limits only matter if something is broken.
        func drainMainQueue(after seconds: TimeInterval) async throws {
            let target = await MainActor.run { count.drained + 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { count.drained += 1 }
            try await waitFor { count.drained >= target }
        }
        func waitFor(_ condition: @escaping @MainActor () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(20)
            while await !MainActor.run(body: condition) && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        }

        await MainActor.run {
            timer.schedule(after: 0.05) { count.n += 1 }
            timer.schedule(after: 0.05) { count.n += 10 } // replaces the first
        }
        try await waitFor { count.n != 0 }
        try await drainMainQueue(after: 0.1) // a replaced timer must not fire late
        #expect(await MainActor.run { count.n } == 10)
        await MainActor.run {
            timer.schedule(after: 0.05) { count.n += 100 }
            timer.cancel()
        }
        try await drainMainQueue(after: 0.1) // nor a cancelled one
        #expect(await MainActor.run { count.n } == 10)
    }
}
