import AppKit
import Combine

/// The AI tab: one running conversation in the notch, answered by Apple's on-device model, Claude Code, Claude via T3
/// Code or the Claude API (see ChatEngines.swift), with files dropped on the notch as context and a live activity while it works.
/// All state changes happen on the main thread.
final class AssistantService: ObservableObject {
    struct ChatMessage: Identifiable, Equatable {
        enum Role { case user, assistant }
        let id = UUID()
        let role: Role
        var text: String
        var attachmentNames: [String] = []
        var sources: [ClaudeSource] = []
        var isError = false
        var note: String?
        /// Which engine wrote this answer.
        var engine: ChatEngineKind?
        /// Things the AI did (or proposes to do) while answering.
        var actions: [ActionRecord] = []
    }

    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var attachments: [ClaudeAttachment] = []
    @Published private(set) var isStreaming = false
    @Published private(set) var activity: StreamAccumulator.Activity = .thinking
    /// The engine answering right now (or that answered last).
    @Published private(set) var activeEngine: ChatEngineKind?
    /// Something the T3 Code chat is waiting on (an approval or a question).
    @Published private(set) var pending: AgentsService.PendingRequest?
    @Published private(set) var available: Set<ChatEngineKind> = []
    @Published private(set) var statusNotes: [ChatEngineKind: String] = [:]
    @Published private(set) var checking = false
    @Published private(set) var credentialSource: ClaudeCredentialSource?
    /// Whether an API key is saved in Notchy's keychain. Starts false and is filled in by the first availability check,
    /// off the main thread: a slow Keychain (locked, securityd busy, iCloud Keychain syncing) must never freeze the notch.
    @Published private(set) var hasSavedKey = false
    @Published private(set) var testResult: (ok: Bool, message: String)?
    @Published var focusRequest = 0
    /// The last `focusRequest` the AI tab acted on (kept here: the tab view is rebuilt each time it opens).
    var handledFocusRequest = 0
    /// Text from a notchy://ask link, waiting to be placed in the composer (never sent automatically).
    @Published var linkDraft: String?
    /// A spoken question that arrived while an answer was still streaming, waiting in the composer.
    @Published var spokenDraft: String?
    /// A link's question that came while the panel was open: kept here, away from the screen, until the person opens the
    /// AI tab themselves or the panel closes (then a pop-up offers it). Not published: nothing redraws because of it.
    private(set) var heldLinkQuestion: String?
    /// Longest question a link may fill in.
    static let maxLinkQuestion = 4_000

    @Published var choice: EngineChoice = EngineChoice(rawValue: AppDefaults.store.string(forKey: "aiEngine") ?? "") ?? .auto {
        didSet { AppDefaults.store.set(choice.rawValue, forKey: "aiEngine") }
    }
    /// Whether the user's own Claude Code (the `claude` command) may answer questions. On by default once it's found.
    @Published var claudeCodeEnabled: Bool {
        didSet {
            defaults.set(claudeCodeEnabled, forKey: "claudeCodeEnabled")
            claudeCodeOptedOut.set(to: !claudeCodeEnabled)
            if claudeCodeEnabled != oldValue {
                claudeCodeProblem = nil
                // Off means off right away, not after the next refresh finishes.
                if !claudeCodeEnabled {
                    claudeCodeDetectGeneration &+= 1 // a detection that's running was cut short: its result doesn't count
                    available.remove(.claudeCode)
                    MainActor.assumeIsolated { claudeCodeEngine.executable = nil }
                }
                refreshAvailability()
            }
        }
    }
    /// Where `claude` was found on this Mac (checked once, then again only when Settings opens or after a failure).
    @Published private(set) var claudeCodeStatus = ClaudeCodeStatus.notInstalled
    /// Why Claude Code can't answer right now even though it was found (signed out, won't start, too old). While this is
    /// set, Automatic skips it so T3 Code or the API still answer; picking Claude Code yourself still shows the error.
    /// Cleared by a good answer, by Refresh in Settings, or by turning the switch off and on.
    @Published private(set) var claudeCodeProblem: String?
    /// Model for Claude via T3 Code.
    @Published var t3Model: ClaudeModel = ClaudeModel(rawValue: AppDefaults.store.string(forKey: "t3ChatModel") ?? "") ?? .default {
        didSet { AppDefaults.store.set(t3Model.rawValue, forKey: "t3ChatModel"); MainActor.assumeIsolated { t3Engine.model = t3Model.rawValue } }
    }
    /// Model, effort and web search for the Claude API.
    @Published var model: ClaudeModel = ClaudeModel(rawValue: AppDefaults.store.string(forKey: "claudeModel") ?? "") ?? .default {
        didSet { AppDefaults.store.set(model.rawValue, forKey: "claudeModel"); MainActor.assumeIsolated { apiEngine.model = model } }
    }
    @Published var effort: ClaudeEffort = ClaudeEffort(rawValue: AppDefaults.store.string(forKey: "claudeEffort") ?? "") ?? .default {
        didSet { AppDefaults.store.set(effort.rawValue, forKey: "claudeEffort"); MainActor.assumeIsolated { apiEngine.effort = effort } }
    }
    @Published var webSearch: Bool = AppDefaults.store.object(forKey: "claudeWebSearch") as? Bool ?? true {
        didSet { AppDefaults.store.set(webSearch, forKey: "claudeWebSearch"); MainActor.assumeIsolated { apiEngine.webSearch = webSearch } }
    }

