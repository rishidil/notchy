import Foundation
import Testing

// The test system checks itself: waits that can't give up early on a busy Mac, and a run that can't stop partway and
// still pass. Both bugs made tests fail only when the Mac (or a CI runner) was busy, and passed when run alone.

@Suite("Test system")
struct TestSystemTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let testsDir = root.appendingPathComponent("Tests/NotchyTests")

    static func testSources() throws -> [(name: String, text: String)] {
        try FileManager.default.contentsOfDirectory(at: testsDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    /// A second `waitUntil` in GoogleTasksTests gave up after 8 s on the clock, and Swift picked it over Waiting.swift's
    /// for every `await waitUntil { … }` written without `timeout:`, in every file (45 waits). On a busy Mac those waits ran out before the
    /// work they waited for ran. Only Waiting.swift may define waits, and no test may count down on the clock itself.
    @Test func testWaitsNeverGiveUpOnTheClock() throws {
        let waitNames = ["waitUntil", "waitOffMain", "waitUntilIdle", "drainMainQueue", "block"]
        let sources = try Self.testSources()
        #expect(sources.count > 20)
        for (name, text) in sources {
            for (n, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                if code.hasPrefix("//") { continue }
                if name != "Waiting.swift" {
                    for wait in waitNames where code.range(of: #"func \#(wait)\b\s*[(<]"#, options: .regularExpression) != nil {
                        Issue.record("\(name):\(n + 1) defines its own \(wait). Use the one in Waiting.swift (patience counted in checks, not seconds).")
                    }
                }
                // `while … Date() < deadline`: a loop that stops on the clock, which a frozen runner uses up.
                if code.hasPrefix("while"), code.range(of: #"Date\(\)\s*[<>]|[<>]=?\s*Date\(\)"#, options: .regularExpression) != nil {
                    Issue.record("\(name):\(n + 1) waits on the clock. Use waitUntil / waitOffMain from Waiting.swift.")
                }
            }
        }
    }

    // MARK: scripts/test.sh refuses a run that stopped partway

    private static func check(_ log: String, args: [String] = []) throws -> (status: Int32, output: String) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-check-\(UUID().uuidString).log")
        try log.write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [root.appendingPathComponent("scripts/test.sh").path] + args
        var env = ProcessInfo.processInfo.environment
        env["CHECK_ONLY"] = file.path
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private static var declaredTests: Int {
        get throws {
            try testSources().reduce(0) { total, file in
                total + file.text.components(separatedBy: "\n").filter {
                    !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && $0.range(of: "@" + #"Test\b"#, options: .regularExpression) != nil // split, so this line isn't counted itself
                }.count
            }
        }
    }

    @Test func aRunThatStopsPartwayNeverPasses() throws {
        let all = try Self.declaredTests
        let complete = "◇ Test run started.\n✔ Test run with \(all) tests in 9 suites passed after 30.1 seconds.\n"
        let passed = try Self.check(complete)
        #expect(passed.status == 0, "\(passed.output)")
        // Cut off before the summary (the process died, or `swift test` lost it): never a pass.
        let cut = try Self.check("◇ Test run started.\n✔ Test a() passed after 0.1 seconds.\n")
        #expect(cut.status != 0 && cut.output.contains("didn't finish"), "\(cut.output)")
        // A summary with fewer tests than Tests/ declares: part of the suite never ran.
        let short = try Self.check("✔ Test run with \(all - 40) tests in 9 suites passed after 3.0 seconds.\n")
        #expect(short.status != 0 && short.output.contains("only \(all - 40) tests ran"), "\(short.output)")
        // A failed run stays failed even with its count.
        let failed = try Self.check("✘ Test run with \(all) tests in 9 suites failed after 30.0 seconds with 1 issue.\n")
        #expect(failed.status != 0, "\(failed.output)")
        // A filtered run only needs to finish, but a filter that matches nothing says so.
        #expect(try Self.check("✔ Test run with 3 tests in 1 suite passed after 1.0 seconds.\n", args: ["--filter", "Foo"]).status == 0)
        for log in ["", "✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.\n"] {
            let none = try Self.check(log, args: ["--filter", "Foo"])
            #expect(none.status != 0 && none.output.contains("no tests ran"), "\(none.output)")
        }
    }
}
