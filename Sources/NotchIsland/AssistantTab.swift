import AppKit
import SwiftUI

// MARK: - Claude tab

struct AssistantTab: View {
    @ObservedObject var claude: AssistantService
    @EnvironmentObject var vm: NotchViewModel
    @State private var draft = ""
    @FocusState private var focused: Bool
    /// The composer holds text that came from a notchy://ask link (treated as untrusted when sent).
    @State private var draftFromLink = false
    /// Whether the opening scroll is over: the person scrolled the conversation, or new messages came in. Then a resize
    /// leaves it where it is.
    @State private var scrolled = PersonScrolled()
    @AppStorage("seenActionsNotice", store: AppDefaults.store) private var seenActionsNotice = false
    @AppStorage("aiAskBeforeActing", store: AppDefaults.store) private var askFirst = false
    @AppStorage("aiActions", store: AppDefaults.store) private var actionsOn = true

    /// Shown once after updating: the AI can now act on your behalf, and how to change that.
    private var actionsNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "wand.and.stars").foregroundStyle(Color.claude)
            Text("New: the AI can act for you (timers, to-dos, calendar events, Dark Mode).")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            Spacer(minLength: 4)
            Toggle("Ask first", isOn: $askFirst).toggleStyle(.switch).controlSize(.mini).font(.system(size: 10.5))
            Toggle("On", isOn: $actionsOn).toggleStyle(.switch).controlSize(.mini).font(.system(size: 10.5))
            PillButton(title: "Got it") { seenActionsNotice = true }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.claude.opacity(0.12)))
    }

    /// The hint under "Ask anything": the talk key, or, on a Mac with no microphone, what to plug in. Nil with no talk key.
    static func talkHint(hotkey: VoiceService.Hotkey, hasMicrophone: Bool) -> String? {
        guard hotkey != .off else { return nil }
        return hasMicrophone ? "Hold \(hotkey.keyName) to talk" : "Connect a microphone to talk"
    }

    /// The composer's mic button: only with the AI tab on and a microphone to listen with. Kept while listening, so a
    /// microphone unplugged mid-question can still be stopped.
    static func showsMicButton(aiTabOn: Bool, hasMicrophone: Bool, isListening: Bool) -> Bool {
        aiTabOn && (hasMicrophone || isListening)
    }

    var body: some View {
        if !claude.isConfigured {
            if claude.checking {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyTabMessage(symbol: "sparkle", title: "Set up AI",
                                subtitle: "Turn on Apple Intelligence for free on-device answers, or connect Claude through T3 Code or an API key.",
                                button: "Set up…") { vm.openSettings(page: .connections) }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                header
                if !seenActionsNotice && !isDemoMode { actionsNotice }
                conversation
                if !claude.attachments.isEmpty { attachmentRow }
                if draftFromLink && !draft.isEmpty { linkNotice }
                composer
            }
            .onChange(of: claude.focusRequest) { _ in focusSoon() }
            .onChange(of: draft) { if $0.isEmpty { draftFromLink = false } }
            // Answers can contain links written by a model (or a web page it read): only open ordinary web and mail
            // links, never file://, notchy:// or other apps' schemes.
            .environment(\.openURL, OpenURLAction { url in
                guard Markdown.isSafeLink(url) else { return .discarded }
                NSWorkspace.shared.open(url)
                return .handled
            })
            .onChange(of: claude.spokenDraft) { text in
                guard let text else { return }
                draft = text
                draftFromLink = false
                claude.spokenDraft = nil
            }
            .onChange(of: claude.linkDraft) { _ in applyLinkDraft() }
            .onChange(of: focused) { vm.composerActive = $0 }
            .onAppear {
                claude.prewarm()
                vm.voice.refreshMicrophone() // plugged in or out while Notchy wasn't told
                // A link's question that arrived while the panel was open, or just before this tab was built: placed now,
                // into an empty composer only (see `AssistantService.linkQuestionMayFill`).
                applyLinkDraft()
                if AssistantService.linkQuestionMayFill(draft: draft), let held = claude.takeHeldLinkQuestion() {
                    draft = held
                    draftFromLink = true
                }
                // A focus request can arrive just before the tab appears (the Home shortcut button, a link).
                if !claude.attachments.isEmpty || claude.focusRequest != claude.handledFocusRequest { focusSoon() }
            }
            .onDisappear { vm.composerActive = false }
        }
    }

    /// Places a link's question in the composer for review, never over text the person typed (it is dropped then: the
    /// link is untrusted, and the person's own words come first).
    private func applyLinkDraft() {
        guard let text = claude.linkDraft else { return }
        claude.linkDraft = nil
        guard AssistantService.linkQuestionMayFill(draft: draft) else { return }
        draft = text
        draftFromLink = true
    }

    private func focusSoon() {
        claude.handledFocusRequest = claude.focusRequest
        // The panel only accepts keyboard focus once this tab is showing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
    }

    // MARK: Header

    /// At Medium and Small the band above the tabs already says "AI", so the header doesn't repeat it.
    private var titleIsInBand: Bool {
        vm.minimal.size.isMinimal && (vm.tabRowBelow || (vm.hasDynamicIsland && !vm.tabsBesideIsland && !vm.isFloating))
    }

    private var header: some View {
        HStack(spacing: 6) {
            if !titleIsInBand { Text("AI").font(.system(size: 13, weight: .semibold)) }
            Menu {
                Picker("Answer with", selection: $claude.choice) {
                    ForEach(EngineChoice.allCases) { c in
                        Text(c.title).tag(c)
                            .disabled(c.engine.map { !claude.available.contains($0) } ?? false)
                    }
                }
                if claude.available.contains(.claudeT3) {
                    Picker("Claude model (T3 Code)", selection: $claude.t3Model) {
                        ForEach(ClaudeModel.allCases) { Text($0.title).tag($0) }
                    }
                }
                if claude.available.contains(.claudeAPI) {
                    Picker("Claude API model", selection: $claude.model) {
                        ForEach(ClaudeModel.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Web search (Claude API)", isOn: $claude.webSearch)
                }
                Divider()
                Button("AI settings…") { vm.openSettings(page: .connections) }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: engineSymbol).font(.system(size: 8.5))
                    Text(engineLabel)
                }
                .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(.white.opacity(0.08)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Which AI answers")
            Spacer()
            if claude.isStreaming {
                PillButton(title: "Stop", symbol: "stop.fill") { claude.cancel() }
            }
            if !claude.messages.isEmpty {
                PillButton(title: "New chat", symbol: "square.and.pencil") { claude.clear(); draft = "" }
            }
        }
    }

    private var engineLabel: String {
        if claude.choice == .auto { return "Auto" + (claude.activeEngine.map { " · \($0.shortName)" } ?? "") }
        return claude.choice.engine?.shortName ?? "Auto"
    }

    private var engineSymbol: String { (claude.choice.engine ?? claude.activeEngine)?.symbol ?? "sparkle" }

    // MARK: Conversation

    @ViewBuilder private var conversation: some View {
        if claude.messages.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "sparkle").font(.system(size: 22)).foregroundStyle(Color.claude)
                Text("Ask anything").font(.system(size: 13, weight: .semibold))
                Text(emptyHint)
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    if vm.brief.enabled { PillButton(title: "Brief me", symbol: "sun.horizon.fill") { vm.showBrief() } }
                    if let hint = AssistantTab.talkHint(hotkey: vm.voice.hotkey, hasMicrophone: vm.voice.hasMicrophone) {
                        Text(hint).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.4))
                    }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(claude.messages) { m in
                            MessageRow(message: m, streaming: claude.isStreaming && m.id == claude.messages.last?.id,
                                       activity: claude.activity,
                                       offerClaude: !claude.isStreaming && claude.canAskClaudeInstead && m.engine == .onDevice
                                           && m.id == claude.messages.last?.id,
                                       askClaude: { claude.askClaudeInstead() },
                                       onConfirm: { claude.confirmAction($0) }, onCancel: { claude.cancelAction($0) },
                                       onUndo: { claude.undoAction($0) })
                                .id(m.id)
                        }
                        if let r = claude.pending { PendingCard(request: r, agents: vm.agents) }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .notesPersonScrolling(scrolled)
                    .settlesAsContentGrows(unless: scrolled) { scrollToOpening(proxy) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // New messages and a streaming answer follow the end, and take over from the opening scroll for good,
                // so an answer finishing never jumps back to its question.
                .onChange(of: claude.messages.last?.text) { _ in followEnd(proxy) }
                .onChange(of: claude.messages.count) { _ in followEnd(proxy) }
                // Opens at the latest question, and stays there while the island finishes resizing.
                .settlesWhileResizing(unless: scrolled) { scrollToOpening(proxy) }
            }
        }
    }

    /// Where the conversation opens: while an answer streams in, its end; otherwise the latest question at the top, so
    /// a finished answer reads from its start, attachments and all. (An exchange shorter than the tab still sits at the
    /// bottom: a scroll can't go past the end.)
    static func openingScroll(_ messages: [AssistantService.ChatMessage], streaming: Bool) -> (id: AnyHashable, anchor: UnitPoint) {
        guard !streaming, let question = messages.last(where: { $0.role == .user }) else { return ("bottom", .bottom) }
        return (question.id, .top)
    }

    private func followEnd(_ proxy: ScrollViewProxy) {
        scrolled.value = true
        proxy.scrollTo("bottom", anchor: .bottom)
    }

    private func scrollToOpening(_ proxy: ScrollViewProxy) {
        // Opened while an answer streams in: follow its end from the start, so it stays there when it finishes.
        if claude.isStreaming { followEnd(proxy); return }
        let target = Self.openingScroll(claude.messages, streaming: claude.isStreaming)
        proxy.scrollTo(target.id, anchor: target.anchor)
    }

    private var emptyHint: String {
        let quick = claude.available.contains(.onDevice)
        if quick && claude.hasClaude && claude.choice == .auto {
            return claude.canReadFiles ? "Quick questions are answered on your Mac for free. Files and bigger questions go to Claude."
                : "Quick questions are answered on your Mac for free. Bigger questions go to Claude. Files need T3 Code or an API key."
        }
        if quick && !claude.hasClaude { return "Answered on your Mac by Apple's model: free and private. Connect Claude for files and harder questions." }
        if claude.choice == .claudeCode && claude.available.contains(.claudeCode) {
            return "Ask anything. Claude Code answers questions only: for files, pick Automatic or another Claude in Settings → Connections → AI."
        }
        if !claude.canReadFiles && claude.available.contains(.claudeCode) {
            return "Ask anything. Claude Code answers questions only: for files, connect T3 Code or an API key."
        }
        return "Drop files on the notch and pick Ask AI to ask about them."
    }

    // MARK: Attachments

    private var attachmentRow: some View {
        ScrollsWhenTall(maxHeight: 50) { // two lines, then it scrolls
            WrapStack(spacing: 6, lineSpacing: 6) {
                ForEach(claude.attachments) { a in
                    HStack(spacing: 4) {
                        Image(systemName: a.symbol).font(.system(size: 9.5))
                            .foregroundStyle(a.isUsable ? Color.claude : .orange)
                        Text(a.name).font(.system(size: 10.5, weight: .medium)).lineLimit(1).frame(maxWidth: 150)
                        Button { claude.removeAttachment(a) } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                        }
                        .buttonStyle(PressableStyle())
                    }
                    .padding(.horizontal, 7).frame(height: 22)
                    .background(Capsule().fill(.white.opacity(0.08)))
                    .help(helpText(a))
                }
            }
        }
    }

    private func helpText(_ a: ClaudeAttachment) -> String {
        if case .unsupported(let why) = a.kind { return "\(why). It won't be sent." }
        return a.url.path
    }

    // MARK: Composer

    private var composer: some View {
        HStack(spacing: 8) {
            TextField(claude.attachments.isEmpty ? "Ask anything…" : "Ask about \(claude.attachments.count == 1 ? "this file" : "these files")…",
                      text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(1...3)
                .focused($focused)
                .onSubmit(submit)
            if AssistantTab.showsMicButton(aiTabOn: vm.isTabEnabled(.claude), hasMicrophone: vm.voice.hasMicrophone,
                                           isListening: vm.voice.isListening) {
                Button { vm.voice.isListening ? vm.voice.finish() : vm.voice.start() } label: {
                    Image(systemName: vm.voice.isListening ? "waveform" : "mic.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(vm.voice.isListening ? Color.red : .white.opacity(0.6))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(PressableStyle())
                .help(vm.voice.isListening ? "Stop and ask" : "Talk (or hold \(vm.voice.hotkey.keyName) anywhere)")
            }
            Button(action: claude.isStreaming ? claude.cancel : submit) {
                Image(systemName: claude.isStreaming ? "stop.fill" : "arrow.up")
                    .font(.system(size: claude.isStreaming ? 9 : 11, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(canSend || claude.isStreaming ? Color.claude : Color.white.opacity(0.12)))
            }
            .buttonStyle(PressableStyle())
            .disabled(!canSend && !claude.isStreaming)
            .help(claude.isStreaming ? "Stop" : "Send (Return)")
        }
        .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 4)
        .frame(minHeight: 30)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(focused ? 0.12 : 0.07)))
    }

    private var canSend: Bool {
        !claude.isStreaming && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || claude.attachments.contains(where: \.isUsable))
    }

    /// Shown when a link filled in the question: read it before sending.
    private var linkNotice: some View {
        HStack(spacing: 6) {
            Image(systemName: "link").foregroundStyle(.orange)
            Text("A link filled in this question. Read it before you send it. It won't go to T3 Code, and any action asks first.")
                .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
            Spacer(minLength: 4)
            PillButton(title: "Clear") { draft = ""; draftFromLink = false }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.1)))
    }

    private func submit() {
        guard canSend else { return }
        claude.send(draft, untrusted: draftFromLink)
        draftFromLink = false
        draft = ""
    }
}

