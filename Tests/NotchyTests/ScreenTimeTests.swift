import Combine
import Foundation
import Testing
@testable import NotchIsland

/// Screen Time keeps a tally every 30 s while you use your Mac. Only what its tab shows should redraw anything.
@Suite("Screen Time", .serialized)
struct ScreenTimeTests {
    /// While you were active, every 30-second tally redrew Screen Time and, through the island, the closed notch, even
    /// though the tab shows whole minutes and the closed island shows no Screen Time at all.
    @Test @MainActor func screenTimeOnlyRedrawsWhenTheMinutesShownChange() {
        let tracker = ScreenTimeTracker()
        var changes = 0
        let sub = tracker.objectWillChange.sink { changes += 1 }
        defer { sub.cancel() }
        let now = Date()
        // Sweep two hours of 30-second checkpoints in one app: each one changes the shown time at most once a minute.
        var lastShown = tracker.shown
        var shownChanges = 0
        for _ in 0..<240 {
            tracker.record(30, app: "sample.notchy.editor", at: now)
            if tracker.shown != lastShown { shownChanges += 1; lastShown = tracker.shown }
        }
        #expect(tracker.total(for: now) == 7200)
        #expect(changes == shownChanges, "publishes exactly when what's shown changes")
        #expect(changes <= 121, "at most once a minute, not every 30 s (was \(changes))")
        // A few seconds more, still inside the same minute: nothing to redraw.
        let before = changes
        tracker.record(5, app: "sample.notchy.editor", at: now)
        #expect(changes == before)
    }

    /// The closed island never shows Screen Time, so a tally never redraws it. (Other services may redraw it meanwhile on
    /// a busy test runner, so this counts against the tallies: before, each one that changed the minutes redrew it.)
    @Test @MainActor func screenTimeNeverRedrawsTheClosedIsland() async {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        await drainMainQueue(after: 0) // what the island queued while starting up (services announce on the main queue)
        var redraws = 0
        let sub = vm.objectWillChange.sink { redraws += 1 }
        defer { sub.cancel() }
        let tallies = 100
        var announced = 0
        let counter = vm.screenTime.objectWillChange.sink { announced += 1 }
        defer { counter.cancel() }
        for _ in 0..<tallies { vm.screenTime.record(60, app: "sample.notchy.editor", at: Date()) }
        await drainMainQueue(after: 0)
        #expect(announced == tallies, "each tally changed the minutes shown")
        #expect(redraws < tallies, "the island redrew \(redraws) times for \(tallies) tallies")
    }
}
