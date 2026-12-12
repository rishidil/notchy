import Foundation
import Testing
@testable import NotchIsland

@Suite("Old copies after an update")
struct OldCopiesTests {
    let id = "dev.notchisland.app"
    let running = URL(fileURLWithPath: "/Applications/Notchy.app")

    func found(_ path: String, _ version: String?, id: String? = "dev.notchisland.app") -> OldCopies.Found {
        .init(url: URL(fileURLWithPath: path), bundleID: id, version: version)
    }

    @Test func onlyOlderNotchysThatArentOpenGo() {
        let all = [
            found("/Applications/Notchy.app", "1.19.0"),             // the running copy
            found("/Applications/Notchy 2.app", "1.17.0"),           // older: goes
            found("/Users/x/Applications/Notchy.app", "1.3.1"),      // older: goes
            found("/Applications/Notchy Beta.app", "1.20.0"),        // newer (a beta someone kept): stays
            found("/Applications/Notchy copy.app", "1.19.0"),        // same version: stays
            found("/Applications/Other.app", "1.0", id: "com.example.other"), // not Notchy: stays
            found("/Applications/Notchy old.app", "1.10.0"),         // older but open right now: stays
            found("/Applications/Broken.app", nil),                  // no version: stays
        ]
        let gone = OldCopies.toRemove(all, running: running, bundleID: id, currentVersion: "1.19.0",
                                      open: ["/Applications/Notchy old.app"])
        #expect(gone.map(\.path) == ["/Applications/Notchy 2.app", "/Users/x/Applications/Notchy.app"])
    }

    @Test func aLeftoverFromAnInterruptedUpdateGoes() {
        #expect(OldCopies.isUpdateLeftover(URL(fileURLWithPath: "/Applications/Notchy.app.old-4242"), running: running))
        #expect(!OldCopies.isUpdateLeftover(URL(fileURLWithPath: "/Applications/Notchy 2.app"), running: running))
        #expect(!OldCopies.isUpdateLeftover(URL(fileURLWithPath: "/Applications/Notchy.app.old-backup"), running: running))
        #expect(!OldCopies.isUpdateLeftover(URL(fileURLWithPath: "/Applications/Notchy.app.old-"), running: running))
        let gone = OldCopies.toRemove([found("/Applications/Notchy.app.old-4242", "1.19.0")], running: running,
                                      bundleID: id, currentVersion: "1.19.0", open: [])
        #expect(gone.count == 1)
    }

    @Test func onlyTheUpdatersOwnTempFoldersAreRemoved() {
        #expect(OldCopies.isUpdateFolder("NotchyUpdate-\(UUID().uuidString)"))
        #expect(!OldCopies.isUpdateFolder("NotchyUpdate-notes"))
        #expect(!OldCopies.isUpdateFolder("Other-\(UUID().uuidString)"))
    }

    @Test func staleCleanupRemovesOnlyOldUpdateFolders() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("notchy-stale-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        let folder = tmp.appendingPathComponent("NotchyUpdate-\(UUID().uuidString)")
        let file = tmp.appendingPathComponent("NotchyUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file) // a file with a valid name: never removed
        OldCopies.removeStaleDownloads(in: tmp, now: Date().addingTimeInterval(2 * 86_400))
        #expect(!fm.fileExists(atPath: folder.path))
        #expect(fm.fileExists(atPath: file.path))
    }

    @Test func aMissingFolderIsEmptyButAnUnreadableOneIsReported() throws {
        var unreadable = false
        _ = OldCopies.scan(folders: [URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")], running: running,
                           unreadable: &unreadable)
        #expect(!unreadable)
        let fm = FileManager.default
        let locked = fm.temporaryDirectory.appendingPathComponent("notchy-locked-\(UUID().uuidString)")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path); try? fm.removeItem(at: locked) }
        _ = OldCopies.scan(folders: [locked], running: running, unreadable: &unreadable)
        #expect(unreadable)
    }

    @Test func craftedVersionsNeverCrashOrCount() {
        #expect(UpdateService.compare("-9223372036854775808", "1.0") < 0) // used to overflow
        #expect(UpdateService.compare("1.0", "-9223372036854775808") > 0)
        let gone = OldCopies.toRemove([found("/Applications/Evil.app", "-9223372036854775808")], running: running,
                                      bundleID: id, currentVersion: "1.19.0", open: [])
        #expect(gone.isEmpty)
    }

    @Test func aLinkedApplicationsFolderIsNeverFollowed() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("notchy-linked-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let real = root.appendingPathComponent("Elsewhere/Notchy.app/Contents")
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        let plist: NSDictionary = ["CFBundleIdentifier": id, "CFBundleShortVersionString": "1.0"]
        plist.write(to: real.appendingPathComponent("Info.plist"), atomically: true)
        let link = root.appendingPathComponent("Applications")
        try fm.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("Elsewhere"))
        #expect(OldCopies.scan(folders: [link], running: running).isEmpty)
    }

    @Test func onlyRunsFromApplications() {
        #expect(OldCopies.isInstalled(URL(fileURLWithPath: "/Applications/Notchy.app"), home: "/Users/x"))
        #expect(OldCopies.isInstalled(URL(fileURLWithPath: "/Users/x/Applications/Notchy.app"), home: "/Users/x"))
        #expect(!OldCopies.isInstalled(URL(fileURLWithPath: "/Volumes/Notchy/Notchy.app"), home: "/Users/x"))
        #expect(!OldCopies.isInstalled(URL(fileURLWithPath: "/Users/x/Downloads/Notchy.app"), home: "/Users/x"))
        #expect(!OldCopies.isInstalled(URL(fileURLWithPath: "/Applications/Backups/Notchy.app"), home: "/Users/x"))
    }

    @Test func scanSeesTopLevelBundlesOnlyAndNeverFollowsLinks() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("notchy-oldcopies-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        func app(_ rel: String, version: String) throws {
            let contents = root.appendingPathComponent(rel).appendingPathComponent("Contents")
            try fm.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist: NSDictionary = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version]
            plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true)
        }
        try app("Notchy 2.app", version: "1.2")
        try app("Backups/Notchy.app", version: "1.1") // a backup in a subfolder: never seen
        try app("Notchy.app.old-7", version: "1.0")
        try fm.createSymbolicLink(at: root.appendingPathComponent("Alias.app"),
                                  withDestinationURL: root.appendingPathComponent("Notchy 2.app"))
        let names = OldCopies.scan(folders: [root], running: running).map(\.url.lastPathComponent).sorted()
        #expect(names == ["Notchy 2.app", "Notchy.app.old-7"])
    }
}