// MARK: - Message

private struct MessageRow: View {
    let message: AssistantService.ChatMessage
    let streaming: Bool
    let activity: StreamAccumulator.Activity
    var offerClaude = false
    var askClaude: () -> Void = {}
    var onConfirm: (ActionRecord) -> Void = { _ in }
    var onCancel: (ActionRecord) -> Void = { _ in }
    var onUndo: (ActionRecord) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: message.role == .user ? "person.fill" : (message.engine?.symbol ?? "sparkle"))
                .font(.system(size: 9.5))
                .foregroundStyle(message.role == .user ? Color.white.opacity(0.5) : (message.engine == .onDevice ? Color.cyan : Color.claude))
                .frame(width: 12).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                if message.role == .user {
                    Text(message.text).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6))
                        .textSelection(.enabled)
                    if !message.attachmentNames.isEmpty {
                        Text(message.attachmentNames.joined(separator: " · "))
                            .font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.claude.opacity(0.85)).lineLimit(1)
                    }
                } else if message.text.isEmpty && streaming {
                    ActivityLabel(activity: activity)
                } else {
                    Text(Markdown.render(message.text))
                        .font(.system(size: 12))
                        .foregroundStyle(message.isError ? Color.orange : .white.opacity(0.92))
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if streaming, activity != .writing { ActivityLabel(activity: activity) }
                    ForEach(message.actions) { a in ActionRow(action: a, onConfirm: onConfirm, onCancel: onCancel, onUndo: onUndo) }
                    if !message.sources.isEmpty { sources }
                    HStack(spacing: 8) {
                        if let e = message.engine, !streaming {
                            Text(e.shortName).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.35))
                        }
                        if let note = message.note {
                            Text(note).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.4))
                        }
                        if offerClaude {
                            Button(action: askClaude) {
                                Label("Ask Claude instead", systemImage: "sparkle").font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Color.claude)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contextMenu {
            if !message.text.isEmpty {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.text, forType: .string)
                }
            }
        }
    }

    private var sources: some View {
        WrapStack(spacing: 4, lineSpacing: 4) { // inside the chat, which scrolls up and down
            ForEach(message.sources.prefix(6)) { s in
                Button { if Markdown.isSafeLink(s.url) { NSWorkspace.shared.open(s.url) } } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "globe").font(.system(size: 8))
                        Text(s.host).font(.system(size: 9.5, weight: .medium)).lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.07)))
                }
                .buttonStyle(PressableStyle())
                .help(s.title)
            }
        }
    }
}

