import AppKit
import AVFoundation
import CoreBluetooth
import CoreLocation
import EventKit
import ServiceManagement
import Speech
import SwiftUI

// MARK: - Window

final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    /// Settings → Home's draft: kept while the window is closed, so unsaved edits are still there when it opens again
    /// (until Notchy quits).
    let homeBuilder = HomeBuilderStore()
    /// Where the window was before it moved left to fit Settings → Home on screen; it goes back there when it shrinks.
    private var originBeforeShift: CGPoint?
    /// The x the window was last moved to here (so a move by the person can be told apart from ours).
    private var shiftedTo: CGPoint?

    func show(vm: NotchViewModel, welcome: Bool, page: SettingsPage = .tabs, homeDemoEditing: Bool = false) {
        if isDemoMode && page == .home {
            // Each demo state shows its own draft, never one left over from the state before.
            homeBuilder.draft = homeDemoEditing ? .demoEditing(dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather)
                                                : HomeBuilderDraft(saved: vm.homeLayout, dynamicIsland: vm.hasDynamicIsland,
                                                                   weather: vm.homeStandardHasWeather)
        }
        if let window {
            NotificationCenter.default.post(name: .showSettingsPage, object: page)
            AppFocus.shared.showSettings(window) // Dock icon and a working menu bar while Settings is open
            return
        }
        let root = SettingsView(welcome: welcome, initialPage: page, homeDemoEditing: homeDemoEditing,
                                homeBuilder: homeBuilder) { [weak self] in self?.window?.close() }
            .environmentObject(vm)
        // The window follows the page's width (Settings → Home is wider, to show the island at its real size).
        let width = SettingsView.width(for: page, vm: vm)
        let w = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 580),
                         styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Notchy Settings"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.contentViewController = NSHostingController(rootView: root)
        w.setContentSize(NSSize(width: width, height: 580))
        w.center()
        w.delegate = self
        window = w
        AppFocus.shared.showSettings(w)
    }

    /// Settings → Home is wider than the other pages and the window grows to the right: keep it on its screen, and
    /// put it back where it was when it shrinks again.
    func windowDidResize(_ notification: Notification) {
        guard let window, let visible = window.screen?.visibleFrame else { return }
        let settled = SettingsView.settledFrame(window.frame, visible: visible, remembered: originBeforeShift)
        originBeforeShift = settled.remembered
        guard settled.frame.origin.x != window.frame.origin.x else { return }
        let origin = NSPoint(x: settled.frame.origin.x, y: window.frame.origin.y)
        shiftedTo = origin
        window.setFrameOrigin(origin)
    }

    /// A move that isn't Notchy's own shift (any direction, even straight up or down) came from the person.
    nonisolated static func personMoved(_ origin: CGPoint, shiftedTo: CGPoint?) -> Bool { origin != shiftedTo }

    /// The person moved the window: that's where it stays, so forget where it was before a shift.
    func windowDidMove(_ notification: Notification) {
        guard let window, Self.personMoved(window.frame.origin, shiftedTo: shiftedTo) else { return }
        originBeforeShift = nil
        shiftedTo = nil
    }

    /// Closing Settings marks onboarding done, except in the demo (sample data, nothing saved).
    nonisolated static func closingCompletesOnboarding(demo: Bool) -> Bool { !demo }

    func windowWillClose(_ notification: Notification) {
        originBeforeShift = nil
        shiftedTo = nil
        if Self.closingCompletesOnboarding(demo: isDemoMode) { AppDefaults.store.set(true, forKey: "hasCompletedOnboarding") }
        window = nil
        AppFocus.shared.settingsDidClose() // back out of the Dock; the app you were using gets its menus and keyboard back
    }
}

// MARK: - Root

enum SettingsPage: String, CaseIterable, Identifiable {
    case tabs, home, size, features, connections, permissions, developer, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tabs: "Tabs"
        case .home: "Home"
        case .size: "Notch size"
        case .features: "Features"
        case .connections: "Connections"
        case .permissions: "Permissions"
        case .developer: "Developer"
        case .about: "About"
        }
    }
    var symbol: String {
        switch self {
        case .tabs: "square.grid.2x2.fill"
        case .home: "house.fill"
        case .size: "rectangle.compress.vertical"
        case .features: "slider.horizontal.3"
        case .connections: "link"
        case .permissions: "lock.shield.fill"
        case .developer: "hammer.fill"
        case .about: "info.circle.fill"
        }
    }
}

extension Notification.Name {
    static let showSettingsPage = Notification.Name("notchy.showSettingsPage")
}

struct SettingsView: View {
    let welcome: Bool
    /// `--demo` state `settings-home-editing`: Settings → Home opens with sample edits (never saved).
    var homeDemoEditing = false
    let close: () -> Void
    @EnvironmentObject var vm: NotchViewModel
    @State private var page: SettingsPage
    /// Settings → Home's draft, owned above the pages so switching pages keeps unsaved edits.
    @StateObject private var homeBuilder: HomeBuilderStore

    init(welcome: Bool, initialPage: SettingsPage = .tabs, homeDemoEditing: Bool = false,
         homeBuilder: HomeBuilderStore? = nil, close: @escaping () -> Void) {
        self.welcome = welcome
        self.homeDemoEditing = homeDemoEditing
        self.close = close
        _page = State(initialValue: initialPage)
        _homeBuilder = StateObject(wrappedValue: homeBuilder ?? HomeBuilderStore())
    }

    static let baseWidth: CGFloat = 780
    static let height: CGFloat = 580
    static let sidebarWidth: CGFloat = 200
    static let pagePadding: CGFloat = 28

    /// `frame` moved left as far as needed to end inside `visible` (never past its left edge).
    static func keptOnScreen(_ frame: CGRect, visible: CGRect) -> CGRect {
        var f = frame
        if f.maxX > visible.maxX { f.origin.x = max(visible.minX, visible.maxX - f.width) }
        return f
    }

    /// Where the window goes after its width changed, and the origin to remember. Growing past the screen's right edge
    /// moves it left and remembers where it was (the first time); shrinking moves it back toward that spot, as far as
    /// fits, and forgets it once it's there.
    static func settledFrame(_ frame: CGRect, visible: CGRect, remembered: CGPoint?) -> (frame: CGRect, remembered: CGPoint?) {
        if frame.maxX > visible.maxX { return (keptOnScreen(frame, visible: visible), remembered ?? frame.origin) }
        guard let r = remembered else { return (frame, nil) }
        var back = frame
        back.origin.x = max(frame.origin.x, min(r.x, visible.maxX - frame.width))
        return (back, back.origin.x >= r.x ? nil : r)
    }

