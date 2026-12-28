import AppKit
import SwiftUI

// MARK: - Container

struct ExpandedView: View {
    @EnvironmentObject var vm: NotchViewModel
    @GestureState private var previewTab: NotchTab?

    var body: some View {
        VStack(spacing: 0) {
            if vm.tabRowBelow {
                // Small (and Medium with many tabs): the notch band holds the title, the tabs get a row of their own.
                MinimalTopBand(title: (previewTab ?? vm.tab).shortTitle).frame(height: vm.notchSize.height)
                HeaderBar(preview: $previewTab).frame(height: MinimalLayout.tabRowHeight)
            } else if vm.tabsInOwnRow {
                // A wide pill (or large tabs beside a notch) leaves too little room for all the tabs.
                IslandTopBand(title: vm.minimal.size.isMinimal ? (previewTab ?? vm.tab).shortTitle : (previewTab ?? vm.tab).title)
                    .frame(height: vm.headerHeight)
                HeaderBar(preview: $previewTab).frame(height: NotchViewModel.islandTabRowHeight)
            } else {
                // A single header: beside the notch or a compact island, or entirely below a system card.
                HeaderBar(preview: $previewTab).frame(height: vm.headerHeight)
            }
            let pad = MinimalLayout.contentPadding(vm.minimal.size)
            Group {
                if vm.showsDropActions {
                    DropActionsView()
                } else {
                    switch vm.tab {
                    case .home: HomeTab()
                    case .claude: AssistantTab(claude: vm.assistant)
                    case .calendar: if vm.minimal.size == .small { MinimalAgendaTab(calendar: vm.calendar) } else { CalendarTab(calendar: vm.calendar) }
                    case .timer: if vm.minimal.size.isMinimal { MinimalTimerTab(timer: vm.timer) } else { TimerTab(timer: vm.timer) }
                    case .shelf: ShelfTab(files: vm.files)
                    case .weather: WeatherTab(weather: vm.weather)
                    case .sports: SportsTab(sports: vm.sports)
                    case .todo: TodoTab(todos: vm.todos, google: vm.google)
                    case .lyrics: LyricsTab(lyrics: vm.lyrics, music: vm.music)
                    case .agents: AgentsTab(agents: vm.agents)
                    case .bluetooth: BluetoothTab(bluetooth: vm.bluetooth)
                    case .system: SystemTab(system: vm.system, battery: vm.battery)
                    case .screenTime: ScreenTimeTab(tracker: vm.screenTime)
                    case .notifications: NotificationsTab(notifications: vm.notifications)
                    }
                }
            }
            .padding(.horizontal, pad.horizontal)
            .padding(.top, pad.top)
            .padding(.bottom, pad.bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(.white)
        // Volume / brightness changes stay visible whichever tab is open.
        .overlay {
            if let kind = vm.activeHUD {
                ExpandedHUDOverlay(kind: kind)
                    .transition(.opacity.animation(.easeInOut(duration: 0.35)))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: vm.activeHUD)
    }
}

struct HeaderBar: View {
    @EnvironmentObject var vm: NotchViewModel
    let preview: GestureState<NotchTab?>

    var body: some View {
        let tabs = vm.tabs
        let w = vm.headerTabWidth
        if vm.isFloating {
            HStack(spacing: IslandLayout.controlsSpacing) {
                tabGroup(tabs, width: w)
                Spacer(minLength: 0)
                HeaderTrailing()
            }
            .padding(.horizontal, 22)
        } else if vm.tabsInOwnRow {
            // One centered row under Apple's island or the notch; the battery and the gear are in the band above.
            tabGroup(tabs, width: w)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 22)
        } else if vm.hasDynamicIsland {
            let gap = IslandTopBand.gap(centerGap: vm.centerGap, width: vm.expandedWidth)
            let split = IslandLayout.split(tabCount: tabs.count, slot: w + 2)
            HStack(spacing: IslandLayout.controlsSpacing) {
                tabGroup(Array(tabs.prefix(split.left)), width: w)
                Spacer(minLength: gap)
                if split.right > 0 { tabGroup(Array(tabs.suffix(split.right)), width: w) }
                HeaderTrailing()
            }
            .padding(.horizontal, 22)
        } else if vm.tabRowBelow {
            tabGroup(tabs, width: w).frame(maxWidth: .infinity)
        } else {
            let room = TabBarLayout.capacity(width: vm.expandedWidth, notchWidth: vm.notchSize.width, slot: w + 2,
                                             trailingReserve: vm.headerReserve)
            let leftCount = min(tabs.count, max(1, max(room.left, tabs.count - room.right)))
            HStack(spacing: 8) {
                tabGroup(Array(tabs.prefix(leftCount)), width: w)
                Spacer(minLength: vm.notchSize.width + 24)
                if tabs.count > leftCount { tabGroup(Array(tabs.dropFirst(leftCount)), width: w) }
                HeaderTrailing()
            }
            .padding(.horizontal, 22)
        }
    }

    @ViewBuilder private func tabGroup(_ tabs: [NotchTab], width: CGFloat) -> some View {
        let group = HStack(spacing: 2) {
            ForEach(tabs) { t in
                let highlighted = (preview.wrappedValue ?? vm.tab) == t && !vm.showsDropActions
                Button {
                    vm.selectTab(t)
                } label: {
                    Image(systemName: t.symbol)
                        .font(.system(size: vm.largeTabs ? 13 : 11, weight: .semibold))
                        .frame(width: width, height: vm.largeTabs ? 30 : 22)
                        .background(Capsule().fill(highlighted ? Color.white.opacity(0.16) : .clear))
                        .foregroundStyle(highlighted ? Color.white : Color.white.opacity(0.5))
                        .overlay(alignment: .topTrailing) { badge(for: t) }
                        .frame(height: vm.largeTabs ? NotchViewModel.islandButtonSize : 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(vm.tab == t ? .isSelected : [])
                .help(t.title)
            }
        }
        if vm.largeTabs && tabs.count > 1 {
            // Leave ordinary taps to the buttons. A slide only switches tabs when the user lets go.
            group.simultaneousGesture(DragGesture(minimumDistance: 10)
                .updating(preview) { drag, state, _ in
                    state = IslandLayout.slideTarget(at: drag.location, translation: drag.translation, tabs: tabs)
                }
                .onEnded { drag in
                    guard let tab = IslandLayout.slideTarget(at: drag.location, translation: drag.translation, tabs: tabs),
                          vm.isExpanded, !vm.showsDropActions, vm.isTabEnabled(tab) else { return }
                    vm.selectTab(tab)
                })
        } else {
            group
        }
    }

    @ViewBuilder private func badge(for tab: NotchTab) -> some View {
        let color: Color? = switch tab {
        case .timer: vm.timer.isActive ? (vm.timer.phase?.color ?? .orange) : nil
        case .shelf: vm.files.items.isEmpty ? nil : .blue
        case .claude: vm.assistant.isStreaming ? .claude : nil
        case .todo: vm.todos.remaining > 0 ? .green : nil
        case .sports: vm.sports.liveGame != nil ? NotchTab.sports.tint : nil
        case .lyrics: vm.lyrics.state == .synced ? .pink : nil
        case .agents: vm.agents.attentionCount > 0 ? .orange : (vm.agents.runningCount > 0 ? .green
            : (vm.agents.threads.contains(where: \.isUnreadDone) ? .blue : nil))
        default: nil
        }
        if let color {
            Circle().fill(color).frame(width: 5, height: 5).offset(x: -4, y: 3)
        }
    }
}

/// The battery readout and the Settings gear, at the right end of the header.
struct HeaderTrailing: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let gearSize: CGFloat = vm.largeTabs ? NotchViewModel.islandButtonSize : 22
        HStack(spacing: 8) {
            BatteryBadge(battery: vm.battery, compact: vm.minimal.size.isMinimal).fixedSize()
            Button { vm.openSettings() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13))
                    .frame(width: gearSize, height: gearSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .opacity(0.6)
            .accessibilityLabel("Settings")
            .help("Settings")
        }
        .frame(width: vm.hasDynamicIsland ? IslandLayout.controlsWidth : nil, alignment: .trailing)
    }
}

/// With a Dynamic Island: the top band of the open island. Its middle is left clear for Apple's island.
struct IslandTopBand: View {
    @EnvironmentObject var vm: NotchViewModel
    let title: String

    var body: some View {
        let side = (vm.expandedWidth - vm.centerGap) / 2
        let padding = min(22, max(0, side - IslandLayout.controlsWidth))
        HStack(spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .frame(width: side - padding, alignment: .leading)
            Spacer(minLength: Self.gap(centerGap: vm.centerGap, width: vm.expandedWidth))
            HeaderTrailing()
        }
        .padding(.horizontal, padding)
    }

    /// The clear space on the left of the band, never so wide that it pushes the battery or the gear out of the island.
    static func gap(centerGap: CGFloat, width: CGFloat) -> CGFloat {
        max(0, min(centerGap, width - 2 * 22 - NotchViewModel.headerTrailingReserve))
    }
}

struct BatteryBadge: View {
    @ObservedObject var battery: BatteryMonitor
    var compact = false

    var body: some View {
        if battery.hasBattery {
            HStack(spacing: 4) {
                if !compact { Text("\(battery.level)%").font(.system(size: 11, weight: .semibold).monospacedDigit()) }
                Image(systemName: symbol).font(.system(size: 14)).symbolRenderingMode(.hierarchical)
            }
            .foregroundStyle(battery.onAC ? Color.green : (battery.level <= 20 ? .red : .white.opacity(0.8)))
        }
    }

    private var symbol: String {
        if battery.onAC { return "battery.100percent.bolt" }
        switch battery.level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

// MARK: - Home

struct HomeTab: View {
    @EnvironmentObject var vm: NotchViewModel

    /// Large draws Home from tiles (the saved layout, or the standard one: today's Home). Medium and Small keep their
    /// compact Home.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if vm.brief.isVisible {
                // One line while the whole card would push the grid into scrolling; only the whole card is measured.
                let compact = vm.briefIsCompact
                BriefCard(brief: vm.brief, compact: compact, mail: vm.mail).background { if vm.activeHomeLayout != nil && !compact { BriefHeightReader() } }
            }
            if let layout = vm.activeHomeLayout {
                VStack(alignment: .leading, spacing: NotchViewModel.homeEditRowGap) {
                    HomeGridView(layout: layout)
                    if vm.showsHomeEditButton { HomeEditRow() }
                }
            } else {
                MinimalHome(size: vm.minimal.size, island: vm.hasDynamicIsland)
            }
        }
        .fixedSize(horizontal: false, vertical: vm.hasDynamicIsland) // report the natural height, not the room it's given
        .background { if vm.hasDynamicIsland { HomeHeightReader() } }
    }
}

/// Home's Edit button, under the grid: opens Settings → Home, where the tiles are picked, sized and ordered.
struct HomeEditRow: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        HStack {
            if vm.homeLayouts.layouts.count > 1 { HomeLayoutMenu() }
            Spacer(minLength: 0)
            PillButton(title: "Edit", symbol: "square.grid.2x2") { vm.openHomeBuilder() }
                .accessibilityLabel("Edit Home")
                .help("Choose the tiles on Home in Settings → Home")
        }
        .frame(height: NotchViewModel.homeEditRowHeight)
    }
}

