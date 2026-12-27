import SwiftUI

// MARK: - Closed notch at Medium and Small

/// The closed notch at Medium and Small: an icon on the left of the notch, a number or short word on the right, and (at
/// Medium, where words are the point) one slim line underneath. Idle is drawn by `CollapsedView`, like at Large.
///
/// Kept in small views on purpose: huge `@ViewBuilder` functions can stall the release optimizer (see CLAUDE.md).
struct MinimalCollapsedView: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(spacing: 0) {
            if vm.isFloating {
                floating
            } else {
                HStack(spacing: 0) {
                    MinimalSlot(side: .leading).frame(width: vm.sideWidth)
                    Spacer(minLength: 0)
                    MinimalSlot(side: .trailing).frame(width: vm.sideWidth)
                }
                .frame(height: vm.bandHeight)
                // Centered in the capsule beside Apple's pill (only while it's one line).
                .offset(y: vm.collapsedSize.height > vm.bandHeight ? 0 : vm.capsuleContentOffset)
                MinimalRow()
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
    }

    /// With no camera in the way, everything sits on one line.
    @ViewBuilder private var floating: some View {
        if MinimalLayout.rowHeight(vm.minimal.size, activity: vm.activity, showsLyric: vm.showsLyricLine,
                                   dynamicIsland: vm.hasDynamicIsland) > 0 {
            HStack(spacing: 0) {
                MinimalSlot(side: .leading).frame(width: vm.sideWidth)
                MinimalRow().frame(maxWidth: .infinity)
                MinimalSlot(side: .trailing).frame(width: vm.sideWidth)
            }
            .frame(height: vm.collapsedSize.height)
        } else {
            HStack(spacing: 0) {
                MinimalSlot(side: .leading).frame(width: vm.sideWidth)
                Spacer(minLength: 0)
                MinimalSlot(side: .trailing).frame(width: vm.sideWidth)
            }
            .frame(height: vm.collapsedSize.height)
        }
    }
}

/// Type sizes for the closed notch at each size (never under 9.5 pt).
struct MinimalStyle {
    let icon: CGFloat
    let text: CGFloat
    let dot: CGFloat

    init(_ size: NotchSize) {
        switch size {
        case .small: (icon, text, dot) = (11, 10, 7)
        default: (icon, text, dot) = (12, 10.5, 7)
        }
    }
}

/// One side of the closed notch.
struct MinimalSlot: View {
    enum Side { case leading, trailing }
    let side: Side
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let style = MinimalStyle(vm.minimal.size)
        let small = vm.minimal.size == .small
        switch side {
        case .leading: MinimalLeading(activity: vm.activity, style: style, small: small)
        case .trailing: MinimalTrailing(activity: vm.activity, style: style, small: small)
        }
    }
}

private func symbol(_ name: String, _ size: CGFloat, _ color: Color) -> some View {
    Image(systemName: name).font(.system(size: size, weight: .semibold)).foregroundStyle(color)
}

private func number(_ text: String, _ size: CGFloat, _ color: Color = .white) -> some View {
    Text(text).font(.system(size: size, weight: .semibold).monospacedDigit()).foregroundStyle(color).lineLimit(1).fixedSize()
}

