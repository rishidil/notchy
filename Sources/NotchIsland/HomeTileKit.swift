import AppKit
import SwiftUI

// MARK: - Home tiles: what a tap does, the shared pieces, and the pure helpers
//
// Every tile is drawn by a "face": a small view fed plain values (`HomeTileFaces.swift`). The island feeds faces from
// Notchy's services and runs what they ask for (`NotchViewModel.performHomeTileAction`); Settings → Home's preview feeds
// them fixed sample data and runs nothing. So the preview and the island draw the same thing.

/// Something a tile asks for. Faces never act themselves: they hand one of these to `homeTileAction`.
enum HomeTileAction: Equatable {
    /// The body of a tile: its tab (only if that tab is on).
    case openTab(NotchTab)
    case playPause, previousTrack, nextTrack, openPlayer
    case startTimer(TimeInterval), pauseOrResumeTimer, stopTimer, addTimerMinute, startFocus
    case completeTodo(UUID)
    /// The To-dos tab with its field focused.
    case addTodo
    /// Opens the Agents tab on that thread, where the request card and its guards are. Home never approves anything.
    case review(threadID: String)
    case toggle(HomeQuickToggle)
    /// A meeting link from the calendar (only http(s) links are ever opened).
    case join(URL)
    case askAI, talk
    /// The AI tab with this text in the field, never sent (Ask AI's suggestion chips).
    case prefillAI(String)
    /// The Home shortcut chosen in Settings → Features → Home → Shortcut button.
    case shortcut
    /// Settings → Permissions, to allow Calendar.
    case allowCalendar
}

private struct HomeTileActionKey: EnvironmentKey {
    static let defaultValue: @MainActor (HomeTileAction) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Runs what a tile asks for. Nothing by default (Settings → Home's preview); the island sets it.
    var homeTileAction: @MainActor (HomeTileAction) -> Void {
        get { self[HomeTileActionKey.self] }
        set { self[HomeTileActionKey.self] = newValue }
    }
}

extension HomeTileKind {
    /// What a tap anywhere on the Small tile does: a Small tile is one button. `active` is whether the tile's thing is
    /// going (music playing or paused, a timer set).
    func smallAction(active: Bool, lastTimer: TimeInterval = 25 * 60, toggle: HomeQuickToggle = .keepAwake) -> HomeTileAction {
        switch self {
        case .nowPlaying: .playPause
        case .nextEvent: .openTab(.calendar)
        case .weather: .openTab(.weather)
        case .timer: active ? .pauseOrResumeTimer : .startTimer(lastTimer)
        case .todos: .openTab(.todo)
        case .agents: .openTab(.agents)
        case .toggles: .toggle(toggle)
        case .volume, .brightness, .apps: .openTab(.home) // a slider is its own control; apps have no Small
        case .askAI: .shortcut
        case .battery: .openTab(.bluetooth)
        case .sports: .openTab(.sports)
        }
    }

