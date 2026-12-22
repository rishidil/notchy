import AppKit
import SwiftUI

// MARK: - The grid

/// Home drawn from a layout: its tiles packed on the 4-column grid (see `HomeGrid`). The packing is worked out by the
/// view model (`homeGridArrangement`), so the island's height and the grid always agree. Tiles keep their identity
/// (`HomeTile.identity`), so when one hides or shows the others slide to their new places.
struct HomeGridView: View {
    @EnvironmentObject var vm: NotchViewModel
    let layout: HomeLayout

    var body: some View {
        let arranged = vm.homeGridArrangement(layout)
        let shown = vm.homeGridVisibleHeight(arranged)
        if arranged.items.isEmpty {
            HomeGridNothingToShow().frame(height: shown)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    ForEach(arranged.items) { item in
                        HomeTileView(tile: item.tile)
                            .frame(width: item.frame.width, height: item.frame.height)
                            .offset(x: item.frame.minX, y: item.frame.minY)
                    }
                }
                .frame(width: vm.homeGridWidth, height: arranged.height, alignment: .topLeading)
            }
            .scrollDisabled(!vm.homeGridScrolls(arranged))
            .frame(height: shown)
            .mask { HomeGridScrollFade(fades: vm.homeGridScrolls(arranged)) }
        }
    }
}

/// The grid's mask: while it scrolls, its bottom 16 pt fade out, so a cut-off row reads as "more below".
struct HomeGridScrollFade: View {
    static let height: CGFloat = 16
    let fades: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .black.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                .frame(height: fades ? Self.height : 0)
        }
    }
}

/// Every tile is hidden (nothing playing, no events): one quiet line instead of an empty island.
private struct HomeGridNothingToShow: View {
    var body: some View {
        Text("Nothing on Home right now")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One tile: picks the view for its kind. Each kind is its own small view (big view builders stall release builds).
struct HomeTileView: View {
    @EnvironmentObject var vm: NotchViewModel
    let tile: HomeTile

    var body: some View {
        switch tile.kind {
        case .nowPlaying: NowPlayingTile(music: vm.music, size: tile.size)
        case .nextEvent: NextEventTile(calendar: vm.calendar)
        case .weather: WeatherTile(weather: vm.weather, size: tile.size)
        case .timer: TimerTile(timer: vm.timer, size: tile.size)
        case .todos: TodosTile(todos: vm.todos, size: tile.size)
        case .agents: AgentsTile(agents: vm.agents, size: tile.size)
        case .toggles: TogglesTile(toggles: vm.toggles, volume: vm.volume, tile: tile)
        case .volume: VolumeTile(volume: vm.volume, size: tile.size)
        case .brightness: BrightnessTile(brightness: vm.brightness, size: tile.size)
        case .apps: AppsTile(shelf: vm.shelf)
        case .askAI: HomeShortcutButton().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: tile.size == .small ? .center : .trailing)
        case .battery: BatteryTile(battery: vm.battery, size: tile.size)
        case .sports: SportsTile(sports: vm.sports, size: tile.size)
        }
    }
}

/// A tile's card: a white fill at 6% with continuous 12 pt corners, the content filling it.
struct HomeTileCard<Content: View>: View {
    var padding: CGFloat = HomeGrid.cardPadding
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
    }
}

/// A tile's small caption: the tile's symbol in its tint and a short label.
private struct TileCaption: View {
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

/// Opens a tab from a tile, when that tab is on (a tab with no button would be a dead end).
private func openTab(_ tab: NotchTab, _ vm: NotchViewModel) {
    if vm.isTabEnabled(tab) { vm.tab = tab }
}

// MARK: - Tiles

private struct NowPlayingTile: View {
    @ObservedObject var music: MusicController
    let size: HomeTileSize

    var body: some View {
        if size == .large {
            // Today's card, as Home has always shown it.
            NowPlayingCard(music: music).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            HomeTileCard { row }
        }
    }

