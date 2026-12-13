import Foundation
import Testing
@testable import NotchIsland

/// Review round eight: a start that fails after its composer is gone, typed answers kept in the service, and giving a
/// typed answer back only once it is really back.
@Suite("Review round eight") struct ReviewRoundEightTests {
    private let composer = AgentDrafts.Key.newThread("P")

    private func entry(_ q: String, _ text: String, key: AgentDrafts.Key = .thread("T")) -> TypedAnswers.Entry {
        .init(questionID: q, key: key, text: text, tag: DraftRequestTags().saved(for: key))
    }

    // MARK: A start that fails after its composer is gone

    @Test func theOriginComposerIsOnScreenOnlyWhileNothingChangedSinceTheStart() {
        func onScreen(open: Bool = true, shows: Bool = true, composer c: String? = "P", session: Int = 3, now: Int = 3) -> Bool {
            AgentsTab.originComposerOnScreen(panelOpen: open, showsComposer: shows, composer: c, started: "P",
                                             sessionAtSubmit: session, sessionNow: now)
        }
        #expect(onScreen())
        #expect(!onScreen(open: false)) // the panel closed
        #expect(!onScreen(shows: false)) // another tab or thread is showing
        #expect(!onScreen(composer: nil)) // the composer is gone
        #expect(!onScreen(now: 4)) // closed or replaced since
    }

    @Test func aFailedStartAfterItsComposerWentWaitsForAnyComposerOfTheProject() {
        // Its own composer is still on screen: only that composer session takes it.
        #expect(!AgentsTab.takesFailedText(key: composer, sessionAtSubmit: 3, sessionNow: 5, composer: "P"))
        // The composer was gone: the project's saved draft takes it whichever composer shows next.
        #expect(AgentsTab.takesFailedText(key: composer, sessionAtSubmit: 3, sessionNow: 5, composer: "P", toProjectDraft: true))
        #expect(AgentsTab.takesFailedText(key: composer, sessionAtSubmit: 3, sessionNow: 3, composer: "P", toProjectDraft: true))
    }

