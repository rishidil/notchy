import Foundation
import Testing
@testable import NotchIsland

/// Draft tags after a failed send, held "needs you" alerts, the AI-off notice, Bluetooth polling and the starting tabs.
@Suite("Review round 4", .serialized)
struct ReviewRoundFourTests {
    typealias D = DraftSubmitDecision
    private let key = AgentDrafts.Key.thread("T")

    private func decide(_ tags: DraftRequestTags, current: String?, answersQuestion: Bool = true) -> D {
        D.decide(requestAtTyping: tags.requestAtTyping(for: key), hasTag: tags.hasTag(for: key), current: current,
                 answersQuestion: answersQuestion, armed: true)
    }

    // MARK: Draft tags after a failed send

    @Test func aFailedLastAnswerReturnsToQuestionOneAndTheNextReturnHolds() {
        let q1 = ApprovalArming.key(requestID: "R", questionID: "q1")
        let q2 = ApprovalArming.key(requestID: "R", questionID: "q2")
        var tags = DraftRequestTags()
        var drafts = AgentDrafts()
        // Typed while question 2 showed.
        tags.draftChanged(for: key, wasEmpty: true, isEmpty: false, current: q2)
        drafts.set("my answer", for: key)

        // Return: the text is taken and the answers go out; the send fails and the card is back on question 1.
        let text = drafts.take(for: key)!
        let before = tags.saved(for: key)
        tags.clear(for: key)
        let restored = drafts.restore(text, for: key)
        tags.restoreAfterFailure(before, for: key, textRestored: restored, current: q1)

        #expect(restored && drafts.text(for: key) == "my answer")
        let next = decide(tags, current: q1)
        #expect(next == .holdRequestChanged(.reopened)) // never recorded as question 1's answer
        #expect(next.notice == "Check the request above, then press Return again.")
        // After the person has looked, the next Return goes through.
        tags.acknowledge(for: key, current: q1)
        #expect(decide(tags, current: q1) == .answer)
    }

    @Test func aFailureThatLeavesTheSameQuestionShowingNeedsNoExtraHold() {
        let q2 = ApprovalArming.key(requestID: "R", questionID: "q2")
        var tags = DraftRequestTags()
        tags.draftChanged(for: key, wasEmpty: true, isEmpty: false, current: q2)
        let before = tags.saved(for: key)
        tags.clear(for: key)
        tags.restoreAfterFailure(before, for: key, textRestored: true, current: q2)
        #expect(tags.requestAtTyping(for: key) == q2)
        #expect(decide(tags, current: q2) == .answer)
    }

    @Test func aMessageThatFailsAfterAQuestionAppearedKeepsItsOriginalTag() {
        // Typed with nothing showing; Return sends it as a message. A pending read publishes question Q before the failure.
        let q = ApprovalArming.key(requestID: "R", questionID: "q1")
        var tags = DraftRequestTags()
        var drafts = AgentDrafts()
        tags.draftChanged(for: key, wasEmpty: true, isEmpty: false, current: nil)
        drafts.set("keep going", for: key)

        let text = drafts.take(for: key)!
        let before = tags.saved(for: key)
        tags.clear(for: key)
        let restored = drafts.restore(text, for: key)
        tags.restoreAfterFailure(before, for: key, textRestored: restored, current: q)

        // Tagged "nothing was showing", not "Q": the person is told a question appeared and must press Return again.
        #expect(tags.hasTag(for: key) && tags.requestAtTyping(for: key) == nil)
        #expect(decide(tags, current: q) == .holdRequestChanged(.question(takesText: true)))
    }

    @Test func newerTextKeepsItsOwnTagWhenTheOldTextCouldNotBeRestored() {
        let q = ApprovalArming.key(requestID: "R", questionID: "q1")
        var tags = DraftRequestTags()
        var drafts = AgentDrafts()
        tags.draftChanged(for: key, wasEmpty: true, isEmpty: false, current: nil)
        drafts.set("first", for: key)
        let text = drafts.take(for: key)!
        let before = tags.saved(for: key)
        tags.clear(for: key)

        // Meanwhile the person types something new, with question Q showing.
        tags.draftChanged(for: key, wasEmpty: true, isEmpty: false, current: q)
        drafts.set("second", for: key)

        let restored = drafts.restore(text, for: key)
        tags.restoreAfterFailure(before, for: key, textRestored: restored, current: q)
        #expect(!restored && drafts.text(for: key) == "second")
        #expect(tags.requestAtTyping(for: key) == q) // untouched: "second" was typed for Q
    }

    @Test func aDraftWithNoTagStaysWithoutOne() {
        var tags = DraftRequestTags()
        let before = tags.saved(for: key)
        tags.restoreAfterFailure(before, for: key, textRestored: true, current: "A")
        #expect(!tags.hasTag(for: key))
        tags.restoreAfterFailure(before, for: nil, textRestored: true, current: "A")
        #expect(tags == DraftRequestTags())
    }

