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
            && FileManager.default.isExecutableFile(atPath: path) && !isWorldWritable(path)
    }

    /// True if anyone else on the Mac could have replaced this program, so it's never run (it would see every question):
    /// - the program, or a link to it, belongs to another user (not you or the system), or is writable by its group or everyone;
    /// - any folder above the link or the real program is writable by everyone without the sticky bit (anyone could
    ///   rename it and put their own in its place); the folder holding it can't be writable by everyone at all.
    static func isWorldWritable(_ path: String, uid: uid_t = getuid()) -> Bool {
        let given = URL(fileURLWithPath: path)
        let real = given.resolvingSymlinksInPath()
        func info(_ p: String) -> (mode: Int, owner: uid_t)? {
            var st = stat()
            guard lstat(p, &st) == 0 else { return nil }
            return (Int(st.st_mode), st.st_uid)
        }
        // The program and the link itself: yours or the system's, and not writable by everyone.
        // (A link's own permission bits mean nothing on macOS, so a link is checked for its owner only.)
        for p in Set([given.path, real.path]) {
            guard let f = info(p), f.owner == uid || f.owner == 0 else { return true }
            let isLink = f.mode & Int(S_IFMT) == Int(S_IFLNK)
            // Writable by its group or by everyone: someone else could rewrite it in place.
            if !isLink && f.mode & 0o022 != 0 { return true }
        }
        // Every folder above the link and above the real program.
        for start in [given.deletingLastPathComponent().resolvingSymlinksInPath(), real.deletingLastPathComponent()] {
            var dir = start, isParent = true
            while true {
                guard let d = info(dir.path) else { return true }
                let worldWritable = d.mode & 0o002 != 0, sticky = d.mode & 0o1000 != 0
                if worldWritable && (isParent || !sticky) { return true }
                if dir.path == "/" { break }
                dir = dir.deletingLastPathComponent()
                isParent = false
            }
        }
        return false
    }

    /// Finds a working `claude`: it must be executable and answer `--version` like Claude Code does. Runs `Process`,
    /// so call it off the main thread.
    static func detect(systemPaths: [String] = ClaudeCodeCLI.systemPaths(),
                       pathEnv: String? = ProcessInfo.processInfo.environment["PATH"],
                       home: String = NSHomeDirectory(), versionTimeout: TimeInterval = 5,
                       shouldContinue: @Sendable () -> Bool = { true }) -> ClaudeCodeStatus {
        var firstProblem: ClaudeCodeStatus?
        for path in candidates(systemPaths: systemPaths, pathEnv: pathEnv) where isExecutable(path) {
            // Switched off (or otherwise no longer wanted) while looking: no further candidate is launched.
            guard shouldContinue() else { break }
            if let output = versionOutput(of: path, home: home, timeout: versionTimeout, shouldContinue: shouldContinue),
               output.contains("Claude Code") {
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

    /// Runs `claude --version` with a real time limit (5 seconds by default): the output is read on its own queue, so a
    /// program that never answers (or whose child keeps the pipe open) can't hold the caller up. Nothing from the user
    /// is involved.
    static func versionOutput(of path: String, home: String = NSHomeDirectory(), timeout: TimeInterval = 5,
                              shouldContinue: @Sendable () -> Bool = { true }) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["--version"]
        p.environment = environment(for: path, home: home)
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        let out = Pipe()
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exited.signal() }
        do { try p.run() } catch { return nil }

        let box = DataBox()
        let stopReading = DataFlag()
        let drained = DispatchGroup()
        drained.enter()
        runOnNewThread {
            // Stops when the probe is over, and closes its own end: nothing is left behind if a child keeps the pipe open.
            let fd = out.fileHandleForReading.fileDescriptor
            while let chunk = readPipeChunk(fd, stop: { stopReading.isSet }) { box.append(chunk, limit: 2_000) }
            try? out.fileHandleForReading.close()
            drained.leave()
        }
        defer { stopReading.set() }
        // Waits in short steps so a stop request (Claude Code switched off) ends the probe too.
        let deadline = DispatchTime.now() + timeout
        var done = false
        while !done {
            if exited.wait(timeout: min(.now() + 0.25, deadline)) == .success { done = true; break }
            if DispatchTime.now() >= deadline || !shouldContinue() { break }
        }
        guard done else {
            // Stuck (or no longer wanted): kill it and move on. The reader is abandoned and ends by itself once the pipe closes.
            kill(p.processIdentifier, SIGKILL)
            return nil
        }
        // The process is done; something it started could still hold the pipe open, so don't wait long for the rest.
        _ = drained.wait(timeout: .now() + 3)
        guard p.terminationStatus == 0 else { return nil }
        return String(decoding: box.value, as: UTF8.self)
    }

    /// Variables that would switch `claude` away from the user's own Claude Code sign-in: an API key or token, or a cloud
    /// provider (Amazon Bedrock, Google Vertex AI, Microsoft Foundry), which would send the questions there and bill
    /// that account. Notchy never passes them on; Claude Code then uses whatever it's signed in with.
    static let billingVariables = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_USE_BEDROCK",
                                   "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY"]

    /// Inherited variables `claude` never gets: the billing switches above, anything else that points Claude Code at
    /// another server, account or config (`ANTHROPIC_*`, `CLAUDE_CODE_*`, `CLAUDE_CONFIG_DIR`), and variables that inject
    /// code into the process it starts (`NODE_OPTIONS`, `DYLD_*`).
    static func isScrubbed(_ key: String) -> Bool {
        billingVariables.contains(key) || key.hasPrefix("ANTHROPIC_") || key.hasPrefix("CLAUDE_CODE_")
            || key == "CLAUDE_CONFIG_DIR" || key == "NODE_OPTIONS" || key.hasPrefix("DYLD_")
    }

    /// The environment for `claude`: the app's own, plus the usual install folders on PATH (apps launched from the Dock
    /// get a short PATH, and npm installs need `node` to be findable).
    static func environment(for executable: String, base: [String: String] = ProcessInfo.processInfo.environment,
                            home: String = NSHomeDirectory()) -> [String: String] {
        var env = base
        // Questions use the sign-in the user gave Claude Code itself: an API key, token or cloud-provider switch that
        // Notchy happened to inherit must never send them somewhere else (or bill another account) instead.
        for key in env.keys where isScrubbed(key) { env.removeValue(forKey: key) }
        let extra = [URL(fileURLWithPath: executable).deletingLastPathComponent().path, home + "/.local/bin",
                     "/opt/homebrew/bin", "/usr/local/bin"]
        let existing = (base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        var seen = Set<String>()
        env["PATH"] = (extra + existing).filter { seen.insert($0).inserted }.joined(separator: ":")
        return env
    }
}

