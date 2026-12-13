import Foundation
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

    @Test func theServiceIgnoresAnApprovalThatIsNoLongerCurrent() {
        let agents = AgentsService()
        agents.overrideCLI("/usr/bin/true")
        // Nothing pending (the request was answered or replaced): the click is refused before anything is sent.
        let stale = AgentsService.PendingRequest(id: "gone", threadID: "t1", kind: .approval(
            requestKind: "command", prompt: "rm -rf build", reason: nil, options: AgentsService.PendingRequest.defaultApprovalOptions))
        var results: [Bool] = []
        agents.respond(to: stale, decision: "accept") { results.append($0) }
        #expect(results == [false])
        #expect(agents.responding == nil && agents.lastError == nil)
    }

    @Test func aStartedThreadOnlyMovesTheSelectionWhenNothingChanged() {
        func selects(epoch: Int = 1, A: String? = "A", now: String? = "A", follow: Bool = true) -> Bool {
            AgentsService.selectsStartedThread(epochAtStart: 1, epochNow: epoch, selectedAtStart: A, selectedNow: now, mayFollow: follow)
        }
        #expect(selects())
        #expect(!selects(epoch: 2))
        #expect(!selects(now: "X")) // the person clicked another thread meanwhile
        #expect(!selects(now: nil))
        #expect(!selects(follow: false))
        #expect(selects(A: nil, now: nil))
    }

    @Test func aStartedThreadWaitsForAnOpenPanelToBeIdle() {
        typealias VM = NotchViewModel
        #expect(VM.startedThreadMayTakeSelection(isExpanded: false, composerFocused: true, draftActive: true))
        #expect(VM.startedThreadMayTakeSelection(isExpanded: true, composerFocused: false, draftActive: false))
        #expect(!VM.startedThreadMayTakeSelection(isExpanded: true, composerFocused: true, draftActive: false))
        #expect(!VM.startedThreadMayTakeSelection(isExpanded: true, composerFocused: false, draftActive: true))
    }

    @Test func aLinkNeverMovesAnOpenPanelToAnotherTab() {
        #expect(NotchViewModel.urlMayChangeTab(isExpanded: false))
        #expect(!NotchViewModel.urlMayChangeTab(isExpanded: true))
    }

    // MARK: Return

    @Test func returnWaitsWhenTheRequestChangedWhileTyping() {
        typealias D = DraftSubmitDecision
        // Typed with no request; a question appeared: hold, and say why.
        let appeared = D.decide(requestAtTyping: nil, hasTag: true, current: "Q", answersQuestion: true, armed: true)
        #expect(appeared == .holdRequestChanged(requestAppeared: true))
        #expect(appeared.notice?.contains("new request") == true)
        // Typed an answer to Q; it was handled elsewhere: don't send it as a message.
        let gone = D.decide(requestAtTyping: "Q", hasTag: true, current: nil, answersQuestion: false, armed: true)
        #expect(gone == .holdRequestChanged(requestAppeared: false))
        // Another request replaced it.
        #expect(D.decide(requestAtTyping: "Q1", hasTag: true, current: "Q2", answersQuestion: true, armed: true)
                == .holdRequestChanged(requestAppeared: true))
        // Plain cases still work.
        #expect(D.decide(requestAtTyping: nil, hasTag: true, current: nil, answersQuestion: false, armed: true) == .send)
        #expect(D.decide(requestAtTyping: "Q", hasTag: true, current: "Q", answersQuestion: true, armed: true) == .answer)
        #expect(D.decide(requestAtTyping: nil, hasTag: false, current: "Q", answersQuestion: false, armed: true) == .send)
        // Answering waits while the card has just appeared; a plain message doesn't.
        #expect(D.decide(requestAtTyping: "Q", hasTag: true, current: "Q", answersQuestion: true, armed: false) == .holdJustAppeared)
        #expect(D.decide(requestAtTyping: "Q", hasTag: true, current: "Q", answersQuestion: false, armed: false) == .send)
        #expect(D.holdJustAppeared.notice?.contains("!") == false)
        for held in [D.holdRequestChanged(requestAppeared: true), .holdRequestChanged(requestAppeared: false), .holdJustAppeared] {
            #expect(held.notice?.contains("!") == false)
        }
        #expect(D.send.notice == nil && D.answer.notice == nil)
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
        final class Count: @unchecked Sendable { var n = 0 }
        let count = Count()
        timer.schedule(after: 0.05) { count.n += 1 }
        timer.schedule(after: 0.05) { count.n += 10 } // replaces the first
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(count.n == 10)
        timer.schedule(after: 0.05) { count.n += 100 }
        timer.cancel()
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(count.n == 10)
    }
}
