import Combine
#if canImport(FoundationModels)
import FoundationModels
#endif
import Foundation
import SQLite3
import Testing
@testable import NotchIsland

@Suite("Engine routing")
struct EngineRouterTests {
    let all: Set<ChatEngineKind> = [.onDevice, .claudeT3, .claudeAPI]

    @Test func automaticSendsQuickQuestionsOnDevice() {
        #expect(EngineRouter.pick(choice: .auto, available: all, hasFiles: false, questionLength: 30, current: nil) == .onDevice)
    }

    @Test func automaticSendsFilesAndLongQuestionsToClaudeT3First() {
        #expect(EngineRouter.pick(choice: .auto, available: all, hasFiles: true, questionLength: 30, current: nil) == .claudeT3)
        #expect(EngineRouter.pick(choice: .auto, available: all, hasFiles: false, questionLength: 900, current: nil) == .claudeT3)
        #expect(EngineRouter.pick(choice: .auto, available: [.onDevice, .claudeAPI], hasFiles: true, questionLength: 30, current: nil) == .claudeAPI)
        #expect(EngineRouter.pick(choice: .auto, available: all, hasFiles: false, questionLength: 30, current: nil, preferClaude: true) == .claudeT3)
    }

    @Test func automaticKeepsTheChatsEngine() {
        // Once a chat moved to Claude, short follow-ups stay there (Claude has the context).
        #expect(EngineRouter.pick(choice: .auto, available: all, hasFiles: false, questionLength: 20, current: .claudeT3) == .claudeT3)
        // A chat on the on-device model moves to Claude when files arrive.
        #expect(EngineRouter.pick(choice: .auto, available: all, hasFiles: true, questionLength: 20, current: .onDevice) == .claudeT3)
    }

    @Test func automaticFallsBack() {
        #expect(EngineRouter.pick(choice: .auto, available: [.claudeAPI], hasFiles: false, questionLength: 10, current: nil) == .claudeAPI)
        #expect(EngineRouter.pick(choice: .auto, available: [.onDevice], hasFiles: false, questionLength: 900, current: nil) == .onDevice)
        // Files with only the on-device model: it can still read short text files.
        #expect(EngineRouter.pick(choice: .auto, available: [.onDevice], hasFiles: true, questionLength: 10, current: nil) == .onDevice)
        #expect(EngineRouter.pick(choice: .auto, available: [], hasFiles: false, questionLength: 10, current: nil) == nil)
    }

    @Test func forcedChoiceIsRespected() {
        #expect(EngineRouter.pick(choice: .claudeAPI, available: all, hasFiles: false, questionLength: 10, current: .onDevice) == .claudeAPI)
        #expect(EngineRouter.pick(choice: .onDevice, available: all, hasFiles: true, questionLength: 10, current: nil) == .onDevice)
        #expect(EngineRouter.pick(choice: .claudeT3, available: [.onDevice], hasFiles: false, questionLength: 10, current: nil) == nil)
    }

    @Test func transcriptForAnEngineJoiningMidChat() throws {
        typealias M = AssistantService.ChatMessage
        let msgs = [M(role: .user, text: "Hi"), M(role: .assistant, text: "Hello!"), M(role: .user, text: "x"),
                    M(role: .assistant, text: "Oops", isError: true)]
        let t = try #require(EngineRouter.transcript(msgs))
        #expect(t == "Earlier in this chat:\nUser: Hi\n\nAssistant: Hello!\n\nUser: x")
        #expect(EngineRouter.transcript([]) == nil)
    }
}

@Suite("On-device prompts")
struct OnDevicePromptTests {
    @Test func inlinesShortTextFiles() throws {
        let t = TempDir()
        let f = ClaudeAttachment.make(t.file("list.txt", "eggs, milk"))
        let p = try OnDeviceEngine.prompt("What's on the list?", files: [f], context: "Earlier in this chat:\nUser: hi")
        #expect(p == "Earlier in this chat:\nUser: hi\n\nFile list.txt:\neggs, milk\n\nWhat's on the list?")
    }

