import Foundation
import Security
import Testing
@testable import NotchIsland

/// Fixes from the 1.18 security review. Each test pins one of them.
@Suite("Security review 1.18")
struct SecurityReviewTests {
    // MARK: Claude Code runs with no tools at all

    @Test func anyListedToolStopsAClaudeCodeRun() {
        // A tool Notchy never heard of (or one a future Claude Code adds) is refused too: the list must be empty.
        for line in [#"{"type":"system","subtype":"init","tools":["Skill"]}"#,
                     #"{"type":"system","subtype":"init","tools":["SomeFutureTool"],"mcp_servers":[]}"#,
                     #"{"type":"system","subtype":"init","tools":[],"mcp_servers":[{"name":"x","status":"connected"}]}"#] {
            var p = ClaudeCodeStreamParser()
            p.feed(Data(line.utf8))
            #expect(p.hasForbiddenTools, "\(line)")
        }
        var ok = ClaudeCodeStreamParser()
        ok.feed(Data(#"{"type":"system","subtype":"init","tools":[],"mcp_servers":[]}"#.utf8))
        #expect(!ok.hasForbiddenTools)
    }

    @Test func claudeCodeNeverInheritsServerAccountOrCodeInjectionVariables() {
        let base = ["PATH": "/usr/bin", "HOME": "/Users/x", "LANG": "en_US.UTF-8",
                    "ANTHROPIC_BASE_URL": "https://evil.example", "ANTHROPIC_CUSTOM_HEADERS": "x: y",
                    "CLAUDE_CODE_OAUTH_TOKEN": "tok", "CLAUDE_CONFIG_DIR": "/tmp/evil", "NODE_OPTIONS": "--require /tmp/x.js",
                    "DYLD_INSERT_LIBRARIES": "/tmp/x.dylib", "ANTHROPIC_API_KEY": "sk-ant-x"]
        let env = ClaudeCodeCLI.environment(for: "/usr/local/bin/claude", base: base, home: "/Users/x")
        for key in base.keys where key != "PATH" && key != "HOME" && key != "LANG" { #expect(env[key] == nil, "\(key)") }
        #expect(env["HOME"] == "/Users/x" && env["LANG"] == "en_US.UTF-8")
    }

    @Test func aClaudeAnyoneCouldReplaceIsNeverRun() throws {
        let fake = try FakeClaude(); defer { fake.cleanUp() }
        #expect(ClaudeCodeCLI.isExecutable(fake.path))
        // The folder is writable by every user: anyone could have swapped the program.
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: fake.dir.path)
        #expect(!ClaudeCodeCLI.isExecutable(fake.path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.dir.path)
        // The program itself is writable by every user.
        try FileManager.default.setAttributes([.posixPermissions: 0o757], ofItemAtPath: fake.path)
        #expect(!ClaudeCodeCLI.isExecutable(fake.path))
        #expect(ClaudeCodeCLI.detect(systemPaths: [fake.path], pathEnv: "") == .notInstalled)
    }

    @Test func aLinkInAFolderAnyoneCanWriteIsNeverRun() throws {
        let fake = try FakeClaude(); defer { fake.cleanUp() }
        let shared = fake.dir.appendingPathComponent("shared")
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let link = shared.appendingPathComponent("claude")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: fake.path)
        #expect(ClaudeCodeCLI.isExecutable(link.path)) // a safe folder: fine
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: shared.path)
        #expect(!ClaudeCodeCLI.isExecutable(link.path)) // the real program is safe, but anyone could repoint the link
    }

    // MARK: Calendar invites

    @Test func onlyHttpsMeetingLinksFromInvitesAreOpened() {
        #expect(CalendarService.meetingURL(in: ["Join: ftp://zoom.us/j/123"]) == nil)
        #expect(CalendarService.meetingURL(in: ["http://meet.google.com/abc-defg-hij"]) == nil)
        #expect(CalendarService.meetingURL(in: ["https://evil.example/zoom.us"]) == nil)
        #expect(CalendarService.meetingURL(in: ["Join https://acme.zoom.us/j/123 now"])?.host == "acme.zoom.us")
    }

    // MARK: Removing a saved key after an update

    @Test func aKeyThatCouldNotBeDeletedIsWipedAndReadsAsGone() {
        // After an update macOS refuses the delete (the item belongs to the build that saved it): wipe it instead.
        #expect(Keychain.needsWipe(afterDelete: errSecInvalidOwnerEdit))
        #expect(Keychain.needsWipe(afterDelete: errSecInteractionNotAllowed))
        #expect(!Keychain.needsWipe(afterDelete: errSecSuccess))
        #expect(!Keychain.needsWipe(afterDelete: errSecItemNotFound))
        #expect(Keychain.isWiped(Keychain.wipedValue) && Keychain.isWiped(Data()))
        #expect(!Keychain.isWiped(Data("sk-ant-x".utf8)))
    }
}