    /// Called when an answer finishes (with its first line), so the notch can announce it if you're not looking.
    var onAnswer: ((String) -> Void)?

    var isConfigured: Bool { !available.isEmpty }
    var hasClaude: Bool { claudeCodeCanAnswer || canReadFiles }
    private var claudeCodeCanAnswer: Bool {
        available.contains(.claudeCode) && claudeCodeEnabled && (claudeCodeProblem == nil || choice == .claudeCode)
    }
    /// Whether "Ask Claude instead" can work for the last question. One that had files needs an engine that can open
    /// them (T3 Code or the API) and that this chat may use: text from a link keeps T3 Code out of the chat.
    /// Only in Automatic: a pinned engine would answer the retry itself, so the button would just repeat the question.
    var canAskClaudeInstead: Bool {
        guard choice == .auto, !chatHasMail, let last = messages.last(where: { $0.role == .user }) else { return false }
        let usable = chatHasLinkText ? available.subtracting([.claudeT3]) : available
        let filesOK = usable.contains(.claudeT3) || usable.contains(.claudeAPI)
        return last.attachmentNames.isEmpty ? (claudeCodeCanAnswer || filesOK) : filesOK
    }
    /// Claude Code can't open files, so asking about files needs T3 Code or the API.
    var canReadFiles: Bool { available.contains(.claudeT3) || available.contains(.claudeAPI) }
    /// The text currently streaming in (for the live activity).
    var streamingText: String { isStreaming ? (messages.last?.role == .assistant ? messages.last?.text ?? "" : "") : "" }
    /// Who's answering, for the live activity.
    var speaker: String { (activeEngine ?? .claudeT3).speaker }

    let agents: AgentsService
    /// Runs the AI's actions (timers, to-dos, events, toggles). The view model plugs in the services.
    @MainActor private(set) lazy var actions: ActionCenter = {
        let c = ActionCenter()
        c.onRecord = { [weak self] r in self?.record(r) }
        c.onUntrustedText = { [weak self] in self?.chatHasSyncedText = true }
        return c
    }()
    @MainActor private(set) lazy var onDevice: OnDeviceEngine = {
        let e = OnDeviceEngine()
        e.actionHandler = actionHandler
        return e
    }()
    @MainActor private(set) lazy var claudeCodeEngine: ClaudeCodeEngine = {
        let e = ClaudeCodeEngine()
        e.executable = claudeCodeStatus.path
        // Like T3 Code, replies are plain text Notchy parses, so every action needs confirming.
        e.actionHandler = confirmingActionHandler
        e.onFailure = { [weak self] failure in self?.claudeCodeFailed(failure) }
        return e
    }()
    @MainActor private(set) lazy var t3Engine: T3ChatEngine = {
        let e = T3ChatEngine(agents: agents, model: t3Model.rawValue)
        // Actions in a T3 Code reply always need confirming: Claude Code reads web pages and files that could carry
        // instructions, and its replies are plain text Notchy parses.
        e.actionHandler = confirmingActionHandler
        return e
    }()
    @MainActor private(set) lazy var apiEngine: ClaudeAPIEngine = {
        let e = ClaudeAPIEngine(resolver: resolver, session: session, model: model, effort: effort, webSearch: webSearch)
        e.actionHandler = actionHandler
        e.confirmingActionHandler = confirmingActionHandler
        return e
    }()