/// The brief card's height above Home's grid, so the grid takes exactly what's left (see `NotchViewModel.briefSpace`).
private struct BriefHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct BriefHeightReader: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        GeometryReader { geo in
            Color.clear.preference(key: BriefHeightKey.self, value: geo.size.height)
        }
        .onPreferenceChange(BriefHeightKey.self) { vm.setBriefCardHeight($0) }
    }
}

/// Home's natural height, read from its own layout, so the open island can hug it (see `NotchViewModel.expandedSize`).
struct HomeHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct HomeHeightReader: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        GeometryReader { geo in
            Color.clear.preference(key: HomeHeightKey.self, value: geo.size.height)
        }
        .onPreferenceChange(HomeHeightKey.self) { vm.setHomeContentHeight($0) }
    }
}

struct LevelSliders: View {
    @ObservedObject var volume: VolumeController
    @ObservedObject var brightness: BrightnessController

    var body: some View {
        HStack(spacing: 14) {
            MiniSlider(symbol: volume.muted || volume.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                       value: volume.muted ? 0 : Double(volume.volume)) { volume.setVolume(Float($0)) }
                .help("Volume")
            MiniSlider(symbol: "sun.max.fill", value: Double(brightness.level)) { brightness.set(Float($0)) }
                .help("Brightness")
        }
    }
}

