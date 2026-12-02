import Testing
@testable import NotchIsland

@Suite("Keep Awake with Amphetamine")
struct KeepAwakeTests {
    @Test func indefiniteUsesZeroDurationAndZeroInterval() {
        // Amphetamine's dictionary: "For an infinite duration session, use 0 for duration, and 0 for interval."
        let script = SystemToggles.amphetamineStartScript(minutes: 0)
        #expect(script.contains("{duration:0, interval:0, displaySleepAllowed:false}"))
        #expect(!script.contains("interval:minutes"))
    }

    @Test func timedSessionsUseMinutes() {
        #expect(SystemToggles.amphetamineStartScript(minutes: 60)
            == #"tell application id "com.if.Amphetamine" to start new session with options {duration:60, interval:minutes, displaySleepAllowed:false}"#)
    }

    @Test func noLengthUsesAmphetaminesDefault() {
        #expect(SystemToggles.amphetamineStartScript(minutes: nil)
            == #"tell application id "com.if.Amphetamine" to start new session"#)
    }

    @Test func negativeMinutesNeverReachAmphetamine() {
        #expect(SystemToggles.amphetamineStartScript(minutes: -5).contains("duration:0, interval:0"))
    }
}
