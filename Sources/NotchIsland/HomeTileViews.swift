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

/// One tile: builds its face from Notchy's services, at its size. Each kind is its own small view (big view builders
/// stall release builds). What a tile asks for runs through `NotchViewModel.performHomeTileAction`.
struct HomeTileView: View {
    @EnvironmentObject var vm: NotchViewModel
    let tile: HomeTile

    var body: some View {
        content.environment(\.homeTileAction) { [vm] action in vm.performHomeTileAction(action) }
    }

    @ViewBuilder private var content: some View {
        switch tile.kind {
        case .nowPlaying: NowPlayingTile(music: vm.music, size: tile.size)
        case .nextEvent: CalendarTile(calendar: vm.calendar, size: tile.size)
        case .weather: WeatherTile(weather: vm.weather, size: tile.size)
        case .timer: TimerTile(timer: vm.timer, size: tile.size)
        case .todos: TodosTile(todos: vm.todos, size: tile.size)
        case .agents: AgentsTile(agents: vm.agents, size: tile.size)
        case .toggles: TogglesTile(toggles: vm.toggles, volume: vm.volume, tile: tile)
        case .volume: VolumeTile(volume: vm.volume, size: tile.size)
        case .brightness: BrightnessTile(brightness: vm.brightness, size: tile.size)
        case .apps: AppsTile(shelf: vm.shelf, rows: tile.size == .large ? 2 : 1)
        case .askAI: AskAITile(voice: vm.voice, size: tile.size)
        case .battery: BatteryTile(battery: vm.battery, bluetooth: vm.bluetooth, size: tile.size)
        case .sports: SportsTile(sports: vm.sports, size: tile.size)
        }
    }
}

/// A tile's card: a white fill at 6% with continuous 12 pt corners, the content filling it. The card is always its
/// cell's size; content taller than the cell less the padding (a glance number over a caption in a 48 pt row) takes
/// some of the top and bottom padding, centred, down to `HomeCardInset.minVertical`, and never grows the card.
struct HomeTileCard<Content: View>: View {
    var padding: CGFloat = HomeGrid.cardPadding
    @ViewBuilder let content: () -> Content