struct MiniSlider: View {
    let symbol: String
    let value: Double
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 16)
            GeometryReader { geo in
                LevelBar(level: value)
                    .frame(height: 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                        onChange(min(max(g.location.x / geo.size.width, 0), 1))
                    })
            }
            .frame(height: 18)
        }
    }
}

struct NowPlayingCard: View {
    @ObservedObject var music: MusicController

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ArtworkView(image: music.artwork, size: 76, radius: 14)
                .shadow(color: music.accent.opacity(music.artwork == nil ? 0 : 0.35), radius: 10)
                .onTapGesture { music.openPlayer() }
            if music.hasTrack { trackInfo } else { emptyState }
        }
        .padding(.top, 4)
    }

    private var trackInfo: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(music.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text(music.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            ProgressBar(music: music).padding(.top, 6)
            HStack(spacing: 24) {
                IconButton(symbol: "backward.fill", size: 14) { music.previous() }
                IconButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 20) { music.playPause() }
                IconButton(symbol: "forward.fill", size: 14) { music.next() }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Nothing playing").font(.system(size: 13, weight: .semibold))
            Text("Play something in Spotify or Music").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 6) {
                ForEach(music.installedPlayers) { p in
                    PillButton(title: p.name) { music.launch(p) }
                }
            }
            .padding(.top, 2)
        }
    }
}

