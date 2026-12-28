import AppKit
import Security

/// In-app updates from GitHub Releases. Checks the latest release, downloads Notchy.zip, verifies that the new app
/// is signed by the same certificate as this one, then swaps it in place and relaunches.
/// Developer mode members can also list every release, install an older one (rollback) or get betas (pre-releases).
final class UpdateService: ObservableObject {
    struct Release: Equatable, Identifiable {
        let version: String
        let notes: String
        let zipURL: URL
        let pageURL: URL
        var prerelease = false
        var published: Date?
        /// The oldest macOS it runs on ("14.0"), from the marker the release workflow adds to its notes. Nil for
        /// releases made before the marker: the downloaded app's own Info.plist is checked before installing.
        var minimumOS: String?
        var id: String { version }
    }

    enum ListState: Equatable { case idle, loading, loaded, failed(String) }

    enum State: Equatable {
        case idle, checking, upToDate, available, downloading(Double), installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var latest: Release?
    @Published private(set) var lastChecked: Date?
    /// A newer version that needs a newer macOS than this Mac has (shown in About instead of offering it).
    @Published private(set) var needsNewerMacOS: Release?
    /// This Mac's macOS version ("15.6.1"). Tests set it.
    var osVersion = UpdateService.runningOS
    static let runningOS: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }()
    @Published var autoCheck = AppDefaults.store.object(forKey: "autoCheckUpdates") as? Bool ?? true {
        didSet {
            AppDefaults.store.set(autoCheck, forKey: "autoCheckUpdates")
            if autoCheck && pausedAtVersion != nil { setPaused(nil) } // turned back on in About
            schedule()
        }
    }

    /// Every published release with a Notchy.zip, newest first (Settings → Developer → Versions). Loaded on demand.
    @Published private(set) var releases: [Release] = []
    @Published private(set) var listState: ListState = .idle

    /// Developer mode: also offer betas (GitHub pre-releases) as updates.
    @Published var includeBetas = AppDefaults.store.bool(forKey: "updateIncludeBetas") {
        didSet {
            AppDefaults.store.set(includeBetas, forKey: "updateIncludeBetas")
            if !includeBetas { withdrawBetaOffer() }
        }
    }

    /// Betas are offered only while Developer mode is on and Get beta versions is on.
    var betasAllowed: Bool { includeBetas && DeveloperMode.shared.isMember }

    /// Set after installing an older version, so automatic updates don't undo the rollback. Holds that version.
    @Published private(set) var pausedAtVersion = AppDefaults.store.string(forKey: "updatesPausedAtVersion")

    /// Fired once per newly found version (to show a pop-up in the notch).
    var onUpdateAvailable: ((Release) -> Void)?

    static let repo = "rishidil/notchy"
    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    private var timer: Timer?
    private var downloadTask: URLSessionDownloadTask?
    private var progressObservation: NSKeyValueObservation?

