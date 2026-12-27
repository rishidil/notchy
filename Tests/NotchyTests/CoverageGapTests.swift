import AppKit
import Foundation
import Testing
@testable import NotchIsland

// Behaviors docs/test-coverage.md listed as uncovered: live lyrics, the Pomodoro cycle, the timer's countdown text and
// the update signature check. Each sweeps the whole range instead of one example.

@Suite("Live lyrics: LRC timing")
struct LyricsTimingTests {
    @Test func everyTimestampFormatLRCLIBSendsIsRead() {
        let lrc = """
        [ar:Neon Coast]
        [ti:Midnight Drive]
        [offset:+0]
        [00:01.50] First
        [00:03:25] Colon centiseconds
        [1:05] No fraction
        [00:10.00][00:20.00] Twice
        [00:30.123]
        not a lyric line
        """
        let lines = LyricsService.parse(lrc)
        #expect(lines.map(\.time) == [1.5, 3.25, 10, 20, 30.123, 65])
        #expect(lines.map(\.text) == ["First", "Colon centiseconds", "Twice", "Twice", "", "No fraction"])
        #expect(lines.map(\.id) == Array(0..<6)) // ids follow the sorted order, so rows don't jump
        #expect(LyricsService.parse("").isEmpty && LyricsService.parse("[ar:Only tags]\nplain words").isEmpty)
    }

    @Test func oddTextSurvivesParsing() {
        let texts = ["שלום עולם", "مرحبا", "🎶 la la 🎶", String(repeating: "long ", count: 200), "[not a time] words"]
        let lines = LyricsService.parse(texts.enumerated().map { "[00:\(String(format: "%02d", $0.offset)).00] \($0.element)" }
            .joined(separator: "\n"))
        #expect(lines.map(\.text) == texts.map { $0.trimmingCharacters(in: .whitespaces) })
    }

    /// At every moment of the song (every 50 ms), the line shown is the last one that has started, a quarter second
    /// early so it appears as it's sung; nothing before the first line.
    @Test func theLineShownIsAlwaysTheOneBeingSung() {
        let lyrics = LyricsService()
        lyrics.applyDemo() // lines at 60, 64, …, 88 s
        let starts = (0..<8).map { 60 + Double($0) * 4 }
        for step in 0...2000 {
            let position = Double(step) * 0.05
            let expected = starts.lastIndex { $0 <= position + 0.25 }
            #expect(lyrics.index(at: position) == expected, "at \(position) s")
            #expect(lyrics.line(at: position) == expected.map { lyrics.lines[$0].text })
        }
    }
}

@Suite("Timer and Pomodoro", .serialized)
@MainActor
struct TimerCycleTests {
    /// Through three full rounds: focus and short breaks alternate, and every Nth focus is followed by the long break,
    /// each phase as long as Settings → Features → Pomodoro says.
    @Test func pomodoroCyclesThroughFocusShortAndLongBreaks() {
        let timer = TimerService()
        defer { timer.cancel() }
        let cycles = max(1, timer.cyclesBeforeLongBreak)
        var changes: [PomodoroPhase] = []
        timer.onPhaseChange = { changes.append($0) }
        timer.startPomodoro()
        var expected: [PomodoroPhase] = []
        var focusDone = 0
        for _ in 0..<(cycles * 2 * 3) {
            let phase = timer.phase!
            let minutes = phase == .focus ? timer.focusMinutes : phase == .shortBreak ? timer.shortBreakMinutes : timer.longBreakMinutes
            #expect(timer.total == Double(minutes) * 60, "\(phase) lasts \(timer.total) s")
            #expect(timer.isRunning)
            if phase == .focus {
                focusDone += 1
                expected.append(focusDone % cycles == 0 ? .longBreak : .shortBreak)
            } else {
                expected.append(.focus)
            }
            timer.skipPhase()
            #expect(timer.completedFocus == focusDone)
        }
        #expect(changes == expected)
        timer.cancel()
        #expect(timer.phase == nil && !timer.isActive)
        timer.skipPhase() // nothing to skip
        #expect(timer.phase == nil && !timer.isActive)
    }

    @Test func pauseResumeAndAddMinuteKeepTheRemainingTime() {
        let timer = TimerService()
        defer { timer.cancel() }
        timer.start(seconds: 300)
        timer.pause()
        let paused = timer.remaining(at: Date().addingTimeInterval(1000)) // the clock doesn't run while paused
        #expect(paused > 290 && paused <= 300 && !timer.isRunning && timer.isActive)
        timer.addMinute()
        #expect(timer.remaining(at: Date()) == paused + 60 && timer.total == 360)
        timer.resume()
        #expect(timer.isRunning && abs(timer.remaining(at: Date()) - (paused + 60)) < 5)
        #expect(timer.progress(at: Date()) <= 1 && timer.progress(at: .distantFuture) == 0)
        timer.cancel()
        #expect(!timer.isActive && timer.remaining(at: Date()) == 0)
    }

    /// Every second up to two hours reads back as itself (rounded up, so 0.2 s left still shows 0:01, never 0:00 early).
    @Test func theCountdownTextIsRightForEverySecond() {
        for s in 0...7300 {
            for t in [Double(s), Double(s) - 0.8] where t >= 0 {
                let whole = Int(t.rounded(.up))
                let long = TimerService.format(t).split(separator: ":").map { Int($0)! }
                let seconds = long.count == 3 ? long[0] * 3600 + long[1] * 60 + long[2] : long[0] * 60 + long[1]
                #expect(seconds == whole, "\(t) s reads \(TimerService.format(t))")
                let short = TimerService.shortFormat(t)
                if whole >= 3600 {
                    #expect(short == "\(whole / 3600)h" + String(format: "%02d", (whole % 3600) / 60))
                } else {
                    #expect(short == TimerService.format(t))
                }
                #expect(short.count <= 5, "\(short) is too wide for the closed notch")
            }
        }
    }
}

@Suite("Updates: only a build signed like this app installs")
struct UpdateSignatureTests {
    /// The updater must refuse anything not signed with the same certificate as the running app (CLAUDE.md "Updates
    /// install only if signed like the running app"): an empty folder, a plain file, a missing path, and an app signed by
    /// someone else (Apple, here) are all refused.
    @Test func anythingNotSignedLikeThisAppIsRefused() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-update-\(UUID().uuidString)", isDirectory: true)
        let fakeApp = dir.appendingPathComponent("Notchy.app/Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeApp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("#!/bin/sh\necho hi\n".utf8).write(to: fakeApp.appendingPathComponent("Notchy"))
        let file = dir.appendingPathComponent("plain.txt")
        try Data("hello".utf8).write(to: file)
        var candidates = [dir.appendingPathComponent("Notchy.app"), file, dir, dir.appendingPathComponent("missing.app")]
        for apple in ["/System/Applications/Calculator.app", "/System/Applications/TextEdit.app"]
        where FileManager.default.fileExists(atPath: apple) {
            candidates.append(URL(fileURLWithPath: apple))
        }
        for url in candidates {
            #expect(!UpdateService.isSignedLikeMe(url), "\(url.path) would be installed")
        }
    }
}