struct ProgressBar: View {
    @ObservedObject var music: MusicController

    var body: some View {
        // Moves once a second while music plays; paused (or a stream with no length, where nothing moves), it's a fixed
        // value, so nothing ticks.
        TimerClock(running: music.isPlaying && PlaybackTime.hasLength(music.duration), every: 1) { date in
            switch PlaybackTime.display(position: music.position(at: date), duration: music.duration, isLive: music.isLiveStream) {
            case .times(let elapsed, let remaining, let fraction): bar(fraction: fraction, times: (elapsed, remaining))
            case .live: live
            case .waiting: bar(fraction: 0, times: ("", "")) // a new song's length is on its way
            }
        }
    }

    /// A live stream (radio, a live set) has no length: no scrub position and no times, just "Live". It showed
    /// "0:00 / -0:00".
    private var live: some View {
        VStack(spacing: 3) {
            Color.clear.frame(height: 10)
            HStack {
                Text("Live")
                Spacer()
            }
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.45))
        }
    }

    private func bar(fraction frac: Double, times: (elapsed: String, remaining: String)) -> some View {
            VStack(spacing: 3) {
                GeometryReader { geo in
                    LevelBar(level: frac, color: music.accent)
                        .frame(height: 4)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard music.duration > 0 else { return }
                            music.seek(to: Double(location.x / geo.size.width) * music.duration)
                        }
                }
                .frame(height: 10)
                HStack {
                    Text(times.elapsed)
                    Spacer()
                    Text(times.remaining)
                }
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
            }
    }

    static func format(_ t: Double) -> String {
        guard t.isFinite else { return "0:00" } // (Int of infinity would crash)
        let s = Int(min(max(t, 0), 359_999)) // at most 99:59:59 worth of minutes
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Elapsed and remaining time for the Music tab and the Now Playing tile.
enum PlaybackTime {
    enum Display: Equatable {
        /// "1:02", "-2:32" and how far along the bar is.
        case times(elapsed: String, remaining: String, fraction: Double)
        /// A live stream (radio, a live set): "Live", no times and no scrub position.
        case live
        /// A new song whose length the player hasn't said yet: the bar, empty, with no times (never "Live").
        case waiting
    }

    /// Whether there's a length to count against (not none, negative or not a number).
    static func hasLength(_ duration: Double) -> Bool { duration.isFinite && duration > 0 }

    /// What the progress row shows. `isLive` is `MusicController.isLiveStream`: the player confirmed there's no length.
    static func display(position: Double, duration: Double, isLive: Bool) -> Display {
        if hasLength(duration) {
            let pos = position.isFinite ? min(max(position, 0), duration) : 0
            return .times(elapsed: ProgressBar.format(pos), remaining: "-" + ProgressBar.format(duration - pos),
                          fraction: pos / duration)
        }
        return isLive ? .live : .waiting
    }

    /// The times and bar to draw: blank and empty for anything but `.times`.
    static func parts(_ display: Display) -> (elapsed: String, remaining: String, fraction: Double) {
        if case .times(let elapsed, let remaining, let fraction) = display { return (elapsed, remaining, fraction) }
        return ("", "", 0)
    }
}

struct NextEventRow: View {
    @ObservedObject var calendar: CalendarService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        NextEventContent(calendar: calendar)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.07)))
            .contentShape(Rectangle())
            .onTapGesture { Self.tap(calendar: calendar, vm: vm) }
    }

    /// Opens the Calendar tab, or asks for access (see `tapAction`). Shared with the Next event tile.
    static func tap(calendar: CalendarService, vm: NotchViewModel) {
        switch tapAction(authorized: calendar.authorized, calendarTabEnabled: vm.isTabEnabled(.calendar)) {
        case .openCalendar: vm.tab = .calendar
        case .requestAccess: calendar.requestAccess()
        case .nothing: break
        }
    }

    enum TapAction: Equatable { case openCalendar, requestAccess, nothing }

    /// What a tap on the preview does. The permission prompt always works; the Calendar tab opens only where it is a tab
    /// (at Small or Medium it may be turned off, and an open tab with no button for it would be a dead end).
    static func tapAction(authorized: Bool, calendarTabEnabled: Bool) -> TapAction {
        if !authorized { return .requestAccess }
        return calendarTabEnabled ? .openCalendar : .nothing
    }
}

