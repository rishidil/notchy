import AppKit
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The daily brief: the first time you open the notch each morning (after 5am), the Home tab shows today's meetings,
/// the weather, open to-dos and timers, what your T3 Code agents did overnight and the notifications you missed.
/// Everything is gathered on the Mac; the one-line summary is written by Apple's on-device model when available
/// (otherwise a plain summary is used). Nothing is sent anywhere.
final class BriefService: ObservableObject {
    struct Item: Identifiable, Equatable {
        enum Kind: String { case meetings, weather, todos, timer, agents, notifications }
        var id: Kind { kind }
        let kind: Kind
        let symbol: String
        let text: String
        var url: URL?
    }

    struct Brief: Equatable {
        let date: Date
        let greeting: String
        let items: [Item]
        /// One or two friendly sentences (on-device model), or a plain fallback.
        var summary: String
        var summaryIsAI = false
    }

    /// Everything the brief is made from, collected by the view model.
    struct Inputs {
        var now = Date()
        var events: [CalendarService.EventInfo] = []
        var calendarAuthorized = true
        var weatherNow: (temp: Double, code: Int)?
        var weatherToday: (low: Double, high: Double, rain: Int)?
        var todos: [String] = []
        var timerRemaining: TimeInterval?
        var threads: [AgentsService.AgentThread] = []
        var notifications: [NotificationItem] = []
    }

    @Published private(set) var brief: Brief?
    @Published private(set) var isVisible = false
    @Published private(set) var summarizing = false

    @Published var enabled: Bool = AppDefaults.store.object(forKey: "dailyBrief") as? Bool ?? true {
        didSet { AppDefaults.store.set(enabled, forKey: "dailyBrief"); if !enabled { isVisible = false } }
    }

    private var summaryTask: Task<Void, Never>?
    private static let shownKey = "dailyBriefShownDay"
    static let morningHour = 5

    // MARK: When to show

    /// True the first time the notch opens on a new day, after 5am.
    func shouldShowAutomatically(now: Date = Date(), defaults: UserDefaults = AppDefaults.store) -> Bool {
        guard enabled else { return false }
        let cal = Calendar.current
        guard cal.component(.hour, from: now) >= Self.morningHour else { return false }
        return defaults.string(forKey: Self.shownKey) != Self.dayKey(now)
    }

    static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    func show(_ inputs: Inputs, markShown: Bool = true) {
        let b = Self.build(inputs)
        brief = b
        isVisible = true
        if markShown && !isDemoMode { AppDefaults.store.set(Self.dayKey(inputs.now), forKey: Self.shownKey) }
        summarize(b)
    }

    func dismiss() {
        isVisible = false
        summaryTask?.cancel()
    }

    // MARK: Building

    static func build(_ i: Inputs) -> Brief {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: i.now)
        let greeting = hour < 12 ? "Good morning" : (hour < 17 ? "Good afternoon" : "Good evening")
        var items: [Item] = []

        let today = i.events.filter { cal.isDate($0.start, inSameDayAs: i.now) && $0.end > i.now }
        if !today.isEmpty {
            let timed = today.filter { !$0.isAllDay }
            if let first = timed.first {
                let more = timed.count > 1 ? " · \(timed.count - 1) more" : ""
                items.append(Item(kind: .meetings, symbol: "calendar",
                                  text: "\(first.start.formatted(date: .omitted, time: .shortened)) \(first.title)\(more)",
                                  url: first.meetingURL))
            } else {
                items.append(Item(kind: .meetings, symbol: "calendar", text: today.map(\.title).joined(separator: ", ")))
            }
        } else if i.calendarAuthorized {
            items.append(Item(kind: .meetings, symbol: "calendar", text: "No meetings today"))
        }

        if let w = i.weatherNow {
            var text = "\(WeatherService.degrees(w.temp)) \(WeatherService.describe(code: w.code).lowercased())"
            if let d = i.weatherToday {
                text += ", \(WeatherService.degrees(d.low))–\(WeatherService.degrees(d.high))"
                if d.rain >= 30 { text += ", \(d.rain)% rain" }
            }
            items.append(Item(kind: .weather, symbol: WeatherService.symbol(code: w.code, isDay: true), text: text))
        }

        if !i.todos.isEmpty {
            let first = i.todos.prefix(2).joined(separator: ", ")
            items.append(Item(kind: .todos, symbol: "checklist",
                              text: "\(i.todos.count) to-do\(i.todos.count == 1 ? "" : "s"): \(first)\(i.todos.count > 2 ? "…" : "")"))
        }