    /// Like `actionHandler`, but every action becomes a proposal the user confirms.
    private var confirmingActionHandler: ActionHandler {
        { [weak self] name, data in
            let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            return await MainActor.run {
                guard let self else { return "Error: Notchy isn't ready." }
                // A turn that was stopped (New Chat, Stop) must not put a proposal into whatever chat replaced it.
                guard !Task.isCancelled else { return "Error: that question was stopped." }
                let before = self.actions.forceConfirm
                self.actions.forceConfirm = true
                defer { self.actions.forceConfirm = before }
                return self.actions.handle(name, args)
            }
        }
    }

    /// Tool calls from any engine land here, on the main thread.
    private var actionHandler: ActionHandler {
        { [weak self] name, data in
            let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            return await MainActor.run { self?.actions.handle(name, args) ?? "Error: Notchy isn't ready." }
        }
    }
    var resolver: ClaudeCredentialResolver { didSet { MainActor.assumeIsolated { apiEngine.resolver = resolver } } }
    var session: URLSession = .shared { didSet { MainActor.assumeIsolated { apiEngine.session = session } } }
    private var task: Task<Void, Never>?
    /// This chat has contained text from a link: Claude via T3 Code (a full-access agent) is off for the rest of it,
    /// so neither the text nor a transcript containing it can reach T3, and every action needs confirming.
    private(set) var chatHasLinkText = false
    /// This chat has contained dropped files (still in the engine's context): every action needs confirming.
    private(set) var chatHasFiles = false
    /// The model has read to-dos synced from Google Tasks (text others may have written): every action needs confirming.
    private(set) var chatHasSyncedText = false
    /// This chat has read mail (untrusted, and private): only Apple's on-device model may answer for the rest of it, so
    /// neither the mail nor a transcript containing it can reach Claude, and every action needs confirming.
    private(set) var chatHasMail = false
    private var availabilityOverridden = false
    /// Bumped by every availability check; only the newest check's results are published.
    private var availabilityGeneration = 0
    /// How many availability checks have come back, published or dropped (tests wait on it instead of on time).
    private(set) var availabilityChecksFinished = 0
    /// Whether `claude` has been looked for yet (the result is cached in `claudeCodeStatus`).
    private var claudeCodeChecked = false
    /// Finds `claude`. Replaceable in tests.
    /// Looks for `claude`; the argument says whether to keep going (false once Claude Code is switched off).
    var detectClaudeCode: @Sendable (@Sendable () -> Bool) -> ClaudeCodeStatus
    /// True while Claude Code is switched off. Detection running on another thread reads it between candidates.
    private let claudeCodeOptedOut = DataFlag()
    /// The engine this chat's history lives in.
    private var chatEngine: ChatEngineKind?

    /// Where the Claude Code switch is kept (tests use their own, so they can't affect each other).
    private let defaults: UserDefaults

    /// `resolver` is where the API key and sign-in are read from; tests pass a stand-in so they never touch the real
    /// Keychain (assigning `resolver` after init is too late for the check `init` starts).
    init(agents: AgentsService, detectClaudeCode: @escaping @Sendable (@Sendable () -> Bool) -> ClaudeCodeStatus = { ClaudeCodeCLI.detect(shouldContinue: $0) },
         defaults: UserDefaults = AppDefaults.store, checksAvailability: Bool = true, resolver: ClaudeCredentialResolver = ClaudeCredentialResolver()) {
        self.agents = agents
        self.defaults = defaults
        self.resolver = resolver
        claudeCodeEnabled = defaults.object(forKey: "claudeCodeEnabled") as? Bool ?? true
        self.detectClaudeCode = detectClaudeCode
        claudeCodeOptedOut.set(to: !claudeCodeEnabled)
        guard !isDemoMode, checksAvailability else { return }
        refreshAvailability()
    }

    // MARK: Engines

