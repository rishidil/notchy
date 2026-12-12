import Testing
@testable import NotchIsland

/// A click on empty space in the island must never jump to the tab of a pop-up that already went away.
@Suite("Island taps")
struct IslandTapTests {
    @Test func aGonePopupNoLongerDecidesTheTab() {
        // "Agent finished" pop-up showing: clicking it opens Agents.
        #expect(NotchViewModel.tabForTap(transientShowing: true, tabForTransient: .agents) == .agents)
        // It went away (timed out or dismissed): a click on the island stays on the current tab.
        #expect(NotchViewModel.tabForTap(transientShowing: false, tabForTransient: .agents) == nil)
        #expect(NotchViewModel.tabForTap(transientShowing: false, tabForTransient: nil) == nil)
    }
}