/// The icon beside the notch.
struct MinimalLeading: View {
    let activity: LiveActivity
    let style: MinimalStyle
    let small: Bool
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        switch activity {
        case .timer, .timerDone: timerIcon
        case .music: musicIcon
        case .agents(_, let waiting): agentsIcon(waiting: waiting)
        case .claude: symbol("sparkle", style.icon, Color.claude).symbolEffect(.pulse, options: .repeating)
        case .listening: symbol("mic.fill", style.icon, .red).symbolEffect(.pulse, options: .repeating)
        case .event: symbol("calendar", style.icon, Color(nsColor: vm.calendar.startingNext?.color ?? .systemOrange))
        case .sports(let line): symbol(line.symbol, style.icon, NotchTab.sports.tint)
        case .battery(_, let onAC): symbol(onAC ? "bolt.fill" : "bolt.slash.fill", style.icon, onAC ? .green : .white.opacity(0.8))
        case .hud(let kind): symbol(vm.hudSymbol(kind), style.icon, .white).contentTransition(.symbolEffect(.replace))
        case .device(let d): symbol(d.kind.symbol, style.icon, .white)
        case .toast(let name, _, let tint):
            Image(systemName: name).symbolRenderingMode(.palette).font(.system(size: style.icon, weight: .semibold)).foregroundStyle(tint, tint)
        case .notification(let n): notificationIcon(n)
        case .none: EmptyView()
        }
    }

    private var timerColor: Color { vm.timer.phase?.color ?? .orange }

    /// Small: a ring that empties as time runs out. Medium: the timer's own symbol.
    @ViewBuilder private var timerIcon: some View {
        if activity == .timerDone {
            symbol("bell.badge.fill", style.icon, .orange)
        } else if small {
            TimerClock(running: vm.timer.isRunning, every: 1) { date in
                MinimalRing(progress: vm.timer.progress(at: date), color: timerColor.opacity(vm.timer.isRunning ? 1 : 0.5))
            }
        } else {
            symbol(vm.timer.phase?.symbol ?? "timer", style.icon, timerColor)
        }
    }

    /// Small: moving bars (the artwork is too small to read). Medium: the artwork. With a Dynamic Island, Apple's own
    /// island shows the song, so Notchy adds nothing here.
    @ViewBuilder private var musicIcon: some View {
        if vm.hasDynamicIsland {
            EmptyView()
        } else if small {
            EqualizerView(color: vm.music.accent).frame(width: 14, height: 11)
        } else {
            ArtworkView(image: vm.music.artwork, size: 18, radius: 5)
        }
    }

    @ViewBuilder private func agentsIcon(waiting: Int) -> some View {
        if small {
            Circle().fill(waiting > 0 ? .orange : .green).frame(width: style.dot + 1, height: style.dot + 1)
        } else {
            symbol(waiting > 0 ? "hand.raised.fill" : "sparkles", style.icon, waiting > 0 ? .orange : .purple)
        }
    }

    /// Medium's pop-up has its own line underneath; at Small the app's icon is all there is.
    @ViewBuilder private func notificationIcon(_ n: NotificationItem) -> some View {
        if small {
            if let icon = n.icon {
                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
            } else {
                symbol("bell.fill", style.icon, .white)
            }
        }
    }
}

/// The number or short word on the other side of the notch.
struct MinimalTrailing: View {
    let activity: LiveActivity
    let style: MinimalStyle
    let small: Bool
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        switch activity {
        case .timer: timerText
        case .timerDone: if !small { number("0:00", style.text, .orange) }
        case .event(let minutes): number(minutes == 0 ? "now" : "\(minutes)m", style.text, Color(nsColor: vm.calendar.startingNext?.color ?? .systemOrange))
        case .music: if !small && !vm.hasDynamicIsland { EqualizerView(color: vm.music.accent).frame(width: 14, height: 11) }
        case .agents(let running, let waiting): agentsCount(running: running, waiting: waiting)
        case .claude: if !small { claudeState }
        case .listening: symbol("waveform", style.icon, .white.opacity(0.7)).symbolEffect(.variableColor.iterative, options: .repeating)
        case .sports(let line): sportsScore(line)
        case .battery(let level, let onAC): number(small ? "\(level)" : "\(level)%", style.text, onAC ? .green : .white)
        case .hud(let kind): number("\(Int((vm.hudLevel(kind) * 100).rounded()))", style.text, .white.opacity(0.7))
        case .device(let d): if let level = d.battery?.lowest { BatteryRing(level: level, size: small ? 18 : 20) }
        case .toast, .notification, .none: EmptyView()
        }
    }

    /// Medium beside Apple's Dynamic Island: the score ("3–2"), since there's no line under the island, when it fits the
    /// side slot. Otherwise "+1" for other followed games that are live (the score is on Medium's line).
    @ViewBuilder private func sportsScore(_ line: SportsLine) -> some View {
        if !small, vm.hasDynamicIsland, let score = line.score, SportsLine.scoreFits(score, slot: vm.sideWidth, medium: true) {
            Text(score).font(.system(size: SportsLine.compactFont(medium: true), weight: .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(SportsLine.compactMinimumScale(medium: true))
                .padding(.horizontal, SportsLine.compactMargin) // clear of the capsule's round end
        } else if line.others > 0 {
            number("+\(line.others)", style.text, .white.opacity(0.6))
        }
    }

    /// Small: whole minutes left. Medium: the clock.
    private var timerText: some View {
        TimerClock(running: vm.timer.isRunning, every: 1) { date in
            let remaining = vm.timer.remaining(at: date)
            let color = (vm.timer.phase?.color ?? .orange).opacity(vm.timer.isRunning ? 1 : 0.5)
            number(small ? Self.minutesLeft(remaining) : TimerService.shortFormat(remaining), style.text, color)
        }
    }

    /// "12" for 11 min 20 s left, "<1" in the last minute.
    static func minutesLeft(_ remaining: TimeInterval) -> String {
        remaining <= 60 ? "<1" : "\(Int(ceil(remaining / 60)))"
    }

    /// The dot (green: working, orange: needs you), and a count when there are several.
    @ViewBuilder private func agentsCount(running: Int, waiting: Int) -> some View {
        let count = waiting > 0 ? waiting : running
        if small {
            if count > 1 { number("\(count)", style.text, waiting > 0 ? .orange : .white) }
        } else {
            HStack(spacing: 3) {
                Circle().fill(waiting > 0 ? .orange : .green).frame(width: style.dot, height: style.dot)
                if count > 1 { number("\(count)", style.text) }
            }
        }
    }

    private var claudeState: some View {
        let name = vm.assistant.activity == .thinking ? "ellipsis" : (vm.assistant.activity == .writing ? "text.alignleft" : "globe")
        return symbol(name, style.icon, .white.opacity(0.6)).symbolEffect(.variableColor.iterative, options: .repeating)
    }
}

/// A progress ring for Small's timer: the colored part is the time that's left.
struct MinimalRing: View {
    let progress: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 15, height: 15)
    }
}

