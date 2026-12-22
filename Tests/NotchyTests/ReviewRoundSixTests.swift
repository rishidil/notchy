import Foundation
import Testing
@testable import NotchIsland

/// Review round six: text that comes back after a failure outlives the tab, errors stay with their request, the size
/// math behind Medium's tab row and Home, hover and drops, and the T3 command runner.
@Suite("Review round six") struct ReviewRoundSixTests {
    // MARK: Failed text kept by the service

    @MainActor @Test func aFailedTextIsKeptByTheServiceForTheTabToTake() {
        let agents = AgentsService()
        let key = AgentDrafts.Key.newThread("P")
        let tag = DraftRequestTags().saved(for: key)
        let attempt = agents.beginAttempt(for: key)
        agents.parkFailed(.init(key: key, text: "do it", tag: tag, session: 2, attempt: attempt))
        #expect(agents.failedTexts[key]?.text == "do it" && agents.failedTexts[key]?.unconfirmed == false)
        agents.markUnconfirmed(key, attempt: attempt)
        #expect(agents.failedTexts[key]?.unconfirmed == true)
        agents.discardFailed(key)
        #expect(agents.failedTexts[key] == nil)
    }

    @MainActor @Test func anOlderFailureNeverTakesTheDraftFromANewerAttempt() {
        let agents = AgentsService()
        let key = AgentDrafts.Key.newThread("P")
        let tag = DraftRequestTags().saved(for: key)
        let first = agents.beginAttempt(for: key)
        let second = agents.beginAttempt(for: key) // submitted again for the same project
        agents.parkFailed(.init(key: key, text: "older", tag: tag, session: 1, attempt: first))
        #expect(agents.failedTexts[key] == nil) // the older failure is ignored
        agents.markUnconfirmed(key, attempt: first)
        #expect(agents.failedTexts[key] == nil)
        agents.parkFailed(.init(key: key, text: "newer", tag: tag, session: 2, attempt: second))
        #expect(agents.failedTexts[key]?.text == "newer") // the newer one still recovers
    }

    @MainActor @Test func aNewAttemptReplacesAFailedTextStillWaiting() {
        let agents = AgentsService()
        let key = AgentDrafts.Key.thread("T")
        let tag = DraftRequestTags().saved(for: key)
        let first = agents.beginAttempt(for: key)
        agents.parkFailed(.init(key: key, text: "old", tag: tag, session: 1, attempt: first))
        _ = agents.beginAttempt(for: key)
        #expect(agents.failedTexts[key] == nil)
        // Other drafts are untouched.
        let other = AgentDrafts.Key.thread("U")
        let o = agents.beginAttempt(for: other)
        agents.parkFailed(.init(key: other, text: "x", tag: tag, session: 1, attempt: o))
        _ = agents.beginAttempt(for: key)
        #expect(agents.failedTexts[other]?.text == "x")
    }

    @MainActor @Test func onlyOpeningOrClosingAComposerChangesTheComposerSession() {
        let agents = AgentsService()
        let session = agents.composerSession
        agents.pickThread("A") // e.g. a pop-up tapped while a thread is starting
        agents.notePicked()
        #expect(agents.composerSession == session)
        agents.noteComposerChanged()
        #expect(agents.composerSession == session + 1)
    }

    @Test func aPopUpTapDuringAStartKeepsTheTextOfTheSameComposer() {
        // The tap picks a thread (a pick, not a composer change): the failed text still goes back to the same composer.
        #expect(AgentsTab.takesFailedText(key: .newThread("P"), sessionAtSubmit: 4, sessionNow: 4, composer: "P"))
        #expect(AgentsTab.closesComposerAfterStart(ok: true, composer: "P", started: "P", sessionAtSubmit: 4, sessionNow: 4))
    }

    // MARK: Errors stay with their request