/// The next event's color bar, title, time and Join button (Home's row and the Next event tile).
struct NextEventContent: View {
    @ObservedObject var calendar: CalendarService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(nsColor: calendar.nextEvent?.color ?? .systemOrange))
                .frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let url = calendar.nextEvent?.meetingURL {
                PillButton(title: "Join", symbol: "video.fill", tint: .green.opacity(0.85)) {
                    CalendarService.join(url)
                    vm.collapse()
                }
            }
        }
    }

    private var title: String {
        if !calendar.authorized { return calendar.denied ? "Calendar access denied" : "Connect your calendar" }
        return calendar.nextEvent?.title ?? "No upcoming events"
    }

    private var subtitle: String {
        if !calendar.authorized { return calendar.denied ? "Click to open System Settings" : "Click to allow access" }
        guard let e = calendar.nextEvent else { return "You're free for the rest of the day" }
        return EventFormat.relative(e)
    }
}

enum EventFormat {
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    static func relative(_ e: CalendarService.EventInfo, now: Date = Date(), calendar: Calendar = .current) -> String {
        // An all-day event has no clock time (its start is midnight), so say the day instead of "12:00 AM".
        if e.isAllDay {
            if e.start <= now && e.end > now { return "All day" }
            if calendar.isDate(e.start, inSameDayAs: now) { return "Today · All day" }
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(e.start, inSameDayAs: tomorrow) { return "Tomorrow · All day" }
            return "\(e.start.formatted(date: .abbreviated, time: .omitted)) · All day"
        }
        if e.start <= now { return "Now · until \(time(e.end))" }
        let mins = Int(ceil(e.start.timeIntervalSince(now) / 60))
        if mins < 60 { return "In \(mins) min · \(time(e.start))" }
        if calendar.isDate(e.start, inSameDayAs: now) { return "Today · \(time(e.start))" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(e.start, inSameDayAs: tomorrow) { return "Tomorrow · \(time(e.start))" }
        return e.start.formatted(date: .abbreviated, time: .shortened)
    }
}

struct TogglesRow: View {
    @ObservedObject var toggles: SystemToggles
    @ObservedObject var volume: VolumeController
    var spacing: CGFloat = 8
    /// The switches to show, in order (the Home layout's switches row picks them).
    var switches: [HomeQuickToggle] = HomeQuickToggle.allCases

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(switches) { t in
                QuickToggleChip(toggle: t, toggles: toggles, volume: volume)
            }
        }
    }
}

/// One of Home's quick switches in the compact Home's row (Medium and Small notch sizes).
struct QuickToggleChip: View {
    let toggle: HomeQuickToggle
    @ObservedObject var toggles: SystemToggles
    @ObservedObject var volume: VolumeController
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let face = toggle.face(isOn: toggle.isOn(toggles: toggles, volume: volume))
        let label = toggle == .keepAwake && toggles.usesAmphetamine ? "Keep Awake (Amphetamine) — right-click for durations" : toggle.title
        ToggleChip(symbol: face.symbol, label: label, isOn: face.isOn) { toggle.run(toggles: toggles, volume: volume, vm: vm) }
            .modifier(KeepAwakeMenu(toggle: toggle, toggles: toggles))
    }
}

extension HomeQuickToggle {
    /// Whether the switch is on right now (actions never are).
    func isOn(toggles: SystemToggles, volume: VolumeController) -> Bool {
        switch self {
        case .darkMode: toggles.darkMode
        case .keepAwake: toggles.keepAwake
        case .mute: volume.muted
        case .screenshot, .sleepDisplay: false
        }
    }

    /// Flips the switch, or does the action.
    func run(toggles: SystemToggles, volume: VolumeController, vm: NotchViewModel) {
        switch self {
        case .darkMode: toggles.toggleDarkMode()
        case .keepAwake: toggles.toggleKeepAwake()
        case .mute: volume.toggleMute()
        case .screenshot:
            vm.collapse()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { toggles.screenshot() }
        case .sleepDisplay: toggles.sleepDisplay()
        }
    }
}