    init() {
        guard !isDemoMode else { return }
        reconcilePause()
        schedule()
        // First check shortly after launch, without slowing startup.
        if autoCheck {
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.check(userInitiated: false) }
        }
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard autoCheck, !isDemoMode else { return }
        timer = Timer.every(12 * 3600) { [weak self] _ in self?.check(userInitiated: false) }
    }

    // MARK: Check

    func check(userInitiated: Bool) {
        guard !isDemoMode else { return } // the demo never checks GitHub or replaces the app
        if case .downloading = state { return }
        if state == .installing || state == .checking { return }
        state = .checking
        // The list, not /releases/latest: betas are pre-releases (which /latest never returns), and when the newest
        // version needs a newer macOS, the newest one this Mac can run is still offered.
        fetch(request("releases?per_page=15")) { [weak self] data, response, error in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let list = ok ? data.map(Self.parseList) ?? [] : []
            DispatchQueue.main.async {
                guard let self else { return }
                self.lastChecked = Date()
                guard !list.isEmpty else {
                    self.state = userInitiated ? .failed(Self.networkFailure(error: error, response: response)
                                                         ?? "Couldn't read the latest release. Try again in a minute.") : .idle
                    return
                }
                // Betas are judged now, not when the check started: turned off meanwhile, none is offered.
                let pick = Self.pick(list, current: self.currentVersion, betasAllowed: self.betasAllowed, os: self.osVersion)
                if pick.needsNewerMacOS != self.needsNewerMacOS { self.needsNewerMacOS = pick.needsNewerMacOS }
                if let release = pick.offer {
                    let isNew = self.latest?.version != release.version
                    self.latest = release
                    self.state = .available
                    let announced = AppDefaults.store.string(forKey: "announcedUpdateVersion")
                    if isNew && (userInitiated || announced != release.version) {
                        AppDefaults.store.set(release.version, forKey: "announcedUpdateVersion")
                        if !userInitiated { self.onUpdateAvailable?(release) }
                    }
                } else {
                    self.latest = nil
                    self.state = .upToDate
                }
            }
        }
    }

    /// Reads a GitHub API answer for `check`. Replaceable in tests, so they never go online.
    var fetch: (URLRequest, @escaping (Data?, URLResponse?, Error?) -> Void) -> Void = { request, done in
        URLSession.shared.dataTask(with: request) { data, response, error in done(data, response, error) }.resume()
    }

    // MARK: Network errors

    static let offline = "You're offline. Connect to the internet and try again."
    static let gitHubUnreachable = "Can't reach GitHub right now. Try again in a few minutes."
    static let badDownload = "The download didn't finish. Try again, or download Notchy from GitHub."

    /// What went wrong talking to GitHub, in plain words with the next step, told apart: this Mac is offline, GitHub
    /// can't be reached or is down, GitHub asked Notchy to wait (rate limit), or a download broke off. Nil when the
    /// request worked (an answer that can't be read is the caller's own message).
    static func networkFailure(error: Error?, response: URLResponse?, download: Bool = false, now: Date = Date()) -> String? {
        if let error {
            let code = (error as? URLError)?.code ?? URLError.Code(rawValue: (error as NSError).domain == NSURLErrorDomain
                                                                    ? (error as NSError).code : URLError.unknown.rawValue)
            switch code {
            case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
                return offline
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut, .secureConnectionFailed,
                 .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                 .serverCertificateHasUnknownRoot, .clientCertificateRejected, .appTransportSecurityRequiresSecureConnection:
                return gitHubUnreachable
            default:
                // Broke off partway (connection lost, a bad or cut-short reply, nowhere to save it).
                return download ? badDownload : gitHubUnreachable
            }
        }
        guard let http = response as? HTTPURLResponse else { return download ? badDownload : nil }
        switch http.statusCode {
        case 200: return nil
        case 403, 429:
            let remaining = http.value(forHTTPHeaderField: "X-RateLimit-Remaining")
            guard http.statusCode == 429 || remaining == "0" || http.value(forHTTPHeaderField: "Retry-After") != nil else {
                return download ? badDownload : gitHubUnreachable
            }
            return rateLimited(http, now: now)
        case 500...599: return gitHubUnreachable
        default: return download ? badDownload : gitHubUnreachable
        }
    }

    /// GitHub limits how often one address may ask without an account. Says how long to wait, from its headers.
    private static func rateLimited(_ http: HTTPURLResponse, now: Date) -> String {
        // As GitHub asks: Retry-After when it's there (its short "slow down" limit), else the hourly window's reset time,
        // but only once that window is used up (it can be most of an hour away while requests are still left).
        var wait: TimeInterval?
        if let after = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) {
            wait = after
        } else if http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0",
                  let reset = http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init) {
            wait = reset - now.timeIntervalSince1970
        }
        // (A reset time already past means the window just opened again: a minute is plenty.)
        guard let wait, wait.isFinite else { return "GitHub is busy. Try again in an hour." }
        // Clamped before it becomes an Int: a header like "1e300" must not crash.
        let minutes = Int(min(max((wait / 60).rounded(.up), 1), 60))
        return minutes >= 60 ? "GitHub is busy. Try again in an hour."
            : "GitHub is busy. Try again in \(minutes) minute\(minutes == 1 ? "" : "s")."
    }

    /// What a check offers from the release list (newest first): the newest allowed version this Mac can run, if it's
    /// newer than `current`; and the newest allowed version, if it's newer still but needs a newer macOS.
    static func pick(_ list: [Release], current: String, betasAllowed: Bool, os: String)
        -> (offer: Release?, needsNewerMacOS: Release?) {
        let allowed = list.filter { offerAllowed($0, betasAllowed: betasAllowed) && compare($0.version, current) > 0 }
        let offer = allowed.first { runs($0, on: os) }
        let blocked = allowed.first.flatMap { runs($0, on: os) ? nil : $0 }
        return (offer, blocked)
    }

    /// Whether this Mac's macOS (`os`) can run the release. A release that doesn't say counts as yes; the downloaded
    /// app is checked again before it's installed.
    static func runs(_ release: Release, on os: String) -> Bool {
        release.minimumOS.map { compare($0, os) <= 0 } ?? true
    }

    /// Release notes end with `<!-- notchy-minimum-macos: 14.0 -->` (added by the release workflow; invisible on
    /// GitHub). Hands back the notes without it, and the version it names.
    static func minimumOS(in body: String) -> (notes: String, minimum: String?) {
        let marker = "<!-- notchy-minimum-macos:"
        var minimum: String?
        // Notes saved in GitHub's web editor come back with "\r\n" line breaks: split on any of them.
        let kept = body.components(separatedBy: .newlines).filter { line in
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.hasPrefix(marker), t.hasSuffix("-->") else { return true }
            let v = t.dropFirst(marker.count).dropLast(3).trimmingCharacters(in: .whitespaces)
            if !v.isEmpty, v.allSatisfy({ $0.isNumber || $0 == "." }) { minimum = v }
            return false
        }
        return (kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), minimum)
    }

    private func request(_ path: String) -> URLRequest {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/\(path)")!, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Notchy/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        return req
    }

    /// A release list (GET /releases): drafts and releases without Notchy.zip are skipped; newest version first.
    static func parseList(_ data: Data) -> [Release] {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        return list.compactMap(parse(object:))
            .filter { seen.insert($0.version).inserted }
            .sorted { compare($0.version, $1.version) > 0 }
    }

    private static func parse(object obj: [String: Any]) -> Release? {
        guard obj["draft"] as? Bool != true,
              let tag = obj["tag_name"] as? String,
              let page = (obj["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = obj["assets"] as? [[String: Any]],
              let zip = assets.first(where: { ($0["name"] as? String) == "Notchy.zip" }),
              let zipURL = (zip["browser_download_url"] as? String).flatMap(URL.init(string:)),
              isGitHub(page), isGitHub(zipURL) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !version.isEmpty, version.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        let published = (obj["published_at"] as? String).flatMap { try? Date($0, strategy: .iso8601) }
        let body = minimumOS(in: obj["body"] as? String ?? "")
        return Release(version: version, notes: body.notes, zipURL: zipURL, pageURL: page,
                       prerelease: obj["prerelease"] as? Bool ?? false, published: published, minimumOS: body.minimum)
    }

    /// Release pages and downloads only ever come from GitHub over HTTPS.
    static func isGitHub(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".github.com") || host.hasSuffix(".githubusercontent.com")
    }

    // MARK: Versions (Developer mode)

    func loadReleases() {
        guard !isDemoMode else { return }
        guard listState != .loading else { return }
        listState = .loading
        URLSession.shared.dataTask(with: request("releases?per_page=40")) { [weak self] data, response, error in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let list = ok ? data.map(Self.parseList) ?? [] : []
            DispatchQueue.main.async {
                guard let self else { return }
                if list.isEmpty {
                    self.listState = .failed(Self.networkFailure(error: error, response: response)
                                             ?? "Couldn't load the list of versions. Try again in a minute.")
                } else {
                    if list != self.releases { self.releases = list }
                    self.listState = .loaded
                }
            }
        }.resume()
    }

    /// Whether installing `version` should pause automatic updates: true if it's older than the newest regular release,
    /// so the next automatic check doesn't replace it straight away.
    /// Without a regular release in the list, it compares with the running version instead.
    static func shouldPause(installing version: String, newestStable: String?, current: String) -> Bool {
        compare(version, newestStable ?? current) < 0
    }

    /// Turns automatic updates on (after a rollback, or when leaving Developer mode) and checks straight away.
    func resumeUpdates() {
        autoCheck = true
        setPaused(nil)
        check(userInitiated: true)
    }

    private func setPaused(_ version: String?) {
        pausedAtVersion = version
        AppDefaults.store.set(version, forKey: "updatesPausedAtVersion")
    }

    /// Drops an offered beta (Update Now in About) once betas aren't allowed any more. Regular offers stay.
    func withdrawBetaOffer() {
        if needsNewerMacOS?.prerelease == true { needsNewerMacOS = nil }
        guard latest?.prerelease == true else { return }
        latest = nil
        if state == .available { state = .idle }
    }

    /// The pause is saved just before Notchy swaps itself for the older version. If that swap never happened (the
    /// helper failed, or the old app was restored), the running version isn't the paused one: undo the pause and
    /// put automatic updates back the way they were.
    private func reconcilePause() {
        guard let paused = pausedAtVersion,
              Self.pauseIsStale(paused: paused, running: currentVersion) else { return }
        pausedAtVersion = nil
        AppDefaults.store.removeObject(forKey: "updatesPausedAtVersion")
        let before = AppDefaults.store.object(forKey: "autoCheckBeforePause") as? Bool ?? true
        autoCheck = before
        AppDefaults.store.set(before, forKey: "autoCheckUpdates")
    }

    /// A beta is only offered as an update while betas are allowed; regular releases always are.
    static func offerAllowed(_ release: Release, betasAllowed: Bool) -> Bool { !release.prerelease || betasAllowed }

    /// One install at a time, and none while a check runs: its result could overwrite the download's progress and
    /// offer a second install.
    static func canStartInstall(_ state: State) -> Bool {
        switch state {
        case .downloading, .installing, .checking: false
        default: true
        }
    }

    static func pauseIsStale(paused: String, running: String) -> Bool { compare(paused, running) != 0 }

    /// Numeric version comparison ("1.10" > "1.9"). Returns >0 if a is newer.
    static func compare(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? -1 : 1 } // never subtract: a crafted version string could overflow
        }
        return 0
    }

    // MARK: Install

    func installUpdate() {
        guard let release = latest else { return }
        guard Self.offerAllowed(release, betasAllowed: betasAllowed) else { return withdrawBetaOffer() }
        install(release)
    }

    /// Downloads and installs any release, newer or older. Still installs only an app signed like this one.
    func install(_ release: Release) {
        guard !isDemoMode else { return }
        guard Self.canStartInstall(state) else { return }
        if !Self.runs(release, on: osVersion), let minimum = release.minimumOS {
            state = .failed(Self.needsMacOSMessage(release.version, minimum: minimum))
            return
        }
        let appURL = Bundle.main.bundleURL
        if let blocker = Self.installBlocker(appPath: appURL.path,
                                             folderWritable: FileManager.default.isWritableFile(atPath: appURL.deletingLastPathComponent().path)) {
            state = .failed(blocker)
            return
        }
        state = .downloading(0)
        let task = URLSession.shared.downloadTask(with: release.zipURL) { [weak self] tmp, response, error in
            guard let self else { return }
            guard let tmp, (response as? HTTPURLResponse)?.statusCode == 200 else {
                let message = Self.networkFailure(error: error, response: response, download: true) ?? Self.badDownload
                DispatchQueue.main.async { self.state = .failed(message) }
                return
            }
            self.unpackAndInstall(zip: tmp, replacing: appURL, version: release.version)
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
            DispatchQueue.main.async {
                if case .downloading = self?.state { self?.state = .downloading(p.fractionCompleted) }
            }
        }
        downloadTask = task
        task.resume()
    }

    private func unpackAndInstall(zip tmp: URL, replacing appURL: URL, version: String) {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("NotchyUpdate-\(UUID().uuidString)", isDirectory: true)
        func fail(_ msg: String) {
            try? fm.removeItem(at: work)
            DispatchQueue.main.async { self.state = .failed(msg) }
        }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("Notchy.zip")
            try fm.moveItem(at: tmp, to: zip)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zip.path, work.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { return fail("Couldn't unpack the update. Try again, or download it from GitHub.") }
        } catch {
            return fail("Couldn't prepare the update. Try again, or download it from GitHub.")
        }
        guard let newApp = (try? fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil))?
            .first(where: { $0.pathExtension == "app" }) else { return fail("The update didn't contain an app. Try again, or download it from GitHub.") }

        // Only install an app signed by the same certificate as this one.
        guard Self.isSignedLikeMe(newApp) else { return fail("This update isn't signed by Notchy, so it wasn't installed. Download it from GitHub instead.") }
        // And only one this Mac can run: the swap removes this version, so an app that won't open would leave none.
        if let minimum = Self.minimumOS(ofApp: newApp), Self.compare(minimum, osVersion) > 0 {
            return fail(Self.needsMacOSMessage(version, minimum: minimum))
        }

        DispatchQueue.main.async {
            self.state = .installing
            // Going back to an older version: pause automatic updates so it stays installed. Going forward again
            // (to the newest version or a beta) turns them back on. Older versions already respect this setting.
            // Only members pause: if they left Developer mode while this downloaded, automatic updates stay on.
            let newestStable = self.releases.first(where: { !$0.prerelease })?.version
            let (autoBefore, pausedBefore) = (self.autoCheck, self.pausedAtVersion)
            if DeveloperMode.shared.isMember,
               Self.shouldPause(installing: version, newestStable: newestStable, current: self.currentVersion) {
                if self.pausedAtVersion == nil { AppDefaults.store.set(self.autoCheck, forKey: "autoCheckBeforePause") }
                self.setPaused(version)
                self.autoCheck = false
            } else if self.pausedAtVersion != nil {
                self.setPaused(nil)
                self.autoCheck = true
            }
            if !Self.swapAndRelaunch(newApp: newApp, replacing: appURL, cleanup: work) {
                // The swap never started: this version keeps running, so put the update settings back.
                self.setPaused(pausedBefore)
                self.autoCheck = autoBefore
                self.state = .failed("Couldn't finish installing. The new version is open in Finder: drag it into Applications.")
            }
        }
    }

    /// Why Notchy can't replace itself where it runs, in plain words with the next step (never a file path, which
    /// means nothing to most people); nil when it can. Opened straight from Downloads, macOS runs the app from a hidden
    /// read-only copy (App Translocation); opened from the disk image, it runs from that read-only disk.
    static func installBlocker(appPath: String, folderWritable: Bool) -> String? {
        // The copy that's running stays where it is, so the next step is to open the one in Applications.
        let next = "Drag Notchy into Applications in Finder, then open it from there and try again."
        // (macOS does this for a downloaded app opened anywhere Finder didn't move it to: Downloads, the Desktop, a
        // folder, or an Applications copy made by an unzip tool.)
        if appPath.contains("/AppTranslocation/") {
            return "macOS is running Notchy from a protected copy, so it can't update itself. \(next)"
        }
        guard !folderWritable else { return nil }
        if appPath.hasPrefix("/Volumes/") { return "Notchy is running from its disk image, so it can't update itself. \(next)" }
        // Already in Applications, on an account that can't change it (not an administrator): moving it wouldn't help.
        if isInApplications(appPath) {
            return "This account can't replace apps in Applications. Download the new version from GitHub, then ask an administrator to drag it into Applications."
        }
        return "Notchy can't update itself in the folder it's in. \(next)"
    }

    /// Whether the app is in an Applications folder (the Mac's, or this account's own), or a folder inside one
    /// (`/Applications/Utilities`).
    static func isInApplications(_ appPath: String) -> Bool {
        let parent = (appPath as NSString).deletingLastPathComponent
        let home = (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        return ["/Applications", home].contains { parent == $0 || parent.hasPrefix($0 + "/") }
    }

    /// The oldest macOS an app bundle says it runs on (`LSMinimumSystemVersion`), or nil if it doesn't say.
    static func minimumOS(ofApp app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return info["LSMinimumSystemVersion"] as? String
    }

    static func needsMacOSMessage(_ version: String, minimum: String) -> String {
        "Notchy \(version) needs macOS \(minimum) or later, so it wasn't installed. Your current version keeps working."
    }

    /// True if `url` satisfies this running app's designated requirement (same bundle id and signing certificate).
    static func isSignedLikeMe(_ url: URL) -> Bool {
        var me: SecCode?
        var meStatic: SecStaticCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &requirement) == errSecSuccess, let requirement else { return false }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let staticCode else { return false }
        return SecStaticCodeCheckValidity(staticCode, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), requirement) == errSecSuccess
    }

    /// Waits for this process to quit, swaps the bundles, and opens the new version. False if the helper couldn't start
    /// (the new app is then shown in Finder and this version keeps running).
    @discardableResult
    private static func swapAndRelaunch(newApp: URL, replacing appURL: URL, cleanup: URL) -> Bool {
        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        OLD="$1.old-$$"
        mv "$1" "$OLD" && mv "$2" "$1" && rm -rf "$OLD"
        [ -d "$1" ] || mv "$OLD" "$1"
        xattr -dr com.apple.quarantine "$1" 2>/dev/null
        rm -rf "$3"
        open "$1"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "notchy-update", appURL.path, newApp.path, cleanup.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
        } catch {
            NSWorkspace.shared.activateFileViewerSelecting([newApp])
            return false
        }
        NSApp.terminate(nil)
        return true
    }


    func openReleasePage() {
        NSWorkspace.shared.open(latest?.pageURL ?? URL(string: "https://github.com/\(Self.repo)/releases/latest")!)
    }
}
