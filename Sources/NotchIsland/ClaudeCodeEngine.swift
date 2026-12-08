import Foundation

// Claude Code engine: answers quick questions with the user's own `claude` command-line app, so it runs on their Claude
// plan without T3 Code. Notchy never sees Claude credentials and never offers a login: it only runs the app the user
// installed and signed in to themselves (Anthropic doesn't allow third-party apps to use claude.ai logins).
//
// Safety, in order of importance:
//   • No tools. Every built-in tool is off, no MCP servers load, permissions are "deny anything that would ask", and
//     the folder it runs in is empty. It can only answer in text.
//   • No shell. `Process` with an argument array. The question goes in through stdin, never the command line.
//   • Actions use the same `NOTCHY_ACTION:` reply lines as Claude via T3 Code and always become Confirm proposals.
//   • Nothing runs at idle: it's detected once, again when Settings opens or after a failure, and launched per question.

// MARK: - Finding the app

struct ClaudeCodeStatus: Equatable, Sendable {
    var path: String?
    var version: String?
    /// Why a file named `claude` was found but can't be used.
    var problem: String?

    var isUsable: Bool { path != nil && problem == nil }
    static let notInstalled = ClaudeCodeStatus()

    var note: String {
        if let problem { return problem }
        guard path != nil else { return "Not installed" }
        return version.map { "Found · version \($0)" } ?? "Found"
    }
}

enum ClaudeCodeCLI {
    /// Where Claude Code installs itself (besides PATH), most common first.
    static func systemPaths(home: String = NSHomeDirectory()) -> [String] {
        [home + "/.local/bin/claude", home + "/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    }

    /// Absolute candidate paths: the usual install spots, then each PATH entry. Relative PATH entries are ignored so a
    /// file named `claude` in whatever folder Notchy happens to be in can never be picked up.
    static func candidates(systemPaths: [String], pathEnv: String?) -> [String] {
        var out: [String] = []
        for p in systemPaths + (pathEnv ?? "").split(separator: ":").filter { $0.hasPrefix("/") }.map({ String($0) + "/claude" })
        where !out.contains(p) { out.append(p) }
        return out
    }

    static func isExecutable(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: path)
    }

    /// Finds a working `claude`: it must be executable and answer `--version` like Claude Code does. Runs `Process`,
    /// so call it off the main thread.
    static func detect(systemPaths: [String] = ClaudeCodeCLI.systemPaths(),
                       pathEnv: String? = ProcessInfo.processInfo.environment["PATH"],
                       home: String = NSHomeDirectory()) -> ClaudeCodeStatus {
        var firstProblem: ClaudeCodeStatus?
        for path in candidates(systemPaths: systemPaths, pathEnv: pathEnv) where isExecutable(path) {
            if let output = versionOutput(of: path, home: home), output.contains("Claude Code") {
                return ClaudeCodeStatus(path: path, version: parseVersion(output), problem: nil)
            }
            firstProblem = firstProblem ?? ClaudeCodeStatus(path: path, version: nil,
                                                            problem: "Found, but it didn't start. Run claude in Terminal to check it.")
        }
        return firstProblem ?? .notInstalled
    }

    /// "2.1.339 (Claude Code)" → "2.1.339".
    static func parseVersion(_ output: String) -> String? {
        guard let first = output.split(whereSeparator: \.isWhitespace).first, first.first?.isNumber == true else { return nil }
        return String(first)
    }

    /// Runs `claude --version` (5 second limit). Nothing from the user is involved.
    static func versionOutput(of path: String, home: String = NSHomeDirectory()) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["--version"]
        p.environment = environment(for: path, home: home)
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        let out = Pipe()
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: killer)
        let data = (try? out.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit()
        killer.cancel()
        guard p.terminationStatus == 0 else { return nil }
        return String(decoding: data.prefix(2_000), as: UTF8.self)
    }