/// Keep Awake's durations, on right-click (every other switch has no menu).
struct KeepAwakeMenu: ViewModifier {
    let toggle: HomeQuickToggle
    @ObservedObject var toggles: SystemToggles

    func body(content: Content) -> some View {
        if toggle == .keepAwake {
            content.contextMenu {
                Button("Keep awake for 1 hour") { toggles.startKeepAwake(minutes: 60) }
                Button("Keep awake for 2 hours") { toggles.startKeepAwake(minutes: 120) }
                Button("Keep awake for 4 hours") { toggles.startKeepAwake(minutes: 240) }
                Button("Keep awake until I stop it") { toggles.startKeepAwake(minutes: 0) }
                if toggles.keepAwake {
                    Divider()
                    Button("Stop keeping awake") { toggles.stopKeepAwake() }
                }
            }
        } else {
            content
        }
    }
}

struct ToggleChip: View {
    let symbol: String
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(Circle().fill(isOn ? Color.white : Color.white.opacity(0.1)))
                .foregroundStyle(isOn ? Color.black : Color.white)
        }
        .buttonStyle(PressableStyle())
        .help(label)
    }
}

/// Home's app row: one line of apps and the add button. When more apps are pinned than fit in `width`, the last
/// slot becomes a "+N" menu of the rest.
struct AppShelfRow: View {
    @ObservedObject var shelf: AppShelf
    let width: CGFloat
    /// Rows of apps (a Large apps tile on Home has two).
    var rows: Int = 1
    @EnvironmentObject var vm: NotchViewModel

    /// Each app takes 30 pt, with 6 pt between them.
    static let slot: CGFloat = 36

    /// How many apps show in `rows` rows `width` wide: all of them when they fit beside the add button, otherwise as
    /// many as fit beside the "+N" menu and the add button.
    static func shownCount(apps: Int, width: CGFloat, rows: Int = 1) -> Int {
        let slots = max(0, Int((width + 6) / slot)) * max(1, rows)
        return apps + 1 <= slots ? apps : max(0, slots - 2)
    }