    @Test func anErrorShowsOnlyUnderTheRequestItWasFor() {
        let failure = (requestID: "A", text: "Couldn't answer")
        #expect(PendingCard.visibleError(failure, for: "A") == "Couldn't answer")
        #expect(PendingCard.visibleError(failure, for: "B") == nil) // a late failure for A never shows under B
        #expect(PendingCard.visibleError(nil, for: "A") == nil)
    }

    // MARK: Small notifications

    @Test func smallSaysNotificationsShowTheAppIcon() {
        #expect(NotchActivityKind.notifications.detail(at: .small) == "The app's icon when a notification arrives")
        #expect(NotchActivityKind.notifications.detail(at: .medium) == "A short preview when a notification arrives")
        #expect(NotchActivityKind.timer.detail(at: .small) == NotchActivityKind.timer.detail)
    }

    // MARK: Medium's tab row and Home columns

    private let tabSlot: (Int) -> CGFloat = { MinimalLayout.headerTabWidth(.medium, tabCount: $0) + 2 }

    @Test func aWideNotchMovesMediumsTabsToTheirOwnRow() {
        // Eight tabs fit beside an ordinary notch…
        #expect(MinimalLayout.tabsBesideNotch(.medium, tabCount: 8, notchWidth: 185))
        // …but not beside a 240 pt gap: the battery and gear would run off the panel.
        #expect(!MinimalLayout.tabsBesideNotch(.medium, tabCount: 8, notchWidth: 240))
        #expect(MinimalLayout.panelWidth(.medium, tabCount: 8, notchWidth: 240) == 480)
        // Fewer tabs still fit beside it.
        #expect(MinimalLayout.tabsBesideNotch(.medium, tabCount: 4, notchWidth: 240))
    }

    @Test func whenMediumsTabsSitBesideTheNotchTheyAndTheControlsFitThePanel() {
        for notch in stride(from: CGFloat(140), through: 300, by: 5) {
            for count in 1...14 {
                let width = MinimalLayout.panelWidth(.medium, tabCount: count, notchWidth: notch)
                #expect(MinimalLayout.mediumWidthRange.contains(width), "\(count) tabs, notch \(notch): \(width)")
                guard MinimalLayout.tabsBesideNotch(.medium, tabCount: count, notchWidth: notch) else { continue }
                // Both sides of the notch hold their share: the left only tabs, the right tabs, the battery and the gear.
                let room = TabBarLayout.capacity(width: width, notchWidth: notch, slot: tabSlot(count),
                                                 trailingReserve: MinimalLayout.headerTrailingReserve(.medium))
                #expect(room.left + room.right >= count, "\(count) tabs, notch \(notch)")
            }
        }
    }

    @Test func aTabRowOfItsOwnAlwaysGetsTheStandardWidth() {
        // The panel's width and the height's extra tab row follow the same answer (`tabsBesideNotch`).
        for notch in [CGFloat(185), 215, 240, 280] {
            for count in 1...14 where !MinimalLayout.tabsBesideNotch(.medium, tabCount: count, notchWidth: notch) {
                #expect(MinimalLayout.panelWidth(.medium, tabCount: count, notchWidth: notch) == 480)
            }
        }
    }

    @Test func homesColumnsAlwaysLeaveTheSwitchesTheirRoom() {
        let pad = MinimalLayout.contentPadding(.medium).horizontal
        var panels: [CGFloat] = [480]
        for width in stride(from: 460, through: 560, by: 4) { panels.append(CGFloat(width)) }
        for panel in panels {
            let content = panel - 2 * pad
            let left = MinimalLayout.homeLeftColumn(contentWidth: content)
            #expect(MinimalLayout.homeLeftColumnRange.contains(left))
            let used: CGFloat = left + MinimalLayout.homeRightColumnNeeds
            #expect(used <= content, "panel \(panel)")
        }
        // Wide panels keep the current layout.
        #expect(MinimalLayout.homeLeftColumn(contentWidth: 524) == 224)
        // 5 switches of 34 with 8 between, plus the divider and its gaps, is what the right column needs.
        let switches: CGFloat = 5 * 34 + 4 * 8
        let dividerAndGaps: CGFloat = 12 + 1 + 12
        #expect(MinimalLayout.homeRightColumnNeeds == switches + dividerAndGaps)
    }