    /// The environment for `claude`: the app's own, plus the usual install folders on PATH (apps launched from the Dock
    /// get a short PATH, and npm installs need `node` to be findable).
    static func environment(for executable: String, base: [String: String] = ProcessInfo.processInfo.environment,
                            home: String = NSHomeDirectory()) -> [String: String] {
        var env = base
        let extra = [URL(fileURLWithPath: executable).deletingLastPathComponent().path, home + "/.local/bin",
                     "/opt/homebrew/bin", "/usr/local/bin"]
        let existing = (base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        var seen = Set<String>()
        env["PATH"] = (extra + existing).filter { seen.insert($0).inserted }.joined(separator: ":")
        return env
    }
}

// MARK: - The command

enum ClaudeCodeCommand {
    /// Flags every run needs. None of them contains anything the user typed.
    static func arguments(systemPrompt: String, minimal: Bool = false) -> [String] {
        var args = [
            "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--tools", "",                                   // no built-in tools at all
            "--permission-mode", "dontAsk",                  // anything that would ask is denied
            "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#, // no MCP servers
            "--no-session-persistence",                      // nothing saved in Claude Code's history
            "--system-prompt", systemPrompt,
        ]
        // Extra guards that older versions may not know. If one is refused, the run is retried without them.
        if !minimal {
            args += ["--permission-prompts", "none", "--disable-slash-commands", "--max-turns", "1"]
        }
        return args
    }

    static func systemPrompt(actions: Bool, now: Date = Date()) -> String {
        var s = """
        You are Claude, answering quick questions in Notchy, a small chat panel under a Mac's notch. Answer like a chat \
        assistant: lead with the answer, keep it short, use light Markdown. You have no tools: you can't browse the \
        web, read files or run commands, so if a question needs one of those, say so in one line.
        """
        if actions { s += " " + ActionTools.t3Instructions() }
        s += " Now is \(ActionTools.nowString(now))."
        return s
    }

    struct Turn: Equatable {
        let question: String
        let answer: String
    }

    static let maxHistoryTurns = 10
    static let maxHistoryCharacters = 30_000

    /// What goes to Claude Code's stdin: earlier turns of this chat (it keeps no session), then the new question.
    static func stdinText(question: String, context: String?, history: [Turn]) -> String {
        var parts: [String] = []
        if let context {
            parts.append(context)
        } else if !history.isEmpty {
            var kept: [Turn] = []
            var budget = maxHistoryCharacters
            for t in history.suffix(maxHistoryTurns).reversed() {
                budget -= t.question.count + t.answer.count
                if budget < 0 { break }
                kept.insert(t, at: 0)
            }
            if !kept.isEmpty {
                parts.append("Earlier in this chat:\n" + kept.map { "User: \($0.question)\n\nAssistant: \($0.answer)" }.joined(separator: "\n\n"))
                parts.append("The user now writes:")
            }
        }
        parts.append(question)
        return parts.joined(separator: "\n\n")
    }
}

// MARK: - Reading the output

/// Reads Claude Code's `stream-json` output one line at a time, tolerating anything unexpected: unknown event types are
/// skipped and lines that aren't JSON are counted and ignored.
struct ClaudeCodeStreamParser {
    /// Tools that must never be available. If the app lists any, the run is stopped.
    static let forbiddenTools: Set<String> = ["Bash", "Edit", "Write", "MultiEdit", "NotebookEdit", "PowerShell", "WebFetch",
                                              "WebSearch", "Task", "Agent", "Read", "Glob", "Grep", "KillShell", "BashOutput"]
    static let maxCharacters = 100_000

    private var order: [String] = []
    private var texts: [String: String] = [:]
    private var currentID: String?
    private var total = 0

