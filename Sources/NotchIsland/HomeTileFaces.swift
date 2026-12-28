import AppKit
import SwiftUI

// MARK: - Home tile faces: every tile at every size, from plain values
//
// Each size does its own job (see `HomeTileKind.sizes`): Small is one fact or one control and the whole tile is the
// button; Medium the fact, its context and one button; Large a short list; Wide Medium plus a strip; Tall a longer list.
// Faces only draw and ask (`homeTileAction`); the island (`HomeTileViews.swift`) and Settings → Home's preview
// (`HomeSampleTile`) feed them. Each face is its own small view: big view builders stall release builds.

// MARK: Now playing

struct NowPlayingModel {
    var hasTrack: Bool
    var title: String
    var artist: String
    var artwork: NSImage?
    var isPlaying: Bool
    var duration: Double
    /// A live stream: the player confirmed it has no length (`MusicController.isLiveStream`).
    var isLive = false
    /// Where the song is at a moment (for the progress bar, which moves only while Home is open and music plays).
    var position: (Date) -> Double
    /// The player to resume ("Music", "Spotify").
    var playerName: String
}

struct NowPlayingFace: View {
    let model: NowPlayingModel
    let size: HomeTileSize

    var body: some View {
        if size == .small {
            NowPlayingSmall(model: model)
        } else if !model.hasTrack {
            NowPlayingResume(model: model, size: size)
        } else if size == .large {
            NowPlayingLarge(model: model)
        } else {
            NowPlayingRow(model: model, wide: size == .wide)
        }
    }
}

private struct NowPlayingSmall: View {
    let model: NowPlayingModel

    var body: some View {
        HomeSmallTile(kind: .nowPlaying, active: model.hasTrack, help: model.isPlaying ? "Pause" : (model.hasTrack ? "Play" : "Resume \(model.playerName)")) {
            HStack(spacing: 8) {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: HomeGrid.controlHeight, height: HomeGrid.controlHeight)
                    .background(Circle().fill(.white.opacity(model.hasTrack ? 0.18 : 0.1)))
                TileTitles(title: model.hasTrack ? model.title : "Resume", subtitle: model.hasTrack ? model.artist : model.playerName,
                           titleSize: 11.5)
                Spacer(minLength: 0)
            }
        }
        .background {
            if model.hasTrack, let art = model.artwork {
                // Filled into the card's own frame and clipped there, so the art never spills past the card.
                Color.clear
                    .overlay { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) }
                    .overlay(Color.black.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .allowsHitTesting(false)
            }
        }
        .modifier(NowPlayingMenu())
    }
}

/// Right-click a Small now playing tile: previous, next, open the player.
private struct NowPlayingMenu: ViewModifier {
    @Environment(\.homeTileAction) private var perform

    func body(content: Content) -> some View {
        content.contextMenu {
            Button("Previous song") { perform(.previousTrack) }
            Button("Next song") { perform(.nextTrack) }
            Button("Open the player") { perform(.openPlayer) }
        }
    }
}

private struct NowPlayingRow: View {
    let model: NowPlayingModel
    let wide: Bool
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        HomeTileCard {
            HStack(spacing: 8) {
                ArtworkView(image: model.artwork, size: 32, radius: 7).onTapGesture { perform(.openPlayer) }
                TileTitles(title: model.title, subtitle: model.artist).frame(maxWidth: wide ? 170 : .infinity, alignment: .leading)
                if wide { NowPlayingProgress(model: model) } else { Spacer(minLength: 0) }
                NowPlayingControls(isPlaying: model.isPlaying, all: wide)
            }
        }
    }
}

private struct NowPlayingLarge: View {
    let model: NowPlayingModel
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        HomeTileCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    ArtworkView(image: model.artwork, size: 40, radius: 9).onTapGesture { perform(.openPlayer) }
                    TileTitles(title: model.title, subtitle: model.artist)
                    Spacer(minLength: 0)
                }
                NowPlayingProgress(model: model, stacked: true)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// The progress bar with elapsed and remaining time. It moves once a second, only while music plays and Home is open.
private struct NowPlayingProgress: View {
    let model: NowPlayingModel
    var stacked = false