    /// One line on what each size adds, for the builder's size picker.
    func sizeHint(_ size: HomeTileSize) -> String {
        switch (self, size) {
        case (.nowPlaying, .small): "Play and pause, over the album art"
        case (.nowPlaying, .medium): "The song, the artist and play/pause"
        case (.nowPlaying, .large): "Adds the progress bar, previous and next"
        case (.nowPlaying, .wide): "The song with progress, previous and next in one row"
        case (.nextEvent, .small): "Today's date and your next event's time"
        case (.nextEvent, .medium): "Your next event, with Join when it's about to start"
        case (.nextEvent, .large): "Up to three events today"
        case (.nextEvent, .wide): "The date and your next two events"
        case (.weather, .small): "The temperature, today's high and low"
        case (.weather, .medium): "Adds the next few hours"
        case (.weather, .large): "Adds the next few hours and 3 days"
        case (.weather, .wide): "The next few hours, with the chance of rain"
        case (.timer, .small): "The countdown, or start your last timer in one click"
        case (.timer, .medium): "Pause and stop, or start 5, 15 or 25 minutes"
        case (.timer, .wide): "Adds more lengths, a focus timer and +1 min"
        case (.todos, .small): "How many to-dos are left"
        case (.todos, .medium): "Your top to-do, with a box to check it off"
        case (.todos, .large): "Two to-dos and Add a to-do"
        case (.todos, .wide): "Your top two to-dos side by side"
        case (.agents, .small): "How many agents need you or are working"
        case (.agents, .medium): "The top agent, with Review when it needs you"
        case (.agents, .wide): "Your top two agents"
        case (.agents, .tallWide): "Up to three agents with their project"
        case (.toggles, .small): "One switch"
        case (.toggles, .medium): "Three switches"
        case (.toggles, .large): "Four switches"
        case (.toggles, .wide): "All five switches"
        case (.volume, .small), (.brightness, .small): "A slider"
        case (.volume, .medium), (.brightness, .medium): "Adds the level in percent"
        case (.volume, .wide): "Adds a mute button"
        case (.brightness, .wide): "A full-width slider"
        case (.apps, .medium): "About 6 apps"
        case (.apps, .large): "Two rows of apps"
        case (.apps, .wide): "About 14 apps"
        case (.askAI, .small): "One button for your Home shortcut"
        case (.askAI, .medium): "A field to ask anything, and a mic"
        case (.askAI, .wide): "Adds three suggestions that fill in the question"
        case (.battery, .small): "Your Mac's battery"
        case (.battery, .medium): "Adds the lowest Bluetooth device"
        case (.battery, .wide): "Up to four devices"
        case (.sports, .small): "The score, or when it starts"
        case (.sports, .medium): "Both teams and the clock"
        case (.sports, .wide): "Two games side by side"
        default: size.title
        }
    }
}

// MARK: Shared pieces

/// A Small tile: the whole card is one button that does `action`. Tiles pass their kind, so the click is always the
/// kind's `smallAction` (what `aSmallTileIsOneClick` checks); only the calendar's "Allow Calendar" card passes its own.
struct HomeSmallTile<Content: View>: View {
    let action: HomeTileAction
    let help: String
    @ViewBuilder let content: () -> Content
    @Environment(\.homeTileAction) private var perform

    init(kind: HomeTileKind, active: Bool = false, lastTimer: TimeInterval = 25 * 60, help: String,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(action: kind.smallAction(active: active, lastTimer: lastTimer), help: help, content: content)
    }

    init(action: HomeTileAction, help: String, @ViewBuilder content: @escaping () -> Content) {
        self.action = action
        self.help = help
        self.content = content
    }

    var body: some View {
        Button { perform(action) } label: {
            HomeTileCard { content() }.contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .help(help)
        .preference(key: HomeSmallTileActionKey.self, value: [action])
    }
}

/// The click each Small tile drawn in a view does, so tests can check what's really on screen against `smallAction`.
struct HomeSmallTileActionKey: PreferenceKey {
    static let defaultValue: [HomeTileAction] = []
    static func reduce(value: inout [HomeTileAction], nextValue: () -> [HomeTileAction]) { value += nextValue() }
}

/// A card whose body opens a tab (its buttons still do their own thing). For VoiceOver the card is a group that keeps
/// its buttons (Join, Review, a to-do's box) reachable one by one, with an "Open <tab>" action for the body's click.
struct HomeTabCard<Content: View>: View {
    let tab: NotchTab
    @ViewBuilder let content: () -> Content
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        HomeTileCard { content() }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture { perform(.openTab(tab)) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tab.title)
            .accessibilityAction(named: Self.openActionName(tab)) { perform(.openTab(tab)) }
    }

