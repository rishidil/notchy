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
        for i in 0..<500 { _ = d.isNew(item(Int64(i), body: "Message \(i)", request: "r\(i)"), now: start) }
        // Long after, everything has expired and is pruned: a repeat of an early one counts as new again.
        let later = start.addingTimeInterval(NotificationDeduper.sameRequestWindow + 60)
        #expect(seen(&d, item(1000, body: "Message 1", request: "r1"), now: later))
    }
}
