import Foundation
import Testing
@testable import NotchIsland

/// The Pomodoro lengths: one range for the Timer tab and Settings.
@Suite("Pomodoro settings", .serialized)
struct PomodoroSettingsTests {
    static func scratch() -> (UserDefaults, String) {
        let name = "notchy.tests.pomodoro.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    /// The Timer tab's steppers went from 1 to 120 minutes for every phase, while Settings allowed focus 5–120, short
    /// break 1–30 and long break 5–60: the tab could set a 1-minute focus or a 2-hour break that Settings then showed
    /// out of range. Sweeps every setting, stepped down and up from every value, and saved values from outside.
    @Test func theTimerTabAndSettingsKeepTheSameRanges() {
        let expected: [PomodoroSetting: ClosedRange<Int>] = [.focus: 5...120, .shortBreak: 1...30, .longBreak: 5...60, .cycles: 2...8]
        for setting in PomodoroSetting.allCases {
            #expect(setting.range == expected[setting], "\(setting)")
            #expect(setting.range.contains(setting.defaultValue), "\(setting) default")
            for value in -10...200 {
                let down = setting.stepped(value, by: -1), up = setting.stepped(value, by: 1)
                #expect(setting.range.contains(down) && setting.range.contains(up), "\(setting) from \(value): \(down), \(up)")
            }
            #expect(setting.stepped(setting.range.lowerBound, by: -1) == setting.range.lowerBound)
            #expect(setting.stepped(setting.range.upperBound, by: 1) == setting.range.upperBound)
        }
    }

    /// Whoever sets a length (the tab, Settings, or a value saved by an older version), it stays within its range.
    @Test @MainActor func aPomodoroLengthOutsideItsRangeIsNeverKept() {
        let (defaults, name) = Self.scratch()
        defer { UserDefaults().removePersistentDomain(forName: name) }
        // Saved by an older Timer tab, which allowed 1–120 for each.
        defaults.set(1, forKey: "pomodoroFocus"); defaults.set(120, forKey: "pomodoroShort")
        defaults.set(120, forKey: "pomodoroLong"); defaults.set(50, forKey: "pomodoroCycles")
        let timer = TimerService(wakeCenter: NotificationCenter(), defaults: defaults)
        #expect(timer.focusMinutes == 5 && timer.shortBreakMinutes == 30 && timer.longBreakMinutes == 60
                && timer.cyclesBeforeLongBreak == 8)
        timer.focusMinutes = 1
        timer.shortBreakMinutes = 0
        timer.longBreakMinutes = 90
        #expect(timer.focusMinutes == 5 && timer.shortBreakMinutes == 1 && timer.longBreakMinutes == 60)
        #expect(defaults.integer(forKey: "pomodoroFocus") == 5 && defaults.integer(forKey: "pomodoroLong") == 60, "saved clamped")
        timer.focusMinutes = 50
        #expect(timer.focusMinutes == 50 && defaults.integer(forKey: "pomodoroFocus") == 50)
        // A fresh Mac: the defaults.
        let (empty, emptyName) = Self.scratch()
        defer { UserDefaults().removePersistentDomain(forName: emptyName) }
        let fresh = TimerService(wakeCenter: NotificationCenter(), defaults: empty)
        #expect(fresh.focusMinutes == 25 && fresh.shortBreakMinutes == 5 && fresh.longBreakMinutes == 15
                && fresh.cyclesBeforeLongBreak == 4)
    }
}