    /// The window's width for a page: every page is 780 pt wide, except Home, which makes room for the island at its
    /// real size.
    static func width(for page: SettingsPage, vm: NotchViewModel) -> CGFloat {
        page == .home ? HomeBuilderPage.windowWidth(gridWidth: vm.largeHomeGridWidth) : baseWidth
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if welcome && page == .tabs { welcomeBanner }
                        switch page {
                        case .tabs: TabsPage()
                        case .home: HomeBuilderPage(store: homeBuilder, demoEditing: homeDemoEditing)
                        case .size: NotchSizePage()
                        case .features: FeaturesPage()
                        case .connections: ConnectionsPage()
                        case .permissions: PermissionsPage()
                        case .developer: DeveloperPage()
                        case .about: AboutPage()
                        }
                    }
                    .padding(.horizontal, Self.pagePadding)
                    .padding(.top, 36)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if welcome { footer }
            }
        }
        .frame(width: Self.width(for: page, vm: vm), height: Self.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: .showSettingsPage)) { n in
            if let p = n.object as? SettingsPage { page = p }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                NotchLogo(size: 26)
                Text("Notchy").font(.system(size: 15, weight: .bold))
            }
            .padding(.bottom, 18)
            .padding(.leading, 6)
            ForEach(SettingsPage.allCases) { p in
                Button { page = p } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol).frame(width: 18)
                        Text(p.title)
                        Spacer()
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(page == p ? Color.accentColor.opacity(0.18) : .clear))
                    .foregroundStyle(page == p ? Color.accentColor : .primary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 6)
        }
        .padding(.horizontal, 12)
        .padding(.top, 44)
        .padding(.bottom, 16)
        .frame(width: Self.sidebarWidth)
        .background(.ultraThinMaterial)
    }

    private var welcomeBanner: some View {
        HStack(spacing: 16) {
            NotchLogo(size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Notchy").font(.system(size: 20, weight: .bold))
                Text(vm.hasDynamicIsland
                     ? "Push the pointer to the very top center of the screen to open Notchy, even during a Live Activity. You can come back here from ⚙︎ → Settings."
                     : "Pick what your notch shows. Hover over the notch any time to open it. You can come back here from ⚙︎ → Settings.")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [.cyan.opacity(0.18), .purple.opacity(0.18), .pink.opacity(0.14)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
    }

    private var footer: some View {
        HStack {
            Text("\(vm.tabs.count) tab\(vm.tabs.count == 1 ? "" : "s") selected").font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            if page != .permissions {
                Button("Next: Permissions") { page = .permissions }
            }
            Button("Done") { close() }
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .background(.bar)
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 22, weight: .bold))
            Text(subtitle).font(.system(size: 12.5)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Tabs

private struct TabsPage: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Your tabs",
                       subtitle: vm.minimal.size.isMinimal
                           ? "These are the tabs of the Large notch. Drag to change their order: Medium and Small follow it too."
                           : "Turn on the tabs you want in the expanded notch, and drag to change their order.")
            if vm.minimal.size.isMinimal { sizeNote }
            preview
            List {
                ForEach(vm.tabOrder) { t in row(t) }
                    .onMove { vm.moveTabs(from: $0, to: $1) }
            }
            .listStyle(.inset)
            .scrollDisabled(true)
            .frame(height: CGFloat(vm.tabOrder.count) * 52 + 12)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack {
                Spacer()
                Button("Reset to defaults") { vm.resetTabs() }.controlSize(.small)
            }
        }
    }

    /// At Medium and Small the tab switches here don't change what's showing, so say where the ones that do are.
    private var sizeNote: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
            Text("You're using the \(vm.minimal.size.title) notch. Choose its tabs in Settings → Notch size.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Go to Notch size") {
                NotificationCenter.default.post(name: .showSettingsPage, object: SettingsPage.size)
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    /// Miniature of the expanded notch header.
    private var preview: some View {
        HStack(spacing: 4) {
            ForEach(vm.largeNotchTabs) { t in
                Image(systemName: t.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 28, height: 22)
                    .background(Capsule().fill(t == vm.largeNotchTabs.first ? Color.white.opacity(0.18) : .clear))
                    .foregroundStyle(t == vm.largeNotchTabs.first ? .white : .white.opacity(0.55))
            }
        }
        .padding(.horizontal, 14).frame(height: 38)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16).fill(.black))
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: vm.largeNotchTabs)
    }

    private func row(_ t: NotchTab) -> some View {
        let on = vm.enabledTabs.contains(t)
        return HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            Image(systemName: t.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.tint.gradient))
                .opacity(on ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 1) {
                Text(t.title).font(.system(size: 13, weight: .semibold))
                Text(t.blurb).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { on }, set: { vm.setLargeTab(t, enabled: $0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(on && vm.largeNotchTabs.count == 1)
        }
        .frame(height: 44)
    }
}

// MARK: - Features

