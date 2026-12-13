import Foundation
import Testing
@testable import NotchIsland

/// Review round seven: held "needs you" alerts per request, answers that wait for a response, typed answers that come
/// back, Small's timer restart, the agenda clock, the Calendar preview, and drops that lose their destination.
@Suite("Review round seven") struct ReviewRoundSevenTests {
    // MARK: Held alerts follow the requests that are left

    @Test func answeringOneRequestKeepsTheAlertWhileAnotherOnTheThreadWaits() {
        var held = HeldNeedsYouThreads()
        held.hold("T")
        held.hold("U")
        held.answered("T", othersStillPending: true)   // a second request on T still needs the person
        #expect(held.ids == ["U", "T"] || held.ids == ["T", "U"])
        #expect(held.ids.contains("T"))
        held.answered("T", othersStillPending: false)  // the last one is answered: its alert goes, U's stays
        #expect(held.ids == ["U"])
        held.answered(nil, othersStillPending: false)
        #expect(held.ids == ["U"])
    }

    @MainActor @Test func aNewThreadStillStartingCoversTheDetailItBuriesOnceTheTabIsRebuilt() {
        #expect(NotchViewModel.composerCoversDetail(showing: false, startPending: true))
        #expect(NotchViewModel.composerCoversDetail(showing: true, startPending: false))
        #expect(!NotchViewModel.composerCoversDetail(showing: false, startPending: false))
        // The detail is not "seen" while a pending start's composer covers it.
        let covered = NotchViewModel.composerCoversDetail(showing: false, startPending: true)
        #expect(!NotchViewModel.threadDetailVisible(isExpanded: true, tab: .agents, composerShowing: covered, selectedID: "A", thread: "A"))
    }

    // MARK: A background alert is not a pick

    @Test func aBackgroundAlertNeverMovesTheSelectionOfAThreadBeingStarted() {
        typealias VM = NotchViewModel
        #expect(VM.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: false))
        #expect(!VM.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: false, startPending: true))
        // Clicking the alert's own pop-up is the person choosing it.
        #expect(VM.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: true, namedByPopUp: true, startPending: true))
    }

    @MainActor @Test func selectingAWaitingThreadByItselfIsNotAPick() {
        let agents = AgentsService()
        let picks = agents.selectionPicks
        agents.selectWaiting("W")
        #expect(agents.selectedID == "W")
        #expect(agents.selectionPicks == picks)
        agents.pickThread("W") // a click is
        #expect(agents.selectionPicks == picks + 1)
    }

    // MARK: Answers wait for a response in flight

    @Test func anAnswerWaitsWhileAnyResponseIsOnItsWay() {
        #expect(AgentsTab.answerWaitsForResponse(answersQuestion: true, responding: "other-thread-request"))
        #expect(!AgentsTab.answerWaitsForResponse(answersQuestion: true, responding: nil))
        // A plain message isn't an answer.
        #expect(!AgentsTab.answerWaitsForResponse(answersQuestion: false, responding: "x"))
    }

    // MARK: Typed answers come back

    @Test func typedAnswersStayWithTheirRequestUntilTheSetGoesThrough() {
        let tag = DraftRequestTags().saved(for: .thread("T"))
        func entry(_ q: String, _ text: String) -> TypedAnswers.Entry { .init(questionID: q, key: .thread("T"), text: text, tag: tag) }
        var typed = TypedAnswers()
        typed.remember(entry("q1", "first"), for: "R")
        typed.remember(entry("q3", "third"), for: "R")
        typed.remember(entry("q1", "first, again"), for: "R") // one entry per question
        #expect(typed.entries.count == 2)
        // A failed set gives each answer back when its question shows, once.
        let first = typed.take(question: "q1", request: "R")
        let firstAgain = typed.take(question: "q1", request: "R")
        let wrongRequest = typed.take(question: "q3", request: "OTHER")
        let third = typed.take(question: "q3", request: "R")
        #expect(first?.text == "first, again")
        #expect(firstAgain == nil)
        #expect(wrongRequest == nil) // never for another request
        #expect(third?.text == "third")
        // Success clears what's left; a different request starts over.
        typed.remember(entry("q1", "x"), for: "R")
        typed.clear()
        #expect(typed.isEmpty)
        typed.remember(entry("q1", "x"), for: "R")
        typed.remember(entry("q1", "y"), for: "R2")
        #expect(typed.entries.map(\.text) == ["y"] && typed.requestID == "R2")
    }

    @Test func aGivenBackAnswerNeverOverwritesANewerDraft() {
        var drafts = AgentDrafts()
        drafts.set("typed since", for: .thread("T"))
        let restored = drafts.restore("first", for: .thread("T"))
        #expect(!restored)
        #expect(drafts.text(for: .thread("T")) == "typed since")
    }