/// Reads what's available from a pipe, waiting in short steps so a stop request (cancel, timeout, the probe being over)
/// is noticed even when nothing arrives or something the program started keeps the pipe open. Nil means the end, or
/// stopped.
func readPipeChunk(_ fd: Int32, stop: () -> Bool) -> Data? {
    var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    var buffer = [UInt8](repeating: 0, count: 65_536)
    while !stop() {
        let ready = poll(&pfd, 1, 250)
        if ready < 0 { if errno == EINTR { continue }; return nil }
        if ready == 0 { continue }
        let n = read(fd, &buffer, buffer.count)
        if n > 0 { return Data(buffer[0..<n]) }
        if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
        return nil
    }
    return nil
}

/// Writes everything to a pipe without ever blocking for long: it waits in short steps, so `stop` (the run is over, the
/// program has exited) is noticed even if the other end never reads. The pipe is closed at the end, which is the EOF the
/// program waits for.
func writeAll(_ data: Data, to handle: FileHandle, stop: () -> Bool) {
    let fd = handle.fileDescriptor
    _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    data.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        var offset = 0
        while offset < raw.count && !stop() {
            let n = write(fd, base + offset, raw.count - offset)
            if n > 0 { offset += n; continue }
            if n < 0 && errno == EINTR { continue }
            if n < 0 && errno == EAGAIN {
                var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                _ = poll(&pfd, 1, 250)
                continue
            }
            return // the program closed its end, or something else went wrong
        }
    }
    try? handle.close()
}

/// Starts a thread right away. Pipe readers must not wait in line behind other queued work: on a busy Mac that could
/// make them miss the deadline that decides the outcome.
func runOnNewThread(_ body: @escaping @Sendable () -> Void) {
    let t = Thread(block: body)
    t.qualityOfService = .userInitiated
    t.start()
}

/// A yes/no signal between threads.
final class DataFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    func set(to value: Bool = true) { lock.lock(); flag = value; lock.unlock() }
}

