import Foundation
import Testing
@testable import NotchIsland

@Suite("Developer mode")
struct DeveloperModeTests {
    // Same vector as Python: hashlib.pbkdf2_hmac("sha256", b"correct horse battery staple", salt, 1000, 32)
    let salt = "00112233445566778899aabbccddeeff"
    let hash = "dfb233c3b5065575ef404328c881a0cba71b7180f72298a2edc5ea5f3a4c02f9"

    @Test func rightPasswordMatches() {
        #expect(DeveloperMode.matches("correct horse battery staple", salt: salt, hash: hash, iterations: 1000))
    }

    @Test func spacesAroundThePasswordAreIgnored() {
        #expect(DeveloperMode.matches("  correct horse battery staple\n", salt: salt, hash: hash, iterations: 1000))
    }

    @Test func wrongPasswordsDontMatch() {
        for pw in ["", " ", "correct horse battery", "Correct horse battery staple", "correct horse battery staple!"] {
            #expect(!DeveloperMode.matches(pw, salt: salt, hash: hash, iterations: 1000))
        }
        #expect(!DeveloperMode.matches("correct horse battery staple", salt: salt, hash: hash, iterations: 999))
    }

    @Test func badHashesNeverMatch() {
        #expect(!DeveloperMode.matches("x", salt: "zz", hash: hash, iterations: 1000))
        #expect(!DeveloperMode.matches("x", salt: salt, hash: "", iterations: 1000))
        #expect(!DeveloperMode.matches("x", salt: salt, hash: "abc", iterations: 1000))
    }

    @Test func shippedPasswordIsSet() {
        // The real salt and hash must be filled in (scripts/developer-password.sh) before shipping.
        #expect(Data(hex: DeveloperMode.passwordSalt)?.count == 16)
        #expect(Data(hex: DeveloperMode.passwordHash)?.count == 32)
        #expect(DeveloperMode.passwordIterations >= 310_000)
    }

    @Test func hexParsing() {
        #expect(Data(hex: "00ff10") == Data([0, 255, 16]))
        #expect(Data(hex: "0") == nil)
        #expect(Data(hex: "gg") == nil)
    }
}

@Suite("Versions and rollback")
struct VersionsTests {
    private func release(_ tag: String, pre: Bool = false, draft: Bool = false, zip: Bool = true,
                         host: String = "github.com") -> [String: Any] {
        var assets: [[String: Any]] = [["name": "Notchy.dmg", "browser_download_url": "https://\(host)/x/Notchy.dmg"]]
        if zip { assets.append(["name": "Notchy.zip", "browser_download_url": "https://\(host)/rishidil/notchy/releases/download/\(tag)/Notchy.zip"]) }
        return ["tag_name": tag, "html_url": "https://github.com/rishidil/notchy/releases/tag/\(tag)", "assets": assets,
                "prerelease": pre, "draft": draft, "body": "Notes", "published_at": "2026-11-29T14:26:39Z"]
    }

    private func parse(_ list: [[String: Any]]) -> [UpdateService.Release] {
        UpdateService.parseList(try! JSONSerialization.data(withJSONObject: list))
    }

    /// The updater offered the newest release whatever macOS it needed: on an older macOS it downloaded an app that
    /// can't open, and the swap removed the version that could. Across a table of macOS versions and release lists,
    /// only a version this Mac can run is ever offered, and a newer one it can't run is named instead.
    @Test func anUpdateThisMacCantRunIsNeverOffered() {
        func r(_ v: String, min: String?, pre: Bool = false) -> UpdateService.Release {
            let url = URL(string: "https://github.com/rishidil/notchy/releases/download/v\(v)/Notchy.zip")!
            return UpdateService.Release(version: v, notes: "", zipURL: url, pageURL: url, prerelease: pre, minimumOS: min)
        }
        let list = [r("2.1.0", min: "14.0", pre: true), r("2.0.0", min: "26.0"), r("1.9.0", min: "14.0"), r("1.8.5", min: nil)]
        for os in ["14.0", "14.7.1", "15.6.1", "26.0", "26.4", "27.0"] {
            for current in ["1.8.0", "1.9.0", "2.0.0"] {
                for betas in [false, true] {
                    let pick = UpdateService.pick(list, current: current, betasAllowed: betas, os: os)
                    if let offer = pick.offer {
                        #expect(UpdateService.runs(offer, on: os), "macOS \(os): offered \(offer.version), which needs \(offer.minimumOS ?? "-")")
                        #expect(UpdateService.compare(offer.version, current) > 0, "offered \(offer.version) over \(current)")
                        #expect(betas || !offer.prerelease, "offered a beta with betas off")
                    }
                    if let blocked = pick.needsNewerMacOS {
                        #expect(!UpdateService.runs(blocked, on: os))
                        #expect(UpdateService.compare(blocked.version, current) > 0)
                    }
                }
            }
        }
        // The cases that matter, by name.
        let sequoia = UpdateService.pick(list, current: "1.8.0", betasAllowed: false, os: "15.6.1")
        #expect(sequoia.offer?.version == "1.9.0" && sequoia.needsNewerMacOS?.version == "2.0.0")
        let tahoe = UpdateService.pick(list, current: "1.8.0", betasAllowed: false, os: "26.4")
        #expect(tahoe.offer?.version == "2.0.0" && tahoe.needsNewerMacOS == nil)
        let stuck = UpdateService.pick(list, current: "1.9.0", betasAllowed: false, os: "14.7.1")
        #expect(stuck.offer == nil && stuck.needsNewerMacOS?.version == "2.0.0")
        #expect(UpdateService.runs(r("1.0.0", min: nil), on: "14.0"), "releases from before the marker are still offered")
    }