private struct FeaturesPage: View {
    @EnvironmentObject var vm: NotchViewModel
    /// Rows the weather location settings add (city, search results); the form below doesn't scroll on its own.
    @State private var weatherRows = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Features", subtitle: "Fine-tune how the island behaves.")
            Form {
                Section("Notch") {
                    if #available(macOS 27, *), vm.battery.hasBattery {
                        Picker("Dynamic Island", selection: $vm.islandMode) {
                            Text("Automatic").tag(DynamicIsland.Mode.auto)
                            Text("On").tag(DynamicIsland.Mode.on)
                            Text("Off").tag(DynamicIsland.Mode.off)
                        }
                    }
                    if vm.hasDynamicIsland {
                        Toggle(isOn: $vm.showIslandButton) {
                            Text("Show Notchy in the menu bar")
                            Text("Tap the laptop icon to open or close Notchy. You can also push the pointer to the very top center.")
                        }
                    } else if vm.hasNotch {
                        Toggle("Show logo next to the notch when idle", isOn: Binding(get: { vm.showIdleBadge }, set: { vm.setShowIdleBadge($0) }))
                    } else {
                        Toggle("Always show a small Notchy logo to click", isOn: Binding(get: { vm.showIdleLogoNoNotch }, set: { vm.setShowIdleLogoNoNotch($0) }))
                        Toggle("Show music & timer in the menu bar", isOn: Binding(get: { vm.showMenuBarActivities }, set: { vm.setShowMenuBarActivities($0) }))
                    }
                    IslandLookPicker()
                    TabStylePicker()
                    Toggle("Show the current lyric under the notch", isOn: Binding(get: { vm.lyricsInNotch }, set: { vm.setLyricsInNotch($0) }))
                    // Beside Apple's Dynamic Island agents are always small (see `agentsKeptSmall`), so there's nothing to choose.
                    if vm.isTabEnabled(.agents) && !vm.hasDynamicIsland {
                        Toggle(isOn: Binding(get: { vm.agentsCompact }, set: { vm.setAgentsCompact($0) })) {
                            Text("Keep agents small while they work")
                            Text("Agents at work show as a small dot beside the notch. When one needs you, the notch drops down for a moment.")
                        }
                    }
                    Toggle("Drop actions when dragging files onto the notch", isOn: Binding(get: { vm.dropActionsEnabled }, set: { vm.setDropActions($0) }))
                    Toggle("Launch at login", isOn: Binding(get: { vm.launchAtLogin }, set: { _ in vm.toggleLaunchAtLogin() }))
                        // Coming back from Login Items: show the new status (the switch and hint read it when drawn).
                        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                            vm.objectWillChange.send()
                        }
                    if let hint = vm.launchAtLoginHint {
                        HStack {
                            Text(hint).font(.system(size: 11.5)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }.controlSize(.small)
                        }
                    }
                }
                Section {
                    Text("Swipe sideways with two fingers over the open island to switch tabs. Scrolling up and down still scrolls inside the tab.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                } header: { Text("Trackpad") }
                Section {
                    if vm.hasDynamicIsland {
                        Text("Your Mac's Dynamic Island shows volume and brightness, so Notchy leaves them to it.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        Toggle("Replace Apple's volume & brightness pop-up", isOn: Binding(get: { vm.replaceSystemHUD }, set: { vm.setReplaceSystemHUD($0) }))
                    }
                    if vm.usesHUDReplacement && !vm.keyTapActive {
                        Label { Text("Needs Accessibility permission") } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                            .font(.system(size: 12))
                        Button("Allow Accessibility…") { vm.openAccessibilitySettings() }
                    }
                } header: { Text("Volume & brightness") }
                if BatteryReminderState.isSettingVisible(hasBattery: vm.battery.hasBattery) {
                    Section("Battery") {
                        Toggle(isOn: Binding(get: { vm.batteryRemindersEnabled }, set: { vm.setBatteryReminders($0) })) {
                            Text("Battery reminders")
                            Text("When you're not plugged in, the notch reminds you at 20% and 10%. Click the reminder to turn on Low Power Mode; your Mac asks for your password first.")
                        }
                    }
                }
                Section("Notifications") {
                    Toggle("Pop up new notifications in the notch", isOn: Binding(get: { vm.notifications.enabled }, set: { vm.notifications.setEnabled($0) }))
                    if !vm.notifications.hasAccess {
                        Button("Grant Full Disk Access…") { vm.notifications.openFullDiskAccessSettings() }
                    }
                    if !vm.notifications.mutedApps.isEmpty {
                        Button("Unmute \(vm.notifications.mutedApps.count) muted app\(vm.notifications.mutedApps.count == 1 ? "" : "s")") { vm.notifications.unmuteAll() }
                    }
                }
                if vm.isTabEnabled(.home) {
                    Section("Home") {
                        HomeShortcutPicker()
                    }
                }
                Section("Weather") {
                    Picker("Units", selection: Binding(get: { vm.weather.useFahrenheit }, set: { vm.weather.setFahrenheit($0) })) {
                        Text("°F").tag(true)
                        Text("°C").tag(false)
                    }
                    .pickerStyle(.segmented)
                    WeatherLocationSettings(weather: vm.weather, rows: $weatherRows)
                }
                SportsSettingsSection(sports: vm.sports)
                Section("Pomodoro") {
                    Stepper("Focus: \(vm.timer.focusMinutes) min", value: Binding(get: { vm.timer.focusMinutes }, set: { vm.timer.focusMinutes = $0 }), in: PomodoroSetting.focus.range, step: PomodoroSetting.focus.step)
                    Stepper("Short break: \(vm.timer.shortBreakMinutes) min", value: Binding(get: { vm.timer.shortBreakMinutes }, set: { vm.timer.shortBreakMinutes = $0 }), in: PomodoroSetting.shortBreak.range, step: PomodoroSetting.shortBreak.step)
                    Stepper("Long break: \(vm.timer.longBreakMinutes) min", value: Binding(get: { vm.timer.longBreakMinutes }, set: { vm.timer.longBreakMinutes = $0 }), in: PomodoroSetting.longBreak.range, step: PomodoroSetting.longBreak.step)
                    Stepper("Long break every \(vm.timer.cyclesBeforeLongBreak) sessions", value: Binding(get: { vm.timer.cyclesBeforeLongBreak }, set: { vm.timer.cyclesBeforeLongBreak = $0 }), in: PomodoroSetting.cycles.range, step: PomodoroSetting.cycles.step)
                }
                Section("Screen Time") {
                    Button("Reset Screen Time history") { vm.screenTime.reset() }
                        .disabled(!vm.isTabEnabled(.screenTime))
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(minHeight: 1430 + CGFloat(weatherRows) * 38 + (vm.isTabEnabled(.home) ? 96 : 0) // (1430 includes the Sports section and the tab buttons row)
                   + (BatteryReminderState.isSettingVisible(hasBattery: vm.battery.hasBattery) ? 96 : 0))
            .padding(.horizontal, -20)
        }
    }

}

/// Settings → Features → Weather: where the forecast is for. "Automatic" uses the Mac's location; "Choose a city" shows
/// a search box (results come from Open-Meteo's free geocoding service; only the typed city name is sent).
struct WeatherLocationSettings: View {
    @ObservedObject var weather: WeatherService
    @Binding var rows: Int
    @State private var choosing = false
    @State private var query = ""
    @State private var search = CitySearch()
    @State private var showPicker = false

    /// What the segmented control shows: a chosen city, or the user just switched to "Choose a city".
    private var usesCity: Bool { weather.manualPlace != nil || choosing }

    var body: some View {
        Group { content }
            .onAppear { rows = extraRows; openPickerIfRequested() }
            .onChange(of: extraRows) { _, n in rows = n }
            .onChange(of: weather.cityPickerRequested) { _, _ in openPickerIfRequested() }
            .sheet(isPresented: $showPicker) { CityPickerSheet(weather: weather, done: { showPicker = false }) }
    }

    /// The Weather tab's "Choose a city" (its location can't be had): the city search opens at once, instead of
    /// leaving someone to find the Weather section at the bottom of this page.
    private func openPickerIfRequested() {
        guard weather.cityPickerRequested else { return }
        weather.cityPickerRequested = false
        showPicker = true
    }

    @ViewBuilder private var content: some View {
        Picker("Location", selection: Binding(get: { usesCity }, set: setUsesCity)) {
            Text("Automatic").tag(false)
            Text("Choose a city").tag(true)
        }
        .pickerStyle(.segmented)
        if usesCity {
            if let p = weather.manualPlace {
                LabeledContent("City") { Text(p.detail.isEmpty ? p.name : "\(p.name), \(p.detail)").lineLimit(1) }
            }
            LabeledContent(weather.manualPlace == nil ? "Find a city" : "Change city") {
                HStack(spacing: 6) {
                    TextField("City", text: $query, prompt: Text("City name"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .frame(width: 180)
                        .onSubmit(runSearch)
                    Button(search.searching ? "Searching…" : "Search", action: runSearch)
                        .disabled(Self.trimmed(query).isEmpty)
                }
            }
            ForEach(search.results) { place in
                Button {
                    weather.setPlace(place)
                    search.clear()
                    query = ""
                } label: {
                    HStack {
                        Text(place.name)
                        Text(place.detail).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if search.noResults {
                Text("No cities found. Check the spelling, or try a nearby larger city.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else if weather.locationStatus == .denied || weather.locationStatus == .restricted {
            Text("Notchy can't see your location. Turn it on in System Settings → Privacy & Security → Location Services, or choose a city.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Rows shown below the Location picker.
    static func extraRows(usesCity: Bool, hasCity: Bool, results: Int, noResults: Bool, locationDenied: Bool) -> Int {
        guard usesCity else { return locationDenied ? 1 : 0 }
        return (hasCity ? 2 : 1) + results + (noResults ? 1 : 0)
    }

    private var extraRows: Int {
        Self.extraRows(usesCity: usesCity, hasCity: weather.manualPlace != nil, results: search.results.count, noResults: search.noResults,
                       locationDenied: weather.locationStatus == .denied || weather.locationStatus == .restricted)
    }

    private func setUsesCity(_ city: Bool) {
        choosing = city
        if !city {
            query = ""
            search.clear() // a search still on its way is ignored when it lands
            if weather.manualPlace != nil { weather.setPlace(nil) } // back to the Mac's location
        }
    }

    static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func runSearch() {
        guard let (id, q) = search.submit(query) else { return }
        weather.search(q) { places in search.finish(id, places: places) }
    }
}

/// Choose the forecast's city: a search box, its results, and Cancel. Opened by the Weather tab's "Choose a city" when
/// the Mac's location can't be had (denied, or macOS can't find it), so the weather still works.
struct CityPickerSheet: View {
    @ObservedObject var weather: WeatherService
    let done: () -> Void
    @State private var query = ""
    @State private var search = CitySearch()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a city").font(.title3.weight(.semibold))
            Text("The forecast is for this city until you switch back to Automatic in Settings → Features → Weather.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                TextField("City", text: $query, prompt: Text("City name"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(runSearch)
                Button(search.searching ? "Searching…" : "Search", action: runSearch)
                    .disabled(WeatherLocationSettings.trimmed(query).isEmpty)
            }
            ForEach(search.results) { place in
                Button {
                    weather.setPlace(place)
                    done()
                } label: {
                    HStack {
                        Text(place.name)
                        Text(place.detail).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if search.noResults {
                Text("No cities found. Check the spelling, or try a nearby larger city.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { focused = true }
    }

    private func runSearch() {
        guard let (id, q) = search.submit(query) else { return }
        weather.search(q) { places in search.finish(id, places: places) }
    }
}

/// The city search's state: only the latest search may show its results, and clearing (choosing a city, switching to
/// Automatic) drops any search still on its way.
struct CitySearch {
    private(set) var results: [WeatherService.Place] = []
    private(set) var searching = false
    private(set) var noResults = false
    private var latest = 0

    /// Starts a search for `query` (trimmed, at most 100 characters). Returns its id and the text to look up, or nil for
    /// a blank query. A newer search always replaces one in progress.
    mutating func submit(_ query: String) -> (Int, String)? {
        let q = WeatherLocationSettings.trimmed(query)
        guard !q.isEmpty else { return nil }
        latest += 1
        searching = true
        noResults = false
        return (latest, String(q.prefix(100)))
    }

    /// A search came back. Ignored unless it's the latest one.
    mutating func finish(_ id: Int, places: [WeatherService.Place]) {
        guard id == latest else { return }
        results = places
        noResults = places.isEmpty
        searching = false
    }

    mutating func clear() {
        latest += 1
        results = []
        noResults = false
        searching = false
    }
}

/// Settings → Features → Notch → Look.
private struct IslandLookPicker: View {
    @EnvironmentObject var vm: NotchViewModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let available = IslandLook.glassAvailable
        Picker(selection: Binding(get: { vm.islandLook }, set: { vm.setIslandLook($0) })) {
            ForEach(IslandLook.allCases) { look in
                Text(look.title).tag(look)
            }
        } label: {
            Text("Look")
            Text("Black matches the camera notch. Liquid Glass lets your wallpaper show through the open notch and pop-ups; the strip around the camera stays black.")
        }
        .disabled(!available)
        if vm.islandLook == .glass || !available,
           let note = IslandLook.unavailableNote(glassAvailable: available, reduceTransparency: reduceTransparency) {
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Settings → Features → Notch → Tab buttons.
private struct TabStylePicker: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        Picker(selection: Binding(get: { vm.tabStyle }, set: { vm.setTabStyle($0) })) {
            ForEach(TabStyle.allCases) { style in
                Text(style.title).tag(style)
            }
        } label: {
            Text("Tab buttons")
            Text("Automatic uses Large on a MacBook Pro with a Dynamic Island and Standard on other Macs. Large buttons are easier to see and click; slide across them and lift on the one you want.")
        }
        if let note = MinimalConfig.tabButtonsNote(size: vm.minimal.size, hasDynamicIsland: vm.hasDynamicIsland) {
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Settings → Features → Home → Shortcut button.
private struct HomeShortcutPicker: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        Picker("Shortcut button", selection: Binding(get: { vm.homeShortcut }, set: { vm.setHomeShortcut($0) })) {
            ForEach(HomeShortcut.allCases) { s in
                Text(s.menuTitle).tag(s)
            }
        }
        Text(help).font(.caption).foregroundStyle(.secondary)
    }

    private var help: String {
        let s = vm.homeShortcut
        if s == .off { return "The Home tab won't show a shortcut button." }
        if let tab = s.tab, !vm.isTabEnabled(tab) {
            return MinimalConfig.turnOnTabHelp(tab: tab, size: vm.minimal.size)
        }
        return "A one-click button on the Home tab, next to the quick toggles."
    }
}

// MARK: - Connections

private struct ConnectionsPage: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        ConnectionsContent(calendar: vm.calendar, shelf: vm.shelf, files: vm.files, toggles: vm.toggles, music: vm.music,
                           agents: vm.agents, claude: vm.assistant, google: vm.google, voice: vm.voice, brief: vm.brief, agentsTabOn: vm.isTabEnabled(.agents),
                           claudeTabOn: vm.isTabEnabled(.claude), enableAssistantTab: { vm.setTab(.claude, enabled: true) }) {
            vm.setTab(.agents, enabled: true)
        }
    }
}

private struct ConnectionsContent: View {
    @ObservedObject var calendar: CalendarService
    @ObservedObject var shelf: AppShelf
    @ObservedObject var files: FileShelf
    @ObservedObject var toggles: SystemToggles
    @ObservedObject var music: MusicController
    @ObservedObject var agents: AgentsService
    @ObservedObject var claude: AssistantService
    let google: GoogleTasksSync
    let voice: VoiceService
    let brief: BriefService
    let agentsTabOn: Bool
    let claudeTabOn: Bool
    let enableAssistantTab: () -> Void
    let enableAgentsTab: () -> Void
    @State private var keyDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Connections", subtitle: "Accounts, apps and services Notchy works with.")
                .onAppear { claude.refreshAvailability(recheckClaudeCode: true) }

            group("AI", symbol: "sparkle", tint: .claude) {
                claudeSection
            }

            group("AI actions, voice & daily brief", symbol: "wand.and.stars", tint: .indigo) {
                AIExtrasSection(voice: voice, brief: brief)
            }

            // Hidden unless this build has a Google client ID (see CONTRIBUTING.md → Google Tasks).
            if google.isAvailable {
                group("Google Tasks", symbol: "checklist", tint: .green) {
                    GoogleTasksSection(google: google)
                }
            }

            group("T3 Code agents", symbol: "sparkles", tint: .purple) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("T3 Code").font(.system(size: 13, weight: .semibold))
                        Text(agents.isInstalled
                             ? "See your agents in the notch, prompt them, and get a live activity while they work"
                             : "Install T3 Code and open it once to connect it")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if agents.isInstalled {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12, weight: .medium))
                        Button("Open T3 Code") { agents.openInT3(nil) }
                    } else {
                        Link("Get T3 Code", destination: URL(string: "https://t3.codes")!).font(.system(size: 12))
                    }
                }
                if agents.isInstalled {
                    if !agentsTabOn {
                        Divider()
                        HStack {
                            Text("The Agents tab is off.").font(.system(size: 12)).foregroundStyle(.secondary)
                            Spacer()
                            Button("Turn on the Agents tab", action: enableAgentsTab)
                        }
                    }
                    Divider()
                    Text("Projects").font(.system(size: 12, weight: .semibold))
                    if agents.projects.isEmpty {
                        Text(agentsTabOn ? "No projects found yet." : "Turn on the Agents tab to load your projects.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    ForEach(agents.projects) { p in
                        HStack {
                            Image(systemName: "folder.fill").foregroundStyle(.purple)
                            Text(p.title).font(.system(size: 12))
                            Text(p.path).font(.system(size: 10.5)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if agents.extraFolders.contains(p.path) {
                                Button("Remove") { agents.removeFolder(p.path) }.controlSize(.small)
                            }
                        }
                    }
                    HStack {
                        Text("Projects from T3 Code show up automatically. Add a folder if one is missing.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                        Button("Add folder…") { agents.addFolder() }.controlSize(.small)
                    }
                    Divider()
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Answer approvals and questions in the notch").font(.system(size: 12, weight: .semibold))
                            Text(agents.remoteConnected
                                 ? "Notchy is connected to T3 Code. Its access key stays in your keychain on this Mac. Click Disconnect to remove it."
                                 : "The first time you approve or answer from the notch, T3 Code gives Notchy an access key. It stays on your Mac, and you can remove it here.")
                                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if agents.remoteConnected {
                            Button("Disconnect") { agents.disconnectRemote() }.controlSize(.small)
                        }
                    }
                    .onAppear { agents.refreshRemoteConnected() } // a Keychain read, done off the main thread
                }
            }

            group("Calendar accounts", symbol: "calendar", tint: .red) {
                calendarAccountRow("Google Calendar", connected: calendar.hasGoogle,
                                   connect: "Connect Google…",
                                   hint: "Add your Google account to your Mac to see its calendars in Notchy")
                Divider()
                calendarAccountRow("Microsoft Outlook", connected: calendar.hasMicrosoft,
                                   connect: "Connect Microsoft…",
                                   hint: "In Internet Accounts, choose Microsoft Exchange and sign in with your Outlook, work or school email. Work or school accounts may need your IT team to allow it.")
                Divider()
                HStack {
                    Text("iCloud and others work the same way.").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Manage accounts…") { calendar.openInternetAccounts() }.controlSize(.small)
                }
                if !calendar.authorized {
                    Divider()
                    HStack {
                        Label("Notchy doesn't have calendar access yet", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12)).foregroundStyle(.orange)
                        Spacer()
                        Button(calendar.denied ? "Open System Settings" : "Allow access") { calendar.requestAccess() }
                    }
                } else if !calendar.calendars.isEmpty {
                    Divider()
                    Text("Calendars shown in Notchy").font(.system(size: 12, weight: .semibold))
                    let groups = Dictionary(grouping: calendar.calendars, by: \.source)
                    ForEach(groups.keys.sorted(), id: \.self) { source in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(source.uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                            ForEach(groups[source] ?? []) { c in
                                Toggle(isOn: Binding(get: { !calendar.excluded.contains(c.id) },
                                                     set: { calendar.setCalendar(c.id, included: $0) })) {
                                    HStack(spacing: 6) {
                                        Circle().fill(Color(nsColor: c.color ?? .systemBlue)).frame(width: 8, height: 8)
                                        Text(c.title).font(.system(size: 12))
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
            }

            group("Music", symbol: "music.note", tint: .pink) {
                ForEach(PlayerApp.allCases) { p in
                    HStack {
                        Text(p == .spotify ? "Spotify" : "Apple Music").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        // The demo shows both as ready: it never looks up which apps this Mac has.
                        if !isDemoMode && p.appURL == nil {
                            Text("Not installed").font(.system(size: 11)).foregroundStyle(.secondary)
                            if p == .spotify {
                                Link("Get Spotify", destination: URL(string: "https://www.spotify.com/download/mac/")!).font(.system(size: 12))
                            }
                        } else {
                            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12, weight: .medium))
                            Button("Open") { music.launch(p) }.controlSize(.small)
                        }
                    }
                }
                Text("macOS asks once to let Notchy control each app. Lyrics come from LRCLIB.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }

            group("Keep Awake", symbol: "cup.and.saucer.fill", tint: .brown) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Amphetamine").font(.system(size: 13, weight: .semibold))
                        Text(toggles.usesAmphetamine ? "The coffee button starts and stops Amphetamine sessions (right-click it for durations)"
                             : "Not installed. Notchy uses its own keep-awake instead")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if toggles.usesAmphetamine {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12, weight: .medium))
                    } else {
                        Link("Get Amphetamine", destination: URL(string: "https://apps.apple.com/app/amphetamine/id937984704")!).font(.system(size: 12))
                    }
                }
            }

            group("App shelf", symbol: "square.grid.3x3.fill", tint: .blue) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.apps) { app in
                            VStack(spacing: 4) {
                                Image(nsImage: app.icon).resizable().frame(width: 36, height: 36)
                                    .overlay(alignment: .topTrailing) {
                                        Button { shelf.remove(app) } label: {
                                            Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .gray)
                                        }
                                        .buttonStyle(.plain)
                                        .offset(x: 5, y: -5)
                                        .help("Remove \(app.name)")
                                    }
                                Text(app.name).font(.system(size: 10)).lineLimit(1).frame(width: 56)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                HStack {
                    Button("Add apps…") { shelf.addApps() }
                    Button("Reset to defaults") { shelf.reset() }
                    Spacer()
                }
            }

            group("File shelf", symbol: "tray.full.fill", tint: .indigo) {
                HStack {
                    Text(files.items.isEmpty ? "Empty. Drag files onto the notch to keep them here"
                         : "\(files.items.count) item\(files.items.count == 1 ? "" : "s") on the shelf")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear shelf") { files.clear() }.disabled(files.items.isEmpty)
                }
            }
        }
    }

    @ViewBuilder private var claudeSection: some View {
        Picker("Answer with", selection: $claude.choice) {
            ForEach(EngineChoice.allCases) { Text($0.title).tag($0) }
        }
        .frame(maxWidth: 360)
        Text("Automatic answers quick questions on your Mac for free, and sends bigger questions to Claude (Claude Code first, then T3 Code, then the API). Files go to T3 Code or the API when you have one; otherwise Apple's model can read short text files. Claude Code can't open files.")
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

        Divider()
        engineRow(.onDevice, detail: "Apple's built-in model. Free, private, works offline; best for short questions and short text files.")
        if !claude.available.contains(.onDevice) {
            Button("Open Apple Intelligence settings…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!)
            }
            .controlSize(.small)
        }

        Divider()
        engineRow(.claudeCode, detail: "Uses the account you signed in to Claude Code with (usually your Claude plan) on this Mac. Best for quick questions: it can't open files, and it never asks you to sign in here.")
        if claude.claudeCodeStatus.path != nil || !claude.claudeCodeEnabled {
            Toggle("Use Claude Code for Claude questions", isOn: $claude.claudeCodeEnabled)
                .font(.system(size: 12))
        } else {
            Link("Get Claude Code", destination: URL(string: "https://claude.com/product/claude-code")!).font(.system(size: 12))
        }

        Divider()
        engineRow(.claudeT3, detail: "Uses your Claude plan through T3 Code: each chat is a thread in a \"Notchy\" project in T3 Code, so it shows up there too. No API credits needed.")
        if claude.available.contains(.claudeT3) {
            Picker("Model", selection: $claude.t3Model) {
                ForEach(ClaudeModel.allCases) { Text($0.title).tag($0) }
            }
            .frame(maxWidth: 320)
        } else {
            Link("Get T3 Code", destination: URL(string: "https://t3.codes")!).font(.system(size: 12))
        }

        Divider()
        engineRow(.claudeAPI, detail: "For people with an Anthropic API key (pay per use, billed by Anthropic). Adds web search with sources.")
        DisclosureGroup("API key and options") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    SecureField(claude.hasSavedKey ? "Replace your saved API key (sk-ant-…)" : "Paste your API key (sk-ant-…)", text: $keyDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { claude.saveKey(keyDraft); keyDraft = "" }
                    Button("Save") { claude.saveKey(keyDraft); keyDraft = "" }
                        .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    if claude.hasSavedKey { Button("Remove") { claude.removeKey() } }
                }
                HStack(spacing: 10) {
                    Link("Get an API key", destination: URL(string: "https://platform.claude.com/settings/keys")!).font(.system(size: 12))
                    Text("Saved in your keychain, on this Mac only.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if claude.available.contains(.claudeAPI) { Button("Test") { claude.testConnection() }.controlSize(.small) }
                }
                if let r = claude.testResult {
                    Label(r.message, systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5)).foregroundStyle(r.ok ? Color.green : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Picker("Model", selection: $claude.model) {
                    ForEach(ClaudeModel.allCases) { Text($0.title).tag($0) }
                }
                .frame(maxWidth: 320)
                Picker("Answers", selection: $claude.effort) {
                    ForEach(ClaudeEffort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                Toggle("Search the web for current answers ($10 per 1,000 searches)", isOn: $claude.webSearch)
            }
            .padding(.top, 6)
        }
        .font(.system(size: 12))

        if !claudeTabOn {
            Divider()
            HStack {
                Text("The AI tab is off.").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("Turn on the AI tab", action: enableAssistantTab)
            }
        }
        Divider()
        HStack {
            Label("On-device answers never leave your Mac. With Claude, what you type in the AI tab, the files you drop on Ask AI and anything it looks up on your Mac to answer (like your to-dos or calendar) are sent to Anthropic.",
                  systemImage: "lock.fill")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Refresh") { claude.retryClaudeCode() }.controlSize(.small)
        }
    }

    private func engineRow(_ kind: ChatEngineKind, detail: String) -> some View {
        let on = claude.available.contains(kind)
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Label(claude.statusNotes[kind] ?? (on ? "Ready" : "Not set up"),
                  systemImage: on ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(on ? Color.green : .secondary)
                .multilineTextAlignment(.trailing).frame(maxWidth: 230, alignment: .trailing)
        }
    }

    /// One calendar account row (Google, Microsoft): connected state and a button that opens Internet Accounts.
    private func calendarAccountRow(_ name: String, connected: Bool, connect: String, hint: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13, weight: .semibold))
                Text(connected ? "Connected through your Mac's Internet Accounts" : hint)
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if connected {
                Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12, weight: .medium))
            }
            Button(connected ? "Add another…" : connect) { calendar.openInternetAccounts() }
        }
    }

    private func group<Content: View>(_ title: String, symbol: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.gradient))
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        }
    }
}

// MARK: - Permissions

private struct PermissionsPage: View {
    @EnvironmentObject var vm: NotchViewModel
    @State private var requesting = false

    private var voiceOn: Bool {
        VoiceService.needsPermissions(aiTabOn: vm.isTabEnabled(.claude), hotkey: vm.voice.hotkey, hasMicrophone: vm.voice.hasMicrophone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Permissions",
                       subtitle: Permissions.pageSubtitle)
            allowAllCard
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                VStack(spacing: 10) {
                    row("Calendar", symbol: "calendar", tint: .red, needed: vm.isTabEnabled(.calendar) || vm.isTabEnabled(.home) || vm.isTabEnabled(.claude),
                        purpose: "Your meetings (including Google and Outlook calendars), the daily brief, and events the AI adds", state: calendarState) {
                        vm.calendar.requestAccess()
                    }
                    row("Microphone", symbol: "mic.fill", tint: .pink, needed: voiceOn,
                        purpose: "Voice: only while you hold the talk key", state: perm(Permissions.microphone)) {
                        if Permissions.microphone == .denied { open("Privacy_Microphone") } else { AVCaptureDevice.requestAccess(for: .audio) { _ in } }
                    }
                    row("Speech Recognition", symbol: "waveform", tint: .pink, needed: voiceOn,
                        purpose: "Turns what you say into text, on your Mac", state: perm(Permissions.speech)) {
                        if Permissions.speech == .denied { open("Privacy_SpeechRecognition") } else { SFSpeechRecognizer.requestAuthorization { _ in } }
                    }
                    row("Location", symbol: "location.fill", tint: .blue, needed: Permissions.needsLocation(vm),
                        purpose: Permissions.locationPurpose, state: locationState) {
                        if vm.weather.locationStatus == .notDetermined {
                            vm.weather.start(polls: vm.featureServices.weather == .always)
                            vm.weather.requestLocation()
                        } else {
                            open("Privacy_LocationServices")
                        }
                    }
                    row("Bluetooth", symbol: "headphones", tint: .blue, needed: vm.needsBluetooth,
                        purpose: "Lists your devices and their battery levels, and tells you when one connects", state: bluetoothState) {
                        if CBManager.authorization == .notDetermined { vm.bluetooth.requestAccess() } else { open("Privacy_Bluetooth") }
                    }
                    row("Accessibility", symbol: "accessibility", tint: .purple, needed: vm.usesHUDReplacement || voiceOn,
                        purpose: "The hold-to-talk key, and replacing Apple's volume & brightness pop-up", state: AXIsProcessTrusted() ? .granted : .missing) {
                        vm.openAccessibilitySettings()
                    }
                    row("Full Disk Access", symbol: "externaldrive.fill", tint: .gray,
                        needed: vm.notifications.enabled || vm.isTabEnabled(.notifications),
                        purpose: "Notification previews and history (read-only)",
                        state: vm.notifications.hasAccess ? .granted : .missing) {
                        vm.notifications.openFullDiskAccessSettings()
                    }
                    row("Automation", symbol: "gearshape.2.fill", tint: .orange, needed: true,
                        purpose: "Controls Spotify, Music, Dark Mode and Amphetamine (Music and Spotify are asked when they're open)",
                        state: perm(Permissions.automationState)) {
                        if Permissions.automationState == .denied { open("Privacy_Automation") } else { requestAll() }
                    }
                }
            }
            Text("For Full Disk Access and Accessibility, click the button, then turn on Notchy in the list (use + to add it if it's missing).")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    enum PermState { case granted, missing, denied, info }

    private func perm(_ s: Permissions.State) -> PermState {
        switch s {
        case .granted, .notApplicable: .granted
        case .missing: .missing
        case .denied: .denied
        }
    }

    /// One button for everything the user's features need.
    private var allowAllCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.shield.fill").font(.system(size: 22)).foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Allow everything your notch needs").font(.system(size: 13, weight: .semibold))
                Text(Permissions.allowAllNote)
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if requesting { ProgressView().controlSize(.small) }
            Button("Allow all") { requestAll() }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(requesting)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.green.opacity(0.08)))
    }

    private func requestAll() {
        requesting = true
        AppFocus.shared.activate()
        Permissions.requestAll(vm: vm) { requesting = false }
    }

    private var calendarState: PermState { perm(Permissions.calendar) }

    private var locationState: PermState {
        if vm.weather.manualPlace != nil { return .granted }
        switch vm.weather.locationStatus {
        case .notDetermined: return .missing
        case .denied, .restricted: return .denied
        default: return .granted
        }
    }

    private var bluetoothState: PermState {
        switch CBManager.authorization {
        case .allowedAlways: .granted
        case .denied, .restricted: .denied
        default: .missing
        }
    }

    private func open(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// `state` is only read outside the demo, which shows every permission as allowed (and reads none of the Mac's).
    private func row(_ title: String, symbol: String, tint: Color, needed: Bool, purpose: String, state realState: @autoclosure () -> PermState,
                     action: @escaping () -> Void) -> some View {
        let state = isDemoMode ? .granted : realState()
        return HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if !needed && state != .granted {
                        Text("Not needed").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(.quaternary))
                    }
                }
                Text(purpose).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            switch state {
            case .granted:
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12, weight: .medium))
            case .info:
                EmptyView()
            case .missing, .denied:
                Button(state == .denied ? "Open System Settings" : "Allow", action: action).controlSize(.regular)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .opacity(needed || state == .granted ? 1 : 0.65)
    }
}