/// Bytes collected on one thread and read on another.
final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = Data()
    var value: Data { lock.lock(); defer { lock.unlock() }; return stored }
    func append(_ chunk: Data, limit: Int) {
        lock.lock(); defer { lock.unlock() }
        if stored.count < limit { stored.append(chunk.prefix(limit - stored.count)) }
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
            "--setting-sources", "",                         // none of the user's or project's settings (and so no hooks)
            "--settings", #"{"disableAllHooks":true}"#,      // and hooks off, in case a settings file still loads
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

    /// What goes to Claude Code's stdin: the chat so far (it keeps no session), then the new question. `inherited` is the
    /// earlier chat another engine handed over; it keeps going along while the turn history leaves room for it.
    static func stdinText(question: String, inherited: String? = nil, history: [Turn]) -> String {
        var parts: [String] = []
        var kept: [Turn] = []
        var budget = maxHistoryCharacters
        for t in history.suffix(maxHistoryTurns).reversed() {
            budget -= t.question.count + t.answer.count
            if budget < 0 { break }
            kept.insert(t, at: 0)
        }
        if let inherited, !inherited.isEmpty, budget > 0 {
            parts.append(budget >= inherited.count ? inherited : "…" + String(inherited.suffix(budget)))
        }
        if !kept.isEmpty {
            if parts.isEmpty { parts.append("Earlier in this chat:") } // a handed-over chat has its own heading
            parts.append(kept.map { "User: \($0.question)\n\nAssistant: \($0.answer)" }.joined(separator: "\n\n"))
        }
        if !parts.isEmpty { parts.append("The user now writes:") }
        parts.append(question)
        return parts.joined(separator: "\n\n")
    }
}

// MARK: - Reading the output

/// Reads Claude Code's `stream-json` output one line at a time, tolerating anything unexpected: unknown event types are
/// skipped and lines that aren't JSON are counted and ignored.
struct ClaudeCodeStreamParser {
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
    /// (The blank lines between messages count against the limit too.)
    var text: String {
        let joined = order.compactMap { texts[$0] }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        return joined.count > Self.maxCharacters ? String(joined.prefix(Self.maxCharacters)) : joined
    }

    /// The answer to show: the `result` text when present, otherwise what was streamed.
    var answer: String {
        // The final result obeys the same limit as everything streamed.
        let r = String(resultText?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxCharacters) ?? "")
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
        guard obj["subtype"] as? String == "init" else { return }
        // Notchy turns every tool off, so the list must be empty. Anything listed at all (a known tool, an MCP tool, or
        // one a future version adds) stops the run: fail closed rather than trust a list of names. Same for MCP servers.
        let tools = obj["tools"] as? [Any] ?? []
        let servers = obj["mcp_servers"] as? [Any] ?? []
        if !tools.isEmpty || !servers.isEmpty { hasForbiddenTools = true }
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
        // The complete message is authoritative; keep whichever copy is longer. The streamed copy it replaces isn't
        // counted twice, and all messages together stay within the one limit (the end is cut off, never skipped).
        let previous = texts[id]?.count ?? 0
        guard joined.count >= previous else { return }
        let room = Self.maxCharacters - (total - previous)
        guard room >= previous else { return }
        let kept = joined.count <= room ? joined : String(joined.prefix(room))
        total += kept.count - previous
        texts[id] = kept
        activity = .writing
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
        guard let id = currentID, total < Self.maxCharacters else { return }
        let piece = total + t.count <= Self.maxCharacters ? t : String(t.prefix(Self.maxCharacters - total))
        texts[id, default: ""] += piece
        total += piece.count
        activity = .writing
    }
}

/// Cuts the output into lines. A line longer than the limit is thrown away up to its newline (not just its first part),
/// and reading carries on with the next one. A last line without a newline still counts.
struct ClaudeCodeLineSplitter {
    let maxBytes: Int
    private var buffer = Data()
    private var discarding = false
    /// How many oversized lines were dropped.
    private(set) var discarded = 0

    init(maxBytes: Int = ClaudeCodeRun.maxLineBytes) { self.maxBytes = maxBytes }

    mutating func feed(_ chunk: Data) -> [Data] {
        var lines: [Data] = []
        var rest = chunk
        while !rest.isEmpty {
            if let newline = rest.firstIndex(of: 0x0A) {
                let piece = rest[rest.startIndex..<newline]
                rest = Data(rest[(newline + 1)...])
                if discarding { discarding = false; continue }
                if buffer.count + piece.count > maxBytes { discarded += 1; buffer = Data(); continue }
                buffer.append(piece)
                lines.append(buffer)
                buffer = Data()
            } else {
                if !discarding {
                    if buffer.count + rest.count > maxBytes { discarding = true; discarded += 1; buffer = Data() } else { buffer.append(rest) }
                }
                rest = Data()
            }
        }
        return lines
    }