    @Test func aRestoredDraftIsReportedAsRestored() {
        var drafts = AgentDrafts()
        let first = drafts.restore("a", for: key)
        #expect(first)
        let again = drafts.restore("b", for: key)
        let unkeyed = drafts.restore("c", for: nil)
        #expect(!again && !unkeyed)
        #expect(drafts.text(for: key) == "a")
    }

    // MARK: A start only closes its own composer

    @Test func anOldStartNeverClosesANewerComposer() {
        // The composer it started from is still open.
        #expect(AgentsTab.closesComposerAfterStart(ok: true, composer: "P", started: "P", sessionAtSubmit: 3, sessionNow: 3))
        // Failed starts leave it open (the text comes back).
        #expect(!AgentsTab.closesComposerAfterStart(ok: false, composer: "P", started: "P", sessionAtSubmit: 3, sessionNow: 3))
        // Closed and reopened for the same project meanwhile: the picks moved on, so the newer composer stays.
        #expect(!AgentsTab.closesComposerAfterStart(ok: true, composer: "P", started: "P", sessionAtSubmit: 3, sessionNow: 5))
        // Another project's composer, or none at all.
        #expect(!AgentsTab.closesComposerAfterStart(ok: true, composer: "Q", started: "P", sessionAtSubmit: 3, sessionNow: 3))
        #expect(!AgentsTab.closesComposerAfterStart(ok: true, composer: nil, started: "P", sessionAtSubmit: 3, sessionNow: 3))
    }

    // MARK: A plain message answers nothing

    @Test func aPlainMessageDoesNotCountAsAnsweringARequest() async {
        let agents = AgentsService()
        agents.overrideCLI("/usr/bin/true")
        nonisolated(unsafe) var handled: [String] = []
        agents.onUserResponded = { id, _ in handled.append(id) }
        let ok: Bool = await withCheckedContinuation { cont in
            agents.send("keep going", to: "chat", completion: { cont.resume(returning: $0) })
        }
        #expect(ok)
        #expect(handled.isEmpty) // a held alert for that thread stays until its request is answered
    }

    // MARK: Held "needs you" alerts

    @Test func oneThreadsAlertNeverOverwritesOrClearsAnother() {
        var held = HeldNeedsYouThreads()
        held.hold("B")                // B asked while the panel was open on A
        held.handled("A")             // A asks too, and is on screen: only A's own hold goes
        #expect(held.ids == ["B"])
        held.hold("C")
        held.handled(nil)
        #expect(held.ids == ["B", "C"])
        // Answering B clears B only.
        held.handled("B")
        #expect(held.ids == ["C"])
    }

    @Test func heldAlertsComeOutOldestFirstAndAreCapped() {
        var held = HeldNeedsYouThreads()
        for id in ["1", "2", "3", "4", "5", "6"] { held.hold(id) }
        #expect(held.ids == ["3", "4", "5", "6"]) // the oldest two let go
        held.hold("3")                            // asking again moves it to the back
        #expect(held.ids == ["4", "5", "6", "3"])
        let order = [held.takeFirst(), held.takeFirst(), held.takeFirst(), held.takeFirst()]
        #expect(order == ["4", "5", "6", "3"])
        let none = held.takeFirst()
        #expect(none == nil && held.isEmpty)
    }

    @Test func aHiddenAgentAlertDoesNotEndTheDrain() {
        #expect(NotchViewModel.agentAlertEndsDrain(.shown))
        #expect(!NotchViewModel.agentAlertEndsDrain(.hiddenBySize))
        #expect(!NotchViewModel.agentAlertEndsDrain(.ownedByAppleIsland))
    }

    // MARK: The AI-off notice and Ask links

    @Test func theAIOffNoticeOpensTheSettingsForTheSizeThatIsOnWhenClicked() {
        #expect(NotchViewModel.aiOffNoticeClick(aiOn: false, minimal: false) == .tabs)
        #expect(NotchViewModel.aiOffNoticeClick(aiOn: false, minimal: true) == .size)
        // AI is back on by the time of the click: nothing to open.
        #expect(NotchViewModel.aiOffNoticeClick(aiOn: true, minimal: false) == nil)
        #expect(NotchViewModel.aiOffNoticeClick(aiOn: true, minimal: true) == nil)
    }

