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

/// Settings → Features → Screen Time → Reset Screen Time History.
@Suite("Reset Screen Time History", .serialized)
struct ScreenTimeResetTests {
    static func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("notchy-screentime-\(UUID().uuidString).json")
    }

    /// Reset forgets every day (today, the week's bars, older days), starts counting from now, and writes that down at
    /// once, so it's still empty after a restart, whether Screen Time was on or off when you pressed it.
    @Test @MainActor func resetForgetsEveryDayAndStaysForgottenAfterARestart() throws {
        for running in [false, true] {
            let file = Self.tempFile()
            defer { try? FileManager.default.removeItem(at: file) }
            let tracker = ScreenTimeTracker(fileURL: file)
            if running { tracker.start() }
            defer { tracker.stop() }
            let now = Date()
            for day in 0..<20 {
                let date = Calendar.current.date(byAdding: .day, value: -day, to: now)!
                tracker.record(3600, app: "sample.notchy.editor", at: date)
                tracker.record(600, app: "sample.notchy.browser", at: date)
            }
            #expect(tracker.total(for: now) == 4200 && tracker.week.allSatisfy { $0.seconds > 0 })
            tracker.saveNow()

            let pressed = Date()
            tracker.reset()
            // While tracking, the app in front right now may have earned a moment since Reset: never a minute.
            #expect(tracker.usage().isEmpty && tracker.total(for: now) < 60, "[running \(running)]")
            #expect(tracker.week.allSatisfy { $0.seconds < 60 } && tracker.week.count == 7)
            #expect(tracker.shown.rows.isEmpty && tracker.shown.week.allSatisfy { $0 == 0 })
            let since = try #require(tracker.since)
            #expect(since >= pressed.addingTimeInterval(-1) && since <= Date())

            // A restart reads the file: still empty, and counting from when you pressed Reset.
            tracker.stop()
            let again = ScreenTimeTracker(fileURL: file)
            again.start()
            defer { again.stop() }
            #expect(again.total(for: now) < 60 && again.week.allSatisfy { $0.seconds < 60 }, "[running \(running)] came back")
            #expect(abs((again.since ?? .distantPast).timeIntervalSince(since)) < 1)
        }
    }

    /// Reset tells the Screen Time tab to redraw (it publishes only when what's shown changes), and new time after it
    /// counts from zero.
    @Test @MainActor func resetRedrawsTheTabAndCountsFromZero() {
        let file = Self.tempFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let tracker = ScreenTimeTracker(fileURL: file)
        tracker.record(7200, app: "sample.notchy.editor", at: Date())
        var changes = 0
        let sub = tracker.objectWillChange.sink { changes += 1 }
        defer { sub.cancel() }
        tracker.reset()
        #expect(changes >= 1)
        tracker.record(120, app: "sample.notchy.chat", at: Date())
        #expect(tracker.usage().map(\.bundleID) == ["sample.notchy.chat"] && tracker.total(for: Date()) == 120)
    }

    /// A test that made a tracker without a file of its own wrote over the person's real Screen Time history (a lock
    /// event saves). In a test run the default file is a temporary one, never the one in Application Support.
    @Test func testsNeverUseYourScreenTimeFile() {
        let real = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].path
        #expect(ScreenTimeTracker.isTestProcess(ProcessInfo.processInfo))
        #expect(!ScreenTimeTracker.defaultFileURL.path.hasPrefix(real), "\(ScreenTimeTracker.defaultFileURL.path)")
        #expect(ScreenTimeTracker.defaultFileURL.path.hasPrefix(FileManager.default.temporaryDirectory.path))
    }
}
