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
