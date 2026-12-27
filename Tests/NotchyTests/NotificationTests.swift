import Foundation
import Testing
@testable import NotchIsland

@Suite("Notification pop-ups")
struct NotificationDedupeTests {
    private func item(_ id: Int64, bundle: String = "com.apple.FaceTime", title: String = "FaceTime",
                      body: String = "Move this call to your Mac?", request: String = "") -> NotificationItem {
        NotificationItem(id: id, bundleID: bundle, title: title, subtitle: "", body: body, requestID: request)
    }

    /// `#expect` can't call a mutating method directly.
    private func seen(_ d: inout NotificationDeduper, _ item: NotificationItem, now: Date) -> Bool {
        d.isNew(item, now: now)
    }

    @Test func aRepostedBannerPopsUpOnce() {
        // FaceTime re-posts its "move this call" offer every few minutes during a call; each is a new record.
        var d = NotificationDeduper()
        let start = Date()
        #expect(seen(&d, item(1, request: "handoff-1"), now: start))
        for minute in stride(from: 3, through: 60, by: 3) {
            #expect(!seen(&d, item(Int64(minute), request: "handoff-1"), now: start.addingTimeInterval(Double(minute) * 60)))
        }
    }

    @Test func aRepostWithANewIDButTheSameTextIsARepeat() {
        var d = NotificationDeduper()
        let start = Date()
        #expect(seen(&d, item(1, request: "a"), now: start))
        #expect(!seen(&d, item(2, request: "b"), now: start.addingTimeInterval(240)))
    }

    @Test func differentMessagesStillPopUp() {
        var d = NotificationDeduper()
        let now = Date()
        #expect(seen(&d, item(1, bundle: "com.apple.MobileSMS", title: "Sam", body: "Running late", request: "m1"), now: now))
        #expect(seen(&d, item(2, bundle: "com.apple.MobileSMS", title: "Sam", body: "Be there in 5", request: "m2"), now: now))
        #expect(seen(&d, item(3, bundle: "com.apple.MobileSMS", title: "Alex", body: "Running late", request: "m3"), now: now))
        // Same text from a different app is a different notification.
        #expect(seen(&d, item(4, bundle: "com.tinyspeck.slackmacgap", title: "Sam", body: "Running late"), now: now))
    }

    @Test func theSameTextAgainLaterPopsUp() {
        var d = NotificationDeduper()
        let start = Date()
        #expect(seen(&d, item(1, bundle: "com.apple.reminders", title: "Reminders", body: "Stretch"), now: start))
        let later = start.addingTimeInterval(NotificationDeduper.sameTextWindow + 60)
        #expect(seen(&d, item(2, bundle: "com.apple.reminders", title: "Reminders", body: "Stretch"), now: later))
    }

    @Test func memoryStaysSmall() {
        var d = NotificationDeduper()
        let start = Date()
        for i in 0..<5000 { _ = seen(&d, item(Int64(i), body: "Message \(i)", request: "r\(i)"), now: start.addingTimeInterval(Double(i))) }
        #expect(d.count <= 4 * NotificationDeduper.maxEntries)
        // Long after, everything has expired: a repeat of an early one counts as new again.
        let later = start.addingTimeInterval(NotificationDeduper.sameRequestWindow + 6000)
        #expect(seen(&d, item(9999, body: "Message 1", request: "r1"), now: later))
    }

    @Test func notificationsListedAtLaunchDontBlockNewOnes() {
        // A "Stretch" reminder posted an hour before launch shouldn't silence a new one just after launch.
        var d = NotificationDeduper()
        let launch = Date()
        var old = item(1, bundle: "com.apple.reminders", title: "Reminders", body: "Stretch", request: "x")
        old.date = launch.addingTimeInterval(-3600)
        d.remember(old, at: old.date)
        #expect(seen(&d, item(2, bundle: "com.apple.reminders", title: "Reminders", body: "Stretch", request: "y"),
                     now: launch.addingTimeInterval(60)))
        // ...but a re-post of the very same request still doesn't pop up, even once the 15-minute text rule has expired
        // (so only the request id can be matching it).
        #expect(!seen(&d, item(3, bundle: "com.apple.reminders", title: "Reminders", body: "Stretch", request: "x"),
                      now: launch.addingTimeInterval(NotificationDeduper.sameTextWindow + 120)))
    }

    @Test func aLateRecordDoesntSilenceAFreshOne() {
        // Read together: a "Stretch" reminder posted 20 minutes ago (delayed) and a new one just now.
        var d = NotificationDeduper()
        let now = Date()
        var late = item(1, bundle: "com.apple.reminders", title: "Reminders", body: "Stretch", request: "a")
        late.date = now.addingTimeInterval(-20 * 60)
        var fresh = item(2, bundle: "com.apple.reminders", title: "Reminders", body: "Stretch", request: "b")
        fresh.date = now
        #expect(seen(&d, late, now: late.date))
        #expect(seen(&d, fresh, now: fresh.date))
    }

    @Test func rememberNeverMovesASightingBack() {
        var d = NotificationDeduper()
        let now = Date()
        _ = seen(&d, item(1), now: now)
        d.remember(item(2), at: now.addingTimeInterval(-7200))
        #expect(!seen(&d, item(3), now: now.addingTimeInterval(60)))
    }

    @Test func theHistoryAtLaunchListsEachNotificationOnce() {
        let start = Date()
        var items: [NotificationItem] = []
        for i in 0..<5 { var n = item(Int64(i), request: "handoff"); n.date = start.addingTimeInterval(Double(i) * 180); items.append(n) }
        var other = item(9, bundle: "com.apple.MobileSMS", title: "Sam", body: "hi", request: "m")
        other.date = start.addingTimeInterval(200)
        items.append(other)
        let unique = NotificationDeduper.unique(items.sorted { $0.date < $1.date })
        #expect(unique.map(\.id) == [0, 9])
    }

    @Test func fieldsDontRunTogether() {
        // "a" + "b|c" and "a|b" + "c" are different notifications.
        var d = NotificationDeduper()
        let now = Date()
        #expect(seen(&d, NotificationItem(id: 1, bundleID: "app", title: "a", subtitle: "b\u{1F}c", body: ""), now: now))
        #expect(seen(&d, NotificationItem(id: 2, bundleID: "app", title: "a\u{1F}b", subtitle: "c", body: ""), now: now))
    }
}

@Suite("Notifications on every macOS")
struct NotificationDatabaseTests {
    /// On macOS 14 notifications never worked and Full Disk Access always looked missing: Notchy only looked where
    /// macOS 15 and later keep Notification Center's database. Every supported macOS gets its own place, by version.
    @Test func notificationsWorkOnSonomaAndEveryLaterMacOS() {
        let home = "/Users/sam", userDir = "/var/folders/ab/cdef/0/"
        let sonoma = "/var/folders/ab/cdef/0/com.apple.notificationcenter/db2/db"
        let group = "/Users/sam/Library/Group Containers/group.com.apple.usernoted/db2/db"
        let table: [(Int, String)] = [(14, sonoma), (15, group), (26, group), (27, group)]
        for (major, expected) in table {
            #expect(NotificationWatcher.databasePath(macOSMajor: major, home: home, userDir: userDir) == expected, "macOS \(major)")
        }
        #expect(NotificationWatcher.databasePath(macOSMajor: 14, home: home, userDir: "/var/folders/ab/cdef/0") == sonoma,
                "a folder without its trailing slash")
    }
}