        if let r = i.timerRemaining, r > 0 {
            items.append(Item(kind: .timer, symbol: "timer", text: "Timer running · \(TimerService.shortFormat(r)) left"))
        }

        let since = overnightStart(i.now)
        // Helpers (sub-agents) count only while they wait for you: the agent that started them says how the job went.
        let agents = i.threads.filter {
            $0.updatedAt >= since && ($0.needsAttention || !$0.isSubagent && ($0.isDone || $0.isFailed))
        }
        if !agents.isEmpty {
            let waiting = agents.filter(\.needsAttention).count
            let done = agents.filter { $0.isDone && !$0.needsAttention }.count
            let failed = agents.filter { $0.isFailed && !$0.needsAttention }.count
            let parts = [waiting > 0 ? "\(waiting) waiting for you" : nil, done > 0 ? "\(done) finished" : nil,
                         failed > 0 ? "\(failed) failed" : nil].compactMap { $0 }
            items.append(Item(kind: .agents, symbol: waiting > 0 ? "hand.raised.fill" : "sparkles",
                              text: "Agents: " + parts.joined(separator: ", ")))
        }

        let missed = i.notifications.filter { $0.date >= since }
        if !missed.isEmpty {
            let byApp = Dictionary(grouping: missed, by: \.bundleID).sorted { $0.value.count > $1.value.count }
            let top = byApp.prefix(3).map { "\($0.value.first?.appName ?? "App") \($0.value.count)" }.joined(separator: ", ")
            items.append(Item(kind: .notifications, symbol: "bell.fill",
                              text: "\(missed.count) notification\(missed.count == 1 ? "" : "s"): \(top)"))
        }

        return Brief(date: i.now, greeting: greeting, items: items, summary: plainSummary(items: items))
    }

    /// Overnight means since 6pm yesterday.
    static func overnightStart(_ now: Date) -> Date {
        let cal = Calendar.current
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now)) ?? now
        return cal.date(bySettingHour: 18, minute: 0, second: 0, of: yesterday) ?? yesterday
    }

    static func plainSummary(items: [Item]) -> String {
        let meetings = items.first { $0.kind == .meetings }?.text
        if let m = meetings, m != "No meetings today" { return "First up: \(m)." }
        return items.isEmpty ? "Nothing on your plate yet." : "A clear calendar today."
    }

    /// The brief as plain text (for the AI tab and the AI's get_daily_brief tool).
    static func text(_ b: Brief) -> String {
        ([b.greeting + "."] + b.items.map { "- \($0.text)" }).joined(separator: "\n")
    }

    // MARK: On-device summary

    private func summarize(_ b: Brief) {
        summaryTask?.cancel()
        guard !isDemoMode, OnDeviceEngine.status.available, !b.items.isEmpty else { return }
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *) else { return }
        summarizing = true
        let facts = Self.text(b)
        summaryTask = Task { @MainActor [weak self] in
            // No examples in the instructions: the small model tends to repeat them as if they were facts.
            let session = LanguageModelSession(instructions: Self.summaryInstructions)
            let text = try? await session.respond(to: facts).content
            guard let self, !Task.isCancelled else { return }
            self.summarizing = false
            let summary = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Model output is untrusted: keep the plain summary unless every topic it mentions is in the facts.
            if !summary.isEmpty, Self.isGrounded(summary, in: b.items), self.brief?.date == b.date {
                self.brief?.summary = summary
                self.brief?.summaryIsAI = true
            }
        }
        #endif
    }

    static let summaryInstructions = """
    Write a warm one or two sentence summary of the user's day using only the facts given. Lead with what matters \
    most. Never mention anything the facts don't say: no meetings, agents, to-dos, timers, notifications or weather \
    that aren't listed. No greeting, no lists, under 35 words.
    """

    /// Whether a written summary only talks about things the brief actually has (the on-device model sometimes
    /// invents a meeting, an agent or rain). Topics are matched by keyword; anything unmatched is allowed.
    static func isGrounded(_ summary: String, in items: [Item]) -> Bool {
        let said = summary.lowercased()
        // Word starts only, so "between" isn't "wet" and "prevent" isn't "event".
        func mentions(_ words: [String]) -> Bool {
            words.contains { said.range(of: "\\b" + NSRegularExpression.escapedPattern(for: $0), options: .regularExpression) != nil }
        }
        func text(_ kind: Item.Kind) -> String? { items.first { $0.kind == kind }?.text.lowercased() }

        let meetings = text(.meetings).flatMap { $0 == "no meetings today" ? nil : $0 }
        if meetings == nil {
            // "No meetings" is fine, but each mention is checked on its own: "no meetings, but a call at 3" isn't.
            var rest = said
            for phrase in ["no meetings", "no meeting", "free of meetings", "meeting-free", "clear calendar"] {
                rest = rest.replacingOccurrences(of: phrase, with: " ")
            }
            let meetingWords = ["meeting", "call", "event", "appointment", "standup", "stand-up"]
            if meetingWords.contains(where: { rest.range(of: "\\b" + NSRegularExpression.escapedPattern(for: $0),
                                                       options: .regularExpression) != nil }) { return false }
        }
        if text(.agents) == nil, mentions(["agent"]) { return false }
        if text(.todos) == nil, mentions(["to-do", "todo", "task"]) { return false }
        if text(.timer) == nil, mentions(["timer"]) { return false }
        if text(.notifications) == nil, mentions(["notification", "message"]) { return false }
        let weather = text(.weather) ?? ""
        let wet = ["rain", "drizzle", "shower", "storm", "thunder"].contains { weather.contains($0) }
        if !wet, mentions(["rain", "drizzle", "shower", "storm", "thunder", "umbrella"]) { return false }
        if !weather.contains("snow"), mentions(["snow"]) { return false }
        return true
    }

    // MARK: Demo

    func applyDemo() {
        let now = Date()
        brief = Brief(date: now, greeting: "Good morning", items: [
            Item(kind: .meetings, symbol: "calendar", text: "9:30 AM Design Review · 2 more", url: URL(string: "https://meet.google.com/abc")),
            Item(kind: .weather, symbol: "cloud.sun.fill", text: "14° partly cloudy, 9°–18°"),
            Item(kind: .todos, symbol: "checklist", text: "3 to-dos: Send the launch email, Book flights…"),
            Item(kind: .agents, symbol: "hand.raised.fill", text: "Agents: 1 waiting for you, 2 finished"),
            Item(kind: .notifications, symbol: "bell.fill", text: "9 notifications: Messages 4, Slack 3, Mail 2"),
        ], summary: "Design Review starts at 9:30, and one of your agents is waiting for an approval. Light jacket weather.",
                      summaryIsAI: true)
        isVisible = true
    }
}