    private(set) var activity: StreamAccumulator.Activity = .thinking
    /// The final answer from the `result` event, when there was one.
    private(set) var resultText: String?
    private(set) var sawResult = false
    /// The `result` event said the run failed; its text says why.
    private(set) var errorText: String?
    private(set) var hasForbiddenTools = false
    private(set) var malformedLines = 0
    /// Non-JSON output, kept (briefly) only to recognize sign-in problems.
    private(set) var strayText = ""

    /// Everything the assistant has written so far.
    var text: String { order.compactMap { texts[$0] }.filter { !$0.isEmpty }.joined(separator: "\n\n") }

    /// The answer to show: the `result` text when present, otherwise what was streamed.
    var answer: String {
        let r = resultText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return r.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : r
    }

    mutating func noteMalformed() { malformedLines += 1 }

    mutating func feed(_ line: Data) {
        guard line.contains(where: { $0 != 0x20 && $0 != 0x0D && $0 != 0x09 }) else { return }
        guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else {
            malformedLines += 1
            if strayText.count < 500 { strayText += String(decoding: line.prefix(500), as: UTF8.self) + "\n" }
            return
        }
        switch obj["type"] as? String {
        case "system": system(obj)
        case "stream_event": streamEvent(obj)
        case "assistant": assistant(obj)
        case "result": result(obj)
        default: break
        }
    }

    private mutating func system(_ obj: [String: Any]) {
        guard obj["subtype"] as? String == "init", let tools = obj["tools"] as? [Any] else { return }
        for case let name as String in tools where Self.forbiddenTools.contains(name) || name.hasPrefix("mcp__") {
            hasForbiddenTools = true
        }
    }

    private mutating func streamEvent(_ obj: [String: Any]) {
        // Output from a sub-agent isn't the answer.
        if let parent = obj["parent_tool_use_id"] as? String, !parent.isEmpty { return }
        guard let event = obj["event"] as? [String: Any] else { return }
        switch event["type"] as? String {
        case "message_start":
            let id = (event["message"] as? [String: Any])?["id"] as? String ?? "message-\(order.count)"
            select(id)
        case "content_block_start":
            if let block = event["content_block"] as? [String: Any], block["type"] as? String == "text",
               let t = block["text"] as? String, !t.isEmpty { append(t) }
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any] else { return }
            switch delta["type"] as? String {
            case "text_delta": if let t = delta["text"] as? String { append(t) }
            case "thinking_delta": if text.isEmpty { activity = .thinking }
            default: break
            }
        default: break
        }
    }

    private mutating func assistant(_ obj: [String: Any]) {
        guard let message = obj["message"] as? [String: Any] else { return }
        let content = message["content"] as? [[String: Any]] ?? []
        let joined = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        guard !joined.isEmpty else { return }
        let id = message["id"] as? String ?? currentID ?? "message-\(order.count)"
        select(id)
        // The complete message is authoritative; keep whichever copy is longer.
        if joined.count >= (texts[id]?.count ?? 0), joined.count <= Self.maxCharacters {
            total += joined.count - (texts[id]?.count ?? 0)
            texts[id] = joined
            activity = .writing
        }
    }

    private mutating func result(_ obj: [String: Any]) {
        sawResult = true
        resultText = obj["result"] as? String
        if obj["is_error"] as? Bool == true {
            errorText = (resultText?.isEmpty == false ? resultText : nil) ?? "It stopped with an error."
        }
    }

    private mutating func select(_ id: String) {
        currentID = id
        if texts[id] == nil { texts[id] = ""; order.append(id) }
    }

    private mutating func append(_ t: String) {
        if currentID == nil { select("message-\(order.count)") }
        guard let id = currentID, total + t.count <= Self.maxCharacters else { return }
        texts[id, default: ""] += t
        total += t.count
        activity = .writing
    }
}

// MARK: - Running it

/// One run of `claude`: launches it, feeds the question through stdin, reads the stream on a background thread and
/// reports throttled progress (about 20 updates a second) through `events`. Cancel (or the timeout) terminates it.
final class ClaudeCodeRun: @unchecked Sendable {
    enum Failure: Equatable, Sendable {
        case launch, notSignedIn, timedOut, unsupportedFlag, unsafeTools, cli(String), exited(Int32), empty