// MARK: - Performance

private struct PerformanceSection: View {
    @ObservedObject var efficiency: Efficiency
    @EnvironmentObject var vm: NotchViewModel
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 20))
                    .foregroundStyle(efficiency.cpuPercent > Efficiency.cpuLimit ? .orange : .green).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(efficiency.cpuHistory.isEmpty ? "Measuring CPU use…" : "Notchy is using \(String(format: "%.1f", efficiency.cpuPercent))% CPU")
                        .font(.system(size: 13, weight: .semibold))
                    Text(efficiency.isActive ? "Efficiency mode is on: background work runs at half speed."
                         : "Averaged over the last 30 seconds. Notchy slows itself down automatically if this goes above \(Int(Efficiency.cpuLimit))%.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            Picker("Efficiency mode", selection: $efficiency.mode) {
                ForEach(Efficiency.Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .font(.system(size: 12))
            HStack {
                Text("Automatic turns it on in Low Power Mode or if Notchy ever uses too much CPU.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(copied ? "Copied" : "Copy diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(efficiency.diagnostics(vm: vm), forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                }
                .help("Copies an anonymous report (Mac model, displays, features on, CPU history) to paste into a bug report")
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

// MARK: - Updates

private struct UpdatesSection: View {
    @ObservedObject var updater: UpdateService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 22)).foregroundStyle(tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                actionButton
            }
            if case .downloading(let p) = updater.state {
                ProgressView(value: p).progressViewStyle(.linear)
            }
            if updater.state == .available, let notes = updater.latest?.notes, !notes.isEmpty {
                ScrollView {
                    Text(notes).font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
            Divider()
            Toggle("Check for updates automatically", isOn: $updater.autoCheck).font(.system(size: 12))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
    }

    private var title: String {
        switch updater.state {
        case .available: "Notchy \(updater.latest?.version ?? "") is available"
        case .downloading: "Downloading update…"
        case .installing: "Installing… Notchy will reopen"
        case .checking: "Checking for updates…"
        case .upToDate: updater.needsNewerMacOS == nil ? "You're up to date" : "You have the newest version for this Mac"
        case .failed: "Update problem"
        case .idle: "Notchy \(updater.currentVersion)"
        }
    }

    private var subtitle: String {
        switch updater.state {
        case .failed(let msg): msg
        case .available: "You have \(updater.currentVersion). Updating takes a few seconds and keeps your settings and permissions."
        case .upToDate where updater.needsNewerMacOS != nil:
            "Notchy \(updater.needsNewerMacOS?.version ?? "") needs macOS \(updater.needsNewerMacOS?.minimumOS ?? "") or later. To get it, update macOS in System Settings → General → Software Update."
        default:
            if let d = updater.lastChecked { "Version \(updater.currentVersion) · checked \(d.formatted(.relative(presentation: .named)))" }
            else { "Version \(updater.currentVersion)" }
        }
    }

    private var icon: String {
        switch updater.state {
        case .available, .downloading, .installing: "arrow.down.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        default: "checkmark.seal.fill"
        }
    }

    private var tint: Color {
        switch updater.state {
        case .failed: .orange
        case .available, .downloading, .installing: .blue
        default: .green
        }
    }

    @ViewBuilder private var actionButton: some View {
        switch updater.state {
        case .available:
            HStack {
                Button("Release notes") { updater.openReleasePage() }
                Button("Update now") { updater.installUpdate() }.keyboardShortcut(.defaultAction)
            }
        case .downloading, .installing, .checking:
            ProgressView().controlSize(.small)
        case .failed:
            HStack {
                Button("Download from GitHub") { updater.openReleasePage() }
                Button("Try again") { updater.check(userInitiated: true) }
            }
        default:
            Button("Check now") { updater.check(userInitiated: true) }
        }
    }
}

// MARK: - About

private struct AboutPage: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                NotchLogo(size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Notchy").font(.system(size: 24, weight: .bold))
                    Text("A Dynamic Island for your Mac. Free and open source.").foregroundStyle(.secondary)
                }
            }
            UpdatesSection(updater: vm.updater)
            PerformanceSection(efficiency: Efficiency.shared)
            VStack(alignment: .leading, spacing: 8) {
                Link("Website", destination: URL(string: "https://rishidil.github.io/notchy/")!)
                Link("Source code on GitHub", destination: URL(string: "https://github.com/rishidil/notchy")!)
            }
            Text("Weather by Open-Meteo · Lyrics by LRCLIB · Notification content, screen time and your files never leave your Mac.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
            HStack {
                Button("Show welcome again") {
                    AppDefaults.store.set(false, forKey: "hasCompletedOnboarding")
                }
                Button("Quit Notchy") { NSApp.terminate(nil) }
            }
        }
    }
}