    @Test func rejectsWhatTheSmallModelCantRead() {
        let t = TempDir()
        let big = ClaudeAttachment.make(t.file("big.txt", String(repeating: "x", count: OnDeviceEngine.maxInlineCharacters + 1)))
        #expect(throws: EngineError.self) { try OnDeviceEngine.prompt("Summarize", files: [big], context: nil) }
        let image = ClaudeAttachment.make(t.png("p.png", width: 4, height: 4))
        #expect(throws: EngineError.self) { try OnDeviceEngine.prompt("What is this?", files: [image], context: nil) }
    }

    @Test func statusAlwaysExplainsItself() {
        #expect(!OnDeviceEngine.status.note.isEmpty)
    }
}

@Suite("Claude via T3 Code: messages and status")
struct T3ChatMessageTests {
    @Test func firstMessageCarriesThePreamble() {
        let m = T3ChatEngine.message("What's 2+2?", fileNames: ["abc/notes.txt"], context: nil,
                                     preamble: T3ChatEngine.preamble(filesFolder: "files/"))
        #expect(m.hasPrefix("[Notchy]"))
        #expect(m.contains("Attached: files/abc/notes.txt"))
        #expect(m.hasSuffix("What's 2+2?"))
        #expect(T3ChatEngine.message("Next?", fileNames: [], context: nil, preamble: nil) == "Next?")
    }

