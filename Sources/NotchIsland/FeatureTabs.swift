import AppKit
import CoreBluetooth
import SwiftUI

// MARK: - Shared

/// Rounded dark card used across the feature tabs.
struct Card<Content: View>: View {
    var padding: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)))
    }
}

struct Sparkline: View {
    let values: [Double]
    var color: Color = .mint
    var maxValue: Double?

    var body: some View {
        GeometryReader { geo in
            let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let step = geo.size.width / CGFloat(max(values.count - 1, 1))
            let points = values.enumerated().map { i, v in
                CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat(min(v / top, 1))))
            }
            ZStack {
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: CGPoint(x: first.x, y: geo.size.height))
                    points.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: points.last!.x, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    points.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct EmptyTabMessage: View {
    let symbol: String
    let title: String
    var subtitle: String?
    var button: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 24)).foregroundStyle(.white.opacity(0.8))
            Text(title).font(.system(size: 13, weight: .semibold))
            if let subtitle {
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            }
            if let button, let action { PillButton(title: button, action: action).padding(.top, 2) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Weather

struct WeatherTab: View {
    @ObservedObject var weather: WeatherService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        switch weather.status {
        case .needsLocation where weather.current == nil:
            EmptyTabMessage(symbol: "location.slash.fill", title: "Where are you?",
                            subtitle: Self.noLocationHint(locationOff: WeatherService.locationOff(weather.locationStatus)),
                            button: "Choose a city") {
                vm.openWeatherCityPicker()
            }
        case .failed(let msg) where weather.current == nil:
            EmptyTabMessage(symbol: "cloud.fill", title: msg, button: "Try again") { weather.refresh() }
        default:
            if let c = weather.current { content(c) } else {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(weather.manualPlace == nil ? "Finding your location…" : "Loading the forecast…")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                    if weather.manualPlace == nil {
                        Text("If macOS asked for your location, allow it, or pick a city instead.")
                            .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
                        PillButton(title: "Choose a city") { vm.openWeatherCityPicker() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// "Where are you?": with Location off, how to turn it on; with it on (macOS just couldn't tell where this Mac is,
    /// often for a moment), never to turn on what's already on.
    static func noLocationHint(locationOff: Bool) -> String {
        locationOff ? "Notchy can't see your location. Choose a city, or turn on Location in Settings → Permissions."
            : "Notchy can't find where this Mac is right now. Choose a city, or try again later."
    }

    private func content(_ c: WeatherService.Current) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: weather.manualPlace == nil ? "location.fill" : "mappin").font(.system(size: 9))
                    Text(weather.placeName ?? "—").lineLimit(1)
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: WeatherService.symbol(code: c.code, isDay: c.isDay))
                        .symbolRenderingMode(.multicolor).font(.system(size: 34))
                    Text(weather.format(c.temperature)).font(.system(size: 44, weight: .light, design: .rounded))
                }
                Text(WeatherService.describe(code: c.code)).font(.system(size: 12, weight: .semibold))
                if let today = weather.days.first {
                    Text("H \(weather.format(today.high))  L \(weather.format(today.low))"
                         + (c.feelsLike.map { "  ·  Feels \(weather.format($0))" } ?? ""))
                        .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(width: 176, alignment: .leading)
            Rectangle().fill(.white.opacity(0.08)).frame(width: 1, height: 124)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    ForEach(weather.hours.prefix(7)) { h in
                        VStack(spacing: 4) {
                            Text(hourLabel(h.time)).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                            Image(systemName: WeatherService.symbol(code: h.code, isDay: h.isDay))
                                .symbolRenderingMode(.multicolor).font(.system(size: 15)).frame(height: 18)
                            Text(weather.format(h.temperature)).font(.system(size: 12, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Divider().overlay(.white.opacity(0.08))
                HStack(spacing: 6) {
                    ForEach(weather.days.prefix(4)) { d in
                        HStack(spacing: 6) {
                            Text(weather.dayLabel(d.date)).font(.system(size: 10.5, weight: .semibold)).fixedSize()
                            Image(systemName: WeatherService.symbol(code: d.code, isDay: true))
                                .symbolRenderingMode(.multicolor).font(.system(size: 12))
                            Text("\(weather.format(d.high)) / \(weather.format(d.low))")
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit()).fixedSize()
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func hourLabel(_ d: Date) -> String {
        Calendar.current.isDate(d, equalTo: Date(), toGranularity: .hour) ? "Now" : d.formatted(.dateTime.hour())
    }
}

// MARK: - To-Do

/// The columns of a list of cards: two, or one at Small (its panel is too narrow for two to be readable).
extension View {
    static func columns(_ single: Bool, spacing: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing), count: single ? 1 : 2)
    }
}

struct TodoTab: View {
    @ObservedObject var todos: TodoStore
    @ObservedObject var google: GoogleTasksSync
    @EnvironmentObject var vm: NotchViewModel
    @State private var draft = ""
    @State private var draftPriority = TodoStore.Priority.none
    @FocusState private var focused: Bool
    private func focusSoon() {
        todos.handledFocusRequest = todos.focusRequest
        // Wait for the panel to take keyboard focus first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(.green).font(.system(size: 15))
                TextField("Add a to-do and press Return", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($focused)
                    .onSubmit { Self.submit(&draft, priority: &draftPriority, to: todos) }
                    .onChange(of: todos.focusRequest) { _ in focusSoon() }
                    .onAppear { if todos.focusRequest != todos.handledFocusRequest { focusSoon() } } // asked just before it appeared
                    // Typing a to-do keeps the island open, like the AI and Agents composers (the draft lives here).
                    .onChange(of: focused) { vm.composerActive = $0 }
                    .onDisappear { vm.composerActive = false }
                draftFlag
                if todos.items.contains(where: \.done) {
                    PillButton(title: "Clear done", symbol: "checkmark") { todos.clearDone() }
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(focused ? 0.12 : 0.07)))

            if google.isAvailable, let note = google.message {
                Text(note).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
            }

            if todos.items.isEmpty {
                Text("Nothing to do. Enjoy it.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Self.columns(vm.minimal.size == .small, spacing: 10), spacing: 4) {
                        ForEach(todos.items) { item in row(item) }
                    }
                }
            }
        }
        .onAppear { google.tabOpened() }
    }

    private func row(_ item: TodoStore.Item) -> some View {
        TodoRow(item: item, todos: todos, allowsDue: google.isAvailable)
    }

    /// The priority of the to-do being typed: each click moves to the next level, like a row's flag.
    private var draftFlag: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { draftPriority = draftPriority.next }
        } label: {
            Image(systemName: draftPriority == .none ? "flag" : "flag.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(TodoRow.flagOpacity(draftPriority)))
                .frame(width: 18, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Priority for the new to-do: \(draftPriority.title). Click to change.")
        .accessibilityLabel("Priority for the new to-do: \(draftPriority.title)")
    }

    /// Adds the typed to-do with the chosen priority, then clears the field and the priority for the next one.
    /// A blank field adds nothing: it's cleared, and the chosen priority stays for the to-do still to be typed.
    static func submit(_ draft: inout String, priority: inout TodoStore.Priority, to todos: TodoStore) {
        let added = todos.add(draft, priority: priority) != nil
        draft = ""
        guard added else { return }
        priority = .none
    }
}

/// One to-do. The flag shows its priority; tap it (or right-click) to change it. It's always there on open to-dos,
/// so a finger on a touchscreen, which can't hover, can set a priority too.
struct TodoRow: View {
    let item: TodoStore.Item
    @ObservedObject var todos: TodoStore
    /// Setting a due date is offered only while Google Tasks sync is available (it ships hidden until then).
    var allowsDue = false

    var body: some View {
        HStack(spacing: 8) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { todos.toggle(item) } } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(item.done ? Color.green : Color.white.opacity(0.5))
            }
            .buttonStyle(PressableStyle())
            Text(item.title)
                .font(.system(size: 12))
                .strikethrough(item.done)
                .foregroundStyle(.white.opacity(item.done ? 0.4 : 0.92))
                .lineLimit(1)
                .help(item.notes ?? "")
            Spacer(minLength: 0)
            if let due = item.due, let label = Self.dueLabel(due) {
                Text(label).font(.system(size: 10)).foregroundStyle(.white.opacity(item.done ? 0.3 : (Self.isOverdue(due) ? 0.85 : 0.5)))
                    .help("Due \(due)")
            }
            if Self.showsFlag(priority: item.priority, done: item.done) { flag }
        }
        .padding(.horizontal, 8).frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.04)))
        .contextMenu {
            Menu("Priority") { priorityButtons }
            if allowsDue { Menu("Due date") { dueButtons } }
            Button("Delete") { todos.delete(item) }
        }
    }

    /// A plain button (not a native menu, which ignores the dimming): each click moves to the next level.
    private var flag: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { todos.setPriority(item.priority.next, for: item) }
        } label: {
            Image(systemName: item.priority == .none ? "flag" : "flag.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(item.done ? 0.25 : Self.flagOpacity(item.priority)))
                .frame(width: 18, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Priority: \(item.priority.title). Click to change, or right-click for more.")
        .accessibilityLabel("Priority: \(item.priority.title)")
    }

    @ViewBuilder private var priorityButtons: some View {
        ForEach([TodoStore.Priority.high, .medium, .low, .none], id: \.self) { p in
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { todos.setPriority(p, for: item) }
            } label: {
                if item.priority == p { Label(p.title, systemImage: "checkmark") } else { Text(p.title) }
            }
        }
    }

    @ViewBuilder private var dueButtons: some View {
        Button("Today") { todos.setDue(Self.dayString(daysFromNow: 0), for: item) }
        Button("Tomorrow") { todos.setDue(Self.dayString(daysFromNow: 1), for: item) }
        Button("Next week") { todos.setDue(Self.dayString(daysFromNow: 7), for: item) }
        if item.due != nil { Button("No due date") { todos.setDue(nil, for: item) } }
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayString(daysFromNow n: Int, from now: Date = Date()) -> String {
        dayFormat.string(from: Calendar.current.date(byAdding: .day, value: n, to: now) ?? now)
    }

    static func isOverdue(_ due: String, now: Date = Date()) -> Bool { due < dayString(daysFromNow: 0, from: now) }

    /// "Today", "Tomorrow", a weekday within the next week, otherwise "Dec 14". Nil if it isn't a day.
    static func dueLabel(_ due: String, now: Date = Date()) -> String? {
        guard let date = dayFormat.date(from: due) else { return nil }
        let cal = Calendar.current
        if due == dayString(daysFromNow: 0, from: now) { return "Today" }
        if due == dayString(daysFromNow: 1, from: now) { return "Tomorrow" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: date).day ?? 99
        let f = DateFormatter()
        if days > 1 && days < 7 { f.setLocalizedDateFormatFromTemplate("EEE") }
        else if cal.component(.year, from: date) == cal.component(.year, from: now) { f.setLocalizedDateFormatFromTemplate("MMMd") }
        else { f.setLocalizedDateFormatFromTemplate("MMMdy") }
        return f.string(from: date)
    }

    /// Open to-dos always show their flag (faint when there's no priority), so no hover is needed to find it.
    /// Done to-dos keep a flag only if they had a priority.
    static func showsFlag(priority: TodoStore.Priority, done: Bool) -> Bool {
        !done || priority != .none
    }

    /// Brighter flag = more important. White only (green already means done), so just the opacity changes.
    static func flagOpacity(_ p: TodoStore.Priority) -> Double {
        switch p { case .high: 1; case .medium: 0.65; case .low: 0.5; case .none: 0.35 }
    }
}

// MARK: - Lyrics

struct LyricsTab: View {
    @ObservedObject var lyrics: LyricsService
    @ObservedObject var music: MusicController

    var body: some View {
        if !music.hasTrack {
            EmptyTabMessage(symbol: "music.note", title: "Nothing playing",
                            subtitle: "Play a song in Spotify or Music to see its lyrics here.")
        } else {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    ArtworkView(image: music.artwork, size: 64, radius: 12)
                    Text(music.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                    Text(music.artist).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                .frame(width: 120, alignment: .leading)
                lyricsBody.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder private var lyricsBody: some View {
        switch lyrics.state {
        case .synced:
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                SyncedLyricsView(lines: lyrics.lines, current: lyrics.index(at: music.position(at: ctx.date)),
                                 accent: music.accent) { music.seek(to: $0) }
            }
        case .plain:
            ScrollView(.vertical, showsIndicators: false) {
                Text(lyrics.plainText ?? "").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .loading, .idle:
            ProgressView().controlSize(.small)
        case .notFound:
            EmptyTabMessage(symbol: "text.badge.xmark", title: "No lyrics found", subtitle: "LRCLIB doesn't have this song yet.")
        case .failed:
            EmptyTabMessage(symbol: "wifi.slash", title: "Couldn't load lyrics", subtitle: "Check your internet connection.")
        }
    }
}

struct SyncedLyricsView: View {
    let lines: [LyricsService.Line]
    let current: Int?
    let accent: Color
    let seek: (Double) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 7) {
                    Color.clear.frame(height: 30)
                    ForEach(lines) { line in
                        let isCurrent = line.id == current
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: isCurrent ? 16 : 13.5, weight: .bold))
                            .foregroundStyle(isCurrent ? accent : .white.opacity(line.id < (current ?? -1) ? 0.3 : 0.45))
                            .id(line.id)
                            .onTapGesture { seek(line.time) }
                    }
                    Color.clear.frame(height: 50)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.easeOut(duration: 0.25), value: current)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                         .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onAppear { if let c = current { proxy.scrollTo(c, anchor: .center) } }
            .onChange(of: current) { _, c in
                guard let c else { return }
                withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(c, anchor: .center) }
            }
        }
    }
}