// MARK: - The slim line under the notch (Medium)

/// The one line under the notch, only where words are the point. Medium has several; Small has just the pop-ups that
/// are words (a toast, "Timer finished"), in a slimmer line.
struct MinimalRow: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        switch vm.minimal.size {
        case .large: EmptyView()
        case .small:
            switch vm.activity {
            case .toast(_, let text, _): lineText(text, size: 10, weight: .semibold, height: MinimalLayout.rowHeight(.small, activity: vm.activity))
            case .timerDone: lineText("Timer finished", size: 10, weight: .semibold, height: MinimalLayout.rowHeight(.small, activity: vm.activity))
            default: EmptyView()
            }
        case .medium:
            switch vm.activity {
            case .notification(let n): MinimalNotificationRow(item: n)
            case .timerDone: MinimalTimerDoneRow()
            case .toast(_, let text, _): lineText(text, size: 11.5, weight: .semibold, height: 24)
            case .device(let d): MinimalDeviceRow(device: d)
            case .sports(let line) where !vm.hasDynamicIsland: lineText(line.text, size: 11.5, weight: .semibold, height: 22).monospacedDigit()
            case .listening: listeningText
            case .music where vm.showsLyricLine: MinimalLyricRow()
            default: EmptyView()
            }
        }
    }

    private func lineText(_ text: String, size: CGFloat, weight: Font.Weight, height: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: weight))
            .lineLimit(1).truncationMode(.tail)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: height)
    }

    private var listeningText: some View {
        let text = vm.voice.transcript.isEmpty ? "Listening… release \(vm.voice.hotkey.keyName) to ask" : vm.voice.transcript
        return Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(vm.voice.transcript.isEmpty ? 0.6 : 0.95))
            .lineLimit(1).truncationMode(.head)
            .padding(.horizontal, 14)
            .frame(height: 22)
    }
}

struct MinimalNotificationRow: View {
    let item: NotificationItem

    /// "Subtitle · body" on one line (the end truncates); either one alone when the other is empty.
    static func detail(subtitle: String, body: String) -> String {
        [subtitle, body].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let icon = item.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "bell.fill").resizable().scaledToFit().padding(5)
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title.isEmpty ? item.appName : item.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Text(Self.detail(subtitle: item.subtitle, body: item.body)).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }
}

struct MinimalTimerDoneRow: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        HStack(spacing: 8) {
            Text("Timer finished").font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 0)
            PillButton(title: "Restart") { vm.timer.restart(); vm.dismissTransient() }
            PillButton(title: "Done") { vm.dismissTransient() }
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
    }
}

struct MinimalDeviceRow: View {
    let device: BluetoothService.Device

    var body: some View {
        HStack(spacing: 5) {
            Text(device.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
            Text("Connected").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 14)
        .frame(height: 22)
    }
}

/// Redraws a timer's time while it runs. A paused timer shows a fixed value, so nothing is scheduled until it resumes.
struct TimerClock<Content: View>: View {
    let running: Bool
    let every: TimeInterval
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        if running {
            TimelineView(.periodic(from: .now, by: every)) { content($0.date) }
        } else {
            content(Date())
        }
    }
}

struct MinimalLyricRow: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let position = vm.music.position(at: ctx.date)
            Text(vm.lyrics.line(at: position) ?? "♪")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(vm.music.accent)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 22)
                .id(vm.lyrics.index(at: position) ?? -1)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .animation(.easeOut(duration: 0.25), value: vm.lyrics.index(at: position))
        }
    }
}