    var body: some View {
        let shown = Self.shownCount(apps: shelf.apps.count, width: width, rows: rows)
        let perRow = max(1, Int((width + 6) / Self.slot))
        // Every button in order (apps, "+N", add), cut into rows.
        let items: [Item] = shelf.apps.prefix(shown).map { .app($0) } + (shown < shelf.apps.count ? [.more] : []) + [.add]
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(stride(from: 0, to: items.count, by: perRow)), id: \.self) { start in
                HStack(alignment: .top, spacing: 6) {
                    ForEach(items[start..<min(start + perRow, items.count)]) { item in
                        switch item {
                        case .app(let app): appButton(app)
                        case .more: more(Array(shelf.apps.dropFirst(shown)))
                        case .add: addButton
                        }
                    }
                }
            }
        }
    }

    private enum Item: Identifiable {
        case app(AppShelf.ShelfApp), more, add
        var id: String {
            switch self {
            case .app(let app): app.id
            case .more: "more"
            case .add: "add"
            }
        }
    }

    private var addButton: some View {
        Button {
            vm.collapse()
            shelf.addApps()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .bold))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.1)))
                .padding(.bottom, 5)
        }
        .buttonStyle(PressableStyle())
        .help("Add apps")
    }

    private func appButton(_ app: AppShelf.ShelfApp) -> some View {
        Button {
            shelf.open(app)
            vm.collapse()
        } label: {
            VStack(spacing: 2) {
                Image(nsImage: app.icon).resizable().frame(width: 30, height: 30)
                Circle().fill(shelf.running.contains(app.id) ? Color.white.opacity(0.7) : .clear)
                    .frame(width: 3, height: 3)
            }
        }
        .buttonStyle(PressableStyle())
        .help(app.name)
        .contextMenu {
            Button("Remove \(app.name) from shelf") { shelf.remove(app) }
        }
    }

    /// The apps that don't fit, in a menu.
    private func more(_ rest: [AppShelf.ShelfApp]) -> some View {
        Menu {
            ForEach(rest) { app in
                Button(app.name) {
                    shelf.open(app)
                    vm.collapse()
                }
            }
            Divider()
            Menu("Remove from shelf") {
                ForEach(rest) { app in
                    Button("Remove \(app.name) from shelf") { shelf.remove(app) }
                }
            }
        } label: {
            Text("+\(rest.count)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.1)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("\(rest.count) more apps")
        .accessibilityLabel("\(rest.count) more apps")
    }
}

// MARK: - Calendar (the tab itself is in CalendarViews.swift)

struct AgendaRow: View {
    let event: CalendarService.EventInfo
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let now = Date()
        let ongoing = event.start <= now && event.end > now
        let past = event.end <= now && !event.isAllDay
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(nsColor: event.color ?? .systemBlue))
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(detail).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            .opacity(past ? 0.55 : 1)
            Spacer(minLength: 0)
            if let url = event.meetingURL {
                PillButton(title: "Join", symbol: "video.fill", tint: ongoing ? .green.opacity(0.85) : .white.opacity(0.14)) {
                    CalendarService.join(url)
                    vm.collapse()
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(ongoing ? 0.1 : 0.04)))
    }

    private var detail: String {
        let time = event.isAllDay ? "All day"
            : "\(EventFormat.time(event.start)) – \(EventFormat.time(event.end))"
        return [time, event.location].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Timer

struct TimerTab: View {
    @ObservedObject var timer: TimerService
    @State private var customMinutes = 20
    @AppStorage("timerMode", store: AppDefaults.store) private var pomodoroMode = false
    private let presets = [1, 3, 5, 10, 15, 25, 30, 45]

    var body: some View {
        if timer.isActive { running } else { pomodoroMode ? AnyView(pomodoroPicker) : AnyView(picker) }
    }

    private var accent: Color { timer.phase?.color ?? .orange }

    private var modePicker: some View {
        HStack(spacing: 2) {
            ForEach([false, true], id: \.self) { pomo in
                Button { pomodoroMode = pomo } label: {
                    Text(pomo ? "Pomodoro" : "Timer")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 22)
                        .background(Capsule().fill(pomodoroMode == pomo ? Color.white.opacity(0.16) : .clear))
                        .foregroundStyle(pomodoroMode == pomo ? Color.white : Color.white.opacity(0.5))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.06)))
    }

    private var pomodoroPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Focus sessions").font(.system(size: 13, weight: .semibold))
                Spacer()
                modePicker
            }
            HStack(spacing: 10) {
                phaseCard("Focus", .focus, minutes: $timer.focusMinutes, color: PomodoroPhase.focus.color, symbol: "brain.head.profile")
                phaseCard("Short break", .shortBreak, minutes: $timer.shortBreakMinutes, color: .green, symbol: "cup.and.saucer.fill")
                phaseCard("Long break", .longBreak, minutes: $timer.longBreakMinutes, color: .teal, symbol: "figure.walk")
                VStack(spacing: 8) {
                    PillButton(title: "Start", symbol: "play.fill", tint: PomodoroPhase.focus.color, foreground: .black) {
                        timer.startPomodoro()
                    }
                    Text("Long break every \(timer.cyclesBeforeLongBreak)")
                        .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// One phase's length, stepped within the same range (and by the same step) as Settings.
    private func phaseCard(_ title: String, _ setting: PomodoroSetting, minutes: Binding<Int>, color: Color,
                           symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.system(size: 10.5, weight: .medium)).foregroundStyle(color)
            HStack(spacing: 6) {
                IconButton(symbol: "minus", size: 10) { minutes.wrappedValue = setting.stepped(minutes.wrappedValue, by: -1) }
                Text("\(minutes.wrappedValue)")
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .frame(minWidth: 30)
                IconButton(symbol: "plus", size: 10) { minutes.wrappedValue = setting.stepped(minutes.wrappedValue, by: 1) }
            }
            Text("minutes").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
        }
        .padding(10)
        .frame(width: 128, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.07)))
    }

    private var running: some View {
        HStack(spacing: 28) {
            // Ticks four times a second while it runs; paused, nothing moves, so nothing ticks.
            TimerClock(running: timer.isRunning, every: 0.25) { date in
                let remaining = timer.remaining(at: date)
                ZStack {
                    Circle().stroke(.white.opacity(0.12), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: timer.progress(at: date))
                        .stroke(accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: remaining)
                    Text(TimerService.format(remaining))
                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                }
                .frame(width: 112, height: 112)
            }
            VStack(alignment: .leading, spacing: 12) {
                if let phase = timer.phase {
                    HStack(spacing: 8) {
                        Label(phase.title, systemImage: phase.symbol)
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(phase.color)
                        if !timer.isRunning { Text("Paused").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)) }
                    }
                    HStack(spacing: 5) {
                        let cycles = max(1, timer.cyclesBeforeLongBreak)
                        let done = timer.completedFocus % cycles
                        ForEach(0..<cycles, id: \.self) { i in
                            Circle().fill(i < done ? PomodoroPhase.focus.color : .white.opacity(0.18)).frame(width: 7, height: 7)
                        }
                        Text("\(timer.completedFocus) session\(timer.completedFocus == 1 ? "" : "s") done")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).padding(.leading, 4)
                    }
                } else {
                    Text(timer.isRunning ? "Timer running" : "Paused")
                        .font(.system(size: 15, weight: .semibold))
                    Text("It'll show in the notch while it runs.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                }
                HStack(spacing: 8) {
                    PillButton(title: timer.isRunning ? "Pause" : "Resume",
                               symbol: timer.isRunning ? "pause.fill" : "play.fill",
                               tint: accent.opacity(0.9), foreground: .black) {
                        timer.isRunning ? timer.pause() : timer.resume()
                    }
                    if timer.phase != nil {
                        PillButton(title: "Skip", symbol: "forward.end.fill") { timer.skipPhase() }
                        PillButton(title: "Stop", symbol: "stop.fill") { timer.cancel() }
                    } else {
                        PillButton(title: "+1 min", symbol: "plus") { timer.addMinute() }
                        PillButton(title: "Cancel", symbol: "xmark") { timer.cancel() }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 8)
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Start a timer").font(.system(size: 13, weight: .semibold))
                Spacer()
                modePicker
            }
            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { m in
                    Button { timer.start(seconds: Double(m) * 60) } label: {
                        VStack(spacing: 0) {
                            Text("\(m)").font(.system(size: 16, weight: .semibold, design: .rounded))
                            Text("min").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                        }
                        .frame(width: 54, height: 44)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.08)))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            HStack(spacing: 10) {
                Text("Custom").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                IconButton(symbol: "minus.circle.fill", size: 16) { customMinutes = max(1, customMinutes - 1) }
                Text("\(customMinutes) min")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .frame(width: 62)
                IconButton(symbol: "plus.circle.fill", size: 16) { customMinutes = min(600, customMinutes + 1) }
                PillButton(title: "Start", symbol: "play.fill", tint: .orange.opacity(0.9), foreground: .black) {
                    timer.start(seconds: Double(customMinutes) * 60)
                }
            }
        }
    }
}