    @MainActor @Test func aStartThatFailsAfterThePanelClosedComesBackWhenTheComposerIsReopened() {
        let agents = AgentsService()
        let session = agents.composerSession
        let attempt = agents.beginAttempt(for: composer)
        // The panel closed while "Starting…" showed; T3 Code then rejected the start (outcome unknown).
        agents.parkFailed(.init(key: composer, text: "start it", tag: DraftRequestTags().saved(for: composer), session: session,
                                attempt: attempt, toProjectDraft: !AgentsTab.originComposerOnScreen(
                                    panelOpen: false, showsComposer: false, composer: "P", started: "P",
                                    sessionAtSubmit: session, sessionNow: session)))
        agents.markUnconfirmed(composer, attempt: attempt)

        // The tab reappears on thread X: not its draft, so it waits.
        #expect(AgentsTab.failedTextToTake(visibleKey: .thread("X"), entries: agents.failedTexts,
                                           sessionNow: agents.composerSession, composer: nil) == nil)
        // The person opens P's composer (a new composer session): the text and its hold are back.
        agents.noteComposerChanged()
        var drafts = AgentDrafts(), tags = DraftRequestTags(), held = UnconfirmedSends()
        let taken = AgentsTab.failedTextToTake(visibleKey: composer, entries: agents.failedTexts,
                                               sessionNow: agents.composerSession, composer: "P")
        #expect(taken != nil)
        if let taken {
            agents.discardFailed(taken.key)
            AgentsTab.apply(taken, drafts: &drafts, tags: &tags, unconfirmed: &held, current: nil)
        }
        #expect(drafts.text(for: composer) == "start it")
        #expect(held.isHolding(composer))
        #expect(agents.failedTexts[composer] == nil)
    }

    @MainActor @Test func aProjectDraftEntryNeverOverwritesTypedTextAndTheNewestAttemptWins() {
        let agents = AgentsService()
        let tag = DraftRequestTags().saved(for: composer)
        let first = agents.beginAttempt(for: composer)
        agents.parkFailed(.init(key: composer, text: "old", tag: tag, session: 1, attempt: first, toProjectDraft: true))
        // A newer attempt began: the older failure is ignored and the waiting entry is replaced.
        let second = agents.beginAttempt(for: composer)
        agents.parkFailed(.init(key: composer, text: "old", tag: tag, session: 1, attempt: first, toProjectDraft: true))
        #expect(agents.failedTexts[composer] == nil)
        agents.parkFailed(.init(key: composer, text: "newest", tag: tag, session: 1, attempt: second, toProjectDraft: true))
        #expect(agents.failedTexts[composer]?.text == "newest")

        var drafts = AgentDrafts(), tags = DraftRequestTags(), held = UnconfirmedSends()
        drafts.set("typed since", for: composer)
        if let taken = AgentsTab.failedTextToTake(visibleKey: composer, entries: agents.failedTexts, sessionNow: 9, composer: "P") {
            AgentsTab.apply(taken, drafts: &drafts, tags: &tags, unconfirmed: &held, current: nil)
        }
        #expect(drafts.text(for: composer) == "typed since")
    }

    // MARK: Typed answers live in the service

    @MainActor @Test func typedAnswersSurviveTheTabAndClearOnSuccess() {
        let agents = AgentsService()
        agents.typedAnswers.remember(entry("q1", "first"), for: "R")
        agents.typedAnswers.remember(entry("q2", "second"), for: "R")
        // A rebuilt tab reads the same store.
        #expect(agents.typedAnswers.peek(question: "q2", request: "R")?.text == "second")
        #expect(agents.typedAnswers.peek(question: "q2", request: "OTHER") == nil)
        agents.typedAnswers.clear()
        #expect(agents.typedAnswers.isEmpty)
    }

    @Test func typedAnswersAreBoundedAndKeepOneRequestAtATime() {
        var typed = TypedAnswers()
        for i in 0..<(TypedAnswers.maxEntries + 8) { typed.remember(entry("q\(i)", "t\(i)"), for: "R") }
        #expect(typed.entries.count == TypedAnswers.maxEntries)
        #expect(typed.peek(question: "q0", request: "R") == nil) // the oldest went
        #expect(typed.peek(question: "q\(TypedAnswers.maxEntries + 7)", request: "R") != nil)
        typed.remember(entry("a", "other"), for: "R2")
        #expect(typed.entries.count == 1 && typed.requestID == "R2")
    }

    @Test func typedAnswersGoWhenTheirRequestIsGone() {
        var typed = TypedAnswers()
        typed.remember(entry("q1", "x"), for: "R")
        typed.prune(thread: "T", live: ["R"]) // still pending
        #expect(!typed.isEmpty)
        typed.prune(thread: "OTHER", live: []) // another thread's list says nothing about it
        #expect(!typed.isEmpty)
        typed.prune(thread: "T", live: ["R2"]) // the thread's list no longer has it
        #expect(typed.isEmpty && typed.requestID == nil)
    }

    // MARK: Giving a typed answer back

    @Test func aTypedAnswerIsTakenOnlyAfterItIsReallyBack() {
        var typed = TypedAnswers()
        var drafts = AgentDrafts(), tags = DraftRequestTags()
        typed.remember(entry("q1", "mine"), for: "R")

        // Typed since: the draft isn't empty, so nothing is overwritten and the entry stays.
        drafts.set("newer", for: .thread("T"))
        #expect(!AgentsTab.giveBackTypedAnswer(&typed, question: "q1", request: "R", visibleKey: .thread("T"),
                                               drafts: &drafts, tags: &tags, current: "R"))
        #expect(drafts.text(for: .thread("T")) == "newer")
        #expect(typed.peek(question: "q1", request: "R") != nil)

        // Another draft is showing: not its text, and the entry stays too.
        var other = AgentDrafts()
        #expect(!AgentsTab.giveBackTypedAnswer(&typed, question: "q1", request: "R", visibleKey: .thread("Z"),
                                               drafts: &other, tags: &tags, current: "R"))
        #expect(other.text(for: .thread("Z")) == "" && typed.peek(question: "q1", request: "R") != nil)

        // The draft is empty again: it comes back, once.
        drafts = AgentDrafts()
        #expect(AgentsTab.giveBackTypedAnswer(&typed, question: "q1", request: "R", visibleKey: .thread("T"),
                                              drafts: &drafts, tags: &tags, current: "R"))
        #expect(drafts.text(for: .thread("T")) == "mine")
        #expect(typed.peek(question: "q1", request: "R") == nil)
    }

    @Test func aFailedSetShowsTheFirstQuestionOnceSoEachAnswerLandsUnderItsOwn() {
        // After a failure the collected answers are cleared in one step: the question on screen goes straight to q1.
        var typed = TypedAnswers()
        var drafts = AgentDrafts(), tags = DraftRequestTags()
        typed.remember(entry("q1", "one"), for: "R")
        typed.remember(entry("q2", "two"), for: "R")
        // q1 is the question showing: only its text comes back, q2's waits for q2.
        #expect(AgentsTab.giveBackTypedAnswer(&typed, question: "q1", request: "R", visibleKey: .thread("T"),
                                              drafts: &drafts, tags: &tags, current: "R"))
        #expect(drafts.text(for: .thread("T")) == "one")
        #expect(typed.peek(question: "q2", request: "R")?.text == "two")
    }
}
