import SwiftUI

// MARK: - Open panel at Medium and Small

/// The band beside the notch when the tabs have a row of their own: which tab this is, and the battery and the gear.
struct MinimalTopBand: View {
    let title: String
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let side = max(0, (vm.expandedSize.width - vm.notchSize.width) / 2 - 14)
        HStack(spacing: 0) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .frame(width: side, alignment: .leading)
            Color.clear.frame(width: vm.notchSize.width)
            HeaderTrailing().frame(width: side, alignment: .trailing)
        }
        .padding(.horizontal, 14)
    }
}

// MARK: Home

/// Home, rebuilt for Medium and Small (the daily brief card sits above it, as at Large): what's playing, what's next, and the quick switches. Medium puts them side by
/// side with the sliders; Small stacks them in one column. With a Dynamic Island (`island`), Apple's island already shows
/// what's playing, so Home leaves that out and is one column at both sizes (Medium keeps its sliders).
struct MinimalHome: View {
    let size: NotchSize
    var island = false
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        if island { islandColumn } else if size == .small { column } else { columns }
    }

    private var islandColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            NextEventRow(calendar: vm.calendar)
            switches
            if size == .medium { LevelSliders(volume: vm.volume, brightness: vm.brightness) }
        }
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 8) {
            CompactNowPlaying(music: vm.music)
            NextEventRow(calendar: vm.calendar)
            switches
        }
    }

    private var columns: some View {
        let content = vm.expandedWidth - 2 * MinimalLayout.contentPadding(size).horizontal
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    CompactNowPlaying(music: vm.music)
                    LevelSliders(volume: vm.volume, brightness: vm.brightness)
                }
                .frame(width: MinimalLayout.homeLeftColumn(contentWidth: content))
                Rectangle().fill(.white.opacity(0.08)).frame(width: 1, height: 84)
                VStack(alignment: .leading, spacing: 8) {
                    NextEventRow(calendar: vm.calendar)
                    // The right column is only as wide as the five switches: the shortcut gets the row under them.
                    TogglesRow(toggles: vm.toggles, volume: vm.volume)
                    HomeShortcutButton()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The quick switches, and the Home shortcut beside them, or under them when the row is too narrow for both. It is
    /// never dropped: the person chose it in Settings.
    private var switches: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                TogglesRow(toggles: vm.toggles, volume: vm.volume)
                Spacer(minLength: 0)
                HomeShortcutButton()
            }
            VStack(alignment: .leading, spacing: 6) {
                TogglesRow(toggles: vm.toggles, volume: vm.volume)
                HomeShortcutButton()
            }
        }
    }
}

