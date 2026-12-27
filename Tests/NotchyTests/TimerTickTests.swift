import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// A paused timer shows a fixed time, so nothing about it may tick.
@Suite("Timer ticking", .serialized)
struct TimerTickTests {
    /// Whether a view, as built for the timer's current state, schedules a redraw: a `TimelineView` in it, or a
    /// `TimerClock` that's running (its body is one).
    static func ticks<V: View>(_ view: V) -> Bool {
        let tree = String(describing: view)
        return tree.contains("TimelineView<") || tree.contains("running: true")
    }

    /// The Timer tab redrew four times a second, and the closed island's timer once a second, while the timer was
    /// paused. Sweeps a plain timer and every Pomodoro phase, running and paused.
    @Test @MainActor func aPausedTimerNeverTicks() {
        let timer = TimerService(wakeCenter: NotificationCenter())
        timer.chime = {}
        defer { timer.cancel() }
        let starts: [(String, () -> Void)] = [
            ("timer", { timer.start(seconds: 300) }),
            ("focus", { timer.startPomodoro() }),
            ("break", { timer.startPomodoro(); timer.skipPhase() }),
        ]
        for (name, start) in starts {
            start()
            #expect(timer.isRunning, "[\(name)]")
            #expect(Self.ticks(TimerTab(timer: timer).body), "[\(name)] the tab counts down while it runs")
            #expect(Self.ticks(ClosedTimerTime(timer: timer, color: .orange).body), "[\(name)] so does the closed island")
            timer.pause()
            #expect(timer.isActive && !timer.isRunning, "[\(name)]")
            #expect(!Self.ticks(TimerTab(timer: timer).body), "[\(name)] the paused tab ticks")
            #expect(!Self.ticks(ClosedTimerTime(timer: timer, color: .orange).body), "[\(name)] the paused closed island ticks")
            timer.resume()
            #expect(Self.ticks(TimerTab(timer: timer).body), "[\(name)] ticks again once resumed")
            timer.cancel()
        }
        // The clock itself: a paused one is just its content; a running one is a TimelineView.
        #expect(String(describing: TimerClock(running: false, every: 1) { _ in Text("1:00") }.body).contains("falseContent(SwiftUI.Text"))
        #expect(String(describing: TimerClock(running: true, every: 1) { _ in Text("1:00") }.body).contains("trueContent(SwiftUI.TimelineView<"))
    }
}