    // MARK: Hover, alerts and drops

    @Test func hoveringAPopUpOpensTheThreadItNamesEvenWhileAnotherNeedsYou() {
        // The pop-up is about B while A (selected) still needs attention.
        #expect(NotchViewModel.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: true, namedByPopUp: true))
        // Background events and opens without a pop-up target keep the guard.
        #expect(!NotchViewModel.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: true))
        #expect(!NotchViewModel.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: true, namedByPopUp: false))
        // An open panel never moves under the pointer.
        #expect(!NotchViewModel.selectsWaitingThread(isExpanded: true, composerFocused: false, selectedNeedsAttention: false, namedByPopUp: true))
    }

    @Test func aNewThreadComposerCoversTheThreadDetail() {
        typealias VM = NotchViewModel
        #expect(VM.threadDetailVisible(isExpanded: true, tab: .agents, composerShowing: false, selectedID: "A", thread: "A"))
        #expect(!VM.threadDetailVisible(isExpanded: true, tab: .agents, composerShowing: true, selectedID: "A", thread: "A"))
        #expect(!VM.threadDetailVisible(isExpanded: true, tab: .agents, composerShowing: false, selectedID: "B", thread: "A"))
        #expect(!VM.threadDetailVisible(isExpanded: true, tab: .home, composerShowing: false, selectedID: "A", thread: "A"))
        #expect(!VM.threadDetailVisible(isExpanded: false, tab: .agents, composerShowing: false, selectedID: "A", thread: "A"))
        #expect(!VM.threadDetailVisible(isExpanded: true, tab: .agents, composerShowing: false, selectedID: nil, thread: nil))
    }

    @Test func aDropFollowsTheTabsOfTheSizeThatIsOnWhenItsFilesLoaded() {
        typealias VM = NotchViewModel
        #expect(!VM.dropDestinationAvailable(.askClaude, aiOn: false, shelfOn: true))
        #expect(!VM.dropDestinationAvailable(.shelf, aiOn: true, shelfOn: false))
        #expect(VM.dropDestinationAvailable(.askClaude, aiOn: true, shelfOn: false)) // unchanged while enabled
        #expect(VM.dropDestinationAvailable(.shelf, aiOn: false, shelfOn: true))
        #expect(VM.dropDestinationAvailable(.copyPath, aiOn: false, shelfOn: false)) // needs no tab
    }

    @MainActor @Test func turningTheAIOffDropsAnAskPrefillNobodyTook() throws {
        // Reads none of the person's settings and starts no weather, location, Bluetooth or key tap.
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        try #require(vm.isTabEnabled(.claude) && !vm.minimal.size.isMinimal)
        let large = Set(NotchTab.defaultTabs)
        vm.minimal.setTab(.claude, on: false, for: .medium, largeTabs: large)
        vm.assistant.linkDraft = "Summarize my week"
        // A size that keeps the AI on: the question stays.
        vm.applyingSettingsChange { vm.minimal.size = .small }
        try #require(vm.isTabEnabled(.claude))
        #expect(vm.assistant.linkDraft == "Summarize my week")
        // A size without it: the question goes, and doesn't fill the composer after setup.
        vm.applyingSettingsChange { vm.minimal.size = .medium }
        #expect(!vm.isTabEnabled(.claude))
        #expect(vm.assistant.linkDraft == nil)
        vm.applyingSettingsChange { vm.minimal.size = .large }
    }

    // MARK: Talk key refusal