// MARK: - Card

struct BriefCard: View {
    @ObservedObject var brief: BriefService

    /// The card's tallest: the greeting, two lines of summary and two lines of chips (more scroll), and its padding.
    /// Home's grid leaves this much room for it (checked against the real card in `HomeTilesIslandTests`).
    static let maxHeight: CGFloat = 130
    /// The one-line card's height: Home draws the brief this way when the whole card would push the grid into scrolling.
    static let compactHeight: CGFloat = 34

    /// One line (the summary, the dismiss button) instead of the whole card.
    var compact = false
    /// Mail worth knowing about, summarized on the Mac. Shows only while a mail source is connected.
    var mail: MailDigestService?

    var body: some View {
        if let b = brief.brief, compact {
            HStack(spacing: 6) {
                Image(systemName: "sun.horizon.fill").font(.system(size: 11)).foregroundStyle(.orange)
                Text(b.summary).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                dismissButton
            }
            .padding(.horizontal, 10)
            .frame(height: Self.compactHeight)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
            .help(b.summary)
        } else if let b = brief.brief {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sun.horizon.fill").foregroundStyle(.orange)
                    Text(b.greeting).font(.system(size: 13, weight: .semibold))
                    if brief.summarizing { ProgressView().controlSize(.mini) }
                    Spacer()
                    dismissButton
                }
                Text(b.summary).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                ScrollsWhenTall(maxHeight: 50) { // two lines, then it scrolls
                    // Mail first (two lines fill the room), the chips scroll in under it.
                    VStack(alignment: .leading, spacing: 8) {
                        if let mail { BriefMailSection(mail: mail) }
                        WrapStack(spacing: 6, lineSpacing: 6) {
                            ForEach(b.items) { item in
                                HStack(spacing: 4) {
                                    Image(systemName: item.symbol).font(.system(size: 9.5)).symbolRenderingMode(.multicolor)
                                    Text(item.text).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                                    if let url = item.url {
                                        Button("Join") { CalendarService.join(url) }
                                            .buttonStyle(.plain).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.blue)
                                    }
                                }
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(Capsule().fill(.white.opacity(0.08)))
                            }
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
        }
    }

    private var dismissButton: some View {
        Button { brief.dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                .frame(width: 18, height: 18).background(Circle().fill(.white.opacity(0.08)))
        }
        .buttonStyle(PressableStyle())
        .help("Dismiss today's brief")
    }
}
