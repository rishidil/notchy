import AppKit

/// After an update, older copies of Notchy left in Applications are moved to the Trash, so there's only ever one
/// Notchy to open. (The in-app updater already replaces itself in place; this catches copies made another way, such as
/// "Notchy 2.app" from dragging a new download next to the old one, or a leftover from an update that was interrupted.)
///
/// Careful by design:
/// - Only copies directly inside /Applications and ~/Applications. A copy in a subfolder (a backup someone made on
///   purpose) and anything in Downloads or on the Desktop are left alone (those folders would also need a permission).
/// - Only copies **older** than the one running, signed with Notchy's own certificate, and not open right now.
/// - Only when this copy itself runs from Applications (not from the disk image or a quarantined download).
/// - Moved to the Trash, never deleted: drag it back out to undo.
/// - Once per version, a little after launch, off the main thread. Nothing runs while idle.
enum OldCopies {
    static let doneKey = "oldCopiesCleanedForVersion"

    /// The folders checked, top level only.
    static func folders(home: String = NSHomeDirectory()) -> [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true),
         URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent("Applications", isDirectory: true)]
    }

    /// Whether this copy runs from one of those folders (so it's the installed one, not a disk image or download).
    static func isInstalled(_ app: URL, home: String = NSHomeDirectory()) -> Bool {
        let parent = app.standardizedFileURL.deletingLastPathComponent().path
        return folders(home: home).contains { $0.standardizedFileURL.path == parent }
    }

    struct Found: Equatable {
        let url: URL
        let bundleID: String?
        let version: String?
    }

    /// Which of the apps found should go: Notchy (same bundle id), older than the running version, not the running copy,
    /// not open. A leftover from an interrupted update ("Notchy.app.old-123") goes whatever its version.
    static func toRemove(_ found: [Found], running: URL, bundleID: String, currentVersion: String,
                         open: Set<String>) -> [URL] {
        let me = running.standardizedFileURL.resolvingSymlinksInPath().path
        return found.filter { f in
            let path = f.url.standardizedFileURL.resolvingSymlinksInPath().path
            guard path != me, !open.contains(path), f.bundleID == bundleID else { return false }
            if isUpdateLeftover(f.url, running: running) { return true }
            guard let v = f.version, !v.isEmpty, v.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return false }
            return UpdateService.compare(v, currentVersion) < 0
        }.map(\.url)
    }

    /// The updater renames the old app to "<name>.old-<pid>" while swapping; if it was interrupted, that stays behind.
    static func isUpdateLeftover(_ url: URL, running: URL) -> Bool {
        let prefix = running.lastPathComponent + ".old-"
        let name = url.lastPathComponent
        guard name.hasPrefix(prefix) else { return false }
        let pid = name.dropFirst(prefix.count)
        return !pid.isEmpty && pid.allSatisfy(\.isASCII) && pid.allSatisfy(\.isNumber) // "<name>.old-<process id>" only
    }

    /// Lists every app bundle directly inside the folders (including update leftovers, which don't end in .app).
    /// `unreadable` is set if a folder that exists couldn't be read (a missing ~/Applications is just empty), so the
    /// cleanup isn't marked done and the next launch tries again.
    static func scan(folders: [URL], running: URL, unreadable: UnsafeMutablePointer<Bool>? = nil) -> [Found] {
        let fm = FileManager.default
        var out: [Found] = []
        for folder in folders {
            guard fm.fileExists(atPath: folder.path) else { continue }
            // A linked folder (~/Applications pointing somewhere else) is never followed.
            if (try? fm.destinationOfSymbolicLink(atPath: folder.path)) != nil { continue }
            guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                                          options: [.skipsHiddenFiles]) else {
                unreadable?.pointee = true
                continue
            }
            for url in items where url.pathExtension == "app" || isUpdateLeftover(url, running: running) {
                // A link (an alias someone made) is never followed into: only real bundles.
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { continue }
                let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
                out.append(Found(url: url, bundleID: info?["CFBundleIdentifier"] as? String,
                                 version: info?["CFBundleShortVersionString"] as? String))
            }
        }
        return out
    }

    /// Runs the cleanup once for this version. `done` gets the number of copies moved to the Trash (on the main thread).
    static func cleanUpOnce(defaults: UserDefaults = AppDefaults.store, done: @escaping (Int) -> Void) {
        let running = Bundle.main.bundleURL
        guard !isDemoMode, let bundleID = Bundle.main.bundleIdentifier else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        // Run from a disk image or Downloads: wait until it's in Applications (the version isn't marked done yet).
        guard isInstalled(running), defaults.string(forKey: doneKey) != version else { return }
        func openApps() -> Set<String> {
            Set(NSWorkspace.shared.runningApplications.compactMap {
                $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath().path
            })
        }
        let open = openApps()
        DispatchQueue.global(qos: .utility).async {
            var failed = false
            let found = scan(folders: folders(), running: running, unreadable: &failed)
            var moved = 0
            for url in toRemove(found, running: running, bundleID: bundleID, currentVersion: version, open: open)
            where UpdateService.isSignedLikeMe(url) {
                // Checked again right before moving it: a copy someone opened after the scan started stays.
                let path = url.standardizedFileURL.resolvingSymlinksInPath().path
                if DispatchQueue.main.sync(execute: openApps).contains(path) { continue }
                if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { moved += 1 } else { failed = true }
            }
            removeStaleDownloads()
            DispatchQueue.main.async {
                // Done for this version once anything moved (a copy you drag back out of the Trash must stay put), or
                // if nothing failed. Only when every move failed does the next launch try again.
                if moved > 0 || !failed { defaults.set(version, forKey: doneKey) }
                done(moved)
            }
        }
    }

    /// Only the updater's own "NotchyUpdate-<UUID>" folders are ever removed.
    static func isUpdateFolder(_ name: String) -> Bool {
        guard name.hasPrefix("NotchyUpdate-") else { return false }
        return UUID(uuidString: String(name.dropFirst("NotchyUpdate-".count))) != nil
    }

    /// Unpacked updates are normally removed by the updater; one left by an interrupted install is removed here.
    static func removeStaleDownloads(in tmp: URL = FileManager.default.temporaryDirectory, now: Date = Date()) {
        let fm = FileManager.default
        let dayAgo = now.addingTimeInterval(-86_400)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey]
        for url in (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: Array(keys))) ?? []
        where isUpdateFolder(url.lastPathComponent) {
            // Only a real folder (never a file or a link with that name), last changed over a day ago.
            guard let v = try? url.resourceValues(forKeys: keys), v.isDirectory == true, v.isSymbolicLink != true,
                  let modified = v.contentModificationDate, modified < dayAgo else { continue }
            try? fm.removeItem(at: url)
        }
    }
}