        var message: String {
            switch self {
            case .launch: "Claude Code wouldn't start. Open Terminal and run claude to check it, or turn it off in Settings → Connections → AI."
            case .notSignedIn: "Claude Code isn't signed in. Open Terminal and run claude once to sign in, then ask again."
            case .timedOut: "Claude Code took too long to answer. Try again, or pick another answer source in Settings → Connections → AI."
            case .unsupportedFlag: "This version of Claude Code is too old for Notchy. Open Terminal and run claude update."
            case .unsafeTools: "This version of Claude Code wouldn't turn its tools off, so Notchy didn't use it. Open Terminal and run claude update."
            case .cli(let why): "Claude Code couldn't answer: \(why)"
            case .exited(let code): "Claude Code stopped unexpectedly (code \(code)). Open Terminal and run claude to see what's wrong."
            case .empty: "Claude Code didn't send an answer. Try again."
            }
        }
    }

    enum Outcome: Equatable, Sendable {
        case answer(String)
        case failure(Failure)
        case cancelled
    }

    enum Event: Sendable {
        case progress(text: String, activity: StreamAccumulator.Activity)
        case done(Outcome)
    }

    static let maxLineBytes = 4_000_000
    static let minUpdateInterval: TimeInterval = 0.05

    let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private let executable: String
    private let arguments: [String]
    private let stdin: Data
    private let workingDirectory: URL
    private let timeout: TimeInterval
    private let environment: [String: String]

    private let lock = NSLock()
    private var process: Process?
    private var finished = false
    private var cancelled = false
    private var timedOut = false
    private var timeoutItem: DispatchWorkItem?

    init(executable: String, arguments: [String], stdin: Data, workingDirectory: URL, timeout: TimeInterval,
         environment: [String: String]) {
        (events, continuation) = AsyncStream<Event>.makeStream(of: Event.self)
        self.executable = executable
        self.arguments = arguments
        self.stdin = stdin
        self.workingDirectory = workingDirectory
        self.timeout = timeout
        self.environment = environment
    }