// MARK: - Google Tasks

private struct GoogleTasksSection: View {
    @ObservedObject var google: GoogleTasksSync

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Google Tasks").font(.system(size: 13, weight: .semibold))
                Text("Keep your to-dos in step with Google Tasks, so they're on your phone and in Gmail too.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            switch google.connection {
            case .off:
                Button("Connect…") { google.connect() }
            case .connecting:
                ProgressView().controlSize(.small)
                Button("Cancel") { google.cancelConnect() }
            case .connected:
                Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12, weight: .medium))
            }
        }
        .onAppear { google.refreshLists() }
        if google.connection == .connecting {
            Text("Finish signing in in your browser. Notchy is waiting.").font(.system(size: 11)).foregroundStyle(.secondary)
        }
        if google.isConnected {
            Divider()
            Picker("Sync with", selection: Binding(get: { google.listID ?? "" }, set: { google.selectList($0) })) {
                if google.listID == nil { Text("Choose a list").tag("") }
                ForEach(google.lists) { Text($0.title).tag($0.id) }
            }
            .frame(maxWidth: 360)
            HStack(spacing: 10) {
                Button("Sync now") { google.sync(.manual) }.disabled(google.isSyncing || google.listID == nil)
                if google.isSyncing {
                    ProgressView().controlSize(.small)
                } else if let last = google.lastSynced {
                    Text("Synced \(last.formatted(.relative(presentation: .named)))").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Disconnect") { google.disconnect() }
            }
            Text("Titles, done, due dates and notes sync both ways, and so do deletions. Priorities stay on this Mac. Switching lists adds your to-dos to the new list and brings its tasks in.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if let message = google.message {
            Label(message, systemImage: "exclamationmark.triangle.fill").font(.system(size: 11.5)).foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
        Label("Notchy only sees your tasks, nothing else in your Google account. Your sign-in is kept in your Mac's keychain. Disconnect removes it and tells Google to forget it. Your to-dos stay where they are.",
              systemImage: "lock.fill")
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - AI actions, voice, brief

private struct AIExtrasSection: View {
    @ObservedObject var voice: VoiceService
    @ObservedObject var brief: BriefService
    @AppStorage("aiActions", store: AppDefaults.store) private var actions = true
    @AppStorage("aiAskBeforeActing", store: AppDefaults.store) private var askFirst = false

    var body: some View {
        Toggle("Let the AI act for me", isOn: $actions)
        Text("Set timers and Pomodoros, add or check off to-dos, add calendar events, and switch Dark Mode or Keep Awake when you ask. Every action shows up in the chat with Undo.")
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Toggle("Ask before acting", isOn: $askFirst).disabled(!actions).padding(.leading, 18)
        Text("Shows a Confirm button instead of acting right away.")
            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 18)

        Divider()
        Picker("Talk to the notch", selection: $voice.hotkey) {
            ForEach(VoiceService.Hotkey.allCases) { Text($0.title).tag($0) }
        }
        .frame(maxWidth: 360)
        Text("Hold the key anywhere, speak, and let go to ask. Speech is turned into text on your Mac. Notchy only watches for that key, never your typing, and the microphone is on only while you hold it.")
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if !voice.hasMicrophone {
            Label("This Mac has no microphone. Connect one, or a headset like AirPods, to talk to the notch.",
                  systemImage: "mic.slash.fill")
                .font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        if voice.hotkeyNeedsAccessibility {
            HStack {
                Label("The talk key needs Accessibility permission", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(.orange)
                Spacer()
                Button("Allow…") { MediaKeyTap.requestTrust(); voice.installMonitor() }
            }
        }
        if let note = voice.permissionNote {
            HStack {
                Label(note, systemImage: "mic.slash.fill").font(.system(size: 12)).foregroundStyle(.orange)
                Spacer()
                Button("Open System Settings") { voice.openPrivacySettings() }
            }
        }

        Divider()
        Toggle("Show a daily brief each morning", isOn: $brief.enabled)
        Text("The first time you open the notch after 5am: meetings, weather, to-dos and timers, what your agents did overnight and the notifications you missed. Put together on your Mac.")
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
