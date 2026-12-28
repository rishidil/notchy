import Combine
import Foundation
import SQLite3
import Testing
@testable import NotchIsland

/// The Notifications watcher waits for Notification Center to write instead of checking every few seconds, and runs
/// nothing at all while the feature is off or the display sleeps. Uses a stand-in database in a temporary folder, laid
/// out like Notification Center's (`app` and `record` tables, write-ahead log).
@Suite("Notifications watcher runs on file events, never idle", .serialized)
@MainActor
struct NotificationWatcherEventTests {
    /// A stand-in for Notification Center's database that the test writes to.
    final class FakeCenter {
        let dir: URL
        var path: String { dir.appendingPathComponent("db").path }
        private var db: OpaquePointer?
        private var nextID: Int64 = 1

        init() throws {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-nc-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            openWriter()
            exec("PRAGMA journal_mode=WAL")
            exec("CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT)")
            exec("CREATE TABLE record (rec_id INTEGER PRIMARY KEY, app_id INTEGER, data BLOB)")
            exec("INSERT INTO app VALUES (1, 'com.example.chat')")
        }

        deinit {
            sqlite3_close(db)
            try? FileManager.default.removeItem(at: dir)
        }

        private func openWriter() { #expect(sqlite3_open(path, &db) == SQLITE_OK) }

        /// Notification Center closing and reopening the database: the write-ahead log is checkpointed and deleted,
        /// and the next write creates a new one.
        func restart() {
            sqlite3_close(db)
            db = nil
            openWriter()
        }

        var hasLog: Bool { FileManager.default.fileExists(atPath: path + "-wal") }

        private func exec(_ sql: String) { #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "\(sql)") }

        /// Posts a notification the way Notification Center records it.
        func post(_ title: String) throws {
            let plist: [String: Any] = ["date": Date().timeIntervalSinceReferenceDate,
                                        "req": ["titl": title, "body": "Body of \(title)", "iden": UUID().uuidString]]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, "INSERT INTO record VALUES (?, 1, ?)", -1, &stmt, nil) == SQLITE_OK)
            sqlite3_bind_int64(stmt, 1, nextID)
            nextID += 1
            _ = data.withUnsafeBytes { sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32(data.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
            sqlite3_finalize(stmt)
        }
    }

    private func titles(_ w: NotificationWatcher) -> [String] { w.history.map(\.title) }

    @Test func aNewNotificationIsReadAsSoonAsItsWrittenWithNoTimerRunning() async throws {
        let center = try FakeCenter()
        try center.post("Before")
        let w = NotificationWatcher(path: center.path, awake: Just(true).eraseToAnyPublisher(), demo: false, previews: true)
        var popped: [String] = []
        w.onNotification = { popped.append($0.title) }
        #expect(await waitUntil { w.hasAccess && w.isWatching })
        #expect(titles(w) == ["Before"])
        #expect(!w.isCheckingAccess, "a timer runs while the database can be watched")
        try center.post("Lunch?")
        #expect(await waitUntil { titles(w) == ["Lunch?", "Before"] })
        #expect(popped == ["Lunch?"])
        try center.post("Again")
        #expect(await waitUntil { titles(w).first == "Again" })
        #expect(w.isWatching && !w.isCheckingAccess)
    }

    @Test func nothingRunsWhileTheDisplaySleepsAndWakingCatchesUp() async throws {
        let center = try FakeCenter()
        let awake = CurrentValueSubject<Bool, Never>(true)
        let w = NotificationWatcher(path: center.path, awake: awake.eraseToAnyPublisher(), demo: false, previews: true)
        #expect(await waitUntil { w.isWatching })
        awake.send(false)
        #expect(!w.isWatching && !w.isCheckingAccess)
        // Nothing is open to wake it: no event source, no timer.
        try center.post("While asleep")
        #expect(!w.isWatching && !w.isCheckingAccess)
        awake.send(true)
        #expect(await waitUntil { titles(w) == ["While asleep"] && w.isWatching })
    }

    @Test func nothingRunsWhileTheFeatureIsOff() async throws {
        let center = try FakeCenter()
        let w = NotificationWatcher(path: center.path, awake: Just(true).eraseToAnyPublisher(), demo: false, previews: false)
        #expect(!w.isWatching && !w.isCheckingAccess && w.reads == 0)
        // The Notifications tab turned on: watches; off again: stops.
        w.historyEnabled = true
        #expect(await waitUntil { w.isWatching })
        w.historyEnabled = false
        #expect(!w.isWatching && !w.isCheckingAccess)
    }

    @Test func withoutAccessItOnlyChecksNowAndThenAndStopsWhenOff() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-nc-missing-\(UUID().uuidString)/db").path
        let awake = CurrentValueSubject<Bool, Never>(true)
        let w = NotificationWatcher(path: missing, awake: awake.eraseToAnyPublisher(), demo: false, previews: true)
        #expect(await waitUntil { w.isCheckingAccess })
        #expect(!w.hasAccess && !w.isWatching)
        awake.send(false)
        #expect(!w.isCheckingAccess)
        awake.send(true)
        #expect(await waitUntil { w.isCheckingAccess })
        // Settings → Features → Notifications off (the saved setting is put back afterwards).
        let saved = AppDefaults.store.object(forKey: "notificationPreviews")
        defer {
            if let saved { AppDefaults.store.set(saved, forKey: "notificationPreviews") }
            else { AppDefaults.store.removeObject(forKey: "notificationPreviews") }
        }
        w.setEnabled(false)
        #expect(!w.isCheckingAccess && !w.isWatching)
    }

    @Test func theDemoNeverWatchesTheRealDatabase() {
        let w = NotificationWatcher(awake: Just(true).eraseToAnyPublisher(), demo: true, previews: true)
        w.historyEnabled = true
        #expect(!w.isWatching && !w.isCheckingAccess && w.reads == 0)
    }

    @Test func notificationCenterReopeningItsDatabaseIsStillWatched() async throws {
        let center = try FakeCenter()
        try center.post("First")
        let w = NotificationWatcher(path: center.path, awake: Just(true).eraseToAnyPublisher(), demo: false, previews: true)
        #expect(await waitUntil { titles(w) == ["First"] && w.isWatching })
        // Notification Center closes and reopens the database (checkpointing its log): later posts still arrive.
        center.restart()
        try center.post("Second")
        #expect(await waitUntil { titles(w).first == "Second" })
        try center.post("Third")
        #expect(await waitUntil { titles(w).first == "Third" })
        #expect(w.isWatching && w.hasAccess)
    }

    @Test func aBusyDatabaseIsntMissingAccess() {
        for code in [SQLITE_BUSY, SQLITE_LOCKED, SQLITE_IOERR, SQLITE_IOERR | (1 << 8), SQLITE_PROTOCOL, SQLITE_SCHEMA] {
            #expect(NotificationWatcher.isMomentary(code), "\(code)")
        }
        for code in [SQLITE_CANTOPEN, SQLITE_PERM, SQLITE_AUTH, SQLITE_NOTADB, SQLITE_ERROR] {
            #expect(!NotificationWatcher.isMomentary(code), "\(code)")
        }
    }
}