    // MARK: Small's timer

    @Test func theTimerTabOffersRestartOnlyForATimeNoQuickTimeCovers() {
        let presets = [5, 10, 15, 25, 45]
        #expect(MinimalTimerTab.restartTitle(lastDuration: 120, presets: presets) == "Restart 2 min")
        #expect(MinimalTimerTab.restartTitle(lastDuration: 90, presets: presets) == "Restart 1 min 30 sec")
        #expect(MinimalTimerTab.restartTitle(lastDuration: 45, presets: presets) == "Restart 45 sec")
        #expect(MinimalTimerTab.restartTitle(lastDuration: 600, presets: presets) == nil) // the 10 min button does that
        #expect(MinimalTimerTab.restartTitle(lastDuration: 300, presets: presets) == nil)
        #expect(MinimalTimerTab.restartTitle(lastDuration: 0, presets: presets) == nil)
    }

    // MARK: The agenda

    private func event(_ id: String, start: TimeInterval, end: TimeInterval, now: Date) -> CalendarService.EventInfo {
        .init(id: id, title: id, start: now.addingTimeInterval(start), end: now.addingTimeInterval(end), isAllDay: false,
              color: nil, location: nil, meetingURL: nil)
    }

    @Test func anEventThatEndedNeverTakesARowFromTheNextOnes() throws {
        let now = Date()
        let agenda = [
            event("over", start: -3600, end: -60, now: now),     // ended since the last refresh
            event("now", start: -600, end: 600, now: now),
            event("b", start: 3600, end: 7200, now: now),
            event("c", start: 8000, end: 9000, now: now),
            event("d", start: 9500, end: 9900, now: now),
        ]
        let rows = MinimalAgendaTab.upcoming(agenda, now: now)
        #expect(rows.map(\.id) == ["now", "b", "c"])
        let first = try #require(rows.first) // an empty result fails here instead of crashing the test run
        #expect(EventFormat.relative(first, now: now).hasPrefix("Now"))
        #expect(MinimalAgendaTab.upcoming([agenda[0]], now: now).isEmpty) // nothing left: the empty state shows
    }

    // MARK: The Calendar preview

    @Test func theHomePreviewOpensTheCalendarOnlyWhereItIsATab() {
        typealias Row = NextEventRow
        #expect(Row.tapAction(authorized: true, calendarTabEnabled: true) == .openCalendar)
        #expect(Row.tapAction(authorized: true, calendarTabEnabled: false) == .nothing)
        // The permission prompt works either way.
        #expect(Row.tapAction(authorized: false, calendarTabEnabled: false) == .requestAccess)
        #expect(Row.tapAction(authorized: false, calendarTabEnabled: true) == .requestAccess)
    }

    // MARK: Drops that lose their destination

    @Test func anAcceptedDropThatLosesItsDestinationSaysSo() {
        typealias VM = NotchViewModel
        let ai = VM.droppedFilesNotice(.askClaude, aiOn: false, shelfOn: true)
        let shelf = VM.droppedFilesNotice(.shelf, aiOn: true, shelfOn: false)
        #expect(ai == "Ask AI is off at this size. Files not sent.")
        #expect(shelf == "Shelf is off at this size. Files not added.")
        for text in [ai, shelf].compactMap({ $0 }) { #expect(!text.contains("again")) } // nothing the person can retry
        #expect(VM.droppedFilesNotice(.askClaude, aiOn: true, shelfOn: false) == nil)
        #expect(VM.droppedFilesNotice(.copyPath, aiOn: false, shelfOn: false) == nil)
        for text in [ai, shelf].compactMap({ $0 }) { #expect(text.count <= 45 && !text.contains("!")) }
    }

    // MARK: Home's shortcut at Medium

    @Test func mediumHomeAlwaysGivesTheShortcutARowOfItsOwn() {
        // Five 34 pt switches and four 8 pt gaps are 202 pt: the whole right column once the left one is at its floor.
        let switches: CGFloat = 5 * 34 + 4 * 8
        #expect(MinimalLayout.homeRightColumnNeeds - 12 - 1 - 12 == switches)
        let pad = MinimalLayout.contentPadding(.medium).horizontal
        for width in stride(from: 460, through: 560, by: 4) + [480] {
            let content = CGFloat(width) - 2 * pad
            let right = content - MinimalLayout.homeLeftColumn(contentWidth: content) - 25
            #expect(right >= switches, "the switches always fit at \(width)")
            #expect(!MinimalLayout.homeShortcutFitsBeside(contentWidth: content), "no room beside them at \(width)")
        }
        // The panel grows by that row only when the shortcut shows, so nothing is clipped.
        let plain = MinimalLayout.bodyExtra(.medium, tab: .home, briefVisible: false, dropActions: false)
        let withRow = MinimalLayout.bodyExtra(.medium, tab: .home, briefVisible: false, dropActions: false, homeShortcutRow: true)
        #expect(withRow == plain + MinimalLayout.homeShortcutRowHeight)
        #expect(MinimalLayout.bodyExtra(.small, tab: .home, briefVisible: false, dropActions: false, homeShortcutRow: true)
                == MinimalLayout.bodyExtra(.small, tab: .home, briefVisible: false, dropActions: false)) // Small's column is wide enough
    }
}

/// A failed text waits in the service until its own draft is the one on screen.
@Suite("Failed text waits for its draft") struct FailedTextWaitsTests {
    private func parked(_ agents: AgentsService, _ key: AgentDrafts.Key, text: String, session: Int = 1, unconfirmed: Bool = false) {
        let attempt = agents.beginAttempt(for: key)
        agents.parkFailed(.init(key: key, text: text, tag: DraftRequestTags().saved(for: key), session: session, attempt: attempt))
        if unconfirmed { agents.markUnconfirmed(key, attempt: attempt) }
    }