    var body: some View {
        if !PlaybackTime.hasLength(model.duration) && model.isLive {
            live // nothing to count, so nothing ticks
        } else if model.isPlaying && PlaybackTime.hasLength(model.duration) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in content(at: ctx.date) }
        } else {
            content(at: Date())
        }
    }

    /// A live stream: "Live" instead of "0:00 … -0:00", and no scrub position.
    @ViewBuilder private var live: some View {
        let label = Text("Live").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
        if stacked {
            HStack {
                label
                Spacer()
                NowPlayingControls(isPlaying: model.isPlaying, all: true)
                Spacer()
                label.hidden() // keeps the controls centred
            }
        } else {
            HStack { label; Spacer(minLength: 0) }
        }
    }

    @ViewBuilder private func content(at date: Date) -> some View {
        // (A new song whose length hasn't arrived yet: the empty bar with no times, so nothing jumps.)
        let shown = PlaybackTime.display(position: model.position(date), duration: model.duration, isLive: false)
        var elapsed = "", remaining = "", fraction = 0.0
        if case .times(let e, let r, let f) = shown { (elapsed, remaining, fraction) = (e, r, f) }
        if stacked {
            VStack(spacing: 0) {
                TileProgress(value: fraction)
                HStack {
                    time(elapsed)
                    Spacer()
                    NowPlayingControls(isPlaying: model.isPlaying, all: true)
                    Spacer()
                    time(remaining)
                }
            }
        } else {
            HStack(spacing: 6) {
                time(elapsed)
                TileProgress(value: fraction)
                time(remaining)
            }
        }
    }

    private func time(_ text: String) -> some View {
        Text(text).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
    }
}

private struct NowPlayingControls: View {
    let isPlaying: Bool
    let all: Bool

    var body: some View {
        HStack(spacing: 4) {
            if all { TileMediaButton(symbol: "backward.fill", help: "Previous song", action: .previousTrack) }
            TileMediaButton(symbol: isPlaying ? "pause.fill" : "play.fill", size: 16, help: isPlaying ? "Pause" : "Play", action: .playPause)
            if all { TileMediaButton(symbol: "forward.fill", help: "Next song", action: .nextTrack) }
        }
    }
}

/// Nothing playing, and the tile is kept: resume the last player.
private struct NowPlayingResume: View {
    let model: NowPlayingModel
    let size: HomeTileSize

    var body: some View {
        HomeTileCard {
            HStack(spacing: 10) {
                ArtworkView(image: nil, size: size == .large ? 40 : 32, radius: 8).opacity(0.5)
                TileTitles(title: "Nothing playing", subtitle: "Last played in \(model.playerName)")
                Spacer(minLength: 0)
                TilePill(title: "Resume", symbol: "play.fill", action: .playPause)
            }
            .frame(maxHeight: .infinity, alignment: size == .large ? .top : .center)
        }
    }
}

// MARK: Calendar

struct CalendarModel {
    var authorized: Bool
    var denied: Bool
    /// Events left today, in order.
    var today: [CalendarService.EventInfo]
    var tomorrowFirst: CalendarService.EventInfo?
    var now: Date
}

struct CalendarFace: View {
    let model: CalendarModel
    let size: HomeTileSize

    var body: some View {
        if !model.authorized {
            CalendarAllow(model: model, size: size)
        } else {
            switch size {
            case .small: CalendarSmall(model: model)
            case .large, .tallWide: CalendarLarge(model: model)
            case .wide: CalendarWide(model: model)
            case .medium: CalendarMedium(model: model)
            }
        }
    }
}

/// "MON" over "21".
private struct CalendarDate: View {
    let now: Date
    var dayCount = 20.0

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(CalendarGlance.weekday(now)).font(.system(size: 9.5, weight: .bold)).foregroundStyle(NotchTab.calendar.tint)
            GlanceNumber(text: CalendarGlance.day(now), size: dayCount)
        }
        .fixedSize()
    }
}

private struct CalendarBar: View {
    let event: CalendarService.EventInfo?
    var height: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(event.map { Color(nsColor: $0.color ?? .systemBlue) } ?? Color.white.opacity(0.35))
            .frame(width: 3, height: height)
    }
}

private struct CalendarSmall: View {
    let model: CalendarModel