    var body: some View {
        HomeCardInset(horizontal: padding, vertical: padding) {
            content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Pads its one subview by `horizontal` and up to `vertical`: when the subview needs more height than that leaves, the
/// top and bottom padding shrink evenly, to `minVertical` at least. Its ideal height is the subview's plus the least
/// padding, which is what a tile needs from its row (`HomeTileSizesIslandTests.everyTileFitsItsCell`).
struct HomeCardInset: Layout {
    static let minVertical: CGFloat = 4
    var horizontal: CGFloat
    var vertical: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let inner = proposal.width.map { max(0, $0 - 2 * horizontal) }
        let ideal = child.sizeThatFits(ProposedViewSize(width: inner, height: nil))
        return CGSize(width: proposal.width ?? ideal.width + 2 * horizontal,
                      height: proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? ideal.height + 2 * Self.minVertical)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let width = max(0, bounds.width - 2 * horizontal)
        let needed = child.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        let pad = max(Self.minVertical, min(vertical, (bounds.height - needed) / 2))
        child.place(at: CGPoint(x: bounds.minX + horizontal, y: bounds.minY + pad), anchor: .topLeading,
                    proposal: ProposedViewSize(width: width, height: max(0, bounds.height - 2 * pad)))
    }
}

// MARK: - Tiles (services → faces)

private struct NowPlayingTile: View {
    @ObservedObject var music: MusicController
    let size: HomeTileSize

    var body: some View {
        NowPlayingFace(model: NowPlayingModel(
            hasTrack: music.hasTrack, title: music.title, artist: music.artist, artwork: music.artwork, isPlaying: music.isPlaying,
            duration: music.duration, position: { [music] in music.position(at: $0) },
            playerName: (music.player ?? music.installedPlayers.first)?.name ?? "Music"), size: size)
    }
}

struct CalendarTile: View {
    @ObservedObject var calendar: CalendarService
    let size: HomeTileSize

    /// Redrawn each minute while the tile is on screen (only while Home is open), so "In 25 min" counts down and Join
    /// appears 10 minutes before the start. Nothing ticks while Home is closed.
    var body: some View {
        TimelineView(.everyMinute) { context in
            CalendarFace(model: Self.model(authorized: calendar.authorized, denied: calendar.denied, agenda: calendar.agenda,
                                           now: context.date), size: size)
        }
    }

    static func model(authorized: Bool, denied: Bool, agenda: [CalendarService.EventInfo], now: Date) -> CalendarModel {
        CalendarModel(authorized: authorized, denied: denied, today: CalendarGlance.today(agenda, now: now),
                      tomorrowFirst: CalendarGlance.tomorrowFirst(agenda, now: now), now: now)
    }
}

private struct WeatherTile: View {
    @ObservedObject var weather: WeatherService
    let size: HomeTileSize

    var body: some View {
        WeatherFace(model: Self.model(weather, now: Date()), size: size)
    }

    static func model(_ weather: WeatherService, now: Date) -> WeatherModel {
        let format = weather.format
        let today = weather.days.first
        let current = weather.current.map { c in
            WeatherModel.Now(symbol: WeatherService.symbol(code: c.code, isDay: c.isDay), temperature: format(c.temperature),
                             condition: WeatherService.describe(code: c.code),
                             highLow: today.map { "H \(format($0.high)) L \(format($0.low))" }, place: weather.placeName,
                             rainSoon: WeatherGlance.rainSoon(weather.hours, now: now, raining: WeatherGlance.isWet(code: c.code),
                                                    timeZone: weather.placeTimeZone))
        }
        let days = weather.days.dropFirst().prefix(3).map { d in
            (label: weather.weekday(d.date), highLow: "\(format(d.high)) / \(format(d.low))")
        }
        return WeatherModel(now: current, hours: WeatherGlance.hours(weather.hours, now: now, count: 6, timeZone: weather.placeTimeZone, format: format), days: Array(days))
    }
}

private struct TimerTile: View {
    @ObservedObject var timer: TimerService
    let size: HomeTileSize

    var body: some View {
        TimerFace(model: TimerModel(
            isActive: timer.isActive, isRunning: timer.isRunning, phase: timer.phase?.title ?? "Timer",
            round: timer.phase.map { _ in "Round \(timer.completedFocus % max(1, timer.cyclesBeforeLongBreak) + 1) of \(timer.cyclesBeforeLongBreak)" },
            remaining: { [timer] in timer.remaining(at: $0) }, progress: { [timer] in timer.progress(at: $0) },
            lastDuration: timer.lastDuration), size: size)
    }
}

private struct TodosTile: View {
    @ObservedObject var todos: TodoStore
    let size: HomeTileSize

    var body: some View {
        TodosFace(model: TodosModel(open: TodoStore.ordered(todos.items).filter { !$0.done }), size: size)
    }
}

private struct AgentsTile: View {
    @ObservedObject var agents: AgentsService
    let size: HomeTileSize

    var body: some View {
        let waiting = agents.waitingThreads
        let ids = Set(waiting.map(\.id))
        let threads = waiting.map { AgentsModel.Thread(id: $0.id, title: $0.title, project: $0.projectTitle, needsYou: true, updated: $0.updatedAt) }
            + agents.runningThreads.filter { !ids.contains($0.id) }
            .map { AgentsModel.Thread(id: $0.id, title: $0.title, project: $0.projectTitle, needsYou: false, updated: $0.updatedAt) }
        AgentsFace(model: AgentsModel(threads: threads), size: size)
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
        HStack(spacing: 8) {
            FillSlider(symbol: volume.muted || volume.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                       value: volume.muted ? 0 : Double(volume.volume), showsPercent: size != .small, label: "Volume") { volume.setVolume(Float($0)) }
            if size == .wide {
                TileIconButton(symbol: volume.muted ? "speaker.wave.2.fill" : "speaker.slash.fill",
                               help: volume.muted ? "Turn the sound back on" : "Mute", action: .toggle(.mute))
            }
        }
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

/// The apps, bare: one row (Medium, Wide) or two (Large). Apps that don't fit go in a "+N" menu (see `AppShelfRow`).
private struct AppsTile: View {
    @ObservedObject var shelf: AppShelf
    let rows: Int

    var body: some View {
        GeometryReader { geo in
            AppShelfRow(shelf: shelf, width: geo.size.width, rows: rows)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

private struct AskAITile: View {
    @ObservedObject var voice: VoiceService
    let size: HomeTileSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        AskAIFace(model: AskAIModel(shortcut: vm.homeShortcut, isListening: voice.isListening), size: size)
    }
}

struct BatteryTile: View {
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var bluetooth: BluetoothService
    let size: HomeTileSize

    var body: some View {
        BatteryFace(model: BatteryModel(devices: Self.devices(battery: battery, bluetooth: bluetooth)), size: size)
    }

    static func devices(battery: BatteryMonitor, bluetooth: BluetoothService) -> [BatteryModel.Device] {
        devices(mac: battery.hasBattery ? (battery.level, battery.isCharging, battery.onAC) : nil, bluetooth: bluetooth.devices)
    }

    /// This Mac (when it has a battery), then connected Bluetooth devices that report a level, lowest first.
    static func devices(mac: (level: Int, charging: Bool, onAC: Bool)?,
                        bluetooth: [BluetoothService.Device]) -> [BatteryModel.Device] {
        var out: [BatteryModel.Device] = []
        if let mac {
            out.append(.init(name: "This Mac", symbol: "laptopcomputer", level: mac.level, charging: mac.charging,
                             isThisMac: true, pluggedIn: mac.onAC))
        }
        let devices = bluetooth.filter(\.isConnected).compactMap { d -> BatteryModel.Device? in
            guard let level = d.battery?.lowest ?? d.battery?.caseLevel else { return nil }
            return .init(name: d.name, symbol: "headphones", level: level, charging: false, address: d.id)
        }
        return out + devices.sorted { $0.level < $1.level }
    }
}

private struct SportsTile: View {
    @ObservedObject var sports: SportsService
    let size: HomeTileSize

    var body: some View {
        let today = sports.todaysGames()
        let live = today.filter { $0.state == .live }
        SportsFace(games: live + today.filter { $0.state != .live }, size: size)
    }
}