// MARK: - Bluetooth

struct BluetoothTab: View {
    @ObservedObject var bluetooth: BluetoothService

    /// Why the tab can't list devices when Bluetooth access is blocked: turned off for Notchy (you can turn it on), or
    /// blocked by whoever manages this Mac (you can't, so no button). A managed Mac used to say "Bluetooth is off".
    static func blockedMessage(_ authorization: CBManagerAuthorization) -> (title: String, subtitle: String, opensSettings: Bool)? {
        switch authorization {
        case .denied: ("Bluetooth access is off", "Allow Notchy in System Settings → Privacy & Security → Bluetooth.", true)
        case .restricted: ("Bluetooth is managed for this Mac",
                           "Whoever manages this Mac doesn't allow apps to use Bluetooth. Ask them to turn it on for Notchy.", false)
        default: nil
        }
    }

    var body: some View {
        if !isDemoMode, let blocked = Self.blockedMessage(BluetoothService.authorization) {
            if blocked.opensSettings {
                EmptyTabMessage(symbol: "lock.fill", title: blocked.title, subtitle: blocked.subtitle, button: "Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                EmptyTabMessage(symbol: "lock.fill", title: blocked.title, subtitle: blocked.subtitle)
            }
        } else if bluetooth.needsPermission && !isDemoMode {
            EmptyTabMessage(symbol: "headphones", title: "See your Bluetooth devices",
                            subtitle: "Allow Bluetooth to see them and their battery levels here.", button: "Allow Bluetooth") {
                bluetooth.requestAccess()
            }
        } else if !bluetooth.powerOn && !isDemoMode {
            EmptyTabMessage(symbol: "antenna.radiowaves.left.and.right.slash", title: "Bluetooth is off",
                            button: "Bluetooth settings") { bluetooth.openSettings() }
        } else if bluetooth.devices.isEmpty {
            EmptyTabMessage(symbol: "headphones", title: "No devices yet",
                            subtitle: "Pair a device in System Settings to see it here.", button: "Bluetooth settings") {
                bluetooth.openSettings()
            }
        } else {
            // One row of cards, moved by scrolling up and down; sideways swipes keep switching tabs.
            SideScroller(spacing: 10) {
                ForEach(bluetooth.devices) { DeviceCard(device: $0, bluetooth: bluetooth) }
            }
        }
    }
}

struct DeviceCard: View {
    let device: BluetoothService.Device
    @ObservedObject var bluetooth: BluetoothService

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: device.kind.symbol)
                    .font(.system(size: 22))
                    .foregroundStyle(device.isConnected ? .white : .white.opacity(0.4))
                Spacer()
                Button { bluetooth.toggleConnection(device) } label: {
                    Group {
                        if bluetooth.busy.contains(device.id) {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: device.isConnected ? "link" : "link.badge.plus").font(.system(size: 11, weight: .bold))
                        }
                    }
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(device.isConnected ? Color.blue : Color.white.opacity(0.1)))
                }
                .buttonStyle(PressableStyle())
                .help(device.isConnected ? "Disconnect" : "Connect")
            }
            Spacer(minLength: 0)
            Text(device.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            batteryRow
        }
        .padding(10)
        .frame(width: 140, height: 122)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(device.isConnected ? 0.1 : 0.04)))
    }

    @ViewBuilder private var batteryRow: some View {
        if let b = device.battery, device.isConnected {
            HStack(spacing: 8) {
                if b.left != nil || b.right != nil {
                    if let buds = [b.left, b.right].compactMap({ $0 }).min() { level(nil, buds) }
                    if let c = b.caseLevel { level("Case", c) }
                } else if let m = b.main {
                    level(nil, m)
                }
            }
        } else {
            Text(device.isConnected ? "Connected" : "Not connected")
                .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5))
        }
    }

    private func level(_ label: String?, _ pct: Int) -> some View {
        HStack(spacing: 3) {
            if let label { Text(label).foregroundStyle(.white.opacity(0.5)) }
            Text("\(pct)%").foregroundStyle(pct <= 20 ? .red : .green)
        }
        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        .fixedSize()
    }
}