    @Test func theTalkKeyRefusalNeverReplacesAPopUpYouCanClick() {
        // Your own action shows it at once…
        #expect(!NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: false, popUpShowing: true))
        // …but not over a needs-you or update pop-up: it waits for the notch to be free.
        #expect(NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: false, popUpShowing: true, actionablePopUpShowing: true))
        #expect(!NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: false, popUpShowing: false, actionablePopUpShowing: false))
    }
}

/// Real child processes with real timers: kept apart and one at a time so they don't compete with each other.
@Suite("The T3 command runner", .serialized) struct CommandRunnerTests {
    private func script(_ dir: TempDir, _ body: String) -> String {
        let path = dir.url.appendingPathComponent("t3").path
        FileManager.default.createFile(atPath: path, contents: Data("#!/bin/bash\n\(body)\n".utf8), attributes: [.posixPermissions: 0o755])
        return path
    }

    @Test func aCommandThatNeverReadsItsInputStillTimesOut() async {
        let dir = TempDir()
        let path = script(dir, "exec sleep 600") // never reads stdin
        let big = String(repeating: "x", count: 1_000_000) // far more than a pipe holds
        let started = Date()
        let r = await offPool { AgentsService.runDetailed(path, ["thread", "send", "T", "-"], stdin: big, timeout: 0.4, grace: 0.4) }
        #expect(Date().timeIntervalSince(started) < 300) // not the 10 minutes it would sleep
        #expect(r.output == nil && r.exit == .timedOut)
        #expect(!r.inputWritten) // it never took the text, so it is not "maybe sent"
        #expect(r.delivery == .notSent)
    }

    @Test func aCommandThatIgnoresTheStopIsKilled() async {
        let dir = TempDir()
        let path = script(dir, "trap '' TERM\nexec sleep 600") // ignores the polite stop
        let started = Date()
        let r = await offPool { AgentsService.runDetailed(path, [], timeout: 0.3, grace: 0.3) }
        #expect(Date().timeIntervalSince(started) < 300) // not the 10 minutes it would sleep
        #expect(r.exit == .timedOut && r.output == nil)
    }

    @Test func aCommandThatAlreadyExitedIsNotReportedAsTimedOut() async {
        let dir = TempDir()
        // Exits at once with success, but a helper keeps the output open past the time limit. (The limit leaves bash time
        // to start on a busy test machine: only the helper, not the command, may outlast it.)
        let path = script(dir, "echo ok\n(sleep 3.5) &\nexit 0")
        let r = await offPool { AgentsService.runDetailed(path, [], timeout: 2, grace: 0.3) }
        #expect(r.exit == .exited(0))
        #expect(r.output.map { String(decoding: $0, as: UTF8.self) } == "ok\n")
        #expect(r.delivery == .delivered)
    }

    @Test func aCommandThatStopsReadingDoesNotKillTheApp() async {
        let dir = TempDir()
        let path = script(dir, "exit 1") // closes its input without reading it
        let big = String(repeating: "x", count: 1_000_000)
        let r = await offPool { AgentsService.runDetailed(path, [], stdin: big, timeout: 10) }
        #expect(r.exit == .exited(1) && r.delivery == .notSent) // and nothing raised SIGPIPE
    }

    @Test func aCommandThatTookAllTheTextThenTimedOutIsUnconfirmed() async {
        let dir = TempDir()
        let path = script(dir, "cat > /dev/null\nexec sleep 600")
        let r = await offPool { AgentsService.runDetailed(path, [], stdin: "hello", timeout: 0.5, grace: 0.3) }
        #expect(r.exit == .timedOut && r.inputWritten && r.delivery == .unconfirmed)
    }
}

/// Runs a blocking command on its own thread, so process tests never tie up Swift's small shared test thread pool (on a
/// 3-core CI runner that starved the streaming tests running alongside).
func offPool<T>(_ body: @escaping () -> T) async -> T {
    await withCheckedContinuation { c in Thread { c.resume(returning: body()) }.start() }
}
