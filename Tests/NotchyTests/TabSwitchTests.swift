import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// Switching tabs in the open island eases its height to the new tab's. The tab bar, slides, swipes and demo mode's
/// tab states all go through `NotchViewModel.selectTab`, so `scripts/motion-check.sh` (which plays demo states) sees
/// the same motion a click makes, and the motion log marks those changes `ease 0.150` for the analyzer.
/// Serialized: the tests share `MotionLog`'s ease marker.
@Suite("Tab switches", .serialized)
struct TabSwitchTests {
    @MainActor private static func openIsland() -> NotchViewModel {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        vm.hasNotch = true
        vm.notchSize = CGSize(width: 185, height: 32)
        DemoData.apply(state: "home", on: vm)
        return vm
    }

    /// Runs `body` with the ease marker recorded (the motion log itself stays off), starting from no marker.
    @MainActor private static func recordingEase(_ body: () -> Void) {
        MotionLog.recordsEaseForTests = true
        defer { MotionLog.recordsEaseForTests = false; _ = MotionLog.takePendingEase() }
        _ = MotionLog.takePendingEase()
        body()
    }

    @Test func switchingTabsInTheOpenIslandEasesAndAClosedOneDoesNot() {
        #expect(NotchViewModel.tabSwitchAnimation(expanded: true) == .easeInOut(duration: NotchViewModel.tabSwitchDuration))
        #expect(NotchViewModel.tabSwitchDuration == 0.15)
        #expect(NotchViewModel.tabSwitchAnimation(expanded: false) == nil)
    }

    /// The motion check flagged a 90 pt jump on every Home ↔ AI switch: demo mode set the tab with no animation while
    /// a click eases it. A demo tab state in the open island now eases, exactly as a click or swipe does.
    @MainActor @Test func demoTabSwitchesAnimateLikeAClick() {
        Self.recordingEase {
            let vm = Self.openIsland()
            #expect(vm.isExpanded && vm.tab == .home)
            _ = MotionLog.takePendingEase()

            DemoData.apply(state: "tab-claude", on: vm)
            #expect(vm.isExpanded && vm.tab == .claude)
            #expect(MotionLog.takePendingEase() == NotchViewModel.tabSwitchDuration, "the demo switch didn't ease")

            vm.selectTab(.home) // the tab bar and slides
            #expect(vm.tab == .home && MotionLog.takePendingEase() == NotchViewModel.tabSwitchDuration)

            vm.swipeTabs(.left) // a two-finger swipe
            #expect(vm.tab != .home && MotionLog.takePendingEase() == NotchViewModel.tabSwitchDuration)

            vm.selectTab(vm.tab) // the same tab: nothing moves, nothing marked
            #expect(MotionLog.takePendingEase() == nil)

            vm.collapse()
            vm.selectTab(.home) // closed: set straight away (opening springs to it), nothing marked
            #expect(vm.tab == .home && MotionLog.takePendingEase() == nil)
        }
    }

    /// With a Dynamic Island the island's spring resizes it on a tab switch, so the log must not say it eased.
    @MainActor @Test func aDynamicIslandTabSwitchIsNotMarkedEased() {
        Self.recordingEase {
            let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
            DemoData.apply(to: vm)
            vm.hasNotch = true
            vm.notchSize = CGSize(width: 185, height: 38)
            DemoData.apply(state: "home", on: vm)
            _ = MotionLog.takePendingEase()
            #expect(vm.isExpanded)
            DemoData.apply(state: "tab-claude", on: vm)
            #expect(vm.tab == .claude && MotionLog.takePendingEase() == nil)
            vm.selectTab(.home)
            #expect(vm.tab == .home && MotionLog.takePendingEase() == nil)
        }
    }

    /// A marker no island line picked up must not make a later spring look eased to the analyzer.
    @MainActor @Test func aStaleEaseMarkerDoesNotMarkALaterSpring() {
        Self.recordingEase {
            MotionLog.easeNextChange(duration: 0.15)
            #expect(MotionLog.takePendingEase(now: Date().addingTimeInterval(MotionLog.easeMarkerLifetime + 0.2)) == nil)
            MotionLog.easeNextChange(duration: 0.15)
            #expect(MotionLog.takePendingEase() == 0.15)
            #expect(MotionLog.takePendingEase() == nil, "a marker is used once")
        }
    }

    /// The island line `scripts/motion-analyze.py` parses: `<time> island x y w h` then key-value pairs, with the
    /// shape's radii and (for an eased change) its length as numbers.
    @MainActor @Test func theMotionLogIslandLineCarriesTheShapeAndTheEase() throws {
        let vm = Self.openIsland()
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let plain = MotionLog.islandLine(vm, screen: screen)
        #expect(!plain.contains("ease"))
        let line = "1000.0000 " + plain + MotionLog.easeSuffix(0.15)
        let p = line.split(separator: " ").map(String.init)
        #expect(p[1] == "island")
        let rect = p[2..<6].compactMap(Double.init)
        #expect(rect.count == 4)
        let rest = Array(p[6...])
        #expect(rest.count % 2 == 0, "key-value pairs: \(rest)")
        var kv: [String: String] = [:]
        for i in stride(from: 0, to: rest.count - 1, by: 2) { kv[rest[i]] = rest[i + 1] }
        #expect(kv["visible"] == "1" && kv["expanded"] == "1")
        #expect(kv["tab"] == "home")
        let rtop = try #require(kv["rtop"].flatMap(Double.init))
        let rbottom = try #require(kv["rbottom"].flatMap(Double.init))
        #expect(rtop == Double(vm.topRadius) && rtop == 14)
        #expect(rbottom == Double(vm.bottomRadius) && rbottom == 26)
        #expect(kv["ease"].flatMap(Double.init) == 0.15)
        // The logged width is the shape's frame: the body plus a shoulder each side.
        #expect(abs(rect[2] - Double(vm.expandedSize.width + 2 * vm.topRadius)) < 0.1)
    }

    /// The eased tab switch has one home: nothing else animates a tab change with its own copy of the ease.
    @Test func noOtherCodeAnimatesATabSwitchWithItsOwnEase() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/NotchIsland")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        for file in files {
            for line in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            where line.contains("withAnimation(.easeInOut(duration: 0.15))") {
                #expect(!line.contains("tab ="), "\(file.lastPathComponent): use selectTab instead: \(line)")
            }
        }
    }
}