    var body: some View {
        let next = CalendarGlance.next(model.today)
        HomeSmallTile(kind: .nextEvent, help: "Open Calendar") {
            HStack(spacing: 8) {
                CalendarDate(now: model.now)
                VStack(alignment: .leading, spacing: 1) {
                    Text(next.map { $0.isAllDay ? "All day" : EventFormat.time($0.start) } ?? "Free today")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                    Text(next?.title ?? (model.tomorrowFirst.map { "Tomorrow \(EventFormat.time($0.start))" } ?? "Nothing tomorrow"))
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }
}

/// One event: color bar, title, "In 25 min · 2:30 PM", and Join when it's about to start.
private struct CalendarEventRow: View {
    let event: CalendarService.EventInfo
    let now: Date
    var compactJoin = false

    var body: some View {
        HStack(spacing: 8) {
            CalendarBar(event: event)
            TileTitles(title: event.title, subtitle: EventFormat.relative(event, now: now))
            Spacer(minLength: 0)
            if CalendarGlance.showsJoin(event, now: now), let url = event.meetingURL {
                TilePill(title: "Join", symbol: "video.fill", tint: .green.opacity(0.85), action: .join(url))
            }
        }
    }
}

/// A free afternoon, kept on Home: say so, and what's first tomorrow. Never a bare "No upcoming events".
private struct CalendarFree: View {
    let model: CalendarModel

    var body: some View {
        HStack(spacing: 8) {
            CalendarBar(event: nil)
            TileTitles(title: "Free for the rest of today", subtitle: CalendarGlance.tomorrowLine(model.tomorrowFirst))
            Spacer(minLength: 0)
        }
    }
}

private struct CalendarMedium: View {
    let model: CalendarModel

    var body: some View {
        HomeTabCard(tab: .calendar) {
            if let next = CalendarGlance.next(model.today) { CalendarEventRow(event: next, now: model.now) } else { CalendarFree(model: model) }
        }
    }
}

private struct CalendarLarge: View {
    let model: CalendarModel

    var body: some View {
        let next = CalendarGlance.next(model.today)
        let rest = model.today.filter { $0.id != next?.id }.prefix(2)
        HomeTabCard(tab: .calendar) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(CalendarGlance.weekdayLong(model.now)).font(.system(size: 10, weight: .bold)).foregroundStyle(NotchTab.calendar.tint)
                    GlanceNumber(text: CalendarGlance.day(model.now))
                }
                if let next {
                    CalendarEventRow(event: next, now: model.now)
                    ForEach(Array(rest)) { e in
                        HStack(spacing: 8) {
                            CalendarBar(event: e, height: 14)
                            Text(e.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(e.isAllDay ? "All day" : EventFormat.time(e.start)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                } else {
                    CalendarFree(model: model)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct CalendarWide: View {
    let model: CalendarModel

    var body: some View {
        let next = CalendarGlance.next(model.today)
        let second = model.today.first { $0.id != next?.id }
        HomeTabCard(tab: .calendar) {
            HStack(spacing: 10) {
                CalendarDate(now: model.now)
                if let next {
                    CalendarEventRow(event: next, now: model.now)
                    if let second {
                        Rectangle().fill(.white.opacity(0.08)).frame(width: 1, height: 28)
                        CalendarBar(event: second)
                        TileTitles(title: second.title, subtitle: second.isAllDay ? "All day" : EventFormat.time(second.start))
                        Spacer(minLength: 0)
                    }
                } else {
                    CalendarFree(model: model)
                }
            }
        }
    }
}

/// No calendar access yet: one card that says how to allow it.
private struct CalendarAllow: View {
    let model: CalendarModel
    let size: HomeTileSize

    var body: some View {
        if size == .small {
            HomeSmallTile(action: .allowCalendar, help: "Allow calendar access in Settings → Permissions") {
                HStack(spacing: 8) {
                    CalendarDate(now: model.now)
                    TileTitles(title: "Calendar", subtitle: "Click to allow", titleSize: 11.5)
                    Spacer(minLength: 0)
                }
            }
        } else {
            HomeTileCard {
                HStack(spacing: 8) {
                    CalendarBar(event: nil)
                    TileTitles(title: "See your next event here", subtitle: model.denied ? "Calendar access is off" : "Notchy needs your calendar")
                    Spacer(minLength: 0)
                    TilePill(title: "Allow calendar", tint: NotchTab.calendar.tint.opacity(0.85), action: .allowCalendar)
                }
                .frame(maxHeight: .infinity, alignment: size == .large ? .top : .center)
            }
        }
    }
}

// MARK: Weather

struct WeatherModel {
    struct Now {
        var symbol: String
        var temperature: String
        var condition: String
        var highLow: String?
        var place: String?
        var rainSoon: String?
    }
    var now: Now?
    var hours: [WeatherGlance.Hour]
    var days: [(label: String, highLow: String)]
}

struct WeatherFace: View {
    let model: WeatherModel
    let size: HomeTileSize

    var body: some View {
        if let now = model.now {
            switch size {
            case .small: WeatherSmall(now: now)
            case .medium: WeatherMedium(now: now, hours: Array(model.hours.prefix(4)))
            case .large, .tallWide: WeatherLarge(now: now, hours: Array(model.hours.prefix(5)), days: Array(model.days.prefix(3)))
            case .wide: WeatherWide(now: now, hours: Array(model.hours.prefix(6)))
            }
        } else {
            let loading = HStack {
                TileCaption(symbol: "cloud.sun.fill", text: "The weather shows here once it loads", tint: NotchTab.weather.tint)
                Spacer(minLength: 0)
            }
            if size == .small {
                HomeSmallTile(kind: .weather, help: "Open Weather") { TileCaption(symbol: "cloud.sun.fill", text: "Loading", tint: NotchTab.weather.tint) }
            } else {
                HomeTabCard(tab: .weather) { loading }
            }
        }
    }
}

private struct WeatherSymbol: View {
    let name: String
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: name).font(.system(size: size)).symbolRenderingMode(.multicolor).frame(width: size + 6)
    }
}

private struct WeatherHourView: View {
    let hour: WeatherGlance.Hour

    var body: some View {
        // Three short lines in a 48 pt row: the hour, its symbol (laid out at 12 pt) and the temperature or rain. Never
        // squeezed (it would wrap out of the row): `WeatherHourStrip` shows only the hours that fit.
        VStack(spacing: 0) {
            Text(hour.label).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
            Image(systemName: hour.symbol).font(.system(size: 10.5)).symbolRenderingMode(.multicolor).frame(height: 12)
            Text(hour.rain.map { "\($0)%" } ?? hour.temperature)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(hour.rain == nil ? Color.white.opacity(0.9) : NotchTab.weather.tint)
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 30)
        .accessibilityElement(children: .combine)
    }
}

/// The next hours in a row, as many as fit: "12 PM" and "100%" are wider than "3 PM" and "8°", and on a narrow Home
/// four of them didn't fit a Medium tile beside the temperature.
private struct WeatherHourStrip: View {
    let hours: [WeatherGlance.Hour]
    var spacing: CGFloat = 2
    /// Spread the hours across the strip's width (Large and Wide), or keep them together (Medium).
    var spreads = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: hours.count, through: 1, by: -1)), id: \.self) { count in
                HStack(spacing: spacing) {
                    ForEach(hours.prefix(count)) { hour in
                        WeatherHourView(hour: hour).frame(maxWidth: spreads ? .infinity : nil)
                    }
                }
            }
        }
    }
}

private struct WeatherSmall: View {
    let now: WeatherModel.Now

    var body: some View {
        HomeSmallTile(kind: .weather, help: "Open Weather") {
            HStack(spacing: 8) {
                WeatherSymbol(name: now.symbol)
                VStack(alignment: .leading, spacing: 1) {
                    GlanceNumber(text: now.temperature)
                    Text(now.rainSoon ?? now.highLow ?? now.condition).font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(now.rainSoon == nil ? Color.white.opacity(0.5) : NotchTab.weather.tint).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct WeatherMedium: View {
    let now: WeatherModel.Now
    let hours: [WeatherGlance.Hour]

    var body: some View {
        HomeTabCard(tab: .weather) {
            HStack(spacing: 8) {
                WeatherSymbol(name: now.symbol, size: 18)
                // Room for the temperature at least ("-12°"); the hours come next, as many as fit.
                TileTitles(title: now.temperature, subtitle: now.rainSoon ?? now.condition)
                    .frame(minWidth: 44, maxWidth: 96, alignment: .leading)
                Spacer(minLength: 0)
                WeatherHourStrip(hours: hours).layoutPriority(1)
            }
        }
    }
}

private struct WeatherLarge: View {
    let now: WeatherModel.Now
    let hours: [WeatherGlance.Hour]
    let days: [(label: String, highLow: String)]

    var body: some View {
        HomeTabCard(tab: .weather) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    WeatherSymbol(name: now.symbol)
                    GlanceNumber(text: now.temperature)
                    TileTitles(title: now.condition, subtitle: [now.place, now.highLow].compactMap { $0 }.joined(separator: " · "), titleSize: 11.5)
                    Spacer(minLength: 0)
                }
                WeatherHourStrip(hours: hours, spacing: 8, spreads: true)
                HStack {
                    ForEach(days, id: \.label) { d in
                        Text("\(d.label) \(d.highLow)").font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct WeatherWide: View {
    let now: WeatherModel.Now
    let hours: [WeatherGlance.Hour]

    var body: some View {
        HomeTabCard(tab: .weather) {
            HStack(spacing: 10) {
                WeatherSymbol(name: now.symbol)
                Text(now.temperature).font(.system(size: 16, weight: .semibold).monospacedDigit()).lineLimit(1).fixedSize()
                TileTitles(title: now.condition, subtitle: [now.place, now.highLow].compactMap { $0 }.joined(separator: " · "), titleSize: 11.5)
                    .frame(minWidth: 60, maxWidth: 150, alignment: .leading)
                WeatherHourStrip(hours: hours, spacing: 8, spreads: true)
            }
        }
    }
}

// MARK: Timer

struct TimerModel {
    var isActive: Bool
    var isRunning: Bool
    var phase: String
    var round: String?
    var remaining: (Date) -> TimeInterval
    var progress: (Date) -> Double
    /// The last length started, for Small's one-tap start.
    var lastDuration: TimeInterval
}

struct TimerFace: View {
    let model: TimerModel
    let size: HomeTileSize

    var body: some View {
        if Self.ticks(model) {
            // Ticks once a second, and only while a timer runs and Home is open.
            TimelineView(.periodic(from: .now, by: 1)) { ctx in TimerRunning(model: model, size: size, date: ctx.date) }
        } else if model.isActive {
            TimerRunning(model: model, size: size, date: Date()) // paused: nothing moves, so nothing ticks
        } else {
            TimerIdle(model: model, size: size)
        }
    }

    /// Whether the tile redraws every second: only while a timer is running (not paused, not idle).
    static func ticks(_ model: TimerModel) -> Bool { model.isActive && model.isRunning }
}

private struct TimerRunning: View {
    let model: TimerModel
    let size: HomeTileSize
    let date: Date

    var body: some View {
        let left = TimerService.format(model.remaining(date))
        let tint = model.isRunning ? Color.white : Color.white.opacity(0.6)
        if size == .small {
            HomeSmallTile(kind: .timer, active: true, help: model.isRunning ? "Pause the timer" : "Resume the timer") {
                HStack(spacing: 8) {
                    Image(systemName: "timer").font(.system(size: 14)).foregroundStyle(NotchTab.timer.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        GlanceNumber(text: left, color: tint)
                        Text(model.isRunning ? model.phase : "Paused").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: model.isRunning ? "pause.fill" : "play.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                }
            }
        } else {
            HomeTabCard(tab: .timer) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(left).font(.system(size: 16, weight: .semibold).monospacedDigit()).foregroundStyle(tint)
                            Text(model.isRunning ? model.phase : "Paused").font(.system(size: 10)).foregroundStyle(NotchTab.timer.tint)
                            if size == .wide, let round = model.round {
                                Text(round).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        TileProgress(value: model.progress(date), tint: NotchTab.timer.tint)
                    }
                    if size == .wide { TilePill(title: "+1 min", action: .addTimerMinute) }
                    TileIconButton(symbol: model.isRunning ? "pause.fill" : "play.fill", help: model.isRunning ? "Pause" : "Resume", action: .pauseOrResumeTimer)
                    TileIconButton(symbol: "stop.fill", help: "Stop the timer", action: .stopTimer)
                }
            }
        }
    }
}

/// No timer set: one-tap starts. An idle timer is never an empty card.
private struct TimerIdle: View {
    let model: TimerModel
    let size: HomeTileSize

    var body: some View {
        if size == .small {
            HomeSmallTile(kind: .timer, active: false, lastTimer: model.lastDuration, help: "Start a \(Self.minutes(model.lastDuration)) timer") {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(NotchTab.timer.tint)
                        .frame(width: HomeGrid.controlHeight, height: HomeGrid.controlHeight)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.08)))
                    TileTitles(title: "Start", subtitle: Self.minutes(model.lastDuration), titleSize: 12.5)
                    Spacer(minLength: 0)
                }
            }
        } else {
            HomeTileCard {
                HStack(spacing: 6) {
                    Image(systemName: "timer").font(.system(size: 13)).foregroundStyle(NotchTab.timer.tint)
                    Text("Timer").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 4)
                    ForEach(size == .wide ? TimerPresets.wide : TimerPresets.medium, id: \.self) { m in
                        TilePill(title: "\(m) min", action: .startTimer(TimeInterval(m * 60)))
                    }
                    if size == .wide {
                        TilePill(title: "Focus", symbol: "brain.head.profile", tint: NotchTab.timer.tint.opacity(0.85), action: .startFocus)
                    }
                }
            }
        }
    }

    static func minutes(_ t: TimeInterval) -> String {
        let m = max(1, Int((t / 60).rounded()))
        return m >= 60 && m % 60 == 0 ? "\(m / 60) hr" : "\(m) min"
    }
}

// MARK: To-dos

struct TodosModel {
    /// Open to-dos, in the order the To-dos tab shows them.
    var open: [TodoStore.Item]
}

struct TodosFace: View {
    let model: TodosModel
    let size: HomeTileSize

    var body: some View {
        switch size {
        case .small: TodosSmall(model: model)
        case .large, .tallWide: TodosLarge(model: model)
        case .wide: TodosWide(model: model)
        case .medium: TodosMedium(model: model)
        }
    }
}

private struct TodosSmall: View {
    let model: TodosModel

    var body: some View {
        HomeSmallTile(kind: .todos, help: "Open To-dos") {
            HStack(spacing: 8) {
                GlanceNumber(text: "\(model.open.count)", color: model.open.isEmpty ? .green : .white)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.open.isEmpty ? "All done" : "to do").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9))
                    Text(model.open.first?.title ?? "Nothing left").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }
}

/// Every to-do is done: say so, with a way to add one. Never an empty card.
private struct TodosAllDone: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(.green)
                .frame(width: HomeGrid.controlHeight)
            TileTitles(title: "All done", subtitle: "Nothing left to do")
            Spacer(minLength: 0)
            TilePill(title: "Add", symbol: "plus", action: .addTodo)
        }
    }
}

private struct TileTodoRow: View {
    let item: TodoStore.Item