    /// The release workflow's hidden marker is read and kept out of the notes Settings shows; anything malformed is ignored.
    @Test func theMinimumMacOSMarkerIsReadAndHidden() {
        let read = UpdateService.minimumOS(in: "- Fixed a thing\n\n<!-- notchy-minimum-macos: 26.0 -->\n")
        #expect(read.notes == "- Fixed a thing" && read.minimum == "26.0")
        #expect(UpdateService.minimumOS(in: "Notes").minimum == nil)
        // Edited on GitHub's website, the notes come back with Windows line breaks.
        let edited = UpdateService.minimumOS(in: "- Fixed a thing\r\n\r\n<!-- notchy-minimum-macos: 26.0 -->\r\n")
        #expect(edited.minimum == "26.0" && edited.notes == "- Fixed a thing")
        #expect(UpdateService.minimumOS(in: "<!-- notchy-minimum-macos: 26; rm -->").minimum == nil)
        var obj = release("v2.0.0")
        obj["body"] = "Big release\n<!-- notchy-minimum-macos: 26.0 -->"
        let parsed = parse([obj]).first
        #expect(parsed?.minimumOS == "26.0" && parsed?.notes == "Big release")
    }

    /// The downloaded app's own Info.plist is checked too, for releases made before the marker.
    @Test func theDownloadedAppsMinimumMacOSIsRead() throws {
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("NotchyMinOS-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: app) }
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        #expect(UpdateService.minimumOS(ofApp: app) == nil)
        let data = try PropertyListSerialization.data(fromPropertyList: ["LSMinimumSystemVersion": "26.0"], format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
        #expect(UpdateService.minimumOS(ofApp: app) == "26.0")
        #expect(UpdateService.compare("26.0", "15.6.1") > 0 && UpdateService.compare("14.0", "15.6.1") < 0)
    }

    @Test func listIsNewestFirstAndSkipsDraftsAndMissingZips() {
        let list = parse([release("v1.9.0"), release("v1.10.0", pre: true), release("v1.9.2"),
                          release("v1.9.3", draft: true), release("v1.8.0", zip: false), release("v1.9.2")])
        #expect(list.map(\.version) == ["1.10.0", "1.9.2", "1.9.0"])
        #expect(list.first?.prerelease == true)
        #expect(list.last?.published != nil)
    }

    @Test func downloadsMustComeFromGitHub() {
        #expect(parse([release("v1.9.0", host: "evil.example")]).isEmpty)
        #expect(UpdateService.isGitHub(URL(string: "https://objects.githubusercontent.com/a")!))
        #expect(!UpdateService.isGitHub(URL(string: "http://github.com/a")!))
        #expect(!UpdateService.isGitHub(URL(string: "https://github.com.evil.example/a")!))
    }

    @Test func oddTagsAreSkipped() {
        #expect(parse([release("nightly"), release("v1.9.0-rc1"), release("v")]).isEmpty)
    }

    @Test func goingBackPausesUpdatesGoingForwardDoesnt() {
        #expect(UpdateService.shouldPause(installing: "1.8.0", newestStable: "1.9.2", current: "1.9.2"))
        #expect(!UpdateService.shouldPause(installing: "1.9.2", newestStable: "1.9.2", current: "1.8.0"))
        #expect(!UpdateService.shouldPause(installing: "1.10.0", newestStable: "1.9.2", current: "1.9.2")) // a beta
    }

    @Test func withoutARegularReleaseTheRunningVersionIsTheBaseline() {
        // The list had only betas (or none): going back from what's running still pauses updates.
        #expect(UpdateService.shouldPause(installing: "1.8.0", newestStable: nil, current: "1.9.2"))
        #expect(!UpdateService.shouldPause(installing: "1.10.0", newestStable: nil, current: "1.9.2"))
    }

    @Test func aPauseForAVersionThatIsntRunningIsUndone() {
        // The swap to 1.8.0 never happened, so 1.9.2 is still running: the pause is stale.
        #expect(UpdateService.pauseIsStale(paused: "1.8.0", running: "1.9.2"))
        #expect(!UpdateService.pauseIsStale(paused: "1.8.0", running: "1.8.0"))
    }

    @Test func betasAreOfferedOnlyWhileAllowed() {
        let url = URL(string: "https://github.com/rishidil/notchy/releases/download/v1/Notchy.zip")!
        let beta = UpdateService.Release(version: "1.11.0", notes: "", zipURL: url, pageURL: url, prerelease: true)
        let regular = UpdateService.Release(version: "1.10.0", notes: "", zipURL: url, pageURL: url)
        #expect(UpdateService.offerAllowed(beta, betasAllowed: true))
        #expect(!UpdateService.offerAllowed(beta, betasAllowed: false)) // betas off or Developer mode left
        #expect(UpdateService.offerAllowed(regular, betasAllowed: false))
    }

    @Test func noInstallWhileACheckOrAnotherInstallRuns() {
        #expect(!UpdateService.canStartInstall(.checking))
        #expect(!UpdateService.canStartInstall(.downloading(0.3)))
        #expect(!UpdateService.canStartInstall(.installing))
        #expect(UpdateService.canStartInstall(.available))
        #expect(UpdateService.canStartInstall(.upToDate))
        #expect(UpdateService.canStartInstall(.failed("x")))
    }

    @Test func versionsCompareNumerically() {
        #expect(UpdateService.compare("1.10", "1.9") > 0)
        #expect(UpdateService.compare("1.9.0", "1.9") == 0)
    }
}