// MARK: - System monitor

struct SystemTab: View {
    @ObservedObject var system: SystemMonitor
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        HStack(spacing: 10) {
            statCard("CPU", symbol: "cpu", value: "\(Int((system.cpu * 100).rounded()))%",
                     detail: "\(system.cpuCores) cores", color: .mint) {
                Sparkline(values: system.cpuHistory, color: .mint, maxValue: 1)
            }
            statCard("Memory", symbol: "memorychip", value: SystemMonitor.bytes(Double(system.memoryUsed)),
                     detail: "of \(SystemMonitor.bytes(Double(system.memoryTotal)))", color: .yellow) {
                Sparkline(values: system.memoryHistory, color: .yellow, maxValue: 1)
            }
            statCard("Network", symbol: "arrow.up.arrow.down", value: "↓ " + SystemMonitor.rate(system.netIn),
                     detail: "↑ " + SystemMonitor.rate(system.netOut), color: .cyan) {
                Sparkline(values: system.netHistory, color: .cyan)
            }
            statCard("Disk", symbol: "internaldrive", value: SystemMonitor.bytes(Double(system.diskFree)) + " free",
                     detail: battery.hasBattery ? "Battery \(battery.level)%\(battery.onAC ? " · charging" : "")" : thermalText,
                     color: .purple) {
                VStack {
                    Spacer()
                    LevelBar(level: system.diskFraction, color: .purple).frame(height: 6)
                }
            }
        }
    }

    private var thermalText: String {
        switch system.thermal {
        case .nominal: "Thermals normal"
        case .fair: "Running warm"
        case .serious: "Running hot"
        case .critical: "Overheating"
        @unknown default: ""
        }
    }

    private func statCard<G: View>(_ title: String, symbol: String, value: String, detail: String, color: Color,
                                   @ViewBuilder graph: () -> G) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 3) {
                Label(title, systemImage: symbol).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(color)
                Text(value).font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit()).lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                graph().frame(height: 40).padding(.top, 4)
            }
        }
    }
}

// MARK: - Screen Time

struct ScreenTimeTab: View {
    @ObservedObject var tracker: ScreenTimeTracker

    var body: some View {
        let apps = tracker.usage()
        let total = tracker.total()
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TODAY").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                Text(ScreenTimeTracker.format(total)).font(.system(size: 30, weight: .semibold, design: .rounded))
                weekChart.frame(height: 56).padding(.top, 4)
                if let since = tracker.since, Date().timeIntervalSince(since) < 7 * 86400 {
                    Text("Tracking since \(since.formatted(date: .abbreviated, time: .omitted))")
                        .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(width: 170, alignment: .leading)
            Rectangle().fill(.white.opacity(0.08)).frame(width: 1, height: 124)
            if apps.isEmpty {
                EmptyTabMessage(symbol: "hourglass", title: "No usage yet today",
                                subtitle: "Notchy tallies which app you're using, right here on your Mac.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(apps.prefix(10)) { app in appRow(app, max: apps.first?.seconds ?? 1) }
                    }
                }
            }
        }
    }

    private var weekChart: some View {
        let week = tracker.week
        let top = max(week.map(\.seconds).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(week, id: \.date) { day in
                let isToday = Calendar.current.isDateInToday(day.date)
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isToday ? Color.purple : Color.white.opacity(0.22))
                        .frame(height: max(3, 40 * day.seconds / top))
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(isToday ? 0.9 : 0.4))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func appRow(_ app: ScreenTimeTracker.Usage, max: Double) -> some View {
        HStack(spacing: 8) {
            Group {
                if let icon = app.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: app.symbol).resizable().scaledToFit().foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(width: 20, height: 20)
            Text(app.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1).frame(width: 110, alignment: .leading)
            LevelBar(level: app.seconds / max, color: .purple).frame(height: 5)
            Text(ScreenTimeTracker.format(app.seconds))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(width: 56, alignment: .trailing)
        }
    }
}

