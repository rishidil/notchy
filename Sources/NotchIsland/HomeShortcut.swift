import Combine
import SwiftUI

/// The one-click button on the Home tab, beside the quick toggles. You pick what it does in
/// Settings → Features → Home → Shortcut button (Ask AI by default).
enum HomeShortcut: String, CaseIterable, Identifiable {
    case askAI, talk, focusTimer, newTodo, brief, off

    static let defaultsKey = "homeShortcut"
    static let fallback: HomeShortcut = .askAI

    var id: String { rawValue }

    /// The saved choice; unknown or missing values mean the default.
    static func load(_ defaults: UserDefaults = AppDefaults.store) -> HomeShortcut {
        defaults.string(forKey: defaultsKey).flatMap(HomeShortcut.init(rawValue:)) ?? fallback
    }

    /// The button's label.
    var title: String {
        switch self {
        case .askAI: "Ask AI"
        case .talk: "Talk to AI"
        case .focusTimer: "Focus"
        case .newTodo: "New to-do"
        case .brief: "Brief me"
        case .off: "None"
        }
    }

    /// The name in the Settings menu.
    var menuTitle: String {
        switch self {
        case .askAI: "Ask AI (type a question)"
        case .talk: "Talk to AI (start listening)"
        case .focusTimer: "Start a focus timer"
        case .newTodo: "Add a to-do"
        case .brief: "Show today's brief"
        case .off: "None"
        }
    }

    var symbol: String {
        switch self {
        case .askAI: "sparkle"
        case .talk: "mic.fill"
        case .focusTimer: "timer"
        case .newTodo: "plus.circle.fill"
        case .brief: "sun.max.fill"
        case .off: "circle.slash"
        }
    }

    /// The tab whose feature this uses; it needs to be turned on for the button to show. (Each tab's tint colors it.)
    var tab: NotchTab? {
        switch self {
        case .askAI, .talk: .claude
        case .focusTimer: .timer
        case .newTodo: .todo
        case .brief: .home
        case .off: nil
        }
    }

    var tint: Color { tab?.tint ?? .white }

    /// Whether the button shows, given which tabs are turned on. Talk to AI also needs a microphone (a Mac mini with
    /// none would get a button that can only fail, and the open panel shows no pop-up to say why).
    func isAvailable(enabledTabs: Set<NotchTab>, hasMicrophone: Bool = true) -> Bool {
        guard self != .off, let tab else { return false }
        if self == .talk && !hasMicrophone { return false }
        return enabledTabs.contains(tab)
    }
}

extension NotchViewModel {
    /// Does what the Home shortcut button is set to.
    func runHomeShortcut(_ shortcut: HomeShortcut) {
        guard shortcut.isAvailable(enabledTabs: Set(tabs), hasMicrophone: voice.hasMicrophone) else { return }
        switch shortcut {
        case .askAI:
            withAnimation(Self.spring) { tab = .claude }
            assistant.focusRequest &+= 1
        case .talk:
            withAnimation(Self.spring) { tab = .claude }
            // Tap again (or the mic in the AI tab) to stop and send what you said. With no AI set up yet, the AI tab
            // shows how to set it up instead (and has no mic button to stop a recording).
            if voice.isListening { voice.finish() } else { startTalkingWhenReady() }
        case .focusTimer:
            // A timer that's already running is shown, never replaced.
            if HomeShortcut.startsNewFocus(timerActive: timer.isActive) { timer.startPomodoro() }
            withAnimation(Self.spring) { tab = .timer }
        case .newTodo:
            withAnimation(Self.spring) { tab = .todo }
            todos.focusRequest &+= 1
        case .brief:
            withAnimation(Self.spring) { showBrief() }
        case .off:
            break
        }
    }
}