    /// Re-checks which engines can answer (cheap: reads a cache file, the keychain and Apple's model status).
    /// Looking for `claude` runs it once (`--version`), off to the side so it never delays the other engines, and only
    /// while Claude Code is switched on. That result is cached: it's repeated only when `recheckClaudeCode` is set
    /// (Settings opening, a failure), never on a timer.
    func refreshAvailability(recheckClaudeCode: Bool = false) {
        guard !isDemoMode, !availabilityOverridden else { return }
        // Runs every time the AI tab opens. Once an AI is known there's nothing to wait for (the tab shows a spinner only
        // while nothing is), and only values that changed are published: each change redraws the open island, and this
        // lands while it's still springing to the new tab.
        if !isConfigured, !checking { checking = true }
        // Checks run side by side and can finish in any order: only the newest one may publish, so an older check
        // can't bring back a key that was just removed.
        availabilityGeneration &+= 1
        let generation = availabilityGeneration
        let resolver = self.resolver, cli = agents.cliPath
        Task.detached(priority: .utility) {
            // All the slow parts (Keychain, Apple Intelligence's status, T3 Code) off the main thread. The Keychain is
            // read once per check: "saved key" and the credential come from the same read, so they can't disagree.
            let saved = resolver.keychainKey()
            var once = resolver
            once.keychainKey = { saved }
            let source = once.resolve()?.source
            let t3 = T3ChatEngine.status(cliPath: cli)
            let device = OnDeviceEngine.status
            let savedKey = saved != nil
            await MainActor.run {
                self.availabilityChecksFinished += 1
                guard !self.availabilityOverridden, generation == self.availabilityGeneration else { return }
                let code = self.claudeCodeStatus
                var set = Set<ChatEngineKind>()
                if device.available { set.insert(.onDevice) }
                if code.isUsable && self.claudeCodeEnabled { set.insert(.claudeCode) }
                if t3.available { set.insert(.claudeT3) }
                if source != nil { set.insert(.claudeAPI) }
                self.claudeCodeEngine.executable = code.isUsable && self.claudeCodeEnabled ? code.path : nil
                let notes: [ChatEngineKind: String] = [.onDevice: device.note, .claudeT3: t3.note, .claudeCode: self.claudeCodeNote,
                                                        .claudeAPI: source.map { "Connected · \($0.title)" } ?? "Not connected"]
                if self.available != set { self.available = set }
                if self.statusNotes != notes { self.statusNotes = notes }
                if self.credentialSource != source { self.credentialSource = source }
                if self.checking { self.checking = false }
                if self.hasSavedKey != savedKey { self.hasSavedKey = savedKey }
            }
        }
        if claudeCodeEnabled && (recheckClaudeCode || !claudeCodeChecked) { detectClaudeCodeNow() }
    }

    private var claudeCodeNote: String {
        if !claudeCodeEnabled { return claudeCodeStatus.isUsable ? "Found · turned off" : "Turned off" }
        if claudeCodeStatus.isUsable, let problem = claudeCodeProblem { return problem }
        return claudeCodeStatus.note
    }

    private var claudeCodeDetecting = false
    /// Bumped when Claude Code is switched off, so a detection aborted by that is never taken as "not installed".
    private var claudeCodeDetectGeneration = 0

    /// Looks for `claude` on a background queue (the deadline inside `detect` keeps this bounded), then publishes.
    private func detectClaudeCodeNow() {
        guard !claudeCodeDetecting else { return }
        claudeCodeDetecting = true
        let detect = detectClaudeCode
        let optedOut = claudeCodeOptedOut
        let generation = claudeCodeDetectGeneration
        Task.detached(priority: .utility) {
            let found = detect { !optedOut.isSet }
            await MainActor.run {
                self.claudeCodeDetecting = false
                guard self.claudeCodeEnabled else { return } // switched off meanwhile: the result is moot
                // Switched off and on again while it ran: that run may have been aborted, so look again.
                guard generation == self.claudeCodeDetectGeneration else { self.detectClaudeCodeNow(); return }
                guard !self.availabilityOverridden else { return }
                self.claudeCodeStatus = found
                self.claudeCodeChecked = true
                self.refreshAvailability()
            }
        }
    }

    /// Settings → Connections → AI → Refresh: look again, and give Claude Code a fresh chance.
    func retryClaudeCode() {
        claudeCodeProblem = nil
        refreshAvailability(recheckClaudeCode: true)
    }

    /// A Claude Code question failed. If it can't answer at all (signed out, won't start, too old), Automatic stops
    /// choosing it so a signed-out `claude` never blocks T3 Code or the API; the error is still shown for this
    /// question. Every failure also asks for a fresh look at whether `claude` is still there.
    private func claudeCodeFailed(_ failure: ClaudeCodeRun.Failure) {
        switch failure {
        case .notSignedIn, .launch, .unsupportedFlag, .unsafeTools, .blockedByPolicy, .exited: claudeCodeProblem = failure.message
        case .timedOut, .cli, .empty: break // may be a one-off
        }
        refreshAvailability(recheckClaudeCode: true)
    }

