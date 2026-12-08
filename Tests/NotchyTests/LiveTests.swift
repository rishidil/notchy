import Foundation
import Testing
@testable import NotchIsland

// Opt-in tests against real services (see scripts/test.sh). They're skipped unless their environment variable is set.

private let env = ProcessInfo.processInfo.environment

@Suite("Live: T3 Code", .serialized, .enabled(if: env["NOTCHY_LIVE_T3"] == "1"))
struct LiveT3Tests {
    let cli = NSHomeDirectory() + "/.local/bin/t3"

    /// Full round trip (token → ticket → WebSocket → dispatch) against the running T3 Code server, using a
    /// thread that doesn't exist so nothing real is answered. The server's "no such thread" reply proves the
    /// command was authenticated, parsed and routed.
    @Test func respondRoundTrip() throws {
        defer { T3Remote.shared.disconnect(cli: cli) }
        #expect(T3Remote.serverOrigin() != nil, "T3 Code must be running")
        do {
            try T3Remote.shared.respond(cli: cli, threadID: "00000000-0000-0000-0000-000000000000",
                                        requestID: "runtime-request:notchy-test", decision: "decline", answers: nil)
            Issue.record("expected the server to reject an unknown thread")
        } catch let T3Remote.RemoteError.server(message) {
            #expect(message.contains("No orchestration projection"))
        }
        #expect(T3Remote.shared.session != nil)
    }

    /// With NOTCHY_T3_ANSWER_THREAD=<thread id>: waits up to 3 minutes for a question in that thread, then answers
    /// it with the first option, the way the notch does.
    @Test(.enabled(if: env["NOTCHY_T3_ANSWER_THREAD"] != nil), .timeLimit(.minutes(4)))
    func answersARealQuestion() async throws {
        defer { T3Remote.shared.disconnect(cli: cli) }
        let thread = env["NOTCHY_T3_ANSWER_THREAD"]!
        var found: AgentsService.PendingRequest?
        for _ in 0..<180 {
            found = AgentsService.pendingRequests(threadID: thread).first { !$0.isApproval }
            if found != nil { break }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        let request = try #require(found, "no question appeared")
        guard case .questions(let qs) = request.kind else { return }
        var answers: [String: Any] = [:]
        for q in qs { answers[q.id] = q.multiSelect ? [q.options[0].label] : q.options[0].label }
        print("Answering \(qs.map(\.question)) with \(answers)")
        try T3Remote.shared.respond(cli: cli, threadID: thread, requestID: request.id, decision: nil, answers: answers)
        try await Task.sleep(nanoseconds: 2_000_000_000)
        #expect(!AgentsService.pendingRequests(threadID: thread).contains { $0.id == request.id })
    }
}

@Suite("Live: Claude API", .serialized, .enabled(if: env["NOTCHY_LIVE_CLAUDE"] == "1"))
@MainActor
struct LiveClaudeTests {
    func service(_ model: ClaudeModel, web: Bool) -> AssistantService {
        let s = AssistantService(agents: AgentsService())
        s.resolver = ClaudeCredentialResolver(keychainKey: { nil }) // env key or ant sign-in only
        s.choice = .claudeAPI
        s.overrideAvailability([.claudeAPI])
        s.model = model
        s.webSearch = web
        s.effort = .low
        return s
    }

    @Test(.timeLimit(.minutes(2)))
    func answersAQuestion() async throws {
        let s = service(.sonnet, web: false)
        s.send("Reply with exactly the word: pineapple")
        await waitUntilIdle(s, timeout: 90)
        #expect(s.messages.last?.isError == false, "\(s.messages.last?.text ?? "")")
        #expect(s.messages.last?.text.lowercased().contains("pineapple") == true)
        s.send("What word did you just say? One word.")
        await waitUntilIdle(s, timeout: 90)
        #expect(s.messages.last?.text.lowercased().contains("pineapple") == true)
    }

    @Test(.timeLimit(.minutes(3)))
    func searchesTheWebWithSources() async throws {
        let s = service(.sonnet, web: true)
        s.send("Search the web: what is the latest stable version of the Swift programming language? One sentence.")
        await waitUntilIdle(s, timeout: 150)
        let m = try #require(s.messages.last)
        #expect(!m.isError, "\(m.text)")
        #expect(!m.sources.isEmpty)
    }