/// "Thinking…" / "Searching the web for …"
struct ActivityLabel: View {
    let activity: StreamAccumulator.Activity

    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text(Self.text(activity)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
    }

    static func text(_ activity: StreamAccumulator.Activity) -> String {
        switch activity {
        case .thinking: "Thinking…"
        case .searching(let q): q.map { "Searching the web for “\($0)”…" } ?? "Searching the web…"
        case .working(let what): "\(what)…"
        case .writing: "Writing…"
        }
    }
}

// MARK: - Live activity

/// Under the closed notch while Claude works: what it's doing, then the answer as it streams in.
struct AssistantLiveRow: View {
    @ObservedObject var claude: AssistantService

    var body: some View {
        HStack(spacing: 6) {
            let text = claude.streamingText
            if text.isEmpty {
                Text(Self.status(speaker: claude.speaker, activity: claude.activity, waiting: claude.pending != nil))
                    .font(.system(size: 12, weight: .semibold)).fixedSize()
                    .foregroundStyle(claude.pending != nil ? Color.orange : .white)
                if case .searching(let q?) = claude.activity {
                    Text("· \(q)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
            } else {
                Text(Self.tail(text)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1).truncationMode(.head)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 22)
    }

    static func status(speaker: String, activity: StreamAccumulator.Activity, waiting: Bool) -> String {
        if waiting { return "\(speaker) needs your OK" }
        switch activity {
        case .searching: return "\(speaker) is searching the web"
        case .working(let what): return "\(speaker) · \(what)"
        default: return "\(speaker) is thinking"
        }
    }

    static func tail(_ s: String) -> String {
        let flat = s.replacingOccurrences(of: "**", with: "").split(whereSeparator: \.isNewline).joined(separator: " ")
        return String(flat.suffix(140))
    }
}

// MARK: - Markdown

enum Markdown {
    static func isSafeLink(_ url: URL) -> Bool {
        ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "")
    }

    /// Inline Markdown (bold, italics, code, links), keeping line breaks so "- " lists read as lists.
    static func render(_ s: String) -> AttributedString {
        let cleaned = s.replacingOccurrences(of: "\n* ", with: "\n• ").replacingOccurrences(of: "\n- ", with: "\n• ")
        let text = cleaned.hasPrefix("- ") || cleaned.hasPrefix("* ") ? "• " + cleaned.dropFirst(2) : cleaned
        return (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

// MARK: - Approvals in a T3 Code chat

/// When Claude (via T3 Code) needs an approval or asks a question mid-answer, answer it right in the chat.
/// Like the Agents tab, its buttons wait a moment after a different request appears (or the card shows again), and
/// only answer the request they were shown for. Only a single, one-choice question is answered here; anything longer is
/// reviewed in T3 Code, so no answer is ever filled in for a question the person didn't see.
struct PendingCard: View {
    let request: AgentsService.PendingRequest
    @ObservedObject var agents: AgentsService
    @EnvironmentObject var vm: NotchViewModel
    @State private var arming = ApprovalArmingState()
    @State private var armTick = 0
    @State private var armTimer = OneShotTimer()
    /// This card's own error (the Agents tab's errors are not shown here), tied to the request that failed so a late
    /// failure for an earlier request never shows under the next one.
    @State private var failure: (requestID: String, text: String)?
    private var error: String? { Self.visibleError(failure, for: request.id) }

    /// A failure shows only under the request it was for.
    static func visibleError(_ failure: (requestID: String, text: String)?, for requestID: String) -> String? {
        failure?.requestID == requestID ? failure?.text : nil
    }
    /// The request this card answered successfully. The list behind the card updates a moment later, so until the
    /// request itself changes the card stays off: a second click must not reach whatever T3 Code shows next.
    @State private var answeredID: String?

    /// The one question this card can answer on its own (nil: review it in T3 Code instead).
    static func answerableQuestion(in request: AgentsService.PendingRequest) -> AgentsService.PendingRequest.Question? {
        guard case .questions(let qs) = request.kind, qs.count == 1, let q = qs.first, !q.multiSelect, !q.options.isEmpty else { return nil }
        return q
    }

    private var armKey: String { ApprovalArming.key(requestID: request.id, questionID: Self.answerableQuestion(in: request)?.id) }

    private func showRequest() {
        arming.show(armKey, now: Date())
        armTimer.schedule(after: ApprovalArming.delay) { armTick += 1 }
    }

    /// Runs a button's action only for the request it was shown for, once its buttons are on.
    private func act(_ shownFor: String, _ body: () -> Void) {
        guard answeredID != request.id,
              ApprovalArming.acceptsAction(displayedID: shownFor, currentID: armKey), arming.isArmed(for: shownFor, now: Date()) else { return }
        body()
    }

    var body: some View {
        let _ = armTick // re-render when the wait after this request appeared is over
        let shown = armKey
        let off = agents.responding == request.id || answeredID == request.id || !arming.isArmed(for: shown, now: Date())
        VStack(alignment: .leading, spacing: 5) {
            switch request.kind {
            case .approval(_, let prompt, let reason, let options):
                Label("Claude wants to do something", systemImage: "hand.raised.fill")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                if let text = prompt ?? reason {
                    Text(text).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                }
                HStack(spacing: 6) {
                    ForEach(options, id: \.self) { o in
                        PillButton(title: o.label, tint: o.decision == options.first?.decision ? .orange.opacity(0.9) : .white.opacity(0.14),
                                   foreground: o.decision == options.first?.decision ? .black : .white) {
                            act(shown) { respond(decision: o.decision) }
                        }
                        .disabled(off)
                    }
                }
            case .questions(let qs):
                if let q = Self.answerableQuestion(in: request) {
                    Text(q.question).font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange).lineLimit(2)
                    WrapStack(spacing: 5, lineSpacing: 5) { // inside the chat, which scrolls up and down
                        ForEach(q.options, id: \.self) { o in
                            PillButton(title: o.label) {
                                act(shown) { respond(answers: [q.id: o.value ?? o.label]) }
                            }
                            .help(o.description)
                            .disabled(off)
                        }
                    }
                } else {
                    // Several questions, or a pick-many: they're answered one at a time in T3 Code, never filled in here.
                    HStack(spacing: 8) {
                        Label(qs.count > 1 ? "Claude has questions for you" : "Claude has a question for you", systemImage: "hand.raised.fill")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                        PillButton(title: "Review in T3 Code", tint: .orange.opacity(0.9), foreground: .black) { agents.openInT3(nil) }
                    }
                }
            }
            if let error {
                HStack(spacing: 8) {
                    Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                    if error == ApprovalArming.couldntCheckMessage {
                        PillButton(title: "Review in T3 Code", tint: .orange.opacity(0.9), foreground: .black) { agents.openInT3(nil) }
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.08)))
        .onAppear { showRequest() }
        .onChange(of: armKey) { _ in showRequest(); failure = nil }
        .onChange(of: vm.isExpanded) { _ in showRequest() }
        .onDisappear { armTimer.cancel() }
    }

    /// Answers through the service; a failure shows here, under this card, and nowhere else.
    private func respond(decision: String? = nil, answers: [String: Any]? = nil) {
        failure = nil
        let answered = request.id
        agents.respond(to: request, decision: decision, answers: answers,
                       completion: { ok in if ok { answeredID = answered } }, onFailure: { failure = (answered, $0) })
    }
}

// MARK: - Action cards

/// "✓ Started a 12-minute timer · Undo", or a proposal with Confirm / Cancel when "Ask before acting" is on.
private struct ActionRow: View {
    let action: ActionRecord
    let onConfirm: (ActionRecord) -> Void
    let onCancel: (ActionRecord) -> Void
    let onUndo: (ActionRecord) -> Void

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            Spacer(minLength: 4)
            switch action.state {
            case .proposed:
                PillButton(title: "Confirm", tint: Color.claude, foreground: .white) { onConfirm(action) }
                PillButton(title: "Cancel") { onCancel(action) }
            case .done where action.canUndo:
                PillButton(title: "Undo", symbol: "arrow.uturn.backward") { onUndo(action) }
            default:
                EmptyView()
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.06)))
        .overlay(alignment: .bottomLeading) {
            if let note = action.note {
                Text(note).font(.system(size: 9.5)).foregroundStyle(.orange).offset(x: 26, y: 13)
            }
        }
        .padding(.bottom, action.note == nil ? 0 : 12)
    }

    private var text: String {
        switch action.state {
        case .proposed: action.summary + "?"
        case .undone: "Undone: " + action.summary
        case .cancelled: "Cancelled: " + action.summary
        case .failed(let why): why
        case .done: action.summary
        }
    }

    private var symbol: String {
        switch action.state {
        case .proposed: "questionmark.circle.fill"
        case .done: "checkmark.circle.fill"
        case .undone, .cancelled: "arrow.uturn.backward.circle"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch action.state {
        case .proposed: Color.claude
        case .done: .green
        case .failed: .orange
        default: .white.opacity(0.4)
        }
    }
}
