import Foundation
import Testing
@testable import NotchIsland

/// Serves canned API responses and records every request Notchy sends.
///
/// Each test gets its own script (`MockAPI.reset` returns it, and the next `makeService` is wired to it), found again by
/// a header on every request. Several suites use the fake Claude API and run at the same time, so one shared list of
/// replies let a test on a busy Mac take another test's reply (or see its requests) while it waited for an answer.
final class MockAPI: URLProtocol {
    struct Reply { var status = 200; var body: String }
    static let header = "X-Notchy-Test-Script"

    /// One test's replies and what was sent to it.
    final class Script: @unchecked Sendable {
        let id = UUID().uuidString
        private let lock = NSLock()
        private var _replies: [Reply]
        private var _requests: [URLRequest] = []
        private var _bodies: [[String: Any]] = []
        init(_ replies: [Reply]) { _replies = replies }
        var requests: [URLRequest] { lock.withLock { _requests } }
        var bodies: [[String: Any]] { lock.withLock { _bodies } }
        fileprivate func take(_ request: URLRequest, body: [String: Any]?) -> Reply {
            lock.withLock {
                _requests.append(request)
                if let body { _bodies.append(body) }
                return _replies.isEmpty ? Reply(status: 500, body: "{}") : _replies.removeFirst()
            }
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var scripts: [String: Script] = [:]
    nonisolated(unsafe) private static var next: Script?
    nonisolated(unsafe) private static var _unmatched = 0
    /// Requests that carried no known script (a session not made by `makeService`). Always 0, or a test checking
    /// "nothing was sent" could pass without looking.
    static var unmatched: Int { lock.withLock { _unmatched } }

    /// A new script for the test that calls it; the next `makeService` answers from it.
    @discardableResult
    static func reset(_ r: [Reply]) -> Script {
        let script = Script(r)
        lock.withLock { scripts[script.id] = script; next = script }
        return script
    }

    /// The script `reset` just made (or an empty one), for a new service.
    static func takeNext() -> Script {
        lock.withLock {
            if let script = next { next = nil; return script }
            let script = Script([])
            scripts[script.id] = script
            return script
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var d = Data(); var buf = [UInt8](repeating: 0, count: 65_536)
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; d.append(buf, count: n) }
            stream.close(); data = d
        }
        let id = request.value(forHTTPHeaderField: Self.header) ?? ""
        let script = Self.lock.withLock {
            if Self.scripts[id] == nil { Self._unmatched += 1 }
            return Self.scripts[id]
        }
        let body = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let reply = script?.take(request, body: body) ?? Reply(status: 500, body: "{}")
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["content-type": reply.status == 200 ? "text/event-stream" : "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    static func stream(_ events: [[String: Any]]) -> Reply { Reply(body: sse(events).joined(separator: "\n") + "\n") }
}

/// A service talking to the fake Claude API. Call `MockAPI.reset` first (with no `await` in between): the service
/// answers from that script and no other.
@MainActor
func makeService(credential: ClaudeCredential? = ClaudeCredential(kind: .apiKey, secret: "sk-ant-test", source: .keychain),
                 defaults: UserDefaults = .standard, api: MockAPI.Script? = nil) -> AssistantService {
    let s = AssistantService(agents: AgentsService(), detectClaudeCode: { _ in .notInstalled }, defaults: defaults,
                             resolver: ClaudeCredentialResolver(keychainKey: { credential?.secret }, environment: { [:] }, antToken: { nil }))
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockAPI.self]
    config.httpAdditionalHeaders = [MockAPI.header: (api ?? MockAPI.takeNext()).id]
    s.session = URLSession(configuration: config)
    s.model = .sonnet
    s.webSearch = true
    s.choice = .claudeAPI
    s.overrideAvailability(credential == nil ? [] : [.claudeAPI])
    return s
}

@Suite("Claude API conversation", .serialized)
@MainActor
struct AssistantServiceTests {
    @Test func streamsAnAnswerAndKeepsTheConversation() async throws {
        let api = MockAPI.reset([MockAPI.stream(Events.simpleAnswer(["Hello", " there"])), MockAPI.stream(Events.simpleAnswer(["Again"]))])
        let s = makeService()
        var announced: String?
        s.onAnswer = { announced = $0 }

        s.send("  Hi Claude  ")
        #expect(s.isStreaming)
        await waitUntilIdle(s)
        #expect(!s.isStreaming)
        try #require(s.messages.count == 2)
        #expect(s.messages[0].text == "Hi Claude")
        #expect(s.messages[1].text == "Hello there")
        #expect(s.messages[1].engine == .claudeAPI)
        #expect(!s.messages[1].isError)
        #expect(announced == "Hello there")

        let first = try #require(api.bodies.first)
        #expect(first["model"] as? String == "claude-sonnet-5-5")
        #expect((first["tools"] as? [[String: Any]])?.first?["type"] as? String == "web_search_20260209")
        #expect(api.requests.first?.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test")

        s.send("And again?")
        await waitUntilIdle(s)
        let second = try #require(api.bodies.last?["messages"] as? [[String: Any]])
        try #require(second.count == 3) // a failure here must not crash the run on the lines below
        #expect(second[1]["role"] as? String == "assistant")
        #expect(second[1]["content"] as? String == "Hello there")
        #expect(((second[2]["content"] as? [[String: Any]])?.last?["text"]) as? String == "And again?")
        #expect(s.messages.last?.text == "Again")
    }

