import CoreServices
import EventKit
import Testing
@testable import NotchIsland

@Suite("Permissions page rows")
struct PermissionRowsTests {
    /// The Automation row stayed on "Allow" for anyone who doesn't keep Music or Spotify open: macOS can't say about an
    /// app that isn't running, and that counted as not allowed. Across every mix of answers for the four apps, an app
    /// that isn't open never holds the row back, a denial always shows, and the row is allowed only when every app that
    /// could be asked allowed it.
    @Test func theAutomationRowTurnsGreenWithoutMusicOpen() {
        let answers: [OSStatus] = [noErr, OSStatus(errAEEventNotPermitted), OSStatus(procNotFound), OSStatus(errAEEventWouldRequireUserConsent)]
        #expect(Permissions.automationState(OSStatus(procNotFound)) == .notApplicable)
        for a in answers { for b in answers { for c in answers { for d in answers {
            let states = [a, b, c, d].map { Permissions.automationState($0) }
            let overall = Permissions.overallAutomation(states)
            let asked = states.filter { $0 != .notApplicable }
            if asked.contains(.denied) { #expect(overall == .denied) }
            else if asked.allSatisfy({ $0 == .granted }) { #expect(overall == .granted, "\(states)") }
            else { #expect(overall == .missing, "\(states)") }
        } } } }
        // System Events allowed, Music and Spotify closed, Amphetamine not installed: allowed.
        #expect(Permissions.overallAutomation([.granted, .notApplicable, .notApplicable, .notApplicable]) == .granted)
    }

    /// System Events quits when idle, so it's usually "not open". Counting that as not needed turned the Automation row
    /// green with nothing allowed, and Allow All stopped asking for it (Dark Mode and Keep Awake then failed).
    @Test func systemEventsNotRunningStillNeedsAllowing() {
        #expect(Permissions.automationState(OSStatus(procNotFound), startsOnDemand: true) == .missing)
        let closed = Permissions.automationState(OSStatus(procNotFound), startsOnDemand: true)
        let musicClosed = Permissions.automationState(OSStatus(procNotFound))
        #expect(Permissions.overallAutomation([closed, musicClosed, musicClosed, .notApplicable]) == .missing)
    }

    /// Add-only calendar access was "denied" to Allow All (so it never asked) but "Allow" on the page. Both now read it
    /// the same way: Allow, which asks for full access.
    @Test func addOnlyCalendarAccessIsOfferedTheUpgradeEverywhere() {
        #expect(Permissions.calendarState(.writeOnly) == .missing)
        #expect(Permissions.calendarState(.fullAccess) == .granted)
        #expect(Permissions.calendarState(.denied) == .denied && Permissions.calendarState(.restricted) == .denied)
        #expect(Permissions.calendarState(.notDetermined) == .missing)
    }
}