    var body: some View {
        HStack(spacing: 8) {
            TileCheckbox(title: item.title, action: .completeTodo(item.id))
            Text(item.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
        }
    }
}

private struct TodosMedium: View {
    let model: TodosModel

    var body: some View {
        HomeTabCard(tab: .todo) {
            if let top = model.open.first {
                HStack(spacing: 8) {
                    TileCheckbox(title: top.title, action: .completeTodo(top.id))
                    TileTitles(title: top.title, subtitle: model.open.count > 1 ? "\(model.open.count - 1) more to do" : "The last one", titleSize: 11.5)
                    Spacer(minLength: 0)
                    TileIconButton(symbol: "plus", help: "Add a to-do", action: .addTodo)
                }
            } else {
                TodosAllDone()
            }
        }
    }
}

/// Two to-dos and "Add a to-do", one 28 pt row each: every row is as tall as its checkbox's hit area, so no click can
/// land on the wrong to-do (`TodosLarge.rowHeight`, checked in `HomeTileSizesTests`).
struct TodosLarge: View {
    let model: TodosModel
    @Environment(\.homeTileAction) private var perform

    static let rowHeight: CGFloat = HomeGrid.controlHeight
    /// To-dos with a box on the Large tile (the third row is Add).
    static let shown = 2

    /// The rows' frames, top to bottom, in a card `contentHeight` tall: to-dos, then Add.
    static func rowFrames(count: Int, contentHeight: CGFloat) -> [ClosedRange<CGFloat>] {
        (0..<(min(count, shown) + 1)).map { CGFloat($0) * rowHeight...CGFloat($0 + 1) * rowHeight }
            .filter { $0.upperBound <= contentHeight + 0.01 }
    }

