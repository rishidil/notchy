import Foundation
import Testing
@testable import NotchIsland

/// AI inheritance when an activity is ticked, a link's notice never displacing a pop-up, a late failed start, and a send
/// whose outcome Notchy can't confirm.
@Suite("Review round 5", .serialized)
struct ReviewRoundFiveTests {
    // MARK: AI keeps following Large

    private let largeWithAI = Set(NotchTab.defaultTabs).union([.claude, .sports])
    private var largeNoAI: Set<NotchTab> { largeWithAI.subtracting([.claude]) }

    @Test func tickingAnActivityWhoseTabIsAlreadyThereKeepsFollowingLarge() {
        var config = MinimalConfig()
        // Large has AI and Sports, so Medium starts with both.
        #expect(config.tabs(for: .medium, largeTabs: largeWithAI).contains(.sports))
        let before = config
        config.set(.sports, on: true, for: .medium, largeTabs: largeWithAI)
        // The tab list was not saved, so turning AI off at Large still turns it off at Medium.
        #expect(!config.tabs(for: .medium, largeTabs: largeNoAI).contains(.claude))
        #expect(config.tabs(for: .medium, largeTabs: largeNoAI).contains(.sports))
        // Only the activity changed.
        #expect(config.activities(for: .medium).contains(.sports) && !before.activities(for: .medium).contains(.sports))
    }

    @Test func aTabAlreadyOnOrAlreadyOffChangesNothingAndStaysOnTheStartingTabs() {
        var config = MinimalConfig()
        let start = config
        config.setTab(.home, on: true, for: .small, largeTabs: largeWithAI) // already there
        #expect(config == start)
        config.setTab(.weather, on: false, for: .small, largeTabs: largeWithAI) // not a Small tab at all
        #expect(config == start)
        config.set(.timer, on: true, for: .small, largeTabs: largeWithAI) // needs no tab
        #expect(config.tabs(for: .small, largeTabs: largeNoAI) == MinimalConfig.defaultTabs(for: .small, largeTabs: largeNoAI))
    }

    @Test func anActivityThatNeedsAMissingTabStillTurnsItOnAndThenKeepsItsOwnTabs() {
        var config = MinimalConfig()
        let large = largeWithAI.subtracting([.sports]) // Large has no Sports tab
        #expect(!config.tabs(for: .medium, largeTabs: large).contains(.sports))
        config.set(.sports, on: true, for: .medium, largeTabs: large)
        #expect(config.tabs(for: .medium, largeTabs: large).contains(.sports)) // automatic activation kept
    }

    @Test func aTabTheCustomisedSizeTurnedOffStillCountsAsChangingItsTabs() {
        var config = MinimalConfig()
        config.setTab(.claude, on: false, for: .medium, largeTabs: largeWithAI)
        #expect(!config.tabs(for: .medium, largeTabs: largeWithAI).contains(.claude))
        // Its own list now: Large's AI choice no longer reaches it.
        #expect(!config.tabs(for: .medium, largeTabs: largeWithAI).contains(.claude))
        config.setTab(.claude, on: true, for: .medium, largeTabs: largeWithAI)
        #expect(config.tabs(for: .medium, largeTabs: largeNoAI).contains(.claude))
    }

    // MARK: A link's notice never displaces a pop-up

    @Test func aLinkNoticeWaitsForAnyPopUpNotJustClickableOnes() {
        // A notification, a finished timer, "Path copied": none are clickable the same way, all must stay.
        #expect(NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: true, popUpShowing: true))
        #expect(!NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: true, popUpShowing: false))
        // Hold-to-talk is the person's own doing.
        #expect(!NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: false, popUpShowing: true))
    }

    // MARK: A late failed start

    @Test func aFailedStartOnlyPutsTextBackWhereItWasTyped() {
        func takes(session: Int, now: Int, composer: String?) -> Bool {
            AgentsTab.takesFailedText(key: .newThread("P"), sessionAtSubmit: session, sessionNow: now, composer: composer)
        }
        #expect(takes(session: 3, now: 3, composer: "P")) // same composer, none opened or closed since
        #expect(takes(session: 3, now: 3, composer: nil)) // the tab was rebuilt: kept in the project's saved draft
        #expect(takes(session: 3, now: 4, composer: nil)) // closed: kept in the project's saved draft
        #expect(takes(session: 3, now: 4, composer: "Q")) // another project's composer is open
        #expect(!takes(session: 3, now: 5, composer: "P")) // closed and reopened for the same project: that one is the person's
        #expect(AgentsTab.takesFailedText(key: .thread("T"), sessionAtSubmit: 1, sessionNow: 9, composer: "P")) // a thread's draft is its own
    }

    // MARK: Failures told apart