    /// Sets which engines can answer without checking (tests and demo mode).
    func overrideAvailability(_ set: Set<ChatEngineKind>) {
        availabilityOverridden = true
        available = set
        checking = false
    }

    @MainActor private func engine(_ kind: ChatEngineKind) -> ChatEngine {
        switch kind {
        case .onDevice: onDevice
        case .claudeCode: claudeCodeEngine
        case .claudeT3: t3Engine
        case .claudeAPI: apiEngine
        }
    }

    /// Loads Apple's model ahead of the first question (called when the tab opens).
    @MainActor func prewarm() {
        if available.contains(.onDevice) && choice != .claudeT3 && choice != .claudeAPI { onDevice.prewarm() }
    }

    // MARK: API key

    /// What the demo answers instead of asking a real AI.
    static let demoAnswer = "This is a sample answer. In Notchy, your question goes to the AI you choose."

    func saveKey(_ key: String) {
        guard !isDemoMode else { return } // the demo never touches the Keychain
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        testResult = nil
        keyWillChange()
        let store = keyStore
        // Same serial queue as Remove, so a Remove clicked just before can never erase this new key.
        Self.keyQueue.async { [weak self] in
            store.write(k)
            DispatchQueue.main.async {
                self?.refreshAvailability()
                self?.testConnection()
            }
        }
    }

    /// Where the API key is saved. Replaceable in tests, so they never touch the real Keychain.
    struct KeyStore: Sendable {
        var write: @Sendable (String) -> Void = { Keychain.write($0, for: ClaudeCredentialResolver.keychainAccount) }
        var delete: @Sendable () -> Void = { Keychain.delete(ClaudeCredentialResolver.keychainAccount) }
    }
    var keyStore = KeyStore()

    /// The key is about to change: availability checks already running read the old one, so none of them may publish.
    /// The refresh after the change publishes the new state.
    private func keyWillChange() { availabilityGeneration &+= 1 }

    /// Saving and removing the API key run one after another, in the order they were asked for, off the main thread.
    static let keyQueue = DispatchQueue(label: "dev.notchisland.api-key", qos: .userInitiated)

    func removeKey() {
        guard !isDemoMode else { return }
        testResult = nil
        hasSavedKey = false
        keyWillChange()
        let store = keyStore
        // Keychain calls are I/O (and after an update the delete becomes a delete plus an overwrite): keep them off the
        // main thread, then refresh once the key is gone.
        Self.keyQueue.async { [weak self] in
            store.delete()
            DispatchQueue.main.async { self?.refreshAvailability() }
        }
    }

    /// Lists one model: free, and proves the credential works.
    func testConnection() {
        guard !isDemoMode else { return }
        testResult = nil
        let resolver = self.resolver, session = self.session
        Task { @MainActor in
            let credential = await Task.detached { resolver.resolve() }.value
            guard let credential else { testResult = (false, "No API key found. Paste one above and click Save."); return }
            var r = URLRequest(url: ClaudeAPI.modelsURL, timeoutInterval: 20)
            for (k, v) in credential.authHeaders { r.setValue(v, forHTTPHeaderField: k) }
            r.setValue(ClaudeAPI.apiVersion, forHTTPHeaderField: "anthropic-version")
            if !credential.betas.isEmpty { r.setValue(credential.betas.joined(separator: ","), forHTTPHeaderField: "anthropic-beta") }
            do {
                let (data, response) = try await session.data(for: r)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                testResult = status == 200 ? (true, "Connected · \(credential.source.title)")
                    : (false, ClaudeAPI.errorMessage(status: status, body: data))
            } catch {
                testResult = (false, "Couldn't reach Claude. Check your internet connection and try again.")
            }
        }
    }

    // MARK: Attachments

    func attach(_ urls: [URL]) {
        for url in urls where url.isFileURL && !attachments.contains(where: { $0.url == url }) {
            attachments.append(.make(url))
        }
        focusRequest &+= 1
    }

    func removeAttachment(_ a: ClaudeAttachment) { attachments.removeAll { $0 == a } }

    // MARK: Conversation