// MARK: - Notifications

struct NotificationsTab: View {
    @ObservedObject var notifications: NotificationWatcher
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        if !notifications.hasAccess {
            EmptyTabMessage(symbol: "bell.badge", title: "See your notifications here",
                            subtitle: "Notchy needs Full Disk Access to read Notification Center.",
                            button: "Open privacy settings") { notifications.openFullDiskAccessSettings() }
        } else if notifications.history.isEmpty {
            EmptyTabMessage(symbol: "bell.slash", title: "No recent notifications")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Recent").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    PillButton(title: "Clear", symbol: "xmark") { notifications.clearHistory() }
                }
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Self.columns(vm.minimal.size == .small, spacing: 8), spacing: 8) {
                        ForEach(notifications.history) { row($0) }
                    }
                }
            }
        }
    }

    private func row(_ n: NotificationItem) -> some View {
        Button {
            if let url = n.appURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Group {
                    if let icon = n.icon { Image(nsImage: icon).resizable() } else { Image(systemName: "bell.fill").resizable().padding(4) }
                }
                .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(n.title.isEmpty ? n.appName : n.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(n.date, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                            .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
                    }
                    Text(n.body.isEmpty ? n.subtitle : n.body)
                        .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.06)))
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Drop actions

private struct DropFramesKey: PreferenceKey {
    static var defaultValue: [DropAction: CGRect] = [:]
    static func reduce(value: inout [DropAction: CGRect], nextValue: () -> [DropAction: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct DropActionsView: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(spacing: 10) {
            Text("Drop on an action").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            HStack(spacing: 10) {
                ForEach(vm.availableDropActions) { tile($0) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onPreferenceChange(DropFramesKey.self) { vm.dropTileFrames = $0 }
    }

    private func tile(_ a: DropAction) -> some View {
        let hot = vm.dropHover == a
        return VStack(spacing: 8) {
            Image(systemName: a.symbol).font(.system(size: 24, weight: .semibold))
                .foregroundStyle(hot ? .white : a.tint)
            Text(a.title).font(.system(size: 11.5, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(hot ? a.tint.opacity(0.85) : Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: hot ? [] : [5, 4]))
                .foregroundStyle(hot ? .clear : a.tint.opacity(0.5))
        )
        .scaleEffect(hot ? 1.05 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hot)
        .background(GeometryReader { geo in
            Color.clear.preference(key: DropFramesKey.self, value: [a: geo.frame(in: .named("island"))])
        })
    }
}

// MARK: - Agents (T3 Code)

struct AgentsTab: View {
    @ObservedObject var agents: AgentsService
    @EnvironmentObject var vm: NotchViewModel
    /// Drafts per thread (and per new-thread project): the composer shows the selected thread's own text.
    @State private var drafts = AgentDrafts()
    @State private var newIn: AgentsService.Project?
    @FocusState private var focused: Bool
    /// Answers collected so far for the pending questions (question id → label, labels or typed text).
    @State private var answers: [String: Any] = [:]
    @State private var answeringID: String?
    @State private var multiPick = AgentMultiPick()
    /// Which request's buttons are on (they wait a moment after a different request appears), and the one-shot that
    /// re-renders them when the wait is over. Nothing ticks while idle.
    @State private var arming = ApprovalArmingState()
    @State private var armTick = 0
    @State private var armTimer = OneShotTimer()
    /// The request showing when each draft was begun, and a short notice for a Return that was held back.
    @State private var draftTags = DraftRequestTags()
    @State private var notice: String?
    /// Drafts whose send may have gone through unseen: the next Return holds once.
    @State private var unconfirmed = UnconfirmedSends()

    var body: some View {
        if !agents.isInstalled {
            EmptyTabMessage(symbol: "sparkles", title: "T3 Code isn't set up",
                            subtitle: "Install T3 Code and open it once, then come back here.",
                            button: "Get T3 Code") { NSWorkspace.shared.open(URL(string: "https://t3.codes")!) }
        } else if !agents.loaded {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if agents.projects.isEmpty {
            EmptyTabMessage(symbol: "folder.badge.plus", title: "No T3 Code projects found",
                            subtitle: "Add a project in T3 Code, or add its folder in Settings → Connections → T3 Code agents.",
                            button: "Open T3 Code") { agents.openInT3(nil) }
        } else {
            Group {
                if vm.minimal.size.isMinimal {
                    // Medium and Small have room for one column: a thread picker on top, the selected thread below.
                    VStack(alignment: .leading, spacing: 6) {
                        compactThreadPicker
                        detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                } else {
                    HStack(alignment: .top, spacing: 14) {
                        threadList.frame(width: 236)
                        Rectangle().fill(.white.opacity(0.08)).frame(width: 1)
                        detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
            .onChange(of: focused) { vm.composerActive = $0 }
            // A request (or, in a set of questions, the question) that appears, or shows again after a tab switch or the
            // panel opening, is shown before it can be acted on: its buttons stay off for a moment, so a click meant for
            // the one before it can't land on it. A draft that was there before is held once (what it was typed for is unknown).
            .onAppear { seedDraftTag(); takeFailedTexts(); giveBackTypedAnswer(); showRequest(); agents.setShowsComposer(activeNew != nil) }
            .onChange(of: activeNew?.id) { _, id in agents.setShowsComposer(id != nil) }
            .onChange(of: armKey) { _, _ in showRequest() }
            .onChange(of: draftKey) { _, _ in seedDraftTag(); takeFailedTexts() }
            .onChange(of: agents.failedTexts) { _, _ in takeFailedTexts() }
            .onChange(of: vm.isExpanded) { _, _ in showRequest(); seedDraftTag() }
            // A thread picked from outside the tab (a pop-up, a jump to the waiting agent) closes a half-started new thread
            // (its draft is kept under its project).
            // Never while the composer has focus: the person is typing it. Answers collected for one thread's questions
            // never carry over to another's.
            .onChange(of: agents.selectedID) { old, new in
                if Self.closesNewThread(old: old, new: new, composerFocused: focused), newIn != nil { closeComposer() }
                answers = [:]; answeringID = nil; multiPick.clear(); notice = nil
            }
            .onChange(of: agents.lastError) { if $0 != nil { answers = [:]; answeringID = nil; multiPick.clear() } }
            // A typed answer whose set failed comes back when its question shows again (never over a newer draft).
            .onChange(of: currentQuestion?.id) { _, _ in giveBackTypedAnswer() }
            .onDisappear { vm.composerActive = false; armTimer.cancel(); agents.setShowsComposer(false) }
        }
    }

    /// What the card's buttons are armed for: the request and the question showing in it.
    private var armKey: String? {
        request.map { ApprovalArming.key(requestID: $0.id, questionID: currentQuestion?.id) }
    }

    /// Marks the request (and question) on screen as just shown, and re-renders once when its wait is over.
    private func showRequest() {
        arming.show(armKey, now: Date())
        armTimer.cancel()
        guard armKey != nil else { return }
        armTimer.schedule(after: ApprovalArming.delay) { armTick += 1 }
    }

    /// Takes back the failed text of the draft on screen (the service keeps it, so it is here even if the tab was rebuilt
    /// while the command ran). Other drafts' texts stay in the service until their own thread or composer shows, so a tab
    /// switch can't lose them. It only fills an empty draft, with the tag it had, and a send whose outcome is unknown
    /// makes the next Return hold once.
    private func takeFailedTexts() {
        guard let failed = Self.failedTextToTake(visibleKey: draftKey, entries: agents.failedTexts,
                                                 sessionNow: agents.composerSession, composer: newIn?.id) else { return }
        agents.discardFailed(failed.key)
        Self.apply(failed, drafts: &drafts, tags: &draftTags, unconfirmed: &unconfirmed, current: armKey)
    }

    /// The failed text to take now: only the entry for the draft actually showing (the selected thread, or the project's
    /// new-thread composer), and only when `takesFailedText` agrees. Nil when there is none.
    static func failedTextToTake(visibleKey: AgentDrafts.Key?, entries: [AgentDrafts.Key: AgentsService.FailedText],
                                 sessionNow: Int, composer: String?) -> AgentsService.FailedText? {
        guard let key = visibleKey, let failed = entries[key],
              takesFailedText(key: key, sessionAtSubmit: failed.session, sessionNow: sessionNow, composer: composer,
                              toProjectDraft: failed.toProjectDraft) else { return nil }
        return failed
    }

    /// Puts a taken failed text into the drafts. Only an empty draft takes it (never over newer text); the draft's tag and
    /// the unconfirmed hold come back with the text, and only with it.
    static func apply(_ failed: AgentsService.FailedText, drafts: inout AgentDrafts, tags: inout DraftRequestTags,
                      unconfirmed: inout UnconfirmedSends, current: String?) {
        let restored = drafts.restore(failed.text, for: failed.key)
        tags.restoreAfterFailure(failed.tag, for: failed.key, textRestored: restored, current: current)
        if restored, failed.unconfirmed { unconfirmed.mark(failed.key) }
    }

    /// A draft already in the composer when the tab appears was typed before: its first Return is held once.
    private func seedDraftTag() {
        draftTags.seedUnknown(for: draftKey, draftIsEmpty: draft.isEmpty)
    }

    /// Runs a card action only for the request (and question) it was shown for, once its buttons are on.
    private func act(on r: AgentsService.PendingRequest, question q: AgentsService.PendingRequest.Question? = nil,
                     _ body: () -> Void) {
        let shown = ApprovalArming.key(requestID: r.id, questionID: q?.id)
        guard ApprovalArming.acceptsAction(displayedID: shown, currentID: armKey),
              arming.isArmed(for: shown, now: Date()) else { return }
        body()
    }

    /// Whether a finished start closes the new-thread composer: it went through, the composer on screen is still the one it
    /// was started from (same project, and the person has opened or closed no composer since).
    static func closesComposerAfterStart(ok: Bool, composer: String?, started: String, sessionAtSubmit: Int, sessionNow: Int) -> Bool {
        ok && composer == started && sessionAtSubmit == sessionNow
    }

    /// Whether text that came back after a failure goes into the drafts now. A message for a thread always can (it only
    /// fills an empty draft). A new-thread text goes back to the composer it was made from, or (once that composer is
    /// closed) to the project's saved draft. While the person has a different composer open for the same project (opened
    /// since), it waits: that one is theirs, and the old instructions would show up in it unasked. A start that failed
    /// after its composer was gone (`toProjectDraft`) belongs to the project's saved draft: whichever composer for that
    /// project shows next takes it (into an empty draft only; `apply` never overwrites).
    static func takesFailedText(key: AgentDrafts.Key, sessionAtSubmit: Int, sessionNow: Int, composer: String?,
                                toProjectDraft: Bool = false) -> Bool {
        guard case .newThread(let project) = key else { return true }
        return toProjectDraft || sessionAtSubmit == sessionNow || composer != project
    }

    /// Whether the composer a start was made from is still the one on screen when the start fails: the panel is open on
    /// the Agents tab, showing a composer, it is still the one opened here, and none was opened or closed since.
    static func originComposerOnScreen(panelOpen: Bool, showsComposer: Bool, composer: String?, started: String,
                                       sessionAtSubmit: Int, sessionNow: Int) -> Bool {
        panelOpen && showsComposer && composer == started && sessionAtSubmit == sessionNow
    }

    /// A thread picked from outside the tab closes a half-started new thread, unless the person is typing in it.
    static func closesNewThread(old: String?, new: String?, composerFocused: Bool) -> Bool {
        old != nil && new != nil && !composerFocused
    }

    /// Whose draft the composer shows: the new thread being started, or else the selected thread.
    private var draftKey: AgentDrafts.Key? {
        if let p = activeNew { return .newThread(p.id) }
        return agents.selectedID.map { .thread($0) }
    }

    private var draft: String { drafts.text(for: draftKey) }

    /// The new-thread composer on screen: the one opened here, or (after this tab was rebuilt) the one still waiting for
    /// T3 Code to answer, as long as the person hasn't chosen anything else since.
    private var activeNew: AgentsService.Project? {
        if let newIn { return newIn }
        return agents.startingProjectID.flatMap { id in agents.projects.first { $0.id == id } }
    }

    /// A new thread is being started from the open composer: it takes no more text until T3 Code answers.
    private var isStarting: Bool { activeNew != nil && agents.startingProjectID == activeNew?.id }

    private func openComposer(_ p: AgentsService.Project) {
        agents.noteComposerChanged()
        newIn = p
        focused = true
    }

    /// Closes the new-thread composer (and tells the service, so a thread still starting doesn't take the selection).
    private func closeComposer() {
        agents.noteComposerChanged()
        newIn = nil
    }

    private func pickThread(_ id: String) {
        if activeNew != nil { agents.noteComposerChanged() } // the composer on screen goes away
        newIn = nil
        agents.pickThread(id)
    }

    private var draftBinding: Binding<String> {
        Binding(get: { drafts.text(for: draftKey) }, set: { new in
            let key = draftKey
            draftTags.draftChanged(for: key, wasEmpty: drafts.text(for: key).isEmpty, isEmpty: new.isEmpty, current: armKey)
            drafts.set(new, for: key)
            if new.isEmpty { unconfirmed.clear(key) }
            if notice != nil { notice = nil }
        })
    }

    /// The selected thread's first pending approval or question set.
    private var request: AgentsService.PendingRequest? {
        guard activeNew == nil, let id = agents.selectedID else { return nil }
        return agents.pending.first { $0.threadID == id }
    }

    /// The question being asked right now (questions are answered one at a time).
    private var currentQuestion: AgentsService.PendingRequest.Question? {
        guard let r = request, case .questions(let qs) = r.kind else { return nil }
        if answeringID != r.id { return qs.first }
        return qs.first { answers[$0.id] == nil }
    }

    // MARK: List

    private var threadList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Agents").font(.system(size: 13, weight: .semibold))
                if agents.runningCount > 0 {
                    Text("\(agents.runningCount) working").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.green)
                }
                Spacer()
                Menu {
                    ForEach(agents.projects) { p in
                        Button(p.title) { openComposer(p) }
                    }
                } label: {
                    Label("New", systemImage: "plus").font(.system(size: 11, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 3) {
                    if agents.threads.isEmpty {
                        Text("No threads yet. Start one with + New.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                            .padding(.top, 8)
                    }
                    ForEach(agents.threads) { t in row(t) }
                }
            }
        }
    }

    /// Small's thread list: one menu showing the selected thread, with the others (and "New") inside.
    private var compactThreadPicker: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(agents.threads) { t in
                    Button { pickThread(t.id) } label: { Text("\(t.title) · \(t.placeLabel) · \(statusText(t))") }
                }
                Divider()
                ForEach(agents.projects) { p in
                    Button("New thread in \(p.title)") { openComposer(p) }
                }
            } label: {
                HStack(spacing: 6) {
                    if let t = agents.selected { statusDot(t) }
                    Text(agents.selected?.title ?? "Pick a thread").font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    if let t = agents.selected {
                        Text(t.placeLabel).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    }
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            Spacer(minLength: 0)
            if agents.runningCount > 0 {
                Text("\(agents.runningCount) working").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.green)
            }
        }
    }

    private func row(_ t: AgentsService.AgentThread) -> some View {
        let selected = activeNew == nil && agents.selectedID == t.id
        return Button {
            pickThread(t.id)
        } label: {
            HStack(spacing: 8) {
                statusDot(t)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    Text("\(t.placeLabel) · \(statusText(t))")
                        .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(selected ? 0.12 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func statusDot(_ t: AgentsService.AgentThread) -> some View {
        let color: Color = t.needsAttention ? .orange : t.isRunning ? .green : t.isFailed ? .red
            : t.isUnreadDone ? .blue : .white.opacity(0.3)
        return Circle().fill(color).frame(width: 7, height: 7)
            .shadow(color: t.isRunning ? .green.opacity(0.8) : .clear, radius: 3)
    }

    private func statusText(_ t: AgentsService.AgentThread) -> String {
        if t.pendingRequests > 0 { return t.isWaitingOnQuestion ? "Has a question for you" : "Waiting for your approval" }
        if t.isRunning { return "Working" }
        if t.needsAttention { return "Needs you" }
        if t.isWatching { return "Waiting in the background" }
        let when = t.updatedAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
        if t.isFailed { return "Failed · \(when)" }
        if t.isDone { return "Done · \(when)" }
        return when
    }

    // MARK: Detail + composer

    @ViewBuilder private var detail: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let p = activeNew {
                HStack {
                    Label("New thread in \(p.title)", systemImage: "sparkles").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if isStarting { ProgressView().controlSize(.mini) }
                    // Always a way out: while T3 Code answers, Close only stops waiting (the thread still starts there).
                    PillButton(title: "Close") { cancelNew() }
                }
                Text(isStarting ? "Starting in T3 Code… You can close this. The thread still starts."
                         : "Describe what the agent should do. It starts right away in T3 Code.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 0)
            } else if let t = agents.selected {
                HStack(spacing: 6) {
                    if vm.minimal.size.isMinimal {
                        // The picker above already names the thread; say how it's doing instead of repeating it.
                        Text(statusText(t)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    } else {
                        Text(t.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                            .layoutPriority(1) // the model name gives way first
                    }
                    if !t.model.isEmpty {
                        Text(t.model).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(.white.opacity(0.08))).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    // Never wraps: a two-line button pushed the request's heading out of view. The title gives way.
                    PillButton(title: "Open in T3 Code", symbol: "arrow.up.forward.app") { agents.openInT3(t) }
                        .fixedSize()
                }
                messageList(t)
            } else {
                EmptyTabMessage(symbol: "sparkles", title: "Pick a thread")
            }
            if let err = agents.lastError {
                Text(err).font(.system(size: 10.5)).foregroundStyle(.orange)
            }
            if let notice {
                Text(notice).font(.system(size: 10.5)).foregroundStyle(.orange)
            }
            if Self.showsComposer(newThread: activeNew != nil, subagent: agents.selected?.isSubagent == true,
                                  typedAnswer: currentQuestion?.allowCustom == true) {
                composer
            } else {
                Text("Reply in the parent agent")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading).padding(.leading, 10)
                    .onAppear { focused = false } // the hidden box mustn't keep the panel open as if typing
            }
        }
    }

    /// A sub-agent takes its work from the agent that started it, so it gets no message box: only a typed answer to its
    /// own question. (T3 Code doesn't promise that messaging a helper directly is safe.)
    static func showsComposer(newThread: Bool, subagent: Bool, typedAnswer: Bool) -> Bool {
        newThread || !subagent || typedAnswer
    }

    /// The newest messages, pinned to the bottom so the latest reply is always visible.
    private func messageList(_ t: AgentsService.AgentThread) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Spacer(minLength: 0)
            if let r = request {
                // The request matters most: the latest message shows above it only when both fit.
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 5) {
                        messageRows(t)
                        requestCard(r, thread: t)
                    }
                    requestCard(r, thread: t)
                }
            } else {
                messageRows(t)
                if t.pendingRequests > 0 || agents.pendingRequests > 0 {
                    HStack(spacing: 8) {
                        Label(t.isWaitingOnQuestion ? "Waiting for your answer" : "Waiting for your approval", systemImage: "hand.raised.fill")
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.orange)
                        PillButton(title: "Review in T3 Code", tint: .orange.opacity(0.9), foreground: .black) { agents.openInT3(t) }
                    }
                } else if t.isRunning && !agents.messages.isEmpty {
                    Label("Working…", systemImage: "ellipsis").font(.system(size: 10.5)).foregroundStyle(.green)
                }
            }
        }
        // minHeight 0: never taller than the space left, so a long request can't push the island's tabs off the top.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottomLeading)
        .clipped()
    }

    @ViewBuilder private func messageRows(_ t: AgentsService.AgentThread) -> some View {
        if agents.messages.isEmpty {
            Text(t.isRunning ? "Working…" : "No messages yet.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
        }
        ForEach(agents.messages.suffix(request == nil ? 2 : 1)) { m in
            let isLast = m.id == agents.messages.last?.id
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: m.isUser ? "person.fill" : "sparkles")
                    .font(.system(size: 9)).foregroundStyle(m.isUser ? .white.opacity(0.5) : .purple)
                    .frame(width: 12).padding(.top, 2)
                Text(m.text)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(m.isUser ? 0.6 : 0.9))
                    .lineLimit(request != nil ? 1 : (isLast ? 3 : 1))
                    // A long reply at Large shows its end; at Medium and Small the message starts at its beginning and loses its end.
                    .truncationMode(isLast && request == nil && !vm.minimal.size.isMinimal ? .head : .tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: draftBinding)
                .disabled(isStarting)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focused)
                .onSubmit(submit)
            Button(action: submit) {
                Group {
                    if agents.sending { ProgressView().controlSize(.mini) } else {
                        Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold))
                    }
                }
                .frame(width: 22, height: 22)
                .background(Circle().fill(draft.isEmpty ? Color.white.opacity(0.12) : Color.purple))
            }
            .buttonStyle(PressableStyle())
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || agents.sending || isStarting
                       || Self.answerWaitsForResponse(answersQuestion: currentQuestion?.allowCustom == true, responding: agents.responding))
        }
        .padding(.leading, 10).padding(.trailing, 4).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(focused ? 0.12 : 0.07)))
    }

    private func cancelNew() {
        if isStarting { agents.cancelStarting() }
        closeComposer()
    }

    private var placeholder: String {
        if isStarting { return "Starting in T3 Code…" }
        if activeNew != nil { return "What should the agent do?" }
        if let q = currentQuestion, q.allowCustom { return q.options.isEmpty ? "Type your answer…" : "Or type your own answer…" }
        if request?.isApproval == true { return "Or tell the agent what to do instead…" }
        return agents.selected?.isRunning == true ? "Queue a follow-up (sent when it's done)…" : "Message this agent…"
    }

    private func submit() {
        // Only the draft of the thread (or new thread) on screen is sent, and only that draft is cleared.
        let key = draftKey
        guard !isStarting, !drafts.text(for: key).trimmingCharacters(in: .whitespaces).isEmpty else { return }
        // An answer waits while any response is on its way (only one goes at a time): the question stays as it is.
        if Self.answerWaitsForResponse(answersQuestion: currentQuestion?.allowCustom == true, responding: agents.responding) {
            notice = "Another answer is still being sent. Try again in a moment."
            return
        }
        // The last try may have gone through without Notchy hearing: the text came back, and this Return waits once.
        if unconfirmed.holdsReturn(for: key) { notice = UnconfirmedSends.notice(for: key); return }
        // A request that appeared (or went away) while the person typed never turns their text into an answer (or a
        // message) unseen: the text stays, and a second Return goes through.
        // (For a set of questions that is the request and the question showing: a draft typed for one never answers the next.)
        let current = armKey
        let decision = DraftSubmitDecision.decide(
            requestAtTyping: draftTags.requestAtTyping(for: key), hasTag: draftTags.hasTag(for: key), current: current,
            currentIsApproval: request?.isApproval == true, answersQuestion: currentQuestion?.allowCustom == true,
            armed: armKey.map { arming.isArmed(for: $0, now: Date()) } ?? true)
        if let held = decision.notice {
            notice = held
            if case .holdRequestChanged = decision { draftTags.acknowledge(for: key, current: current) }
            return
        }
        guard let text = drafts.take(for: key), let key else { return }
        let tagBefore = draftTags.saved(for: key)
        draftTags.clear(for: key)
        notice = nil
        // If it doesn't go through, the text comes back (unless something new was typed there meanwhile), with the tag it
        // had before, never one for whatever shows by then: Return holds once if the card no longer shows what it was for.
        // The service keeps it (and which attempt it was), so it survives this tab being rebuilt, and an older failure
        // never takes the draft from a newer attempt.
        let session = agents.composerSession
        let attempt = agents.beginAttempt(for: key)
        let restore: (Bool, Bool) -> Void = { ok, onScreen in
            guard !ok else { return }
            agents.parkFailed(.init(key: key, text: text, tag: tagBefore, session: session, attempt: attempt,
                                    toProjectDraft: !onScreen))
        }
        let unconfirmedSend: () -> Void = { agents.markUnconfirmed(key, attempt: attempt) }
        if let r = request, let q = currentQuestion, q.allowCustom {
            // Kept with the request until every answer has gone through: whichever response fails gives it back.
            answer(q, with: text.trimmingCharacters(in: .whitespacesAndNewlines), in: r,
                   typed: .init(questionID: q.id, key: key, text: text, tag: tagBefore))
            return
        }
        if let p = activeNew {
            // The composer stays on "Starting…" (kept in the service, so it survives this tab being rebuilt) until T3 Code
            // answers, so typed text can't land on the thread behind it. A thread started from it takes the selection only
            // if the person chose nothing else meanwhile.
            agents.startThread(text, in: p, completion: { ok in
                // Only the composer this start was made from closes: if the person closed it and opened another meanwhile
                // (even for the same project), that one stays.
                if Self.closesComposerAfterStart(ok: ok, composer: newIn?.id, started: p.id, sessionAtSubmit: session,
                                                 sessionNow: agents.composerSession) { newIn = nil }
                // A failure while that composer is on screen goes back to it; once it is gone (the panel closed, another
                // tab or thread picked), it goes to the project's saved draft instead.
                restore(ok, Self.originComposerOnScreen(panelOpen: vm.isExpanded, showsComposer: agents.showsComposer,
                                                        composer: newIn?.id, started: p.id, sessionAtSubmit: session,
                                                        sessionNow: agents.composerSession))
            }, unconfirmed: unconfirmedSend)
        } else if case .thread(let id) = key {
            agents.send(text, to: id, completion: { restore($0, true) }, unconfirmed: unconfirmedSend)
        }
    }

    // MARK: Approvals & questions

    // Not optimized: Swift 6.3's release-mode inliner spins for 20+ minutes on this view builder. It's UI code, so
    // skipping optimization costs nothing noticeable.
    @_optimize(none) @ViewBuilder private func requestCard(_ r: AgentsService.PendingRequest, thread t: AgentsService.AgentThread) -> some View {
        let _ = armTick // re-render when the wait after this request appeared is over
        let busy = agents.responding == r.id
        let off = agents.responding != nil || !arming.isArmed(for: ApprovalArming.key(requestID: r.id, questionID: currentQuestion?.id), now: Date())
        VStack(alignment: .leading, spacing: 5) {
            switch r.kind {
            case .approval(let kind, let prompt, let reason, let options):
                HStack(spacing: 6) {
                    Label(Self.approvalTitle(kind), systemImage: "hand.raised.fill")
                        .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.orange).lineLimit(1)
                        .layoutPriority(1)
                    if busy { ProgressView().controlSize(.mini) }
                    Spacer(minLength: 4)
                    // Up here, so the answers below keep one line and their whole labels.
                    Button("Review in T3 Code") { agents.openInT3(t) }
                        .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).fixedSize()
                }
                if let main = prompt ?? reason {
                    Text(main)
                        .font(.system(size: 10.5, design: prompt != nil && kind == "command" ? .monospaced : .default))
                        .foregroundStyle(.white.opacity(0.85)).lineLimit(2).truncationMode(.middle)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.06)))
                        .help(main)
                }
                ApprovalButtons(options: options, off: off,
                                pick: { d in act(on: r) { agents.respond(to: r, decision: d, completion: { if $0 { answeredByPerson(r) } }) } })
            case .questions(let qs):
                if let q = currentQuestion {
                    HStack(spacing: 5) {
                        Text(q.header.uppercased()).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.orange).lineLimit(1)
                        if qs.count > 1, let i = qs.firstIndex(of: q) {
                            Text("\(i + 1) of \(qs.count)").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.4)).fixedSize()
                        }
                        if busy { ProgressView().controlSize(.mini) }
                        Spacer(minLength: 4)
                        // Up here (as for approvals), so the answers get the line it took.
                        Button("Review in T3 Code") { agents.openInT3(t) }
                            .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).fixedSize()
                    }
                    Text(q.question).font(.system(size: 11.5, weight: .semibold)).lineLimit(2).help(q.question)
                    // The answers are never cut: they wrap while every line fits, and otherwise sit in one whole row that
                    // moves with scrolling (a box that cut them off showed half a pill, or none, in a short pane).
                    QuestionAnswers { answerPills(q, in: r, off: off) }
                    .layoutPriority(1) // the question gives up its second line before the answers get squeezed
                }
            }
        }
    }

    /// A question's answers (and Done for one with several picks), as pills.
    @ViewBuilder private func answerPills(_ q: AgentsService.PendingRequest.Question, in r: AgentsService.PendingRequest,
                                          off: Bool) -> some View {
        ForEach(q.options, id: \.self) { o in
            let picked = multiPick.picks(for: r.id).contains(o.label)
            PillButton(title: o.label, symbol: q.multiSelect ? (picked ? "checkmark.square.fill" : "square") : nil,
                       tint: picked ? .orange.opacity(0.9) : .white.opacity(0.14), foreground: picked ? .black : .white) {
                act(on: r, question: q) {
                    if q.multiSelect {
                        multiPick.toggle(o.label, for: r.id)
                    } else {
                        answer(q, with: o.value ?? o.label, in: r)
                    }
                }
            }
            .help(o.description)
            .disabled(off)
        }
        if q.multiSelect {
            PillButton(title: "Done", symbol: "arrow.right", tint: multiPick.picks(for: r.id).isEmpty ? .white.opacity(0.08) : .orange.opacity(0.9),
                       foreground: multiPick.picks(for: r.id).isEmpty ? .white.opacity(0.4) : .black) {
                act(on: r, question: q) {
                    let ticked = multiPick.picks(for: r.id)
                    answer(q, with: q.options.map(\.label).filter { ticked.contains($0) }, in: r)
                }
            }
            .disabled(multiPick.picks(for: r.id).isEmpty || off)
        }
    }

    /// Records an answer; once every question has one, sends them all to T3 Code. `typed` is an answer the person typed:
    /// it is kept until the set goes through, and comes back if it doesn't.
    private func answer(_ q: AgentsService.PendingRequest.Question, with value: Any, in r: AgentsService.PendingRequest,
                        typed: TypedAnswers.Entry? = nil) {
        guard case .questions(let qs) = r.kind else { return }
        if answeringID != r.id { answers = [:]; answeringID = r.id }
        answers[q.id] = value
        if let typed { agents.typedAnswers.remember(typed, for: r.id) }
        multiPick.clear()
        if qs.allSatisfy({ answers[$0.id] != nil }) {
            agents.respond(to: r, answers: answers) { ok in
                if ok {
                    agents.typedAnswers.clear()
                    answeredByPerson(r)
                } else if answeringID == r.id {
                    // Not sent (another response was on its way, or it failed): every question shows again, never as
                    // answered, in one step, so the question on screen changes once and each typed answer comes back
                    // under its own question (not q2's text under q1).
                    answers = [:]
                }
            }
        }
    }

    /// Whether an answer must wait: a response is already being sent (only one goes at a time), and this Return would answer.
    static func answerWaitsForResponse(answersQuestion: Bool, responding: String?) -> Bool {
        answersQuestion && responding != nil
    }

    /// A question shows: the answer typed for it earlier (before its set failed) goes back into the draft, unless the
    /// person has typed something there meanwhile.
    private func giveBackTypedAnswer() {
        guard let r = request, let q = currentQuestion else { return }
        Self.giveBackTypedAnswer(&agents.typedAnswers, question: q.id, request: r.id, visibleKey: draftKey,
                                 drafts: &drafts, tags: &draftTags, current: armKey)
    }

    /// Gives back the answer typed for this question, but only into the draft it was typed in and only when that draft is
    /// empty. The entry is looked at first and removed once the text is really back; otherwise it stays for a later try.
    @discardableResult
    static func giveBackTypedAnswer(_ typed: inout TypedAnswers, question: String, request: String, visibleKey: AgentDrafts.Key?,
                                    drafts: inout AgentDrafts, tags: inout DraftRequestTags, current: String?) -> Bool {
        guard let entry = typed.peek(question: question, request: request), entry.key == visibleKey,
              drafts.restore(entry.text, for: entry.key) else { return false }
        typed.remove(question: question, request: request)
        tags.restoreAfterFailure(entry.tag, for: entry.key, textRestored: true, current: current)
        return true
    }

    /// The person's own answer to `r` went through. A message they have typed meanwhile was written with that request on
    /// screen. If nothing shows next, the next Return sends it; if another request is queued, Return holds once so the
    /// person sees that request first (`DraftRequestTags.retagAfterAnswer`).
    private func answeredByPerson(_ r: AgentsService.PendingRequest) {
        guard case .thread(let id)? = draftKey, id == r.threadID else { return }
        draftTags.retagAfterAnswer(for: draftKey, draftIsEmpty: drafts.text(for: draftKey).isEmpty, current: armKey)
    }

    private static func isAccept(_ decision: String) -> Bool { decision.hasPrefix("accept") }

    private static func approvalTitle(_ kind: String) -> String {
        switch kind {
        case "command": "Run this command?"
        case "file-change": "Allow these file changes?"
        case "file-read": "Allow reading these files?"
        case "mcp-elicitation": "A tool needs your input"
        default: "Allow this action?"
        }
    }
}