    @Test(.timeLimit(.minutes(2)))
    func readsAnAttachedFile() async throws {
        let t = TempDir()
        let f = t.file("secret.txt", "The launch code word is MARMALADE.")
        let s = service(.haiku, web: false)
        s.attach([f])
        s.send("What is the code word in the file? One word.")
        await waitUntilIdle(s, timeout: 90)
        #expect(s.messages.last?.text.uppercased().contains("MARMALADE") == true, "\(s.messages.last?.text ?? "")")
    }
}

@Suite("Live: on-device model", .serialized, .enabled(if: env["NOTCHY_LIVE_ONDEVICE"] == "1"))
@MainActor
struct LiveOnDeviceTests {
    @Test(.timeLimit(.minutes(2)))
    func answersAndFollowsUp() async throws {
        #expect(OnDeviceEngine.status.available, "\(OnDeviceEngine.status.note)")
        let s = AssistantService(agents: AgentsService())
        s.choice = .onDevice
        s.overrideAvailability([.onDevice])
        s.send("What is the capital of France? One word.")
        await waitUntilIdle(s, timeout: 90)
        #expect(s.messages.last?.engine == .onDevice)
        #expect(s.messages.last?.text.contains("Paris") == true, "\(s.messages.last?.text ?? "")")
        s.send("And of Italy? One word.")
        await waitUntilIdle(s, timeout: 90)
        #expect(s.messages.last?.text.contains("Rome") == true, "\(s.messages.last?.text ?? "")")
    }
}

extension LiveOnDeviceTests {
    /// Apple's model calls Notchy's tools: "set a timer" should actually start one.
    @Test(.timeLimit(.minutes(2)))
    func usesNotchyTools() async throws {
        let d = UserDefaults.standard
        let old = d.object(forKey: "aiAskBeforeActing")
        d.set(false, forKey: "aiAskBeforeActing")
        defer { d.set(old, forKey: "aiAskBeforeActing") }
        let timer = TimerService()
        defer { timer.cancel() }
        let s = AssistantService(agents: AgentsService())
        s.actions.services = ActionCenter.Services(timer: timer, todos: TodoStore(defaults: throwawayDefaults()), calendar: nil, toggles: nil, weather: nil,
                                                   brief: { "Good morning." })
        s.choice = .onDevice
        s.overrideAvailability([.onDevice])
        s.send("Set a timer for 3 minutes")
        await waitUntilIdle(s, timeout: 90)
        #expect(timer.isActive, "\(s.messages.last?.text ?? "")")
        #expect(s.messages.last?.actions.first?.state == .done)
    }
}

@Suite("Live: Claude via T3 Code", .serialized, .enabled(if: env["NOTCHY_LIVE_T3_CHAT"] == "1"))
@MainActor
struct LiveT3ChatTests {
    /// Starts a real chat thread in the "Notchy" project (on your Claude plan), then a follow-up and a file.
    @Test(.timeLimit(.minutes(5)))
    func chatsThroughT3() async throws {
        let agents = AgentsService()
        // Don't leave a test token in the keychain (the app would then get a keychain prompt).
        defer { T3Remote.shared.disconnect(cli: agents.cliPath) }
        let s = AssistantService(agents: agents)
        s.choice = .claudeT3
        s.t3Model = .haiku
        s.overrideAvailability([.claudeT3])
        s.send("Reply with exactly the word: marmalade")
        await waitUntilIdle(s, timeout: 180)
        #expect(s.messages.last?.isError == false, "\(s.messages.last?.text ?? "")")
        #expect(s.messages.last?.text.lowercased().contains("marmalade") == true, "\(s.messages.last?.text ?? "")")
        let t = TempDir()
        s.attach([t.file("note.txt", "The secret fruit is KUMQUAT.")])
        s.send("What's the secret fruit in the attached file? One word.")
        await waitUntilIdle(s, timeout: 180)
        #expect(s.messages.last?.text.uppercased().contains("KUMQUAT") == true, "\(s.messages.last?.text ?? "")")
    }
}

@Suite("Live: Claude Code", .serialized, .enabled(if: env["NOTCHY_LIVE_CLAUDE_CLI"] == "1"))
@MainActor
struct LiveClaudeCodeTests {
    /// Runs the real `claude` on this Mac (uses a little of the Claude plan it is signed in to).
    @Test(.timeLimit(.minutes(2)))
    func answersAQuestionWithNoTools() async throws {
        let status = ClaudeCodeCLI.detect()
        try #require(status.isUsable, "Claude Code must be installed and working")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-live-claude-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = ClaudeCodeEngine()
        engine.executable = status.path
        engine.folder = folder
        let result = await engine.ask("Reply with exactly the word: pineapple", files: [], context: nil) { _ in }
        guard case .answer(let text, _, _) = result else { Issue.record("expected an answer, got \(result)"); return }
        #expect(text.lowercased().contains("pineapple"))
        let second = await engine.ask("What word did you just say? One word.", files: [], context: nil) { _ in }
        guard case .answer(let again, _, _) = second else { Issue.record("expected an answer, got \(second)"); return }
        #expect(again.lowercased().contains("pineapple"))
        // It ran in the empty folder and left nothing behind in it.
        #expect((try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true)
    }
}