    @Test func aFailureIsClassifiedByHowTheCommandEnded() {
        typealias A = AgentsService
        #expect(A.delivery(of: .launchFailed, inputWritten: false) == .notSent)
        #expect(A.delivery(of: .exited(1), inputWritten: true) == .notSent) // a clear error exit
        #expect(A.delivery(of: .exited(0), inputWritten: true) == .delivered)
        #expect(A.delivery(of: .timedOut, inputWritten: true) == .unconfirmed)
        #expect(A.delivery(of: .signaled(9), inputWritten: true) == .unconfirmed)
        #expect(A.delivery(of: .timedOut, inputWritten: false) == .notSent) // it never had the text
    }

    @Test func aTimedOutRunReportsAnUnknownOutcome() async {
        let dir = TempDir()
        let path = dir.url.appendingPathComponent("t3").path
        FileManager.default.createFile(atPath: path, contents: Data("#!/bin/bash\ncat > /dev/null\nsleep 5\n".utf8),
                                       attributes: [.posixPermissions: 0o755])
        let r = await offPool { AgentsService.runDetailed(path, ["thread", "send", "T", "-"], stdin: "hello", timeout: 0.3) }
        #expect(r.output == nil && r.exit == .timedOut && r.inputWritten)
        #expect(r.delivery == .unconfirmed)
        #expect(await offPool { AgentsService.runDetailed("/nonexistent/t3", [], stdin: "x") }.delivery == .notSent)
    }

    private func cli(_ dir: TempDir, _ body: String) -> String {
        let path = dir.url.appendingPathComponent("t3").path
        FileManager.default.createFile(atPath: path, contents: Data("#!/bin/bash\ncat > /dev/null\n\(body)\n".utf8),
                                       attributes: [.posixPermissions: 0o755])
        return path
    }

    @Test func aSendThatDiesAfterTakingTheTextSaysItCouldNotConfirm() async {
        let dir = TempDir()
        let agents = AgentsService()
        agents.overrideCLI(cli(dir, "kill -9 $$"))
        // Resume from the ordinary completion, one turn later (after `unconfirmed` would have run): a callback that never
        // comes fails the check below instead of leaving the test waiting forever.
        var ok = true, unknown = false
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            agents.send("hello", to: "T", completion: { result in
                ok = result
                DispatchQueue.main.async { cont.resume() }
            }, unconfirmed: { unknown = true })
        }
        #expect(!ok && unknown)
        #expect(agents.lastError == AgentsService.unconfirmedSendMessage)
    }

    @Test func aClearErrorExitIsNotSentAndNeverUnconfirmed() async {
        let dir = TempDir()
        let agents = AgentsService()
        agents.overrideCLI(cli(dir, "exit 1"))
        var unknown = false
        let ok = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            agents.send("hello", to: "T", completion: { cont.resume(returning: $0) }, unconfirmed: { unknown = true })
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(!ok && !unknown)
        #expect(agents.lastError == "Couldn't send. Open T3 Code, then try again.")
    }

    @Test func aThreadStartThatDiesAfterTakingTheTextSaysItCouldNotConfirm() async {
        let dir = TempDir()
        let agents = AgentsService()
        agents.overrideCLI(cli(dir, "kill -9 $$"))
        let project = AgentsService.Project(id: "P", title: "P", path: "/tmp/p")
        var ok = true, unknown = false
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            agents.startThread("do it", in: project, completion: { result in
                ok = result
                DispatchQueue.main.async { cont.resume() }
            }, unconfirmed: { unknown = true })
        }
        #expect(!ok && unknown)
        #expect(agents.lastError == AgentsService.unconfirmedStartMessage)
        #expect(AgentsService.unconfirmedStartMessage == "Notchy couldn't confirm the thread started. Check T3 Code before starting it again.")
        #expect(AgentsService.unconfirmedSendMessage.contains("Check the thread in T3 Code before sending it again."))
    }

    @Test func theNextReturnAfterAnUnconfirmedSendHoldsOnce() {
        let key = AgentDrafts.Key.thread("T")
        var held = UnconfirmedSends()
        let untouched = held.holdsReturn(for: key) // nothing unconfirmed: Return goes through
        #expect(!untouched)
        held.mark(key)
        #expect(held.isHolding(key) && !held.isHolding(.thread("other")))
        let first = held.holdsReturn(for: key) // held once…
        let second = held.holdsReturn(for: key) // …then it goes
        #expect(first && !second)
        held.mark(key)
        held.clear(key) // the draft was emptied
        let afterClear = held.holdsReturn(for: key)
        #expect(!afterClear)
        #expect(UnconfirmedSends.notice(for: .newThread("P")).contains("T3 Code"))
        #expect(UnconfirmedSends.notice(for: key).contains("thread"))
    }
}
