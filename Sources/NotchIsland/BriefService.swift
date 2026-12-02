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

    @Published var enabled: Bool = UserDefaults.standard.object(forKey: "dailyBrief") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "dailyBrief"); if !enabled { isVisible = false } }
    }

    private var summaryTask: Task<Void, Never>?
    private static let shownKey = "dailyBriefShownDay"
    static let morningHour = 5

    // MARK: When to show

    /// True the first time the notch opens on a new day, after 5am.
    func shouldShowAutomatically(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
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
        if markShown && !isDemoMode { UserDefaults.standard.set(Self.dayKey(inputs.now), forKey: Self.shownKey) }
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
            var text = "\(Int(w.temp.rounded()))° \(WeatherService.describe(code: w.code).lowercased())"
            if let d = i.weatherToday {
                text += ", \(Int(d.low.rounded()))°–\(Int(d.high.rounded()))°"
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
        let agents = i.threads.filter { $0.updatedAt >= since && ($0.isDone || $0.isFailed || $0.needsAttention) }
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
            let session = LanguageModelSession(instructions: """
            Write a warm, one or two sentence morning summary for the user from these facts. Mention what matters most \
            first (a meeting soon, an agent waiting, rain). No greeting, no lists, under 35 words.
            """)
            let text = try? await session.respond(to: facts).content
            guard let self, !Task.isCancelled else { return }
            self.summarizing = false
            if let text, !text.isEmpty, self.brief?.date == b.date {
                self.brief?.summary = text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.brief?.summaryIsAI = true
            }
        }
        #endif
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

    var body: some View {
        if let b = brief.brief {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sun.horizon.fill").foregroundStyle(.orange)
                    Text(b.greeting).font(.system(size: 13, weight: .semibold))
                    if brief.summarizing { ProgressView().controlSize(.mini) }
                    Spacer()
                    Button { brief.dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                            .frame(width: 18, height: 18).background(Circle().fill(.white.opacity(0.08)))
                    }
                    .buttonStyle(PressableStyle())
                    .help("Dismiss today's brief")
                }
                Text(b.summary).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                ScrollsWhenTall(maxHeight: 50) { // two lines, then it scrolls
                    WrapStack(spacing: 6, lineSpacing: 6) {
                        ForEach(b.items) { item in
                            HStack(spacing: 4) {
                                Image(systemName: item.symbol).font(.system(size: 9.5)).symbolRenderingMode(.multicolor)
                                Text(item.text).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                                if let url = item.url {
                                    Button("Join") { NSWorkspace.shared.open(url) }
                                        .buttonStyle(.plain).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.blue)
                                }
                            }
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Capsule().fill(.white.opacity(0.08)))
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05)))
        }
    }
}