    /// The unfinished last line, if there is one worth reading.
    mutating func finish() -> Data? {
        defer { buffer = Data(); discarding = false }
        return discarding || buffer.isEmpty ? nil : buffer
    }
}

// MARK: - Running it

/// One run of `claude`: launches it, feeds the question through stdin, reads the stream on a background thread and
/// reports throttled progress (about 20 updates a second) through `events`. Cancel (or the timeout) terminates it.
final class ClaudeCodeRun: @unchecked Sendable {
    enum Failure: Equatable, Sendable {
        case launch, notSignedIn, timedOut, unsupportedFlag, unsafeTools, blockedByPolicy, cli(String), exited(Int32), empty

        var message: String {
            switch self {
            case .launch: "Claude Code wouldn't start. Open Terminal and run claude to check it, or turn it off in Settings → Connections → AI."
            case .notSignedIn: "Claude Code isn't signed in. Open Terminal and run claude once to sign in, then ask again."
            case .timedOut: "Claude Code took too long to answer. Try again, or pick another answer source in Settings → Connections → AI."
            case .unsupportedFlag: "This version of Claude Code is too old for Notchy. Open Terminal and run claude update."
            case .unsafeTools: "This version of Claude Code wouldn't turn its tools off, so Notchy didn't use it. Open Terminal and run claude update."
            case .blockedByPolicy: "Your organization's Claude Code settings don't let Notchy turn its tools off, so Notchy can't use it. Pick another answer source in Settings → Connections → AI, or turn Claude Code off there."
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

    /// How long the pipes may stay open after `claude` itself has exited.
    private static let drainGrace: TimeInterval = 2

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
        let exited = DispatchSemaphore(value: 0)
        let exitedAt = Box<Date?>(nil)
        p.terminationHandler = { _ in exitedAt.value = Date(); exited.signal() }
        do { try p.run() } catch { finish(.failure(.launch)); return }
        lock.lock(); process = p; let stop = cancelled || finished; lock.unlock()
        if stop { Self.terminate(p) }

        // The question goes in through stdin. A process that exits early must not kill Notchy with SIGPIPE, and a helper
        // that holds stdin open without reading must not keep the writer (and the question) alive after the run is over.
        let inHandle = inPipe.fileHandleForWriting
        _ = fcntl(inHandle.fileDescriptor, F_SETNOSIGPIPE, 1)
        let input = stdin
        runOnNewThread { [self] in
            writeAll(input, to: inHandle) { isOver || exitedAt.value != nil }
        }

        // Reading stops when the run is over, or shortly after `claude` has exited (a program it started could
        // otherwise hold the pipes open forever).
        let shouldStop: () -> Bool = { [self] in
            if isOver { return true }
            if let at = exitedAt.value, Date().timeIntervalSince(at) > Self.drainGrace { return true }
            return false
        }

        // Keep the end of stderr (to recognize sign-in and unknown-flag errors). It is never shown or logged.
        let errGroup = DispatchGroup()
        let errBox = Box<String>("")
        errGroup.enter()
        // Its own thread, started right away: waiting in a queue on a busy Mac could miss the deadline and lose the
        // "unknown option" / sign-in text the outcome depends on.
        let errFD = errPipe.fileHandleForReading.fileDescriptor
        runOnNewThread {
            var tail = Data()
            while let chunk = readPipeChunk(errFD, stop: shouldStop) {
                tail.append(chunk)
                if tail.count > 8_192 { tail = tail.suffix(8_192) }
            }
            errBox.value = String(decoding: tail, as: UTF8.self)
            errGroup.leave()
        }

        var parser = ClaudeCodeStreamParser()
        var splitter = ClaudeCodeLineSplitter()
        var lastText = "", lastActivity = parser.activity
        var lastEmit = Date.distantPast
        let outFD = outPipe.fileHandleForReading.fileDescriptor
        while let chunk = readPipeChunk(outFD, stop: shouldStop) {
            for line in splitter.feed(chunk) { parser.feed(line) }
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
        for _ in 0..<splitter.discarded { parser.noteMalformed() }
        if let last = splitter.finish() { parser.feed(last) }

        // Make sure `claude` is gone (cancel, timeout and unsafe tools already asked it to stop), without waiting
        // forever, then let the readers finish and close our ends of the pipes.
        if isOver { Self.terminate(p) }
        var hasExited = exited.wait(timeout: .now() + 5) == .success
        if !hasExited { kill(p.processIdentifier, SIGKILL); hasExited = exited.wait(timeout: .now() + 2) == .success }
        _ = errGroup.wait(timeout: .now() + 3)
        try? outPipe.fileHandleForReading.close()
        try? errPipe.fileHandleForReading.close()

        lock.lock(); let wasCancelled = cancelled, didTimeOut = timedOut; lock.unlock()
        if wasCancelled { finish(.cancelled); return }
        if didTimeOut { finish(.failure(.timedOut)); return }
        finish(Self.outcome(parser: parser, status: hasExited ? p.terminationStatus : -1, stderr: errBox.value))
    }

    private final class Box<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) { stored = value }
        var value: Value {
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
        if looksLikeManagedPolicyBlock(diagnostics) { return .failure(.blockedByPolicy) }
        if diagnostics.lowercased().contains("unknown option") { return .failure(.unsupportedFlag) }
        if status != 0 { return .failure(.exited(status)) }
        return .failure(.empty)
    }

    /// An admin-managed MCP setup (`managed-mcp.json`) makes Claude Code refuse `--strict-mcp-config`. Retrying without
    /// the flag would leave MCP servers on, so this is an answer, not something to work around.
    static func looksLikeManagedPolicyBlock(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.contains("managed-mcp") || t.contains("enterprise mcp config")
            || (t.contains("strict-mcp-config") && t.contains("managed"))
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

    /// The environment `claude` starts from (the app's own); tests replace it.
    var baseEnvironment = ProcessInfo.processInfo.environment
    var folder = ClaudeCodeEngine.defaultFolder
    var timeout = ClaudeCodeEngine.defaultTimeout

    /// The `claude` to run (set from detection). Nil means not installed.
    var executable: String?
    /// Reached for actions in a reply; always the confirming handler.
    var actionHandler: ActionHandler?
    /// Called after a failure, so the app can check whether `claude` is still there and stop using it when it can't answer.
    var onFailure: ((ClaudeCodeRun.Failure) -> Void)?
    private(set) var history: [ClaudeCodeCommand.Turn] = []
    /// The earlier chat another engine handed over when this one joined mid-chat. It goes with every question until
    /// newer turns push it out of the history budget, or New Chat.
    private(set) var inherited: String?

    func reset() { history = []; inherited = nil }

    func ask(_ question: String, files: [ClaudeAttachment], context: String?,
             update: @escaping (EngineUpdate) -> Void) async -> EngineResult {
        guard let executable else {
            return .failure("Claude Code isn't installed. Open Settings → Connections → AI to set it up.")
        }
        guard files.isEmpty else {
            return .failure("Claude Code answers questions only. Use Claude via T3 Code or the Claude API for files.")
        }
        // New Chat (or Stop) before this turn started: it must not leave the old chat behind in the engine.
        guard !Task.isCancelled else { return .failure("Stopped") }
        if let context { history = []; inherited = context } // the router handed over the recent chat, which replaces older turns
        let stdin = Data(ClaudeCodeCommand.stdinText(question: question, inherited: inherited, history: history).utf8)
        let hasActions = actionHandler != nil
        let environment = ClaudeCodeCLI.environment(for: executable, base: baseEnvironment)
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
                onFailure?(f)
                return .failure(f.message)
            case .answer(let raw):
                var text = raw
                if let handler = actionHandler {
                    let (visible, found) = ActionTools.extractT3Actions(raw)
                    text = visible
                    // Only things that change something become proposals. Look-ups (agenda, to-dos, ...) would run before
                    // any confirmation and their results go nowhere, so they are never run from a Claude Code reply.
                    for (name, args) in found where ActionTools.spec(name)?.readOnly == false {
                        // A cancelled turn must not deliver actions into whatever chat replaced it.
                        guard !Task.isCancelled else { break }
                        let data = (try? JSONSerialization.data(withJSONObject: args)) ?? Data("{}".utf8)
                        _ = await handler(name, data)
                    }
                }
                // New Chat (or Stop) while the actions were being handled: this turn belongs to a chat that's gone.
                guard !Task.isCancelled else { return .failure("Stopped") }
                history.append(.init(question: question, answer: text))
                if history.count > ClaudeCodeCommand.maxHistoryTurns { history.removeFirst(history.count - ClaudeCodeCommand.maxHistoryTurns) }
                return .answer(text: text, sources: [], note: nil)
            }
        }
        onFailure?(.unsupportedFlag)
        return .failure(ClaudeCodeRun.Failure.unsupportedFlag.message)
    }

    /// Hides `NOTCHY_ACTION:` lines while the reply streams in.
    private static func visible(_ text: String) -> String {
        text.contains(ActionTools.t3Marker) ? ActionTools.extractT3Actions(text).text : text
    }
}
