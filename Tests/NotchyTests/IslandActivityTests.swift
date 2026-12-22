import Foundation
import Testing
@testable import NotchIsland

@Suite("Native Dynamic Island")
struct IslandActivityTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func priorityAndTimerUpdates() {
        let end = now.addingTimeInterval(120)
        func status(_ phase: PomodoroPhase?, _ end: Date?, _ paused: Double?, _ waiting: Int,
                    _ ai: StreamAccumulator.Activity? = .thinking, at date: Date? = nil) -> IslandStatus? {
            .current(phase: phase, end: end, paused: paused, ai: ai, running: 2, waiting: waiting, now: date ?? now)
        }
        #expect(status(nil, end, nil, 1) == .timer(.timer, end: end))
        #expect(status(.focus, end, nil, 1) == .timer(.focus, end: end))
        #expect(status(.focus, end, nil, 1, at: now.addingTimeInterval(60)) == .timer(.focus, end: end))
        #expect(status(.shortBreak, nil, 6.8, 1) == .paused(.shortBreak, seconds: 7))
        #expect(status(.longBreak, nil, 0, 1) == .paused(.longBreak, seconds: 0))
        #expect(status(nil, now, nil, 1) == .agents(running: 2, waiting: 1))
        #expect(status(nil, nil, nil, 0) == .ai(.thinking))
        #expect(status(nil, nil, nil, 0, nil) == .agents(running: 2, waiting: 0))
        #expect(status(nil, nil, .infinity, 0) == .ai(.thinking))
        #expect(status(nil, nil, 1e30, 0) == .ai(.thinking))
        #expect(IslandStatus.current(phase: nil, end: nil, paused: nil, ai: nil, running: 0, waiting: 0) == nil)
    }

    @Test func privacyAndWidgetRoundTrip() throws {
        let search = IslandStatus.current(phase: nil, end: nil, paused: nil, ai: .searching("private query"), running: 0, waiting: 0)
        let work = IslandStatus.current(phase: nil, end: nil, paused: nil, ai: .working("private file"), running: 0, waiting: 0)
        #expect(search == .ai(.searching))
        #expect(work == .ai(.working))
        let states: [IslandStatus] = [.ai(.writing), try #require(search), try #require(work), .timer(.timer, end: now),
                                      .paused(.focus, seconds: 2), .agents(running: 3, waiting: 1)]
        for state in states {
            let bytes = try JSONEncoder().encode(state)
            let payload = try #require(String(data: bytes, encoding: .utf8))
            #expect(!payload.contains("private"))
            #expect(try JSONDecoder().decode(IslandStatus.self, from: bytes) == state)
            let url = try #require(state.url)
            #expect(IslandStatus.destination(for: url) == state.destination)
            #expect(NotchTab(rawValue: state.destination.rawValue) != nil)
        }
    }

    @Test func linksOnlyNavigate() throws {
        for link in ["notchy://activity/timer?minutes=3", "notchy://activity/agents/approve", "notchy://activity/update",
                     "notchy://activity/claude#send", "notchy://other/activity/timer", "notchy://activity/%74imer",
                     "notchy://user@activity/timer", "https://activity/timer", "notchy://activity/"] {
            let url = try #require(URL(string: link))
            #expect(IslandStatus.destination(for: url) == nil)
        }
    }

    @MainActor
    private final class Publisher: IslandPublishing {
        enum Event: Equatable { case start(IslandStatus), update(IslandStatus), end }
        enum Rejection: Error { case background }
        var events: [Event] = []
        var reject = false
        var dismiss: (() -> Void)?
        var duringUpdate: (() -> Void)?
        var duringEnd: (() -> Void)?

        func start(_ status: IslandStatus, dismissed: @escaping () -> Void) throws {
            events.append(.start(status))
            if reject { throw Rejection.background }
            dismiss = dismissed
        }

        func update(_ status: IslandStatus) async {
            events.append(.update(status))
            duringUpdate?()
        }

        func end() async {
            events.append(.end)
            dismiss = nil
            duringEnd?()
        }
    }

    @Test @MainActor func oneActivityThroughChangesAndQuit() async {
        let publisher = Publisher()
        var visible: [IslandStatus.Destination?] = []
        let session = IslandActivitySession(publisher: publisher) { visible.append($0) }
        let timer = IslandStatus.timer(.focus, end: now)
        session.set(.ai(.thinking))
        session.set(timer)
        await session.settle()
        session.set(timer)
        await session.settle()
        session.set(.paused(.focus, seconds: 7))
        await session.settle()
        session.set(.ai(.writing))
        await session.settle()
        await session.stop()
        session.set(timer)
        await session.settle()
        #expect(publisher.events == [.start(timer), .update(.paused(.focus, seconds: 7)), .update(.ai(.writing)), .end])
        #expect(visible == [.timer, .claude, nil])
    }

    @Test @MainActor func cancellationAndRestartDuringUpdate() async {
        let publisher = Publisher()
        let session = IslandActivitySession(publisher: publisher) { _ in }
        let agents = IslandStatus.agents(running: 2, waiting: 1)
        session.set(.ai(.thinking))
        await session.settle()
        publisher.duringUpdate = { [weak session] in session?.set(nil) }
        publisher.duringEnd = { [weak session] in session?.set(agents) }
        session.set(.ai(.writing))
        await session.settle()
        #expect(publisher.events == [.start(.ai(.thinking)), .update(.ai(.writing)), .end, .start(agents)])
    }

    @Test @MainActor func failedStartDoesNotHideFallbackAndCanRecover() async {
        let publisher = Publisher()
        var visible: IslandStatus.Destination?
        let session = IslandActivitySession(publisher: publisher) { visible = $0 }
        publisher.reject = true
        session.set(.ai(.thinking))
        await session.settle()
        session.set(.ai(.searching))
        await session.settle()
        #expect(visible == nil)
        #expect(publisher.events == [.start(.ai(.thinking))])
        publisher.reject = false
        session.retry()
        await session.settle()
        #expect(visible == .claude)
        #expect(publisher.events.last == .start(.ai(.searching)))
    }

    @Test @MainActor func dismissalSurvivesPauseButNotANewTimer() async {
        let publisher = Publisher()
        let session = IslandActivitySession(publisher: publisher) { _ in }
        let first = UUID()
        let timer = IslandStatus.timer(.timer, end: now)
        session.set(timer, timerID: first)
        await session.settle()
        publisher.dismiss?()
        session.set(.paused(.timer, seconds: 120), timerID: first)
        await session.settle()
        #expect(publisher.events == [.start(timer)])
        session.set(timer, timerID: UUID())
        await session.settle()
        #expect(publisher.events == [.start(timer), .start(timer)])
    }

    @Test @MainActor func aDismissedTimerStaysDismissedWhenASizeHidesItAndBringsItBack() async {
        let publisher = Publisher()
        let session = IslandActivitySession(publisher: publisher) { _ in }
        let run = UUID()
        let timer = IslandStatus.timer(.timer, end: now)
        session.set(timer, timerID: run)
        await session.settle()
        publisher.dismiss?()
        session.set(nil, timerID: run)   // a size that hides timers
        await session.settle()
        session.set(timer, timerID: run) // back to a size that shows them: the same run
        await session.settle()
        #expect(publisher.events == [.start(timer)])
        session.set(timer, timerID: UUID()) // a new timer can publish
        await session.settle()
        #expect(publisher.events == [.start(timer), .start(timer)])
    }

    @Test @MainActor func restoringADismissedTimerStillEndsAnAgentsPublicationInBetween() async {
        let publisher = Publisher()
        var visible: IslandStatus.Destination?
        let session = IslandActivitySession(publisher: publisher) { visible = $0 }
        let run = UUID()
        let timer = IslandStatus.timer(.timer, end: now)
        let agents = IslandStatus.agents(running: 1, waiting: 0)
        session.set(timer, timerID: run)
        await session.settle()
        publisher.dismiss?()
        session.set(nil, timerID: run)
        session.set(agents)
        await session.settle()
        #expect(visible == .agents)
        session.set(timer, timerID: run) // the dismissed timer comes back while agents is still published
        await session.settle()
        #expect(publisher.events == [.start(timer), .start(agents), .end])
        #expect(visible == nil)
        session.set(timer, timerID: UUID())
        await session.settle()
        #expect(publisher.events.last == .start(timer))
    }

    @Test @MainActor func dismissingTheOldPublicationDuringARestartDoesNotDismissTheNewRun() async {
        let publisher = Publisher()
        let session = IslandActivitySession(publisher: publisher) { _ in }
        let first = UUID(), second = UUID()
        let old = IslandStatus.timer(.timer, end: now)
        let new = IslandStatus.timer(.timer, end: now.addingTimeInterval(60))
        session.set(old, timerID: first)
        await session.settle()
        publisher.duringUpdate = { [weak publisher] in publisher?.dismiss?() } // swiped while the restart is in flight
        session.set(new, timerID: second)
        await session.settle()
        #expect(publisher.events == [.start(old), .update(new), .start(new)]) // the new run still publishes
        publisher.duringUpdate = nil
        session.set(nil)
        session.set(old, timerID: first) // the swiped run stays dismissed, even after the new one goes away
        await session.settle()
        #expect(!publisher.events.dropFirst(3).contains(.start(old)))
    }

    @Test @MainActor func aNewRunWithTheSameContentTakesOverThePublicationBeforeItSettles() async {
        let publisher = Publisher()
        let session = IslandActivitySession(publisher: publisher) { _ in }
        let first = UUID(), second = UUID()
        let running = IslandStatus.timer(.timer, end: now)
        let paused = IslandStatus.paused(.timer, seconds: 60)
        session.set(running, timerID: first)
        await session.settle()
        // While the update to "paused" waits, a new run starts and pauses straight away: the same paused content.
        publisher.duringUpdate = { [weak session] in session?.set(paused, timerID: second) }
        session.set(paused, timerID: first)
        await session.settle()
        publisher.duringUpdate = nil
        #expect(publisher.events == [.start(running), .update(paused)])
        publisher.dismiss?() // swiped: the publication on screen now belongs to the new run, so it stays dismissed
        await session.settle()
        #expect(publisher.events == [.start(running), .update(paused)])
    }

    @Test @MainActor func aDismissalArrivingAfterASizeHidesTheTimerStillRemembersItsRun() async {
        let publisher = Publisher()
        let session = IslandActivitySession(publisher: publisher) { _ in }
        let run = UUID()
        let timer = IslandStatus.timer(.timer, end: now)
        let agents = IslandStatus.agents(running: 1, waiting: 0)
        session.set(timer, timerID: run)
        await session.settle()
        // A size hides the timer while an update is pending, and the old publication is dismissed in that window.
        publisher.duringUpdate = { [weak session, weak publisher] in
            session?.set(nil)
            publisher?.dismiss?()
        }
        session.set(agents)
        await session.settle()
        publisher.duringUpdate = nil
        session.set(timer, timerID: run) // back at a size that shows timers: the dismissed run must not return
        await session.settle()
        #expect(publisher.events == [.start(timer), .update(agents)])
        session.set(timer, timerID: UUID())
        await session.settle()
        #expect(publisher.events.last == .start(timer))
    }

    @Test @MainActor func dismissalRestoresLocalPanelUntilExplicitRequestOrNewTask() async {
        let publisher = Publisher()
        var visible: IslandStatus.Destination?
        let session = IslandActivitySession(publisher: publisher) { visible = $0 }
        session.set(.agents(running: 2, waiting: 0))
        await session.settle()
        publisher.dismiss?()
        session.set(.agents(running: 1, waiting: 1))
        session.retry()
        await session.settle()
        #expect(visible == nil)
        #expect(publisher.events.count == 1)
        session.retry(explicit: true)
        await session.settle()
        #expect(visible == .agents)
        publisher.dismiss?()
        session.set(nil)
        session.set(.agents(running: 1, waiting: 0))
        await session.settle()
        #expect(visible == .agents)
        #expect(publisher.events.count == 3)
    }
}