// MARK: - File shelf

struct ShelfTab: View {
    @ObservedObject var files: FileShelf
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("File shelf").font(.system(size: 13, weight: .semibold))
                if !files.items.isEmpty {
                    Text("\(files.items.count) item\(files.items.count == 1 ? "" : "s")")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                if !files.items.isEmpty {
                    PillButton(title: "AirDrop all", symbol: "airplayaudio") { files.airDrop(files.items) }
                    PillButton(title: "Clear", symbol: "trash") { files.clear() }
                }
            }
            if files.items.isEmpty {
                dropZone
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10, alignment: .top)], spacing: 8) {
                        ForEach(files.items) { FileTile(item: $0, files: files) }
                    }
                    .padding(6)
                }
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(vm.isDropTargeted ? Color.blue : .clear, lineWidth: 1.5)
                )
            }
        }
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .foregroundStyle(vm.isDropTargeted ? Color.blue : Color.white.opacity(0.25))
            .background(RoundedRectangle(cornerRadius: 14).fill(vm.isDropTargeted ? Color.blue.opacity(0.12) : .clear))
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22))
                    Text("Drop files on the notch to hold them here")
                        .font(.system(size: 12, weight: .medium))
                    Text("Then drag them out anywhere — or AirDrop them")
                        .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5))
                }
                .foregroundStyle(vm.isDropTargeted ? Color.blue : Color.white.opacity(0.8))
            }
    }
}

struct FileTile: View {
    let item: FileShelf.Item
    @ObservedObject var files: FileShelf

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: item.icon).resizable().frame(width: 48, height: 48)
            Text(item.name)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 76, height: 26, alignment: .top)
        }
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { files.open(item) }
        .help(item.url.path)
        .contextMenu {
            Button("Open") { files.open(item) }
            Button("Show in Finder") { files.reveal(item) }
            Button("AirDrop") { files.airDrop([item]) }
            Divider()
            Button("Remove from shelf") { files.remove(item) }
        }
    }
}