    func start() {
        let item = DispatchWorkItem { [weak self] in self?.expire() }
        lock.lock(); timeoutItem = item; lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: item)
        DispatchQueue.global(qos: .userInitiated).async { [self] in execute() }
    }

    /// Stops the run now. The answer so far is discarded.
    func cancel() {
        lock.lock(); cancelled = true; let p = process; lock.unlock()
        if let p { Self.terminate(p) }
        finish(.cancelled)
    }

    private func expire() {
        lock.lock(); timedOut = true; let p = process; lock.unlock()
        if let p { Self.terminate(p) }
        finish(.failure(.timedOut))
    }

    private func finish(_ outcome: Outcome) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let item = timeoutItem
        timeoutItem = nil
        lock.unlock()
        item?.cancel()
        continuation.yield(.done(outcome))
        continuation.finish()
    }

    private var isOver: Bool { lock.lock(); defer { lock.unlock() }; return finished || cancelled }

    private static func terminate(_ p: Process) {
        guard p.isRunning else { return }
        p.terminate()
        let pid = p.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if p.isRunning { kill(pid, SIGKILL) } }
    }

    private func execute() {
        try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        guard !isOver else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        p.environment = environment
        p.currentDirectoryURL = workingDirectory
        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = errPipe
        do { try p.run() } catch { finish(.failure(.launch)); return }
        lock.lock(); process = p; let stop = cancelled || finished; lock.unlock()
        if stop { Self.terminate(p) }

        // The question goes in through stdin. A process that exits early must not kill Notchy with SIGPIPE.
        let inHandle = inPipe.fileHandleForWriting
        _ = fcntl(inHandle.fileDescriptor, F_SETNOSIGPIPE, 1)
        let input = stdin
        DispatchQueue.global(qos: .userInitiated).async {
            try? inHandle.write(contentsOf: input)
            try? inHandle.close()
        }

        // Keep the end of stderr (to recognize sign-in and unknown-flag errors). It is never shown or logged.
        let errGroup = DispatchGroup()
        let errBox = Box()
        errGroup.enter()
        // Same priority as the stdout reader: on a busy Mac a lower one could miss the deadline below and lose the
        // "unknown option" / sign-in text the outcome depends on.
        DispatchQueue.global(qos: .userInitiated).async {
            var tail = Data()
            while let chunk = try? errPipe.fileHandleForReading.read(upToCount: 4_096), !chunk.isEmpty {
                tail.append(chunk)
                if tail.count > 8_192 { tail = tail.suffix(8_192) }
            }
            errBox.value = String(decoding: tail, as: UTF8.self)
            errGroup.leave()
        }

        var parser = ClaudeCodeStreamParser()
        var buffer = Data()
        var lastText = "", lastActivity = parser.activity
        var lastEmit = Date.distantPast
        let reader = outPipe.fileHandleForReading
        while let chunk = try? reader.read(upToCount: 65_536), !chunk.isEmpty {
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 0x0A) {
                parser.feed(Data(buffer[buffer.startIndex..<newline]))
                buffer.removeSubrange(buffer.startIndex...newline)
            }
            if buffer.count > Self.maxLineBytes { buffer.removeAll(); parser.noteMalformed() }
            if parser.hasForbiddenTools { Self.terminate(p); break }
            let text = parser.text
            if (text != lastText || parser.activity != lastActivity) && !isOver {
                let now = Date()
                if parser.activity != lastActivity || now.timeIntervalSince(lastEmit) >= Self.minUpdateInterval {
                    lastEmit = now
                    lastText = text
                    lastActivity = parser.activity
                    continuation.yield(.progress(text: text, activity: parser.activity))
                }
            }
        }
        if !buffer.isEmpty { parser.feed(buffer) }
        p.waitUntilExit()
        // stderr closes when `claude` exits; the limit only matters if something it started keeps it open.
        _ = errGroup.wait(timeout: .now() + 5)

        lock.lock(); let wasCancelled = cancelled, didTimeOut = timedOut; lock.unlock()
        if wasCancelled { finish(.cancelled); return }
        if didTimeOut { finish(.failure(.timedOut)); return }
        finish(Self.outcome(parser: parser, status: p.terminationStatus, stderr: errBox.value))
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = ""
        var value: String {
            get { lock.lock(); defer { lock.unlock() }; return stored }
            set { lock.lock(); stored = newValue; lock.unlock() }
        }
    }

    /// What a finished run means. Pure, so it can be tested without a process.
    static func outcome(parser: ClaudeCodeStreamParser, status: Int32, stderr: String) -> Outcome {
        if parser.hasForbiddenTools { return .failure(.unsafeTools) }
        let diagnostics = [parser.errorText ?? "", stderr, parser.strayText].joined(separator: "\n")
        if let error = parser.errorText {
            if looksLikeSignInProblem(diagnostics) { return .failure(.notSignedIn) }
            let line = error.split(whereSeparator: \.isNewline).first.map(String.init) ?? error
            return .failure(.cli(String(line.prefix(200))))
        }
        let answer = parser.answer
        if !answer.isEmpty && (parser.sawResult || status == 0) { return .answer(answer) }
        if looksLikeSignInProblem(diagnostics) { return .failure(.notSignedIn) }
        if diagnostics.lowercased().contains("unknown option") { return .failure(.unsupportedFlag) }
        if status != 0 { return .failure(.exited(status)) }
        return .failure(.empty)
    }

    static func looksLikeSignInProblem(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["not logged in", "/login", "invalid api key", "authentication", "unauthorized", "oauth token", "not signed in",
                "please sign in"].contains { t.contains($0) }
    }
}