    /// "Open Calendar": the body's click, named for VoiceOver.
    static func openActionName(_ tab: NotchTab) -> String { "Open \(tab.title)" }
}

/// The one number a Small or Large tile may show at 20 pt (CLAUDE.md, "Text").
struct GlanceNumber: View {
    let text: String
    var color: Color = .white
    var size: CGFloat = 20

    var body: some View {
        // Laid out at the number's own height (digits have no descenders), like CSS's line-height 1 in the mockup, so a
        // number and a caption fit a 48 pt row.
        Text(text).font(.system(size: size, weight: .semibold).monospacedDigit()).foregroundStyle(color).lineLimit(1)
            .minimumScaleFactor(0.75).frame(height: size)
    }
}

/// A tile's small caption: a symbol in its tint and a short label (10 pt).
struct TileCaption: View {
    let symbol: String
    let text: String
    var tint: Color = .white.opacity(0.6)

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
        }
    }
}

/// A title (12.5 pt semibold) over a caption (10 pt), both one line.
struct TileTitles: View {
    let title: String
    var subtitle: String?
    var titleSize: CGFloat = 12.5
    var subtitleColor: Color = .white.opacity(0.6)

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: titleSize, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            if let subtitle { Text(subtitle).font(.system(size: 10.5)).foregroundStyle(subtitleColor).lineLimit(1) }
        }
    }
}

/// A 28 pt pill on a tile: a tinted primary action, or a neutral choice.
struct TilePill: View {
    let title: String
    var symbol: String?
    var tint: Color?
    var height: CGFloat = HomeGrid.controlHeight
    let action: HomeTileAction
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        PillButton(title: title, symbol: symbol, tint: tint ?? .white.opacity(0.1), height: height) { perform(action) }
            .fixedSize()
    }
}

/// A 28 × 28 pt square button with one symbol (stop, pause, add, mic).
struct TileIconButton: View {
    let symbol: String
    let help: String
    let action: HomeTileAction
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        Button { perform(action) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: HomeGrid.controlHeight, height: HomeGrid.controlHeight)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.08)))
        }
        .buttonStyle(PressableStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Previous, play/pause or next: a bare symbol in a 28 pt hit area.
struct TileMediaButton: View {
    let symbol: String
    var size: CGFloat = 13
    let help: String
    let action: HomeTileAction
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        Button { perform(action) } label: {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: HomeGrid.controlHeight, height: HomeGrid.controlHeight)
        }
        .buttonStyle(PressableStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A to-do's round box: a 16 pt ring in a 28 pt hit area. Checking it marks the to-do done.
struct TileCheckbox: View {
    let title: String
    let action: HomeTileAction
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        Button { perform(action) } label: {
            Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5).frame(width: 16, height: 16)
                .frame(width: HomeGrid.controlHeight, height: HomeGrid.controlHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .padding(-6) // the ring lines up with text; the hit area reaches past it
        .help("Mark \u{201C}\(title)\u{201D} done")
        .accessibilityLabel("Mark \(title) done")
    }
}

/// A thin progress bar (music, a timer).
struct TileProgress: View {
    let value: Double
    var tint: Color = .white.opacity(0.85)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(tint).frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: 3)
    }
}

/// A battery ring: green while charging, red at 20% or less.
struct TileBatteryRing: View {
    let level: Int
    var charging = false
    var size: CGFloat = 28

    static func color(level: Int, charging: Bool) -> Color {
        charging ? .green : (level <= 20 ? .red : .white.opacity(0.85))
    }

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 3)
            Circle().trim(from: 0, to: CGFloat(max(0, min(100, level))) / 100)
                .stroke(Self.color(level: level, charging: charging), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size - 3, height: size - 3)
        .frame(width: size, height: size)
    }
}

// MARK: - Pure helpers (tested)

/// What the calendar tile shows: the events left today, and tomorrow's first one for a free afternoon.
enum CalendarGlance {
    /// Today's events that haven't ended, in order (all-day events first).
    static func today(_ agenda: [CalendarService.EventInfo], now: Date, calendar: Calendar = .current) -> [CalendarService.EventInfo] {
        agenda.filter { $0.end > now && calendar.isDate($0.start <= now ? now : $0.start, inSameDayAs: now) }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
    }