    @Test(arguments: [
        (#"{"enabled":true,"installed":true,"auth":{"status":"authenticated","label":"Claude Max Subscription"}}"#, true, "Claude Max"),
        (#"{"enabled":true,"installed":true,"auth":{"status":"unauthenticated"}}"#, false, "Sign in"),
        (#"{"enabled":false,"installed":true,"auth":{"status":"authenticated"}}"#, false, "turned off"),
        (#"{"enabled":true,"installed":false}"#, false, "isn't installed"),
    ])
    func providerStatus(json: String, available: Bool, note: String) throws {
        let obj = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let s = T3ChatEngine.providerStatus(obj)
        #expect(s.available == available)
        #expect(s.note.contains(note))
        #expect(!T3ChatEngine.status(cliPath: nil).available)
    }

    @Test func copiesAttachmentsWithoutOverwriting() throws {
        let src = TempDir(), dst = TempDir()
        let a = ClaudeAttachment.make(src.file("notes.txt", "one"))
        #expect(try T3ChatEngine.copy([a], into: dst.url) == ["notes.txt"])
        #expect(try T3ChatEngine.copy([a], into: dst.url) == ["notes 2.txt"])
        #expect(try String(contentsOf: dst.url.appendingPathComponent("notes 2.txt"), encoding: .utf8) == "one")
    }

    @Test(arguments: [
        ("assistant_message", nil, StreamAccumulator.Activity.writing),
        ("web_search", #"{"patterns":["tahoe weather"]}"#, .searching("tahoe weather")),
        ("command_execution", nil, .working("Running a command")),
        ("reasoning", nil, .thinking),
        ("approval_request", nil, .working("Waiting for you")),
    ] as [(String, String?, StreamAccumulator.Activity)])
    func activityFromTurnItems(type: String, payload: String?, expected: StreamAccumulator.Activity) {
        #expect(T3ChatDB.activity(latestItem: [type, "completed", payload]) == expected)
    }
}

// MARK: - End to end against a fake `t3` and a scratch database

/// A scratch copy of the parts of T3 Code's database the chat engine reads, plus a fake `t3` command that writes to it
/// the way T3 Code does: a run, a web search, then an answer that streams in and completes. Each step of the first
/// answer waits for the test to `release` it, so the test sees every step however slow the machine is.
final class FakeT3 {
    let dir = TempDir()
    var db: String { dir.url.appendingPathComponent("statev2.sqlite").path }
    var cli: String { dir.url.appendingPathComponent("t3").path }
    var log: String { dir.url.appendingPathComponent("calls.log").path }

    /// Lets the fake write its next step: "search-seen" (the partial answer), then "partial-seen" (the full answer).
    func release(_ step: String) { FileManager.default.createFile(atPath: dir.url.appendingPathComponent(step).path, contents: nil) }

    init() {
        let schema = """
        CREATE TABLE projection_projects (project_id TEXT PRIMARY KEY, title TEXT, workspace_root TEXT, deleted_at TEXT, archived_at TEXT);
        CREATE TABLE orchestration_v2_projection_runs (run_id TEXT PRIMARY KEY, thread_id TEXT, ordinal INTEGER, status TEXT);
        CREATE TABLE orchestration_v2_projection_messages (message_id TEXT PRIMARY KEY, thread_id TEXT, run_id TEXT, role TEXT,
            streaming INTEGER, created_at TEXT, payload_json TEXT);
        CREATE TABLE orchestration_v2_projection_turn_items (turn_item_id TEXT PRIMARY KEY, thread_id TEXT, run_id TEXT, ordinal INTEGER,
            type TEXT, status TEXT, payload_json TEXT);
        CREATE TABLE orchestration_v2_projection_runtime_requests (runtime_request_id TEXT PRIMARY KEY, thread_id TEXT, kind TEXT,
            status TEXT, payload_json TEXT);
        """
        var handle: OpaquePointer?
        sqlite3_open(db, &handle)
        sqlite3_exec(handle, schema, nil, nil, nil)
        sqlite3_close(handle)

        let script = """
        #!/bin/bash
        DB='\(db)'
        echo "$*" >> '\(log)'
        # Waits for the test to say it saw the previous step, so no step can be skipped on a slow machine. No time limit
        # (a busy runner can take longer than any): it stops once the test's folder is gone or the test process itself
        # (this command's parent) has ended, say killed or crashed, so nothing is left behind either way.
        RUNNER=$PPID
        release() { while [ ! -f '\(dir.url.path)/'"$1" ]; do
          { [ -d '\(dir.url.path)' ] && kill -0 "$RUNNER" 2>/dev/null; } || exit 0; sleep 0.05; done; }
        # Waits for the database instead of failing when Notchy happens to be reading it (with no wait, a write that
        # collides with a read fails with "database is locked", silently, and that step of the answer is lost).
        db() { sqlite3 -cmd ".timeout 60000" "$DB" "$@"; }
        msg() { db "INSERT OR REPLACE INTO orchestration_v2_projection_messages VALUES ('$1','th1','$2','assistant',$3,'$4','{\\"text\\":\\"$5\\"}');"; }
        case "$1 $2" in
          "project add")
            db "INSERT INTO projection_projects VALUES ('p1','Notchy','${@: -1}',NULL,NULL);" ;;
          "thread send")
            if [ -z "$(db "SELECT run_id FROM orchestration_v2_projection_runs WHERE run_id='r1'")" ]; then
            cat > '\(dir.url.path)/first-message.txt'
            db "INSERT INTO orchestration_v2_projection_runs VALUES ('r1','th1',1,'running');
              INSERT INTO orchestration_v2_projection_turn_items VALUES ('i1','th1','r1',1,'web_search','running','{\\"patterns\\":[\\"capital of japan\\"]}');"
            ( release search-seen; msg m1 r1 1 a "Tokyo is"; release partial-seen; msg m1 r1 0 a "Tokyo is the capital.";
              db "INSERT INTO orchestration_v2_projection_turn_items VALUES ('i2','th1','r1',2,'assistant_message','completed','{}');
                UPDATE orchestration_v2_projection_runs SET status='completed' WHERE run_id='r1';" ) >/dev/null 2>&1 &
            echo '{"runId":"r1"}'
            else
            cat > '\(dir.url.path)/second-message.txt'
            # The finished run and its reply land together: written apart, a busy machine could put more than the
            # engine's grace between them, and the reply would be read as missing.
            ( db "BEGIN; INSERT INTO orchestration_v2_projection_runs VALUES ('r2','th1',2,'completed');
                INSERT OR REPLACE INTO orchestration_v2_projection_messages VALUES ('m2','th1','r2','assistant',0,'b','{\\"text\\":\\"About 14 million people.\\"}');
                COMMIT;" ) >/dev/null 2>&1 &
            echo '{"runId":"r2"}'
            fi ;;
        esac
        """
        FileManager.default.createFile(atPath: cli, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755])
    }
}

@Suite("Claude via T3 Code: end to end (fake T3)", .serialized)
@MainActor
struct T3ChatEngineTests {
    @Test(.timeLimit(.minutes(10))) // a safety net only: on a busy runner the waits inside can add up past a minute
    func startsAChatStreamsTheAnswerAndFollowsUp() async throws {
        let fake = FakeT3()
        let chats = TempDir()
        let oldPath = T3ChatDB.path, oldFolder = T3ChatEngine.folder, oldCreate = T3ChatEngine.createThread
        T3ChatDB.path = fake.db
        T3ChatEngine.folder = chats.url
        nonisolated(unsafe) var created: [String] = []
        T3ChatEngine.createThread = { _, project, title, provider, model in
            created.append("\(project)|\(title)|\(provider)|\(model)")
            return "th1"
        }
        defer { T3ChatDB.path = oldPath; T3ChatEngine.folder = oldFolder; T3ChatEngine.createThread = oldCreate }

        let agents = AgentsService()
        agents.overrideCLI(fake.cli)
        let s = AssistantService(agents: agents, detectClaudeCode: { _ in .notInstalled }, resolver: .noKeys)
        s.choice = .claudeT3
        s.t3Model = .sonnet
        s.overrideAvailability([.claudeT3])
        var activities: [StreamAccumulator.Activity] = []
        var texts: [String] = []
        let watcher = s.$activity.sink { activities.append($0) }
        let textWatcher = s.$messages.sink { if let t = $0.last?.text, !t.isEmpty { texts.append(t) } }
        defer { watcher.cancel(); textWatcher.cancel() }

        let attachments = TempDir()
        let notes = attachments.file("notes.txt", "hi")
        s.attach([notes])
        s.send("What's the capital of Japan?")
        // The fake holds each step until we've seen the one before, so the search and the partial answer can't be
        // skipped by a slow poll: they must each show up before the answer completes.
        #expect(await waitUntil { activities.contains(.searching("capital of japan")) })
        fake.release("search-seen")
        #expect(await waitUntil { texts.contains("Tokyo is") }) // streamed before it completed
        fake.release("partial-seen")
        await waitUntilIdle(s)

        #expect(s.messages.last?.text == "Tokyo is the capital.")
        #expect(s.messages.last?.engine == .claudeT3)
        #expect(!(s.messages.last?.isError ?? true))

        let calls = try String(contentsOfFile: fake.log, encoding: .utf8)
        #expect(calls.contains("project add --title Notchy \(chats.url.path)"))
        // The chat thread is created through T3 Code's API in approval-required mode (never `t3 thread start`).
        #expect(created == ["p1|What's the capital of Japan?|claudeAgent|claude-sonnet-5-5"])
        #expect(!calls.contains("thread start"))
        #expect(calls.contains("thread send th1 -"))
        let first = try String(contentsOfFile: fake.dir.url.path + "/first-message.txt", encoding: .utf8)
        #expect(first.hasPrefix("[Notchy]"))
        #expect(first.contains("Attached: files/"))
        // The file was copied into the chat's folder for Claude to read.
        let copied = try FileManager.default.subpathsOfDirectory(atPath: chats.url.appendingPathComponent("files").path)
        #expect(copied.contains { $0.hasSuffix("notes.txt") })

        s.send("How many people live there?")
        await waitUntilIdle(s)
        #expect(s.messages.last?.text == "About 14 million people.")
        #expect(try String(contentsOfFile: fake.dir.url.path + "/second-message.txt", encoding: .utf8) == "How many people live there?")
        #expect(try String(contentsOfFile: fake.log, encoding: .utf8).contains("thread send th1 -"))
    }

    /// Lets a scripted read stop the turn, the way Stop or New Chat does.
    final class TurnHandle: @unchecked Sendable {
        var task: Task<EngineResult, Never>?
        func stop() { task?.cancel() }
    }

    /// Runs one question through a T3 chat engine whose database reads come from `reads` (call number, turn → snapshot),
    /// so a test decides exactly when the reply appears without sleeping. Time is a fake clock that moves
    /// `secondsPerRead` with each read, so the grace is measured in reads, never in how fast the machine is.
    /// Returns the result and how many reads ran.
    private func askWithScriptedReads(secondsPerRead: TimeInterval = 1,
                                      _ reads: @escaping @Sendable (Int, TurnHandle) -> T3ChatDB.Snapshot?) async -> (EngineResult, Int) {
        let fake = FakeT3()
        // Only `project add` touches the database; `thread send` just succeeds, so nothing writes behind the test's back.
        let script = """
        #!/bin/bash
        if [ "$1 $2" = "project add" ]; then
          sqlite3 '\(fake.db)' "INSERT INTO projection_projects VALUES ('p1','Notchy','${@: -1}',NULL,NULL);"
        fi
        cat >/dev/null
        echo '{}'
        """
        FileManager.default.createFile(atPath: fake.cli, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755])
        let chats = TempDir()
        let old = (T3ChatDB.path, T3ChatEngine.folder, T3ChatEngine.createThread, T3ChatEngine.readSnapshot,
                   T3ChatEngine.pollInterval, T3ChatEngine.now)
        defer {
            (T3ChatDB.path, T3ChatEngine.folder, T3ChatEngine.createThread, T3ChatEngine.readSnapshot,
             T3ChatEngine.pollInterval, T3ChatEngine.now) = old
        }
        T3ChatDB.path = fake.db
        T3ChatEngine.folder = chats.url
        T3ChatEngine.createThread = { _, _, _, _, _ in "th1" }
        T3ChatEngine.pollInterval = 1_000_000 // 1 ms: the test is driven by read count, not time
        let lock = NSLock()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        nonisolated(unsafe) var count = 0
        T3ChatEngine.now = { lock.lock(); defer { lock.unlock() }; return start.addingTimeInterval(Double(count) * secondsPerRead) }
        let handle = TurnHandle()
        T3ChatEngine.readSnapshot = { _, _ in
            lock.lock(); count += 1; let n = count; lock.unlock()
            return reads(n, handle)
        }
        let agents = AgentsService()
        agents.overrideCLI(fake.cli)
        let engine = T3ChatEngine(agents: agents, model: "claude-sonnet-5-5")
        let task = Task { @MainActor in await engine.ask("What's the capital of Japan?", files: [], context: nil) { _ in } }
        handle.task = task // set before the task first runs: this test holds the main actor until the await below
        let result = await task.value
        lock.lock(); defer { lock.unlock() }
        return (result, count)
    }

    nonisolated private static func finished(_ text: String, failed: Bool = false) -> T3ChatDB.Snapshot {
        T3ChatDB.Snapshot(text: text, activity: .writing, finished: true, failed: failed, pending: nil)
    }

    nonisolated private static let running = T3ChatDB.Snapshot(text: "", activity: .thinking, finished: false, failed: false, pending: nil)

    /// T3 Code under load can mark a run completed well before it writes the reply. Notchy used to give up after
    /// about a second and show "(No answer)" for a real answer.
    @Test(.timeLimit(.minutes(1)))
    func aReplyWrittenAfterTheRunFinishesStillShows() async {
        // Finished with no reply for 9 s of reads (far past the old one-second allowance, inside the grace), then the reply.
        let (result, reads) = await askWithScriptedReads { n, _ in Self.finished(n <= 9 ? "" : "Tokyo is the capital.") }
        #expect(result == .answer(text: "Tokyo is the capital.", sources: [], note: nil))
        #expect(reads == 10) // stopped reading as soon as the reply arrived
    }

    /// A reply that never arrives still ends the turn, with a message that says where to look, after exactly the
    /// default 10 s grace: long enough for a busy T3 Code, and bounded so a finished chat stops reading.
    @Test(.timeLimit(.minutes(1)))
    func aReplyThatNeverComesEndsWithAClearMessageAfterTheGrace() async {
        let (result, reads) = await askWithScriptedReads { _, _ in Self.finished("") }
        #expect(result == .failure(T3ChatEngine.noReplyMessage))
        #expect(T3ChatEngine.noReplyMessage.contains("Open the chat in T3 Code"))
        // The grace starts at read 1 (1 s on the fake clock) and runs out at read 11 (11 s): 10 s, no more, no less.
        #expect(reads == 11)
    }

    /// If the run goes back to work after looking finished (T3 Code resumed it), the next "finished, no reply" gets a
    /// fresh grace instead of the leftover of the first one.
    @Test(.timeLimit(.minutes(1)))
    func aRunThatResumesGetsAFreshReplyGrace() async {
        // 6 s per read: finished-empty at 6 s and 12 s, running at 18 s, finished-empty at 24 s and 30 s, reply at 36 s.
        // Without the reset, the grace would be measured from 6 s and run out at read 4 (24 s).
        let (result, reads) = await askWithScriptedReads(secondsPerRead: 6) { n, _ in
            switch n {
            case 3: return Self.running
            case 6...: return Self.finished("Tokyo is the capital.")
            default: return Self.finished("")
            }
        }
        #expect(result == .answer(text: "Tokyo is the capital.", sources: [], note: nil))
        #expect(reads == 6)
    }

    /// Stop (or New Chat) while Notchy waits for a late reply ends the turn right away, with no further reads.
    @Test(.timeLimit(.minutes(1)))
    func stopDuringTheReplyGraceEndsPromptly() async {
        let (result, reads) = await askWithScriptedReads { n, turn in
            if n == 3 { turn.stop() } // the user presses Stop in the middle of the grace
            return Self.finished("")
        }
        #expect(result == .failure("Stopped"))
        #expect(reads == 3)
    }

    /// A run that failed or was interrupted with no reply ends at once: there's no reply coming to wait for.
    @Test(.timeLimit(.minutes(1)))
    func aFailedRunWithoutAReplyEndsWithoutTheGrace() async {
        let (result, reads) = await askWithScriptedReads { _, _ in Self.finished("", failed: true) }
        #expect(result == .failure("Claude stopped without answering. Open the chat in T3 Code for details."))
        #expect(reads == 1)
    }

    @Test func noT3ShowsAHelpfulError() async {
        let agents = AgentsService()
        agents.overrideCLI(nil)
        let s = AssistantService(agents: agents, detectClaudeCode: { _ in .notInstalled }, resolver: .noKeys)
        s.choice = .claudeT3
        s.overrideAvailability([.claudeT3])
        s.send("Hi")
        await waitUntilIdle(s)
        #expect(s.messages.last?.isError == true)
        #expect(s.messages.last?.text.contains("T3 Code") == true)
    }
}

/// Every way the on-device model or the microphone can fail tells the person what to do next (an unsupported language,
/// Apple Intelligence not ready, a Mac mini with no microphone), never a raw system error.
@Suite("AI and voice errors say what to do next")
struct AIVoiceErrorCopyTests {
    static let nextSteps = ["Try again", "try again", "ask Claude", "Ask Claude", "Try asking Claude", "Click New chat", "Type your question instead",
                            "System Settings", "Connect one"]

    static func saysWhatToDo(_ message: String) -> Bool {
        nextSteps.contains { message.contains($0) } && message.hasSuffix(".") && !message.contains("Oops")
            && !message.contains("!") && !message.contains("Error Domain")
    }

    @Test func voiceFailuresSayWhatToDo() {
        struct SystemFailure: Error {}
        let messages = [VoiceService.noMicrophone, VoiceService.noSpeechRecognition,
                        VoiceService.startFailure(EngineError(VoiceService.noMicrophone)),
                        VoiceService.startFailure(SystemFailure()),
                        VoiceService.startFailure(NSError(domain: "com.apple.coreaudio.avfaudio", code: -10868))]
        for m in messages { #expect(Self.saysWhatToDo(m), "\(m)") }
        #expect(VoiceService.startFailure(EngineError(VoiceService.noMicrophone)) == VoiceService.noMicrophone)
    }

    @Test func onDeviceFailuresSayWhatToDo() {
        #expect(Self.saysWhatToDo(OnDeviceEngine.genericFailure))
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            typealias E = LanguageModelSession.GenerationError
            let context = E.Context(debugDescription: "test")
            let errors: [E] = [.exceededContextWindowSize(context), .assetsUnavailable(context), .guardrailViolation(context),
                               .unsupportedGuide(context), .unsupportedLanguageOrLocale(context), .decodingFailure(context),
                               .rateLimited(context), .concurrentRequests(context)]
            for e in errors {
                let m = OnDeviceEngine.failureMessage(for: e)
                #expect(Self.saysWhatToDo(m), "\(e): \(m)")
                #expect(!m.contains("test"))
            }
            #expect(OnDeviceEngine.failureMessage(for: E.unsupportedLanguageOrLocale(context)).contains("language"))
            struct Other: Error {}
            #expect(OnDeviceEngine.failureMessage(for: Other()) == OnDeviceEngine.genericFailure)
        }
        #endif
    }
}