// MARK: - The engine

@MainActor
final class ClaudeCodeEngine: ChatEngine {
    let kind = ChatEngineKind.claudeCode
    /// The default empty folder Claude Code runs in, so there's nothing for it to find.
    static let defaultFolder = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Notchy/ClaudeCode", isDirectory: true)
    static let defaultTimeout: TimeInterval = 180

    var folder = ClaudeCodeEngine.defaultFolder
    var timeout = ClaudeCodeEngine.defaultTimeout

    /// The `claude` to run (set from detection). Nil means not installed.
    var executable: String?
    /// Reached for actions in a reply; always the confirming handler.
    var actionHandler: ActionHandler?
    /// Called after a failure, so the app can check whether `claude` is still there.
    var onFailure: (() -> Void)?
    private(set) var history: [ClaudeCodeCommand.Turn] = []

    func reset() { history = [] }

    func ask(_ question: String, files: [ClaudeAttachment], context: String?,
             update: @escaping (EngineUpdate) -> Void) async -> EngineResult {
        guard let executable else {
            return .failure("Claude Code isn't installed. Open Settings → Connections → AI to set it up.")
        }
        guard files.isEmpty else {
            return .failure("Claude Code answers questions only. Use Claude via T3 Code or the Claude API for files.")
        }
        if context != nil { history = [] } // the router handed over the recent chat, which replaces older turns
        let stdin = Data(ClaudeCodeCommand.stdinText(question: question, context: context, history: history).utf8)
        let hasActions = actionHandler != nil
        let environment = ClaudeCodeCLI.environment(for: executable)
        update(EngineUpdate(activity: .thinking))

        for attempt in 0..<2 {
            let args = ClaudeCodeCommand.arguments(systemPrompt: ClaudeCodeCommand.systemPrompt(actions: hasActions), minimal: attempt == 1)
            let run = ClaudeCodeRun(executable: executable, arguments: args, stdin: stdin, workingDirectory: folder,
                                    timeout: timeout, environment: environment)
            run.start()
            var outcome = ClaudeCodeRun.Outcome.cancelled
            await withTaskCancellationHandler {
                for await event in run.events {
                    switch event {
                    case .progress(let text, let activity):
                        update(EngineUpdate(text: hasActions ? Self.visible(text) : text, activity: activity))
                    case .done(let o):
                        outcome = o
                    }
                }
            } onCancel: { run.cancel() }

            switch outcome {
            case .cancelled:
                return .failure("Stopped")
            case .failure(.unsupportedFlag) where attempt == 0:
                continue // an older version didn't know one of the extra guards: try again with only the essential flags
            case .failure(let f):
                onFailure?()
                return .failure(f.message)
            case .answer(let raw):
                var text = raw
                if let handler = actionHandler {
                    let (visible, found) = ActionTools.extractT3Actions(raw)
                    text = visible
                    for (name, args) in found {
                        // A cancelled turn must not deliver actions into whatever chat replaced it.
                        guard !Task.isCancelled else { break }
                        let data = (try? JSONSerialization.data(withJSONObject: args)) ?? Data("{}".utf8)
                        _ = await handler(name, data)
                    }
                }
                history.append(.init(question: question, answer: text))
                if history.count > ClaudeCodeCommand.maxHistoryTurns { history.removeFirst(history.count - ClaudeCodeCommand.maxHistoryTurns) }
                return .answer(text: text, sources: [], note: nil)
            }
        }
        onFailure?()
        return .failure(ClaudeCodeRun.Failure.unsupportedFlag.message)
    }

    /// Hides `NOTCHY_ACTION:` lines while the reply streams in.
    private static func visible(_ text: String) -> String {
        text.contains(ActionTools.t3Marker) ? ActionTools.extractT3Actions(text).text : text
    }
}