    /// The first timed event tomorrow (or the first all-day one if that's all there is).
    static func tomorrowFirst(_ agenda: [CalendarService.EventInfo], now: Date, calendar: Calendar = .current) -> CalendarService.EventInfo? {
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        let events = agenda.filter { calendar.isDate($0.start, inSameDayAs: tomorrow) }
        return events.filter { !$0.isAllDay }.min { $0.start < $1.start } ?? events.first
    }

    /// The next event worth showing: the first one today that isn't all day, or else the first all-day one.
    static func next(_ today: [CalendarService.EventInfo]) -> CalendarService.EventInfo? {
        today.first { !$0.isAllDay } ?? today.first
    }

    /// Join shows when the event has a meeting link and starts within 10 minutes or is under way.
    static func showsJoin(_ event: CalendarService.EventInfo, now: Date) -> Bool {
        guard let url = event.meetingURL, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        return event.start.timeIntervalSince(now) <= 10 * 60 && event.end > now
    }

    /// "Tomorrow 9:00 AM · Standup", or a plain line when tomorrow is empty too.
    static func tomorrowLine(_ event: CalendarService.EventInfo?) -> String {
        guard let event else { return "Nothing on your calendar tomorrow" }
        return event.isAllDay ? "Tomorrow · \(event.title)" : "Tomorrow \(EventFormat.time(event.start)) · \(event.title)"
    }

    /// "MON", "21".
    static func weekday(_ now: Date) -> String { now.formatted(.dateTime.weekday(.abbreviated)).uppercased() }
    static func weekdayLong(_ now: Date) -> String { now.formatted(.dateTime.weekday(.wide)).uppercased() }
    static func day(_ now: Date) -> String { now.formatted(.dateTime.day()) }
}

/// What the weather tile shows, from the forecast Notchy already has.
enum WeatherGlance {
    struct Hour: Equatable, Identifiable {
        /// The hour itself: two hours can share a label ("1 AM" twice the night clocks go back).
        var id: Date { time }
        let time: Date
        let label: String
        let symbol: String
        let temperature: String
        /// The chance of rain, when it's 30% or more.
        let rain: Int?
    }

    /// The next `count` hours from the current one, labelled as the clock reads at the place.
    static func hours(_ hours: [WeatherService.Hour], now: Date, count: Int, timeZone: TimeZone = .current,
                      format: (Double) -> String) -> [Hour] {
        let start = now.addingTimeInterval(-3600)
        return hours.filter { $0.time > start }.prefix(count).map { h in
            Hour(time: h.time, label: WeatherService.hourName(h.time, in: timeZone), symbol: WeatherService.symbol(code: h.code, isDay: h.isDay),
                 temperature: format(h.temperature), rain: h.precipitation >= 30 ? h.precipitation : nil)
        }
    }

    /// "Rain at 5 PM" when rain is likely (30% or more) in the next 3 hours and isn't falling now.
    static func rainSoon(_ hours: [WeatherService.Hour], now: Date, raining: Bool, timeZone: TimeZone = .current) -> String? {
        guard !raining else { return nil }
        let soon = hours.filter { $0.time > now && $0.time <= now.addingTimeInterval(3 * 3600) }
        return soon.first { $0.precipitation >= 30 }.map { "Rain at \(WeatherService.hourName($0.time, in: timeZone))" }
    }

    /// Weather codes that mean it's raining, drizzling or snowing.
    static func isWet(code: Int) -> Bool { (51...99).contains(code) }
}

enum TimerPresets {
    /// Medium's quick starts, in minutes.
    static let medium = [5, 15, 25]
    /// Wide's quick starts, in minutes (plus Focus).
    static let wide = [1, 5, 10, 15, 25]
}