    /// One appearance of the tab: its drafts are fresh (view state), it takes only what belongs to the key showing.
    @MainActor private func appear(_ agents: AgentsService, showing key: AgentDrafts.Key, composer: String?,
                                   drafts: inout AgentDrafts, unconfirmed: inout UnconfirmedSends) {
        var tags = DraftRequestTags()
        guard let failed = AgentsTab.failedTextToTake(visibleKey: key, entries: agents.failedTexts,
                                                      sessionNow: agents.composerSession, composer: composer) else { return }
        agents.discardFailed(failed.key)
        AgentsTab.apply(failed, drafts: &drafts, tags: &tags, unconfirmed: &unconfirmed, current: nil)
    }

    @MainActor @Test func aTextParkedForAComposerSurvivesAnotherThreadShowingFirst() {
        let agents = AgentsService()
        let composer = AgentDrafts.Key.newThread("P")
        parked(agents, composer, text: "start it", session: agents.composerSession, unconfirmed: true)

        // The tab appears showing thread X, then goes away: its drafts go with it.
        var drafts = AgentDrafts(), held = UnconfirmedSends()
        appear(agents, showing: .thread("X"), composer: nil, drafts: &drafts, unconfirmed: &held)
        #expect(drafts.text(for: composer) == "" && drafts.text(for: .thread("X")) == "")
        #expect(agents.failedTexts[composer]?.text == "start it") // still waiting in the service
        #expect(agents.failedTexts[composer]?.unconfirmed == true)

        // It appears again showing P's composer: the text and the unconfirmed hold are back.
        drafts = AgentDrafts(); held = UnconfirmedSends()
        appear(agents, showing: composer, composer: "P", drafts: &drafts, unconfirmed: &held)
        #expect(drafts.text(for: composer) == "start it")
        #expect(held.isHolding(composer))
        #expect(agents.failedTexts[composer] == nil)
    }

    @MainActor @Test func onlyTheEntryForTheShowingKeyIsTaken() {
        let agents = AgentsService()
        parked(agents, .thread("X"), text: "for x")
        parked(agents, .thread("Y"), text: "for y")
        let taken = AgentsTab.failedTextToTake(visibleKey: .thread("X"), entries: agents.failedTexts, sessionNow: 1, composer: nil)
        #expect(taken?.text == "for x")
        #expect(AgentsTab.failedTextToTake(visibleKey: nil, entries: agents.failedTexts, sessionNow: 1, composer: nil) == nil)
        #expect(AgentsTab.failedTextToTake(visibleKey: .thread("Z"), entries: agents.failedTexts, sessionNow: 1, composer: nil) == nil)
        #expect(agents.failedTexts.count == 2) // one entry per key
    }

    @MainActor @Test func aNewerDraftIsNeverOverwrittenAndTheHoldStaysOff() {
        let agents = AgentsService()
        let key = AgentDrafts.Key.thread("X")
        parked(agents, key, text: "old", unconfirmed: true)
        var drafts = AgentDrafts(), held = UnconfirmedSends()
        drafts.set("typed since", for: key)
        appear(agents, showing: key, composer: nil, drafts: &drafts, unconfirmed: &held)
        #expect(drafts.text(for: key) == "typed since")
        #expect(!held.isHolding(key)) // the hold belongs to the text that came back, not to the newer one
    }

    @MainActor @Test func theNewestAttemptWinsAndTheStoreStaysAtOneEntryPerKey() {
        let agents = AgentsService()
        let key = AgentDrafts.Key.thread("X")
        parked(agents, key, text: "first")
        parked(agents, key, text: "second")
        #expect(agents.failedTexts.count == 1)
        #expect(agents.failedTexts[key]?.text == "second")
    }
}
