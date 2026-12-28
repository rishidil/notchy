import Foundation
import Testing
@testable import NotchIsland

/// Whether the person can be using the Mac, for pausing background work (Efficiency) and Screen Time.
@Suite("Awake, asleep and locked")
struct AwakeStateTests {
    typealias E = AwakeState.Event

    static func state(_ events: [E]) -> AwakeState {
        var s = AwakeState()
        for e in events { s.handle(e) }
        return s
    }

    /// Waking the display on the lock screen (moving the mouse, a notification lighting it up) counted as awake: paused
    /// work started again, and Screen Time counted the time on the lock screen. It stays paused until the Mac is
    /// unlocked.
    @Test func wakingTheDisplayOnTheLockScreenIsntAwake() {
        #expect(!Self.state([.locked, .displaySlept, .displayWoke]).isAwake)
        #expect(!Self.state([.locked, .macWillSleep, .macWoke, .displayWoke]).isAwake)
        #expect(Self.state([.locked, .displaySlept, .displayWoke, .unlocked]).isAwake)
        // Every sequence of up to five events: locked with no unlock since is never awake, whatever else happens; a
        // switch to another user is never awake until it's switched back.
        for length in 1...5 {
            var counter = Array(repeating: 0, count: length)
            let all = E.allCases
            repeat {
                let events = counter.map { all[$0] }
                let s = Self.state(events)
                if let lock = events.lastIndex(of: .locked), !events[lock...].contains(.unlocked) {
                    #expect(!s.isAwake, "\(events)")
                }
                if let away = events.lastIndex(of: .sessionInactive), !events[away...].contains(.sessionActive) {
                    #expect(!s.isAwake, "\(events)")
                }
                // From any state, unlocking, switching back and waking makes it awake.
                var back = s
                for e in [E.unlocked, .sessionActive, .macWoke] { back.handle(e) }
                #expect(back.isAwake, "\(events)")
                var i = length - 1
                while i >= 0 { counter[i] += 1; if counter[i] < all.count { break }; counter[i] = 0; i -= 1 }
                if i < 0 { break }
            } while true
        }
    }

    /// The ordinary cases still work: the display sleeping pauses, waking resumes; the Mac sleeping pauses and waking
    /// resumes even if macOS doesn't say the display woke too.
    @Test func sleepAndWakePauseAndResume() {
        #expect(Self.state([]).isAwake)
        #expect(!Self.state([.displaySlept]).isAwake && Self.state([.displaySlept, .displayWoke]).isAwake)
        #expect(!Self.state([.macWillSleep]).isAwake && Self.state([.displaySlept, .macWillSleep, .macWoke]).isAwake)
        #expect(!Self.state([.sessionInactive]).isAwake && Self.state([.sessionInactive, .sessionActive]).isAwake)
    }

    /// Screen Time follows the same rule: the lock screen with its display on isn't counted.
    @Test func screenTimeDoesntCountTheLockScreen() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-awake-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let tracker = ScreenTimeTracker(fileURL: file) // a lock saves: never to your real Screen Time file
        for e in [E.locked, .displaySlept, .displayWoke] { tracker.handle(e, lockedNow: nil) }
        #expect(tracker.paused, "counting on the lock screen")
        tracker.handle(.unlocked, lockedNow: nil)
        #expect(!tracker.paused)
    }

    /// The lock notifications can come late or never (Notchy isn't the active app; a switch back from another user).
    /// Every wake-up asks macOS whether the screen is locked, so a missed unlock never leaves Notchy paused, and a missed
    /// lock never counts the lock screen.
    @Test func everyWakeUpAsksMacOSWhetherTheScreenIsLocked() {
        for wake in [E.displayWoke, .macWoke, .sessionActive] {
            var missedUnlock = Self.state([.locked, .displaySlept, .sessionInactive])
            for e in [E.displayWoke, .sessionActive] where e != wake { missedUnlock.handle(e, lockedNow: nil) }
            missedUnlock.handle(wake, lockedNow: false)
            #expect(missedUnlock.isAwake, "\(wake)")
            var missedLock = Self.state([.displaySlept])
            missedLock.handle(wake, lockedNow: true)
            #expect(!missedLock.isAwake, "\(wake)")
        }
        // A sleep that was called off: the display lights up with no wake from the Mac.
        #expect(Self.state([.macWillSleep, .displayWoke]).isAwake)
        // Starting up on a locked Mac (after a restart, before you log back in to a saved session) waits for unlock.
        var startedLocked = AwakeState(lockedNow: true)
        #expect(!startedLocked.isAwake)
        startedLocked.handle(.unlocked)
        #expect(startedLocked.isAwake)
    }

    /// The tests ran "asleep" on a locked Mac (the maintainer away while they ran), failing every test that measures the
    /// island. A test run is always awake, whatever the Mac running it is doing.
    @Test func aTestRunIsAwakeEvenOnALockedMac() {
        #expect(Efficiency.shared.isAwake)
    }
}
