import IOKit.pwr_mgt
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

/// A fake Keep Awake backend: Amphetamine installed or not, and scripts held until the test answers them, so any
/// callback order can be played.
final class FakeKeepAwake {
    var installed = false
    var running = true
    var scripts: [(source: String, done: ((Bool?) -> Void)?)] = []
    var created: [IOPMAssertionID] = []
    var released: [IOPMAssertionID] = []
    private var nextID: IOPMAssertionID = 41

    var backend: KeepAwakeBackend {
        KeepAwakeBackend(amphetamineInstalled: { [unowned self] in installed },
                         amphetamineRunning: { [unowned self] in running },
                         runScript: { [unowned self] source, done in scripts.append((source, done)) },
                         createAssertion: { [unowned self] in nextID += 1; created.append(nextID); return nextID },
                         releaseAssertion: { [unowned self] in released.append($0) })
    }

    /// Answers the oldest script still waiting.
    func answer(_ result: Bool?) { let s = scripts.removeFirst(); s.done?(result) }
}

@Suite("Keep Awake sessions", .serialized)
struct KeepAwakeSessionTests {
    /// A built-in session's end checked which backend was available then: with Amphetamine installed meanwhile, the
    /// end asked Amphetamine instead of releasing Notchy's own assertion, so Home could say Off while the Mac was still
    /// kept awake. The assertion Notchy holds is released by Notchy, at the end and on Stop.
    @Test @MainActor func theBuiltInAssertionIsReleasedWhenItsTimeRunsOutEvenWithAmphetamineInstalledSince() {
        for endsBy in ["time", "stop"] {
            let fake = FakeKeepAwake()
            let toggles = SystemToggles(backend: fake.backend)
            toggles.startKeepAwake(minutes: 30)
            let id = fake.created.last
            #expect(toggles.keepAwake && toggles.keepAwakeUntil != nil && id != nil)
            fake.installed = true // Amphetamine installed during the session
            let before = fake.scripts.count
            if endsBy == "time" { toggles.keepAwakeDurationEnded() } else { toggles.stopKeepAwake() }
            #expect(fake.released == [id!], "\(endsBy): Notchy's own assertion is released")
            #expect(!toggles.keepAwake && toggles.keepAwakeUntil == nil && toggles.assertionID == nil)
            #expect(fake.scripts.count == before, "\(endsBy): Amphetamine isn't asked about a session it didn't start")
        }
    }

    /// An Amphetamine read-back that started before a new session could land after it: its "not active" turned Keep
    /// Awake off and dropped the new session's time left, which the next read-back never brought back.
    @Test @MainActor func anEarlierReadBackNeverUndoesANewSession() {
        let fake = FakeKeepAwake()
        fake.installed = true
        let toggles = SystemToggles(backend: fake.backend) // its first read-back is waiting
        #expect(fake.scripts.count == 1)
        toggles.startKeepAwake(minutes: 45)
        let until = toggles.keepAwakeUntil
        #expect(toggles.keepAwake && until != nil)
        fake.answer(false) // the read-back from before the start: stale
        #expect(toggles.keepAwake && toggles.keepAwakeUntil == until, "the new session and its time left stay")
        fake.answer(true) // the start itself; it reads back again
        fake.answer(true)
        #expect(toggles.keepAwake && toggles.keepAwakeUntil == until)
        // A read-back asked after the session started still counts (a session ended from Amphetamine's own menu).
        toggles.refreshKeepAwake()
        fake.answer(false)
        #expect(!toggles.keepAwake && toggles.keepAwakeUntil == nil)
    }
}