/// A question's answer pills, never cut off: they wrap while every line fits, and otherwise sit in one whole row that
/// moves with scrolling (`SideScroller`). A box that cut them off showed half a pill, or none, in a short pane.
struct QuestionAnswers<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            WrapStack(spacing: 5, lineSpacing: 5) { content }
            SideScroller(spacing: 5) { content }
        }
    }
}

/// An approval's answers. They wrap onto a second line rather than cutting a label short ("Approve for this session"
/// showed as "Approve fo…" in a narrow pane); "Review in T3 Code" sits by the heading, so in the tab they fit one line.
/// A label wider than the whole pane (T3 Code sends its own) is still narrowed to fit.
struct ApprovalButtons: View {
    let options: [AgentsService.PendingRequest.ApprovalOption]
    var off = false
    let pick: (String) -> Void

    var body: some View {
        WrapStack(spacing: 6, lineSpacing: 6) {
            ForEach(options, id: \.self) { o in
                let primary = o.decision.hasPrefix("accept") && o.decision == options.first?.decision
                PillButton(title: o.label, tint: primary ? .orange.opacity(0.9) : .white.opacity(0.14),
                           foreground: primary ? .black : .white) { pick(o.decision) }
                    .help(o.warning ?? o.label)
                    .disabled(off)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
