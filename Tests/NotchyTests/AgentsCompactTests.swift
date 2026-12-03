import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("Keep agents small while they work")
struct AgentsCompactTests {
    private let notch = CGSize(width: 185, height: 32)
    private let wide: CGFloat = 185 + 2 * 46

    @Test func compactAgentsStayAtTheNotchHeight() {
        // On (the default): a dot beside the notch, no drop-down, whether agents run or one needs you.
        let compact = NotchViewModel.agentsCollapsedSize(compact: true, notch: notch, wide: wide)
        #expect(compact == CGSize(width: wide, height: notch.height))
        // Off: today's line under the notch.
        let full = NotchViewModel.agentsCollapsedSize(compact: false, notch: notch, wide: wide)
        #expect(full == CGSize(width: max(wide, 340), height: notch.height + 26))
    }

    @Test func needsYouMakesAShortPopUp() {
        let q = NotchViewModel.needsInputToast(question: true, title: "Migrate the users table")
        #expect(q.symbol == "questionmark.bubble.fill")
        #expect(q.text == "T3 has a question for you · Migrate the users table")
        let a = NotchViewModel.needsInputToast(question: false, title: "Upgrade to Postgres 17")
        #expect(a.symbol == "hand.raised.fill")
        #expect(a.text == "T3 is waiting for your approval · Upgrade to Postgres 17")
    }

    @Test func openingWhileAnAgentNeedsYouGoesToItsRequest() {
        let waiting = LiveActivity.agents(running: 1, waiting: 1)
        let running = LiveActivity.agents(running: 2, waiting: 0)
        let popUp = LiveActivity.toast(symbol: "hand.raised.fill", text: "T3 is waiting for your approval · X", tint: .orange)
        // Compact: the orange dot or its pop-up opens the Agents tab.
        #expect(NotchViewModel.opensAgentsOnOpen(compact: true, activity: waiting, transientTab: nil, attention: 1))
        #expect(NotchViewModel.opensAgentsOnOpen(compact: true, activity: popUp, transientTab: .agents, attention: 1))
        // Just running, another pop-up, or nothing waiting: open where you were.
        #expect(!NotchViewModel.opensAgentsOnOpen(compact: true, activity: running, transientTab: nil, attention: 0))
        #expect(!NotchViewModel.opensAgentsOnOpen(compact: true, activity: popUp, transientTab: .claude, attention: 1))
        // A "finished" pop-up for another thread doesn't open a waiting request.
        let finished = LiveActivity.toast(symbol: "checkmark.circle.fill", text: "Agent finished · Y", tint: .green)
        #expect(!NotchViewModel.opensAgentsOnOpen(compact: true, activity: finished, transientTab: .agents, attention: 1))
        #expect(!NotchViewModel.opensAgentsOnOpen(compact: true, activity: .music, transientTab: nil, attention: 1))
        #expect(!NotchViewModel.opensAgentsOnOpen(compact: true, activity: popUp, transientTab: .agents, attention: 0))
        // Off: opening the island works as it always has.
        #expect(!NotchViewModel.opensAgentsOnOpen(compact: false, activity: waiting, transientTab: nil, attention: 1))
    }
}