    @MainActor func clear() {
        cancel()
        chatHasLinkText = false
        chatHasFiles = false
        chatHasSyncedText = false
        chatHasMail = false
        actions.reset()
        messages = []
        attachments = []
        pending = nil
        chatEngine = nil
        for k in ChatEngineKind.allCases { engine(k).reset() }
    }

    func cancel() {
        task?.cancel()
        task = nil
        if isStreaming, let i = messages.indices.last, messages[i].role == .assistant {
            messages[i].note = "Stopped"
            if messages[i].text.isEmpty { messages.remove(at: i) }
        }
        isStreaming = false
        pending = nil
    }

    /// Puts a question from a notchy://ask link in the composer for the user to review. Links can come from any
    /// website, so this never sends anything by itself.
    func prefill(fromLink text: String) {
        guard let cleaned = Self.cleanedLinkQuestion(text) else { return }
        linkDraft = cleaned
        focusRequest &+= 1
    }

    static func cleanedLinkQuestion(_ text: String) -> String? {
        let cleaned = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLinkQuestion))
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Keeps a link's question without showing it, focusing anything or touching any draft (the panel is open). The
    /// newest link replaces an older one.
    func holdLinkQuestion(_ text: String) {
        heldLinkQuestion = Self.cleanedLinkQuestion(text)
    }

    /// Hands over the held question (once).
    func takeHeldLinkQuestion() -> String? {
        defer { heldLinkQuestion = nil }
        return heldLinkQuestion
    }

    /// A link's question may only go into an empty composer: typed words are never overwritten.
    static func linkQuestionMayFill(draft: String) -> Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Asks a question. `preferClaude` sends it to Claude even in Automatic mode ("Ask Claude instead").
    /// `untrusted` marks text that came from a link: it never goes to Claude via T3 Code (a full-access agent), and
    /// any action it leads to needs the user's confirmation.
    func send(_ prompt: String, preferClaude: Bool = false, untrusted: Bool = false) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = attachments.filter(\.isUsable)
        guard !isStreaming, !text.isEmpty || !files.isEmpty else { return }
        let question = text.isEmpty ? "What's in \(files.count == 1 ? "this file" : "these files")?" : text

        // Link text is in this chat from here on, even if the question is refused below: it's in the transcript another
        // engine would be handed.
        if untrusted { chatHasLinkText = true }
        let linkInChat = chatHasLinkText
        let usable = usableEngines(linkInChat: linkInChat)
        guard let kind = EngineRouter.pick(choice: choice, available: usable, hasFiles: !files.isEmpty,
                                           questionLength: question.count, current: chatEngine, preferClaude: preferClaude) else {
            messages.append(ChatMessage(role: .user, text: question, attachmentNames: files.map(\.name)))
            let why = chatHasMail && available.contains(where: \.isClaude)
                ? "This chat has read your mail, so only Apple's on-device model can answer. Click New chat to ask Claude."
                : linkInChat && available.contains(.claudeT3)
                ? "This chat has text from a link, so it can't go to Claude via T3 Code. Click New chat and type your question, or use the on-device model or Claude API."
                : noEngineMessage(hasFiles: !files.isEmpty)
            messages.append(ChatMessage(role: .assistant, text: why, isError: true))
            return
        }
        // Text from a link, or files the user dropped (which could contain instructions), stays in the conversation the
        // engine sees, so actions need confirming for the rest of the chat.
        if !files.isEmpty { chatHasFiles = true }
        MainActor.assumeIsolated { actions.forceConfirm = chatHasLinkText || chatHasFiles || chatHasSyncedText || chatHasMail }
        // An engine joining mid-chat hasn't seen the earlier turns: give it the transcript.
        let context = (chatEngine != nil && chatEngine != kind) ? EngineRouter.transcript(messages) : nil
        let engineBefore = chatEngine
        let hasFiles = !files.isEmpty
        chatEngine = kind
        activeEngine = kind
        attachments = []
        messages.append(ChatMessage(role: .user, text: question, attachmentNames: files.map(\.name)))
        messages.append(ChatMessage(role: .assistant, text: "", engine: kind))
        isStreaming = true
        activity = .thinking
        pending = nil
        // The demo never asks a real AI: engines act (calendar events, T3 Code chats) and read accounts.
        if isDemoMode { finish(text: Self.demoAnswer, sources: [], note: nil); return }

        task = Task { @MainActor [weak self] in
            guard let self else { return }
            var kind = kind, context = context, fellBack: String?
            while true {
                let result = await self.engine(kind).ask(question, files: files, context: context) { [weak self] u in
                    self?.apply(u)
                }
                guard !Task.isCancelled else { return }
                switch result {
                case .answer(let text, let sources, let note):
                    if kind == .claudeCode { self.claudeCodeProblem = nil }
                    let notes = [fellBack, note].compactMap { $0 }
                    self.finish(text: text, sources: sources, note: notes.isEmpty ? nil : notes.joined(separator: " "))
                    return
                case .failure(let message):
                    // Automatic: a Claude Code that can't answer at all (signed out...) hands this same question to the next
                    // engine instead of stopping, and stays out of Automatic until it's checked again.
                    if kind == .claudeCode, self.choice == .auto, let problem = self.claudeCodeProblem,
                       let next = EngineRouter.pick(choice: .auto, available: self.usableEngines(linkInChat: self.chatHasLinkText),
                                                    hasFiles: hasFiles, questionLength: question.count, current: nil,
                                                    preferClaude: preferClaude), next != .claudeCode {
                        kind = next
                        context = engineBefore != next ? EngineRouter.transcript(Array(self.messages.dropLast(2))) : nil
                        self.chatEngine = next
                        self.activeEngine = next
                        if let i = self.messages.indices.last { self.messages[i].engine = next; self.messages[i].text = "" }
                        fellBack = "Answered without Claude Code. " + problem
                        continue
                    }
                    self.finish(error: message)
                    return
                }
            }
        }
    }

    /// The engines a question can use right now: link text keeps Claude via T3 Code out, a Claude Code that can't answer
    /// is left out of Automatic (pinning it still shows its error), and a switched-off one is never used, even if the
    /// list hasn't caught up yet.
    private func usableEngines(linkInChat: Bool) -> Set<ChatEngineKind> {
        var usable = Self.engines(available, linkInChat: linkInChat, mailInChat: chatHasMail)
        if claudeCodeProblem != nil && choice == .auto { usable.remove(.claudeCode) }
        if !claudeCodeEnabled { usable.remove(.claudeCode) }
        return usable
    }

    /// The engines untrusted content in the chat leaves: link text keeps Claude via T3 Code out; mail keeps every Claude
    /// out (mail is only ever read by Apple's on-device model).
    static func engines(_ available: Set<ChatEngineKind>, linkInChat: Bool, mailInChat: Bool) -> Set<ChatEngineKind> {
        if mailInChat { return available.filter { !$0.isClaude } }
        return linkInChat ? available.subtracting([.claudeT3]) : available
    }

    /// Mail is about to be read in this chat (untrusted text from other people): from here on only Apple's on-device
    /// model answers and every action the AI proposes needs Confirm, until New Chat.
    @MainActor func markMailInChat() {
        chatHasMail = true
        actions.forceConfirm = true
    }

    /// Re-asks the last question with Claude (offered under on-device answers).
    @MainActor func askClaudeInstead() {
        guard !isStreaming, canAskClaudeInstead, let lastUser = messages.lastIndex(where: { $0.role == .user }) else { return }
        let question = messages[lastUser].text
        messages.removeSubrange(lastUser...)
        send(question, preferClaude: true)
    }

    private func noEngineMessage(hasFiles: Bool) -> String {
        if choice == .auto, available.contains(.claudeCode), let problem = claudeCodeProblem, !hasFiles { return problem }
        if hasFiles && !canReadFiles { return "Asking about files needs Claude via T3 Code or a Claude API key. Connect one in Settings → Connections → AI." }
        if choice == .claudeCode && hasFiles { return "Claude Code answers questions only. Pick Automatic or Claude via T3 Code to ask about files." }
        if let c = choice.engine { return "\(c.title) isn't available right now. Check Settings → Connections → AI." }
        return "No AI is set up yet. Open Settings → Connections → AI."
    }

    /// Updates a card wherever it is (Undo on an earlier answer updates that answer), or adds a new one to the answer
    /// being written.
    private func record(_ r: ActionRecord) {
        for i in messages.indices.reversed() {
            if let j = messages[i].actions.firstIndex(where: { $0.id == r.id }) {
                messages[i].actions[j] = r
                return
            }
        }
        guard let i = messages.lastIndex(where: { $0.role == .assistant }) else { return }
        messages[i].actions.append(r)
    }

    /// Keeps a spoken question in the composer when it can't be sent right away.
    func keepSpoken(_ text: String) {
        spokenDraft = text
        focusRequest &+= 1
    }

    @MainActor func confirmAction(_ r: ActionRecord) { actions.confirm(r) }
    @MainActor func cancelAction(_ r: ActionRecord) { actions.cancel(r) }
    @MainActor func undoAction(_ r: ActionRecord) { actions.undo(r) }

    private func apply(_ u: EngineUpdate) {
        if u.activity != activity { activity = u.activity }
        if u.pending != pending { pending = u.pending }
        guard let i = messages.indices.last, messages[i].role == .assistant else { return }
        if messages[i].text != u.text { messages[i].text = u.text }
        if messages[i].sources != u.sources { messages[i].sources = u.sources }
    }

    private func finish(text: String, sources: [ClaudeSource], note: String?) {
        MainActor.assumeIsolated { actions.forceConfirm = false }
        let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = messages.indices.last, messages[i].role == .assistant {
            messages[i].text = answer.isEmpty ? "(No answer)" : answer
            messages[i].sources = sources
            messages[i].note = note
        }
        isStreaming = false
        pending = nil
        task = nil
        onAnswer?(Self.firstLine(answer))
    }

    /// Shows an error in place of the answer.
    private func finish(error: String) {
        MainActor.assumeIsolated { actions.forceConfirm = false }
        if let i = messages.indices.last, messages[i].role == .assistant {
            messages[i].text = error
            messages[i].isError = true
            messages[i].sources = []
        }
        isStreaming = false
        pending = nil
        task = nil
    }

    static func firstLine(_ s: String) -> String {
        let line = s.split(whereSeparator: \.isNewline).first.map(String.init) ?? s
        return line.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
    }

    // MARK: Demo

    func applyDemo(files: [URL]) {
        available = [.onDevice, .claudeT3]
        statusNotes = [.onDevice: "Ready · free, private and works offline", .claudeT3: "Connected · Claude Max", .claudeAPI: "Not connected"]
        activeEngine = .claudeT3
        messages = [
            ChatMessage(role: .user, text: "Summarize this and list anything I need to do", attachmentNames: ["Q3 Planning.pdf"]),
            ChatMessage(role: .assistant, text: """
            **Q3 plan in one line:** ship the redesigned onboarding by Aug 15, then move the team to the pricing page.
            - **You own:** the onboarding copy review (due **Jul 28**) and the launch email
            - **Decide by Friday:** whether the beta keeps the old dashboard
            - Budget is flat, and hiring for the second designer starts in September
            """, engine: .claudeT3),
        ]
        attachments = files.prefix(1).map { ClaudeAttachment(url: $0, kind: .image) }
    }

    func demoAction() {
        activeEngine = .onDevice
        attachments = []
        var answer = ChatMessage(role: .assistant, text: "Your tea timer is running. Confirm below and I’ll add lunch with Sam to your calendar.", engine: .onDevice)
        answer.actions = [ActionRecord(summary: "Started a 4-minute timer", state: .done, canUndo: true),
                          ActionRecord(summary: "Add “Lunch with Sam” to your calendar on Tue 12:30 PM", state: .proposed)]
        messages = [ChatMessage(role: .user, text: "Start a 4 minute tea timer and put lunch with Sam on Tuesday at 12:30"), answer]
    }

    func demoQuick() {
        activeEngine = .onDevice
        attachments = []
        messages = [
            ChatMessage(role: .user, text: "How many tablespoons are in a quarter cup?"),
            ChatMessage(role: .assistant, text: "**4 tablespoons.** A full cup is 16 tablespoons, so a quarter cup is 4.", engine: .onDevice),
        ]
    }

    /// Demo: stop the pretend answer (so a later screenshot doesn't still show the AI working).
    func demoStopStreaming() { isStreaming = false }

    /// Demo and tests: a conversation of sample messages. Nothing is sent or saved.
    func demoSetMessages(_ sample: [ChatMessage]) { messages = sample }

    func demoStreaming() {
        activeEngine = .claudeT3
        attachments = []
        // Replaces the conversation, so a second pass (one per notch size in `--sizes`) doesn't pile up questions.
        messages = [ChatMessage(role: .user, text: "What's the weather looking like for the Tahoe trip this weekend?"),
                    ChatMessage(role: .assistant, text: "", engine: .claudeT3)]
        isStreaming = true
        activity = .searching("Lake Tahoe weather this weekend")
    }
}