    @Test func aWebsiteNeverTakesThePlaceOfARealNotice() {
        // A link's refusal waits while an update or agent alert is showing, and while the panel is open.
        #expect(NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: true, popUpShowing: true))
        #expect(NotchViewModel.aiOffNoticeWaits(isExpanded: true, fromLink: true, popUpShowing: false))
        #expect(!NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: true, popUpShowing: false))
        // Any pop-up counts, clickable or not (a notification, a finished timer, "Path copied").
        #expect(NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: true, popUpShowing: true))
        // Hold-to-talk is the person's own doing: it still shows over another pop-up.
        #expect(!NotchViewModel.aiOffNoticeWaits(isExpanded: false, fromLink: false, popUpShowing: true))
        #expect(NotchViewModel.aiOffNoticeWaits(isExpanded: true, fromLink: false, popUpShowing: false))
    }

    @Test func turningAIOffDropsAHeldQuestionButSwitchingSizesKeepsIt() {
        #expect(NotchViewModel.aiJustTurnedOff(was: true, now: false))
        #expect(!NotchViewModel.aiJustTurnedOff(was: true, now: true)) // sizes that both have AI
        #expect(!NotchViewModel.aiJustTurnedOff(was: false, now: false))
        #expect(!NotchViewModel.aiJustTurnedOff(was: false, now: true))
    }

    // MARK: Bluetooth

    @Test func theBatteryTimerOnlyRunsForTheBluetoothTab() {
        // Observing connections for "Devices connecting" alone: events only, no two-minute `ioreg`.
        #expect(!BluetoothService.runsBatteryTimer(isRunning: true, pollsBatteries: false))
        #expect(BluetoothService.runsBatteryTimer(isRunning: true, pollsBatteries: true))
        // Nothing runs while the service is off.
        #expect(!BluetoothService.runsBatteryTimer(isRunning: false, pollsBatteries: true))
        #expect(!BluetoothService.runsBatteryTimer(isRunning: false, pollsBatteries: false))
    }

    @Test func theBluetoothPermissionFollowsTheNotchsActualUse() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let settings = try String(contentsOf: root.appendingPathComponent("Sources/NotchIsland/SettingsView.swift"), encoding: .utf8)
        let permissions = try String(contentsOf: root.appendingPathComponent("Sources/NotchIsland/Permissions.swift"), encoding: .utf8)
        #expect(settings.contains("needed: vm.needsBluetooth"))
        #expect(settings.contains("tells you when one connects"))
        #expect(permissions.contains("vm.needsBluetooth && bluetooth == .missing"))
        #expect(!permissions.contains("vm.isTabEnabled(.bluetooth) && bluetooth"))
    }

    // MARK: Starting tabs follow Large for AI

    @Test func mediumAndSmallOnTheirStartingTabsDropAIWhenLargeHasItOff() {
        let largeWithoutAI: Set<NotchTab> = [.home, .calendar, .timer, .weather, .shelf]
        for size in [NotchSize.medium, .small] {
            #expect(!MinimalConfig.defaultTabs(for: size, largeTabs: largeWithoutAI).contains(.claude))
            #expect(MinimalConfig.defaultTabs(for: size, largeTabs: largeWithoutAI.union([.claude])).contains(.claude))
            // Large on its starting tabs (nothing said): AI is in.
            #expect(MinimalConfig.defaultTabs(for: size).contains(.claude))
            #expect(MinimalConfig.defaultTabs(for: size, largeTabs: Set(NotchTab.defaultTabs)).contains(.claude))
        }
        #expect(MinimalConfig.defaultTabs(for: .small, largeTabs: largeWithoutAI) == [.home, .calendar, .timer])
        // Agents and Sports still follow Large.
        let large = largeWithoutAI.union([.agents])
        #expect(MinimalConfig.defaultTabs(for: .small, largeTabs: large).contains(.agents))
    }

    @Test func holdToTalkStaysOffAtSizesWhoseTabsLeaveAIOut() {
        // The voice key and notchy://ask are allowed only where the AI tab is on (`isTabEnabled(.claude)`).
        let config = MinimalConfig()
        let off: Set<NotchTab> = [.home, .calendar, .timer]
        for size in [NotchSize.medium, .small] {
            #expect(!config.tabs(for: size, largeTabs: off).contains(.claude))
            #expect(config.tabs(for: size, largeTabs: off.union([.claude])).contains(.claude))
        }
    }

    @Test func aSizeYouCustomisedKeepsItsOwnTabs() {
        var config = MinimalConfig()
        let withAI: Set<NotchTab> = [.home, .claude, .calendar, .timer]
        // Changing something at Small saves its tabs (with AI, as it was).
        config.setTab(.timer, on: false, for: .small, largeTabs: withAI)
        #expect(config.tabs(for: .small, largeTabs: withAI).contains(.claude))
        // Turning AI off at Large later changes nothing for a size that has its own list.
        #expect(config.tabs(for: .small, largeTabs: [.home, .timer]).contains(.claude))
        // And one you turned AI off on yourself stays off while Large has it on.
        config.setTab(.claude, on: false, for: .small, largeTabs: withAI)
        #expect(!config.tabs(for: .small, largeTabs: withAI).contains(.claude))
    }
}