/// What's playing, in one row: artwork, the song, and play/pause and next.
struct CompactNowPlaying: View {
    @ObservedObject var music: MusicController

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(image: music.artwork, size: 44, radius: 10)
                .onTapGesture { music.openPlayer() }
            if music.hasTrack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(music.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(music.artist).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    IconButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", size: 15) { music.playPause() }
                    IconButton(symbol: "forward.fill", size: 12) { music.next() }
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Nothing playing").font(.system(size: 12, weight: .semibold))
                    Text("Play something in Spotify or Music").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: Timer

/// The Timer tab at Medium and Small: a few quick times and Pomodoro, and a ring with the controls while one runs.
struct MinimalTimerTab: View {
    @ObservedObject var timer: TimerService
    private let presets = [5, 10, 15, 25, 45]

    var body: some View {
        if timer.isActive { running } else { picker }
    }

    private var accent: Color { timer.phase?.color ?? .orange }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Start a timer").font(.system(size: 12.5, weight: .semibold))
            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { m in
                    Button { timer.start(seconds: Double(m) * 60) } label: {
                        VStack(spacing: 0) {
                            Text("\(m)").font(.system(size: 15, weight: .semibold, design: .rounded))
                            Text("min").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.08)))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            // Wide enough, the two sit side by side; otherwise the second goes underneath.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { pomodoroButton; restartButton }
                VStack(alignment: .leading, spacing: 6) { pomodoroButton; restartButton }
            }
        }
    }

    private var pomodoroButton: some View {
        PillButton(title: "Start a Pomodoro", symbol: "brain.head.profile", tint: PomodoroPhase.focus.color, foreground: .black) {
            timer.startPomodoro()
        }
    }

    /// The last timer again, when it wasn't one of the quick times (a custom time set at Large, say).
    @ViewBuilder private var restartButton: some View {
        if let title = Self.restartTitle(lastDuration: timer.lastDuration, presets: presets) {
            PillButton(title: title, symbol: "arrow.counterclockwise") { timer.restart() }
        }
    }

    /// "Restart 2 min" for a last timer that no quick time covers; nil when one of them already starts it.
    static func restartTitle(lastDuration: TimeInterval, presets: [Int]) -> String? {
        let seconds = Int(lastDuration.rounded())
        guard seconds > 0, !(seconds % 60 == 0 && presets.contains(seconds / 60)) else { return nil }
        if seconds < 60 { return "Restart \(seconds) sec" }
        let (m, s) = (seconds / 60, seconds % 60)
        return s == 0 ? "Restart \(m) min" : "Restart \(m) min \(s) sec"
    }

    private var running: some View {
        HStack(spacing: 16) {
            TimerClock(running: timer.isRunning, every: 0.25) { date in
                let remaining = timer.remaining(at: date)
                ZStack {
                    Circle().stroke(.white.opacity(0.12), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: timer.progress(at: date))
                        .stroke(accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: remaining)
                    Text(TimerService.format(remaining))
                        .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                }
                .frame(width: 84, height: 84)
            }
            VStack(alignment: .leading, spacing: 8) {
                if let phase = timer.phase {
                    Label(phase.title, systemImage: phase.symbol).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(phase.color)
                } else {
                    Text(timer.isRunning ? "Timer running" : "Paused").font(.system(size: 12.5, weight: .semibold))
                }
                HStack(spacing: 6) {
                    PillButton(title: timer.isRunning ? "Pause" : "Resume", symbol: timer.isRunning ? "pause.fill" : "play.fill",
                               tint: accent.opacity(0.9), foreground: .black) {
                        timer.isRunning ? timer.pause() : timer.resume()
                    }
                    if timer.phase != nil { PillButton(title: "Skip", symbol: "forward.end.fill") { timer.skipPhase() } }
                    PillButton(title: timer.phase != nil ? "Stop" : "Cancel", symbol: timer.phase != nil ? "stop.fill" : "xmark") { timer.cancel() }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: Calendar

/// The Calendar tab at Small: what's coming up, with Join for video calls. (Medium keeps the full Calendar.)
struct MinimalAgendaTab: View {
    @ObservedObject var calendar: CalendarService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        if !calendar.authorized {
            EmptyTabMessage(symbol: "calendar.badge.exclamationmark",
                            title: calendar.denied ? "Calendar access was denied" : "Notchy needs calendar access",
                            button: calendar.denied ? "Open System Settings" : "Allow Access") { calendar.requestAccess() }
        } else {
            // One clock reading for the whole list: an event that ended since the last refresh is gone before the first three
            // are taken, and the rows say "Now" or "In 5 min" by that same reading.
            let now = Date()
            let rows = Self.upcoming(calendar.agenda, now: now)
            if rows.isEmpty {
                EmptyTabMessage(symbol: "calendar", title: "Nothing coming up", subtitle: "You're free for the next two days")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Coming up").font(.system(size: 12.5, weight: .semibold))
                    ForEach(rows) { row($0, now: now) }
                }
            }
        }
    }

    /// The first rows of the agenda that haven't ended yet, in order.
    static func upcoming(_ agenda: [CalendarService.EventInfo], now: Date, limit: Int = 3) -> [CalendarService.EventInfo] {
        Array(agenda.filter { $0.end > now }.prefix(limit))
    }

    private func row(_ e: CalendarService.EventInfo, now: Date) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: e.color ?? .systemOrange)).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Text(EventFormat.relative(e, now: now)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let url = e.meetingURL {
                PillButton(title: "Join", symbol: "video.fill", tint: .green.opacity(0.85)) {
                    NSWorkspace.shared.open(url)
                    vm.collapse()
                }
            }
        }
    }
}