    @Test func attachmentsAreSentBeforeTheQuestion() async throws {
        let t = TempDir()
        let notes = t.file("notes.txt", "Buy milk")
        let blob = t.file("x.bin", Data([0, 0, 1]))
        let api = MockAPI.reset([MockAPI.stream(Events.simpleAnswer(["Milk."]))])
        let s = makeService()
        s.attach([notes, blob, notes])
        #expect(s.attachments.count == 2) // no duplicates
        s.send("")
        await waitUntilIdle(s)
        #expect(s.attachments.isEmpty)
        #expect(s.messages[0].text == "What's in this file?")
        #expect(s.messages[0].attachmentNames == ["notes.txt"]) // the unreadable file isn't sent
        let content = try #require((api.bodies.first?["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["document", "text"])
        #expect(content[0]["title"] as? String == "notes.txt")
    }

    @Test func apiErrorIsShownAndTheTurnIsDropped() async throws {
        let api = MockAPI.reset([MockAPI.Reply(status: 401, body: #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#),
                       MockAPI.stream(Events.simpleAnswer(["ok"]))])
        let s = makeService()
        s.send("Hi")
        await waitUntilIdle(s)
        #expect(s.messages[1].isError)
        #expect(s.messages[1].text.contains("API key"))
        s.send("Hi again")
        await waitUntilIdle(s)
        #expect((api.bodies.last?["messages"] as? [[String: Any]])?.count == 1)
    }

    @Test func pausedTurnIsResumed() async throws {
        let paused: [[String: Any]] = [
            Events.start(),
            Events.blockStart(0, ["type": "text", "text": ""]), Events.text(0, "Let me check. "), Events.stop(0),
            Events.blockStart(1, ["type": "server_tool_use", "id": "srv1", "name": "web_search", "input": [String: Any]()]),
            ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": #"{"query":"q"}"#]],
            Events.stop(1),
            Events.done("pause_turn"), Events.end,
        ]
        let api = MockAPI.reset([MockAPI.stream(paused), MockAPI.stream(Events.simpleAnswer(["It's sunny."]))])
        let s = makeService()
        s.send("Weather?")
        await waitUntilIdle(s)
        #expect(api.bodies.count == 2)
        let resumed = try #require(api.bodies.last?["messages"] as? [[String: Any]])
        #expect(resumed.count == 2)
        let assistant = try #require(resumed[1]["content"] as? [[String: Any]])
        #expect(assistant.map { $0["type"] as? String } == ["text", "server_tool_use"])
        #expect((assistant[1]["input"] as? [String: Any])?["query"] as? String == "q")
        #expect(s.messages.last?.text == "Let me check. It's sunny.")
    }

    @Test func refusalIsNotShownAsAnAnswer() async {
        let api = MockAPI.reset([MockAPI.stream(Events.simpleAnswer(["Partial"], reason: "refusal")), MockAPI.stream(Events.simpleAnswer(["ok"]))])
        let s = makeService()
        s.send("Something")
        await waitUntilIdle(s)
        #expect(s.messages[1].isError)
        #expect(!s.messages[1].text.contains("Partial"))
        s.send("Next")
        await waitUntilIdle(s)
        #expect((api.bodies.last?["messages"] as? [[String: Any]])?.count == 1)
    }

    @Test func cutOffAnswerGetsANote() async {
        MockAPI.reset([MockAPI.stream(Events.simpleAnswer(["Long"], reason: "max_tokens"))])
        let s = makeService()
        s.send("Write a lot")
        await waitUntilIdle(s)
        #expect(s.messages[1].text == "Long")
        #expect(s.messages[1].note?.contains("cut off") == true)
    }

    @Test func noCredentialAsksToConnect() async {
        let api = MockAPI.reset([])
        let s = makeService(credential: nil)
        s.send("Hi")
        await waitUntilIdle(s)
        #expect(s.messages[1].isError)
        #expect(s.messages[1].text.contains("isn't available"))
        #expect(api.requests.isEmpty)
    }

    @Test func emptyPromptDoesNothingAndClearResets() async {
        MockAPI.reset([MockAPI.stream(Events.simpleAnswer(["ok"]))])
        let s = makeService()
        s.send("   ")
        #expect(s.messages.isEmpty)
        s.send("Hi")
        await waitUntilIdle(s)
        s.clear()
        #expect(s.messages.isEmpty)
        #expect(s.attachments.isEmpty)
    }

    /// Suites that use the fake Claude API run at the same time. With one shared list of replies, a test on a busy Mac
    /// took another test's reply (a tool turn waiting for Confirm, say) and its answer never finished.
    @Test func aTestsFakeRepliesNeverGoToAnotherTest() async {
        let first = MockAPI.reset([MockAPI.stream(Events.simpleAnswer(["One"]))])
        let a = makeService()
        let second = MockAPI.reset([MockAPI.stream(Events.simpleAnswer(["Two"]))])
        let b = makeService()
        b.send("Second")
        a.send("First")
        await waitUntilIdle(a)
        await waitUntilIdle(b)
        #expect(a.messages.last?.text == "One")
        #expect(b.messages.last?.text == "Two")
        #expect(first.requests.count == 1 && second.requests.count == 1)
        #expect(MockAPI.unmatched == 0, "a request reached the fake without its test's script")
    }
}
