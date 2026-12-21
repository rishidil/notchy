import SwiftUI
import Testing
@testable import NotchIsland

/// Switching tabs in the open island eases its height to the new tab's. The tab bar, slides, swipes and demo mode's
/// tab states all go through `NotchViewModel.selectTab`, so `scripts/motion-check.sh` (which plays demo states) sees
/// the same motion a click makes, instead of a one-frame snap that isn't there for anyone using Notchy.
@Suite("Tab switches")
struct TabSwitchTests {
    private static var sources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/NotchIsland")
    }

    @Test func switchingTabsInTheOpenIslandEasesAndAClosedOneDoesNot() {
        #expect(NotchViewModel.tabSwitchAnimation(expanded: true) == .easeInOut(duration: NotchViewModel.tabSwitchDuration))
        #expect(NotchViewModel.tabSwitchDuration == 0.15)
        #expect(NotchViewModel.tabSwitchAnimation(expanded: false) == nil)
    }

    /// The motion check flagged a 90 pt jump on every Home ↔ AI switch: demo mode set the tab with no animation while
    /// a click eases it. Every animated tab switch must go through `selectTab`, and demo states must never set the tab
    /// directly.
    @Test func demoTabSwitchesAnimateLikeAClick() throws {
        for name in ["DemoData.swift", "ExpandedViews.swift", "TrackpadGestures.swift"] {
            let text = try String(contentsOf: Self.sources.appendingPathComponent(name), encoding: .utf8)
            for line in text.components(separatedBy: "\n") where !line.contains("withAnimation(animation) { tab = t }") { // selectTab itself
                #expect(!(line.contains("withAnimation") && line.contains("tab =")),
                        "\(name): a tab switch animated on its own instead of with selectTab: \(line)")
                if name == "DemoData.swift" {
                    #expect(!line.contains("vm.tab = "), "\(name): a demo state sets the tab without selectTab: \(line)")
                }
            }
            #expect(text.contains("selectTab("), "\(name) doesn't switch tabs with selectTab")
        }
    }

    @MainActor @Test func aDemoTabStateSwitchesTheOpenIsland() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        DemoData.apply(state: "home", on: vm)
        #expect(vm.isExpanded && vm.tab == .home)
        DemoData.apply(state: "tab-claude", on: vm)
        #expect(vm.isExpanded && vm.tab == .claude)
        vm.collapse()
        vm.selectTab(.home) // closed: set straight away, and opening springs to it
        #expect(vm.tab == .home)
    }
}