extension NotchViewModel {
    /// Starts listening once Notchy knows an AI can answer. If it's still checking (just after launch), waits for that,
    /// and only starts if the AI tab is still showing.
    fileprivate func startTalkingWhenReady() {
        // Only for this press: the same open of the island, still on the AI tab (macOS may ask for the microphone first).
        let open = openCount
        let stillHere = { [weak self] in
            guard let self else { return false }
            return self.openCount == open && self.isExpanded && self.tab == .claude && self.homeShortcut == .talk
        }
        HomeShortcut.pendingTalk.removeAll()
        if assistant.isConfigured { voice.start(stillWanted: stillHere); return }
        guard assistant.checking else { return } // no AI set up: the AI tab shows how to set it up
        // Waiting for AI detection: give up within a few seconds, or as soon as you leave the AI tab.
        let pressed = Date(), voiceAttempt = voice.attempt
        assistant.$checking.first { !$0 }.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                HomeShortcut.pendingTalk.removeAll()
                guard let self, HomeShortcut.pendingTalkStillWanted(sameOpen: self.openCount == open && self.isExpanded,
                                                                   onAITab: self.tab == .claude, waited: Date().timeIntervalSince(pressed)),
                      self.assistant.isConfigured, !self.voice.isListening,
                      self.voice.attempt == voiceAttempt else { return } // another start (the hotkey) came first
                self.voice.start(stillWanted: stillHere)
            }
            .store(in: &HomeShortcut.pendingTalk)
        $tab.dropFirst().first { $0 != .claude }
            .sink { _ in HomeShortcut.pendingTalk.removeAll() }
            .store(in: &HomeShortcut.pendingTalk)
        // Any recording in the meantime (the hotkey, the mic) uses up this press.
        voice.$state.dropFirst().first()
            .sink { _ in HomeShortcut.pendingTalk.removeAll() }
            .store(in: &HomeShortcut.pendingTalk)
    }
}

extension HomeShortcut {
    /// The Talk to AI press waiting for Notchy to finish checking which AI is available.
    fileprivate static var pendingTalk = Set<AnyCancellable>()

    /// A Talk press that waited for AI detection still counts only in the same open of the island, on the AI tab, and
    /// for a few seconds; otherwise the microphone could start on a later visit without a press.
    static func pendingTalkStillWanted(sameOpen: Bool, onAITab: Bool, waited: TimeInterval) -> Bool {
        sameOpen && onAITab && waited < 5
    }

    /// Focus starts a Pomodoro only when no timer is running or paused.
    static func startsNewFocus(timerActive: Bool) -> Bool { !timerActive }
}

/// The Home tab's shortcut button.
struct HomeShortcutButton: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let s = vm.homeShortcut
        if s.isAvailable(enabledTabs: Set(vm.tabs), hasMicrophone: vm.voice.hasMicrophone) {
            if s == .talk { TalkShortcutButton(voice: vm.voice) { vm.runHomeShortcut(s) } } else {
                ShortcutPill(title: s.title, symbol: s.symbol, tint: s.tint, help: s.menuTitle) { vm.runHomeShortcut(s) }
            }
        }
    }
}

/// Talk to AI says what a click will do: start listening, or (while listening) stop and send what you said.
private struct TalkShortcutButton: View {
    @ObservedObject var voice: VoiceService
    let action: () -> Void

    var body: some View {
        if voice.isListening {
            ShortcutPill(title: "Stop & Send", symbol: "stop.fill", tint: .red, help: "Stop listening and send what you said",
                         action: action)
        } else {
            let s = HomeShortcut.talk
            ShortcutPill(title: s.title, symbol: s.symbol, tint: s.tint, help: s.menuTitle, action: action)
        }
    }
}

private struct ShortcutPill: View {
    let title: String
    let symbol: String
    let tint: Color
    let help: String
    let action: () -> Void

    var body: some View {
        // With few tabs the island is narrower: fall back to just the symbol rather than squeezing the toggles.
        ViewThatFits(in: .horizontal) {
            PillButton(title: title, symbol: symbol, tint: tint.opacity(0.85), action: action)
            IconPill(symbol: symbol, tint: tint.opacity(0.85), action: action)
        }
        .help("\(help). Change it in Settings → Features → Home.")
        .accessibilityLabel(title)
    }
}

/// A round, symbol-only version of `PillButton`.
private struct IconPill: View {
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(tint))
        }
        .buttonStyle(PressableStyle())
    }
}