    /// Medium and Wide: artwork, the song and play/pause (Wide adds previous and next).
    private var row: some View {
        HStack(spacing: 8) {
            ArtworkView(image: music.artwork, size: 32, radius: 7).onTapGesture { music.openPlayer() }
            titles
            Spacer(minLength: 0)
            if music.hasTrack { controls(compact: size != .wide) }
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(music.hasTrack ? music.title : "Nothing playing").font(.system(size: 12, weight: .semibold)).lineLimit(1)
            if music.hasTrack {
                Text(music.artist).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
        }
    }

    private func controls(compact: Bool) -> some View {
        HStack(spacing: 16) {
            if !compact { IconButton(symbol: "backward.fill", size: 12) { music.previous() } }
            IconButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 16) { music.playPause() }
            if !compact { IconButton(symbol: "forward.fill", size: 12) { music.next() } }
        }
    }
}

private struct NextEventTile: View {
    @ObservedObject var calendar: CalendarService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        NextEventContent(calendar: calendar)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
            .contentShape(Rectangle())
            .onTapGesture { NextEventRow.tap(calendar: calendar, vm: vm) }
            .accessibilityAddTraits(.isButton)
    }
}

private struct WeatherTile: View {
    @ObservedObject var weather: WeatherService
    let size: HomeTileSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        HomeTileCard {
            if let c = weather.current {
                HStack(spacing: 8) {
                    Image(systemName: WeatherService.symbol(code: c.code, isDay: c.isDay))
                        .font(.system(size: 16)).symbolRenderingMode(.multicolor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(weather.format(c.temperature)).font(.system(size: 13, weight: .semibold).monospacedDigit())
                        if size != .small {
                            Text(detail(c)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                        }
                    }
                }
            } else {
                TileCaption(symbol: "cloud.sun.fill", text: "No weather yet", tint: NotchTab.weather.tint)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { openTab(.weather, vm) }
        .accessibilityAddTraits(.isButton)
    }

    private func detail(_ c: WeatherService.Current) -> String {
        let what = WeatherService.describe(code: c.code)
        return weather.placeName.map { "\(what) · \($0)" } ?? what
    }
}

private struct TimerTile: View {
    @ObservedObject var timer: TimerService
    let size: HomeTileSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        HomeTileCard {
            if timer.isActive {
                // Ticks once a second, and only while a timer is set and Home is open.
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    VStack(alignment: .leading, spacing: 1) {
                        if size != .small { TileCaption(symbol: timer.phase?.symbol ?? "timer", text: timer.phase?.title ?? "Timer", tint: NotchTab.timer.tint) }
                        Text(TimerService.format(timer.remaining(at: ctx.date)))
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(timer.isRunning ? Color.white : Color.white.opacity(0.6))
                    }
                }
            } else {
                TileCaption(symbol: "timer", text: "No timer", tint: NotchTab.timer.tint)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { openTab(.timer, vm) }
        .accessibilityAddTraits(.isButton)
    }
}

private struct TodosTile: View {
    @ObservedObject var todos: TodoStore
    let size: HomeTileSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let open = TodoStore.ordered(todos.items).filter { !$0.done }
        HomeTileCard {
            VStack(alignment: .leading, spacing: 4) {
                TileCaption(symbol: "checklist", text: open.isEmpty ? "No to-dos" : "\(open.count) to do", tint: NotchTab.todo.tint)
                ForEach(open.prefix(size == .large ? 3 : 1)) { item in
                    Text(item.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .contentShape(Rectangle())
        .onTapGesture { openTab(.todo, vm) }
        .accessibilityAddTraits(.isButton)
    }
}

private struct AgentsTile: View {
    @ObservedObject var agents: AgentsService
    let size: HomeTileSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let waiting = agents.waitingThreads
        let running = agents.runningThreads
        HomeTileCard {
            VStack(alignment: .leading, spacing: 4) {
                TileCaption(symbol: waiting.isEmpty ? "hammer.fill" : "exclamationmark.bubble.fill",
                            text: summary(running: running.count, waiting: waiting.count),
                            tint: !waiting.isEmpty ? .orange : (running.isEmpty ? .white.opacity(0.6) : .green))
                if size != .medium {
                    ForEach((waiting + running).prefix(size == .tallWide ? 3 : 1)) { t in
                        Text(t.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: size == .tallWide ? .top : .center)
        }
        .contentShape(Rectangle())
        .onTapGesture { openTab(.agents, vm) }
        .accessibilityAddTraits(.isButton)
    }

    private func summary(running: Int, waiting: Int) -> String {
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) need\(waiting == 1 ? "s" : "") you") }
        if running > 0 { parts.append("\(running) working") }
        return parts.isEmpty ? "No agents at work" : parts.joined(separator: " · ")
    }
}

/// The moments Keep Awake's "N min left" changes: each whole minute before it ends, counted back from the end.
struct KeepAwakeCountdown: TimelineSchedule {
    let until: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        // The first change at or after `startDate` is a whole number of minutes before `until`.
        let minutesLeft = max(0, (until.timeIntervalSince(startDate) / 60).rounded(.down))
        var next = until.addingTimeInterval(-minutesLeft * 60)
        var first = true
        return AnyIterator {
            defer { first = false }
            if first { return startDate }
            guard next <= until else { return nil }
            let date = next
            next = next.addingTimeInterval(60)
            return date
        }
    }
}

/// The switches tile: the switches it holds (`HomeTile.shownToggles`), laid out for its size.
private struct TogglesTile: View {
    @ObservedObject var toggles: SystemToggles
    @ObservedObject var volume: VolumeController
    let tile: HomeTile
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        // While Keep Awake runs for a duration, its state line counts the minutes down: redrawn each time the minute
        // left changes (only while this tile is on screen, and only then). Otherwise nothing ticks.
        if let until = toggles.keepAwakeUntil, tile.shownToggles.contains(.keepAwake) {
            TimelineView(KeepAwakeCountdown(until: until)) { context in grid(now: context.date) }
        } else {
            grid(now: Date())
        }
    }

    private func grid(now: Date) -> some View {
        let left = HomeQuickToggle.keepAwakeTimeLeft(until: toggles.keepAwakeUntil, now: now)
        let short = HomeQuickToggle.keepAwakeCountdown(until: toggles.keepAwakeUntil, now: now)
        let faces = tile.shownToggles.map { $0.face(isOn: $0.isOn(toggles: toggles, volume: volume), timeLeft: left, countdown: short) }
        return HomeSwitchGrid(faces: faces, size: tile.size) { face, style in
            HomeSwitchButton(face: face, style: style) { face.toggle.run(toggles: toggles, volume: volume, vm: vm) }
                .modifier(KeepAwakeMenu(toggle: face.toggle, toggles: toggles))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct VolumeTile: View {
    @ObservedObject var volume: VolumeController
    let size: HomeTileSize

    var body: some View {
        FillSlider(symbol: volume.muted || volume.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                   value: volume.muted ? 0 : Double(volume.volume), showsPercent: size != .small, label: "Volume") { volume.setVolume(Float($0)) }
            .frame(maxHeight: .infinity)
    }
}

private struct BrightnessTile: View {
    @ObservedObject var brightness: BrightnessController
    let size: HomeTileSize

    var body: some View {
        FillSlider(symbol: "sun.max.fill", value: Double(brightness.level), showsPercent: size != .small, label: "Brightness") { brightness.set(Float($0)) }
            .frame(maxHeight: .infinity)
    }
}

/// The app row, bare. Apps that don't fit go in a "+N" menu (see `AppShelfRow`).
private struct AppsTile: View {
    @ObservedObject var shelf: AppShelf

    var body: some View {
        GeometryReader { geo in
            AppShelfRow(shelf: shelf, width: geo.size.width)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

private struct BatteryTile: View {
    @ObservedObject var battery: BatteryMonitor
    let size: HomeTileSize

    var body: some View {
        HomeTileCard {
            HStack(spacing: 8) {
                BatteryBadge(battery: battery)
                if size != .small {
                    Text(battery.onAC ? (battery.isCharging ? "Charging" : "Plugged in") : "On battery")
                        .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: size == .small ? .center : .leading)
        }
    }
}

private struct SportsTile: View {
    @ObservedObject var sports: SportsService
    let size: HomeTileSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let game = sports.liveGame?.game ?? sports.todaysGames().first
        HomeTileCard {
            VStack(alignment: .leading, spacing: 2) {
                TileCaption(symbol: "sportscourt.fill", text: caption(game), tint: game?.state == .live ? .green : NotchTab.sports.tint)
                Text(game.map { $0.state == .upcoming ? $0.matchup : $0.scoreLine } ?? "No games today")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit()).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { openTab(.sports, vm) }
        .accessibilityAddTraits(.isButton)
    }

    private func caption(_ game: SportsGame?) -> String {
        guard let game else { return "Sports" }
        switch game.state {
        case .live: return game.detail.isEmpty ? "Live" : game.detail
        case .upcoming: return game.start.formatted(date: .omitted, time: .shortened)
        case .final: return "Final"
        }
    }
}