    var body: some View {
        HomeTabCard(tab: .todo) {
            if model.open.isEmpty {
                TodosAllDone().frame(maxHeight: .infinity, alignment: .top)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.open.prefix(Self.shown)) { TileTodoRow(item: $0).frame(height: Self.rowHeight).clipped() }
                    HStack(spacing: 8) {
                        Button { perform(.addTodo) } label: {
                            Label("Add a to-do", systemImage: "plus").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                                .frame(maxHeight: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        Spacer(minLength: 0)
                        if model.open.count > Self.shown {
                            Text("\(model.open.count - Self.shown) more").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .frame(height: Self.rowHeight)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

private struct TodosWide: View {
    let model: TodosModel

    var body: some View {
        HomeTabCard(tab: .todo) {
            if model.open.isEmpty {
                TodosAllDone()
            } else {
                HStack(spacing: 10) {
                    TileCaption(symbol: "checklist", text: "\(model.open.count) to do", tint: NotchTab.todo.tint).fixedSize()
                    ForEach(model.open.prefix(2)) { TileTodoRow(item: $0).frame(maxWidth: .infinity, alignment: .leading) }
                    if model.open.count > 2 {
                        Text("\(model.open.count - 2) more").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).fixedSize()
                    }
                    TileIconButton(symbol: "plus", help: "Add a to-do", action: .addTodo)
                }
            }
        }
    }
}

// MARK: Agents (T3 Code). Titles only, never message text; Review opens the Agents tab, where the guards are.

struct AgentsModel {
    struct Thread: Identifiable, Equatable {
        let id: String
        let title: String
        let project: String
        let needsYou: Bool
        let updated: Date
    }
    /// Waiting ones first.
    var threads: [Thread]
    var waiting: Int { threads.filter(\.needsYou).count }
    var working: Int { threads.count - waiting }

    var summary: String {
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) need\(waiting == 1 ? "s" : "") you") }
        if working > 0 { parts.append("\(working) working") }
        return parts.isEmpty ? "No agents at work" : parts.joined(separator: " · ")
    }
}

struct AgentsFace: View {
    let model: AgentsModel
    let size: HomeTileSize

    var body: some View {
        switch size {
        case .small: AgentsSmall(model: model)
        case .medium: AgentsMedium(model: model)
        case .wide, .large: AgentsWide(model: model)
        case .tallWide: AgentsTall(model: model)
        }
    }
}

private struct AgentsSmall: View {
    let model: AgentsModel

    var body: some View {
        let waiting = model.waiting > 0
        HomeSmallTile(kind: .agents, help: "Open Agents") {
            HStack(spacing: 8) {
                GlanceNumber(text: "\(waiting ? model.waiting : model.working)", color: waiting ? .orange : (model.working > 0 ? .green : .white))
                VStack(alignment: .leading, spacing: 1) {
                    Text(waiting ? "need\(model.waiting == 1 ? "s" : "") you" : "working").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9))
                    Text(waiting ? (model.working > 0 ? "\(model.working) working" : "Click to review") : "No one needs you")
                        .font(.system(size: 10)).foregroundStyle(waiting && model.working > 0 ? Color.green : Color.white.opacity(0.5))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct AgentDot: View {
    let needsYou: Bool
    var body: some View { Circle().fill(needsYou ? Color.orange : Color.green).frame(width: 6, height: 6) }
}

private struct AgentsMedium: View {
    let model: AgentsModel

    var body: some View {
        let top = model.threads.first
        HomeTabCard(tab: .agents) {
            HStack(spacing: 8) {
                Image(systemName: top?.needsYou == true ? "exclamationmark.bubble.fill" : "hammer.fill")
                    .font(.system(size: 14)).foregroundStyle(top?.needsYou == true ? Color.orange : .green).frame(width: 20)
                TileTitles(title: top?.title ?? "No agents at work", subtitle: model.summary)
                Spacer(minLength: 0)
                if let top, top.needsYou { TilePill(title: "Review", tint: .orange.opacity(0.9), action: .review(threadID: top.id)) }
            }
        }
    }
}

private struct AgentsWide: View {
    let model: AgentsModel

    var body: some View {
        HomeTabCard(tab: .agents) {
            HStack(spacing: 10) {
                TileCaption(symbol: "hammer.fill", text: model.summary, tint: NotchTab.agents.tint).fixedSize()
                ForEach(model.threads.prefix(2)) { t in
                    HStack(spacing: 6) {
                        AgentDot(needsYou: t.needsYou)
                        Text(t.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                        Spacer(minLength: 0)
                        if t.needsYou { TilePill(title: "Review", tint: .orange.opacity(0.9), action: .review(threadID: t.id)) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// Up to three threads at the standard Tall height (two card rows). Three 28 pt Review buttons don't fit under the
/// caption there, so each row is one button the full width of the tile (`HomeTile.tallAgentsRowHeight` tall): click
/// anywhere on it to review that agent. Its "Review" pill only shows which ones need you.
private struct AgentsTall: View {
    let model: AgentsModel
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        HomeTabCard(tab: .agents) {
            VStack(alignment: .leading, spacing: 0) {
                TileCaption(symbol: "hammer.fill", text: model.summary, tint: NotchTab.agents.tint).frame(height: HomeTile.tallAgentsCaption)
                ForEach(model.threads.prefix(HomeTile.tallAgentsRows)) { t in row(t) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func row(_ t: AgentsModel.Thread) -> some View {
        Button { perform(.review(threadID: t.id)) } label: {
            HStack(spacing: 8) {
                AgentDot(needsYou: t.needsYou)
                Text(t.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                    .frame(maxWidth: 240, alignment: .leading)
                Text("\(t.project) · \(t.needsYou ? "needs you" : "working")").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                Spacer(minLength: 0)
                Text(t.updated, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                if t.needsYou {
                    Text("Review").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(minWidth: 56, minHeight: HomeTile.tallAgentsRowHeight - 4)
                        .background(Capsule().fill(Color.orange.opacity(0.9)))
                }
            }
            .frame(height: HomeTile.tallAgentsRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(t.needsYou ? "Review in Agents" : "Open in Agents")
        .accessibilityLabel(t.needsYou ? "Review \(t.title)" : t.title)
    }
}

// MARK: Battery

struct BatteryModel {
    struct Device: Identifiable, Equatable {
        /// This Mac, or the device's Bluetooth address: two devices can have the same name (two pairs of "AirPods", or
        /// one named "This Mac"). Samples without an address go by name.
        var id: String { isThisMac ? "this-mac" : address.map { "bt-\($0)" } ?? "name-\(name)" }
        let name: String
        let symbol: String
        let level: Int
        /// Really charging (not just plugged in at 100%).
        let charging: Bool
        /// This Mac's own battery (Bluetooth devices are named instead).
        var isThisMac = false
        /// On power, whether or not it's charging (only this Mac knows).
        var pluggedIn = false
        /// A Bluetooth device's address.
        var address: String?

        /// The line under the percentage: this Mac's power state, or the device's name (never "On battery" for
        /// AirPods). "Charging" only while it really charges; plugged in and full says so.
        var statusLine: String {
            guard isThisMac else { return name }
            return charging ? "Charging" : (pluggedIn ? "Plugged in" : "On battery")
        }

        /// The Medium and Wide line: "82%", "82% · Charging", or "100% · Plugged in" for this Mac.
        var levelLine: String {
            if charging { return "\(level)% · Charging" }
            return isThisMac && pluggedIn ? "\(level)% · Plugged in" : "\(level)%"
        }
    }
    /// This Mac first (when it has a battery), then Bluetooth devices, lowest first.
    var devices: [Device]
}

struct BatteryFace: View {
    let model: BatteryModel
    let size: HomeTileSize

    var body: some View {
        if size == .small, let mac = model.devices.first { // this Mac, or (without a battery) the lowest device
            HomeSmallTile(kind: .battery, help: "Battery") {
                HStack(spacing: 8) {
                    TileBatteryRing(level: mac.level, charging: mac.charging)
                    VStack(alignment: .leading, spacing: 1) {
                        GlanceNumber(text: "\(mac.level)%", color: mac.level <= 20 && !mac.charging ? .red : .white)
                        Text(mac.statusLine).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            HomeTabCard(tab: .bluetooth) {
                HStack(spacing: 10) {
                    ForEach(model.devices.prefix(size == .wide ? 4 : 2)) { d in
                        HStack(spacing: 8) {
                            TileBatteryRing(level: d.level, charging: d.charging)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(d.name).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9))
                                Text(d.levelLine).font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(d.level <= 20 && !d.charging ? Color.red : .white.opacity(0.5))
                            }
                            .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

// MARK: Sports

struct SportsFace: View {
    /// Followed games today, live first.
    let games: [SportsGame]
    let size: HomeTileSize

    var body: some View {
        if size == .small {
            HomeSmallTile(kind: .sports, help: "Open Sports") { SportsSmall(game: games.first) }
        } else {
            HomeTabCard(tab: .sports) {
                HStack(spacing: 10) {
                    Image(systemName: "sportscourt.fill").font(.system(size: 14)).foregroundStyle(NotchTab.sports.tint)
                    if games.isEmpty {
                        TileTitles(title: "No games today", subtitle: "Your teams' games show here")
                    }
                    ForEach(Array(games.prefix(size == .wide ? 2 : 1).enumerated()), id: \.element.id) { i, g in
                        if i > 0 { Rectangle().fill(.white.opacity(0.08)).frame(width: 1, height: 28) }
                        SportsGameTitles(game: g).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    static func caption(_ game: SportsGame) -> String {
        switch game.state {
        case .live: game.detail.isEmpty ? "Live" : "Live · \(game.detail)"
        case .upcoming: game.start.formatted(date: .omitted, time: .shortened)
        case .final: "Final"
        }
    }
}

private struct SportsGameTitles: View {
    let game: SportsGame

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(game.state == .upcoming ? game.matchup : game.scoreLine).font(.system(size: 12.5, weight: .semibold).monospacedDigit()).lineLimit(1)
            HStack(spacing: 4) {
                if game.state == .live { Circle().fill(Color.green).frame(width: 6, height: 6) }
                Text(SportsFace.caption(game)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
            }
        }
    }
}

private struct SportsSmall: View {
    let game: SportsGame?

    var body: some View {
        HStack(spacing: 8) {
            if let game, game.state != .upcoming {
                VStack(alignment: .leading, spacing: 1) {
                    GlanceNumber(text: "\(game.first.shortScore)–\(game.second.shortScore)", size: 18)
                    HStack(spacing: 4) {
                        if game.state == .live { Circle().fill(Color.green).frame(width: 6, height: 6) }
                        Text("\(game.first.label)–\(game.second.label)").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                    }
                }
            } else {
                TileTitles(title: game?.matchup ?? "No games", subtitle: game.map { SportsFace.caption($0) } ?? "today", titleSize: 11.5)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

// MARK: Ask AI

struct AskAIModel {
    var shortcut: HomeShortcut
    var isListening: Bool
}

struct AskAIFace: View {
    let model: AskAIModel
    let size: HomeTileSize

    static let suggestions = ["Plan my day", "Set a timer", "Add a to-do"]

    var body: some View {
        let isAI = model.shortcut == .askAI || model.shortcut == .talk
        if size == .small {
            HomeSmallTile(kind: .askAI, help: model.shortcut.menuTitle) {
                HStack(spacing: 8) {
                    Image(systemName: model.isListening ? "stop.fill" : model.shortcut.symbol).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(model.isListening ? Color.red : model.shortcut.tint)
                    Text(model.isListening ? "Stop & Send" : model.shortcut.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        } else if isAI {
            HStack(spacing: 6) {
                AskAIField(isListening: model.isListening).frame(maxWidth: size == .wide ? 280 : .infinity)
                if size == .wide {
                    ForEach(Self.suggestions, id: \.self) { TilePill(title: $0, action: .prefillAI($0)) }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            // Another Home shortcut (Settings → Features → Home → Shortcut button): its button, as before.
            HomeShortcutButton().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
    }
}

/// "Ask anything…" with a mic: the field opens the AI tab, the mic starts talking (click again to send).
private struct AskAIField: View {
    let isListening: Bool
    @Environment(\.homeTileAction) private var perform

    var body: some View {
        HStack(spacing: 6) {
            Button { perform(.askAI) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.claude)
                    Text("Ask anything…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .help("Ask AI")
            Button { perform(.talk) } label: {
                Image(systemName: isListening ? "stop.fill" : "mic.fill").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isListening ? Color.red : Color.white.opacity(0.9))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.white.opacity(0.1)))
                    .frame(width: HomeGrid.controlHeight, height: HomeGrid.controlHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .help(isListening ? "Stop listening and send what you said" : "Talk to AI")
            .accessibilityLabel(isListening ? "Stop and send" : "Talk to AI")
        }
        .padding(.leading, 11)
        .padding(.trailing, 2)
        .frame(height: HomeGrid.controlHeight)
        .background(Capsule().fill(.white.opacity(0.08)))
    }
}
