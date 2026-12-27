import Foundation
import Testing
@testable import NotchIsland

/// Muting an app from its notification pop-up, and Settings → Features → Notifications → Unmute muted apps.
@Suite("Muting and unmuting notification apps", .serialized)
struct NotificationMuteTests {
    static let key = "mutedNotificationApps"

    /// Runs `body` with the muted list empty, and puts back whatever was there afterwards.
    static func withCleanMuteList(_ body: () throws -> Void) rethrows {
        let saved = AppDefaults.store.object(forKey: key)
        AppDefaults.store.removeObject(forKey: key)
        defer {
            if let saved { AppDefaults.store.set(saved, forKey: key) } else { AppDefaults.store.removeObject(forKey: key) }
        }
        try body()
    }

    /// Muting from the pop-up hides it straight away and remembers the app across restarts; Unmute clears every muted
    /// app, for good, and the next start mutes nothing.
    @Test @MainActor func muteIsRememberedAndUnmuteClearsEveryApp() {
        Self.withCleanMuteList {
            let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
            defer { vm.dismissTransient() }
            let items = ["com.example.chat", "com.example.mail", "com.example.chat"].enumerated().map { i, id in
                NotificationItem(id: Int64(i), bundleID: id, title: "Title", subtitle: "", body: "Body")
            }
            for item in items {
                vm.show(.notification(item), for: 60)
                vm.muteNotifications(from: item)
                #expect(vm.transient == nil, "the muted app's pop-up stays up")
            }
            #expect(vm.notifications.mutedApps == ["com.example.chat", "com.example.mail"], "each app once")
            #expect(Set(NotificationWatcher().mutedApps) == ["com.example.chat", "com.example.mail"], "kept after a restart")

            vm.notifications.unmuteAll()
            #expect(vm.notifications.mutedApps.isEmpty)
            #expect(AppDefaults.store.object(forKey: Self.key) == nil)
            #expect(NotificationWatcher().mutedApps.isEmpty, "a restart mutes nothing")

            // Muting again after an unmute starts a fresh list.
            vm.notifications.mute("com.example.news")
            #expect(NotificationWatcher().mutedApps == ["com.example.news"])
        }
    }
}
