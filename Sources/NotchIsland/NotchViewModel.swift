import AppKit
import Combine
import os
import ServiceManagement
import SwiftUI

enum HUDKind: Hashable { case volume, brightness }

/// Short-lived things that pop out of the notch.
enum Transient: Equatable {
    case battery
    case hud(HUDKind)
    case notification(NotificationItem)
    case timerDone
    case device(BluetoothService.Device)
    case toast(symbol: String, text: String, tint: Color)
}

/// What the collapsed island is currently showing.
enum LiveActivity: Equatable {
    case none
    case music
    case battery(level: Int, onAC: Bool)
    case event(minutes: Int)
    case timer
    case timerDone
    case hud(HUDKind)
    case notification(NotificationItem)
    case device(BluetoothService.Device)
    case toast(symbol: String, text: String, tint: Color)
    case agents(running: Int, waiting: Int)
    case claude
    case listening
    case sports(SportsLine)
}

/// The live-score line: "BOS 3 – 2 NYR · 2nd 12:41", the sport's symbol, how many other followed games are live, and
/// the score alone ("3–2") for the one-line activity beside Apple's Dynamic Island.
struct SportsLine: Equatable {
    var symbol: String
    var text: String
    var others = 0
    var score: String?

    /// The score's size beside Apple's island: the same as the other numbers there (Large 11.5 pt, Medium 10.5 pt).
    static func compactFont(medium: Bool) -> CGFloat { medium ? 10.5 : 11.5 }
    /// A three-figure score ("102–98") shrinks to fit the side slot, but never below 9.5 pt.
    static func compactMinimumScale(medium: Bool) -> CGFloat { 9.5 / compactFont(medium: medium) }
    /// Clear room on each side of the score, where the capsule's round end curves in.
    static let compactMargin: CGFloat = 2

    /// Whether the score fits a side slot `slot` points wide once shrunk to 9.5 pt. If not (a three-figure score
    /// beside a short band), it's left out cleanly, never cut off with "…"; the teams and score are one hover away.
    static func scoreFits(_ score: String, slot: CGFloat, medium: Bool) -> Bool {
        let font = NSFont.monospacedDigitSystemFont(ofSize: compactFont(medium: medium), weight: .semibold)
        let width = (score as NSString).size(withAttributes: [.font: font]).width
        return width * compactMinimumScale(medium: medium) <= slot - 2 * compactMargin
    }
}

final class NotchViewModel: ObservableObject {
    @Published private(set) var isExpanded = false
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var tab: NotchTab = .home { didSet { if tab != oldValue { tabDidChange() } } }
    @Published private(set) var transient: Transient? {
        didSet {
            // What a click does belongs to the pop-up showing: once it's gone, a click on the island mustn't still
            // switch to its tab or run its action (it used to open Agents after any agent pop-up had come and gone).
            if transient == nil { tabForTransient = nil; actionForTransient = nil; kindForTransient = nil; agentTargetForTransient = nil; offeredLinkQuestion = nil }
        }
    }
    /// Direction of the latest volume/brightness change (drives the sweep direction) and a counter bumped on every change.
    @Published private(set) var hudUp = true
    @Published private(set) var hudPulse = 0
    private var lastHUDLevels: [HUDKind: Double] = [:]
    @Published private(set) var isDropTargeted = false
    @Published private(set) var dropHover: DropAction?
    /// Forces the drop-actions view on screen (used for screenshots).
    @Published var dropPreview = false
    @Published private(set) var replaceSystemHUD = AppDefaults.store.bool(forKey: "replaceSystemHUD")
    /// What the Home tab's shortcut button does (Settings → Features → Home).
    @Published private(set) var homeShortcut = HomeShortcut.load()
    /// How big the tab buttons are (Settings → Features → Notch → Tab buttons).
    @Published private(set) var tabStyle = isDemoMode ? TabStyle.automatic : TabStyle.load()
    /// What the island is made of: Black (default) or Liquid Glass (Settings → Features → Notch → Look).
    @Published private(set) var islandLook = IslandLook.load()
    @Published private(set) var showIdleBadge = AppDefaults.store.object(forKey: "showIdleBadge") as? Bool ?? true
    /// False on Macs/displays without a camera notch: the island then hides until it has something to show.
    @Published var hasNotch = true
    /// True on MacBook Pros with Apple's own Dynamic Island (PROLED XDR) when Notchy is on the built-in screen.
    /// Notchy then builds around Apple's island (see `DynamicIsland`).
    @Published var hasDynamicIsland: Bool {
        didSet {
            guard hasDynamicIsland != oldValue else { return }
            // Apple's island shows volume and brightness itself; intercepting the keys would only show them twice.
            if hasDynamicIsland { stopKeyTap() } else if replaceSystemHUD { enableKeyTap() }
            updateMediaKeyMonitor()
            // Whatever Apple's island owns (volume, a connected device, a call) isn't shown here as well.
            if let transient, !Self.admits(transient, hasDynamicIsland: hasDynamicIsland, native: native) { dismissTransient() }
        }
    }
    @Published var islandMode = DynamicIsland.Mode.load() {
        didSet {
            guard islandMode != oldValue, !isDemoMode else { return }
            AppDefaults.store.set(islandMode.rawValue, forKey: "dynamicIsland")
            onDisplayModeChange?()
        }
    }
    var onDisplayModeChange: (() -> Void)?
    @Published var showIslandButton = AppDefaults.store.object(forKey: "showIslandButton") as? Bool ?? true {
        didSet {
            guard showIslandButton != oldValue, !isDemoMode else { return }
            AppDefaults.store.set(showIslandButton, forKey: "showIslandButton")
            onDisplayModeChange?()
        }
    }
    private(set) var openedFromMenuBar = false
    /// The Live Activity macOS is showing for Notchy, and the one being handed over right now (see `IslandOwnership.Native`).
    @Published private(set) var nativeDestination: IslandStatus.Destination?
    @Published private(set) var nativePending: IslandStatus.Destination?
    var native: IslandOwnership.Native { .init(live: nativeDestination, pending: nativePending) }

    /// Called by the Live Activity session. Both change with the same spring as everything else at the island, so a
    /// hand-over slides instead of snapping.
    func setNative(live: IslandStatus.Destination?) {
        guard live != nativeDestination else { return }
        withAnimation(Self.spring) { nativeDestination = live }
    }

    func setNativePending(_ pending: IslandStatus.Destination?) {
        guard pending != nativePending else { return }
        withAnimation(Self.spring) { nativePending = pending }
    }
    @Published var showInIsland: (() -> Void)?
    /// The gap Notchy leaves for Apple's island (its current width plus a margin).
    @Published private(set) var islandGap: CGFloat = 0
    /// Where Apple's island ends, measured down from the top of the screen.
    @Published private(set) var islandBottom: CGFloat = 0
    /// Where Apple's resting pill starts, measured down from the top of the screen (nil until macOS lets it be probed).
    @Published private(set) var islandTop: CGFloat?
    /// Reads the current width and bottom edge of Apple's island (set by the window controller; nil if not found).
    var measureIsland: (() -> DynamicIsland.Measurement?)? {
        didSet { islandTracker = DynamicIsland.Tracker(); measureIslandChanges &+= 1 }
    }
    /// Counts replacements of `measureIsland`, so a temporary reading (`demoAppleHUD`) can tell whether it's still in place.
    private(set) var measureIslandChanges = 0
    /// Demo only (`demoReadIsland`): the real reading while a scripted one is in place, and when the script went in.
    var demoHUDOriginal: (() -> DynamicIsland.Measurement?)?
    var demoHUDInstalled = -1
    var islandTracker = DynamicIsland.Tracker()
    /// Handing the center over to Apple's island for volume and brightness (see `AppleHUDHandover`).
    var hudHandover = AppleHUDHandover()
    var handoverTimer: Timer?
    var mediaKeyMonitors: [Any] = []
    /// Home's natural content height with a Dynamic Island (measured by the view), so the open island fits it exactly.
    @Published private(set) var homeContentHeight: CGFloat = 0
    /// The saved Home layout (see `HomeLayout`); nil is the standard layout (today's Home). Only Large uses it:
    /// Medium and Small keep their own compact Home.
    /// Change it with `setHomeLayout` (saves) or `demoSetHomeLayout` (the demo, never saved).
    @Published var homeLayout: HomeLayout?
    /// The named layouts (see `HomeLayoutSet`); `homeLayout` is the one in use. Change them with `updateHomeLayouts`.
    @Published var homeLayouts = HomeLayoutSet.single(nil)
    /// Where the Home layouts are saved and read back at launch: the person's settings, or nothing in tests and the
    /// demo (tests that check saving pass their own).
    let homeLayoutDefaults: UserDefaults?
    /// The last packed grid (see `homeGridArrangement`), so it's worked out again only when something changes.
    var homeGridCache: (key: HomeGridKey, value: HomeGridArrangement)?
    /// The open Home grid's height when a service last changed, to spring the island when tiles hide or show.
    var lastHomeGridHeight: CGFloat?
    /// The Settings page last asked for (`openSettings`), so tests can check where a button leads.
    private(set) var lastOpenedSettingsPage: SettingsPage?
    /// Opens a link a Home tile asked for (Join), after `performHomeTileAction` checked it. Tests swap it to see what
    /// would have opened.
    var openHomeLink: (URL) -> Void = { CalendarService.join($0) } // a video call (nothing in the demo)
    /// The brief card's measured height on Home (0 until measured; see `briefSpace`).
    @Published var briefCardHeight: CGFloat = 0 // set through `setBriefCardHeight`
    @Published private(set) var showMenuBarActivities = AppDefaults.store.object(forKey: "showMenuBarActivities") as? Bool ?? true
    /// Macs without a notch: keep a tiny Notchy logo at the top of the screen to click (off by default, to save space).
    @Published private(set) var showIdleLogoNoNotch = AppDefaults.store.bool(forKey: "showIdleLogoNoNotch")
    /// A file is being dragged over the island (detected by Notchy itself, independent of AppKit's drop routing).
    @Published private(set) var fileDragActive = false
    private var lastDropHandled = Date.distantPast
    /// Whether volume/brightness keys are currently being intercepted (false if Accessibility is missing).
    @Published private(set) var keyTapActive = false {
        didSet { brightness.setPollInterval(keyTapActive ? 2 : 0.5) }
    }
    @Published private(set) var lyricsInNotch = AppDefaults.store.bool(forKey: "lyricsInNotch")
    /// Agents at work show as a small dot beside the notch instead of a line under it (on by default).
    @Published private(set) var agentsCompact = AppDefaults.store.object(forKey: "agentsCompact") as? Bool ?? true
    @Published private(set) var dropActionsEnabled = AppDefaults.store.object(forKey: "dropActions") as? Bool ?? true
    /// Pop-ups at 20% and 10% battery (on by default; the setting only shows on Macs with a battery).
    @Published private(set) var batteryRemindersEnabled = AppDefaults.store.object(forKey: "batteryReminders") as? Bool ?? true
    private var batteryReminder = BatteryReminderPolicy()
    private var powerPopup = PowerPopupPolicy()
    private var lowPowerRequestPending = false
    /// A reminder that came due while the island was open (the open island has no pop-ups); shown when it closes.
    private var pendingBatteryReminder: BatteryReminderState.Reminder?
    /// Copies moved to the Trash after an update, held until the island is closed and free so the pop-up is seen.
    private var pendingCleanupNotice: Int?
    /// The "AI tab is off" notice asked for while the panel was open (the open panel draws no pop-ups): shown once it closes.
    private var pendingAIOffNotice = false
    /// "No microphone", held while the panel is open (it draws no pop-ups) and shown once the notch closes.
    private var pendingNoMicrophoneNotice = false
    /// Threads that needed you while the panel was open (it draws no pop-ups): their pop-ups are shown once the panel
    /// closes, one after another, for each that still needs you. The sound already played when it asked.
    private var heldNeedsYou = HeldNeedsYouThreads()
    /// The thread the current "needs you" pop-up is about: clicking the pop-up opens it.
    private var agentTargetForTransient: String?
    /// All tabs in the user's order, and which of them are switched on.
    @Published private(set) var tabOrder: [NotchTab]
    @Published private(set) var enabledTabs: Set<NotchTab>
    /// Which size the notch is (Large, Medium or Small) and what Medium and Small show. See `MinimalConfig`.
    @Published var minimal = isDemoMode ? MinimalConfig() : MinimalConfig.load()

    let music: MusicController
    let battery: BatteryMonitor
    let calendar = CalendarService()
    let toggles: SystemToggles
    let shelf: AppShelf
    let volume: VolumeController
    let brightness: BrightnessController
    let timer = TimerService()
    let notifications = NotificationWatcher()
    let files: FileShelf
    let weather = WeatherService()
    let todos = TodoStore()
    let google: GoogleTasksSync
    let lyrics = LyricsService()
    let bluetooth = BluetoothService()
    let system = SystemMonitor()
    let screenTime = ScreenTimeTracker()
    let agents = AgentsService()
    let sports = SportsService()
    private(set) lazy var assistant: AssistantService = {
        guard isolatedForTests else { return AssistantService(agents: agents) }
        // Tests start nothing: no looking for `claude`, no T3 Code or Keychain checks behind other suites' backs.
        let service = AssistantService(agents: agents, detectClaudeCode: { _ in .notInstalled }, checksAvailability: false)
        service.overrideAvailability([])
        return service
    }()
    let updater = UpdateService()
    let brief = BriefService()
    /// Mail for the brief. No source exists yet outside the demo, so it stays hidden and idle (real sources come later).
    let mail = MailDigestService(sources: isDemoMode ? [DemoMailSource()] : [])
    let voice = VoiceService()
    /// Something to do when the user clicks the current pop-up (e.g. open the update screen).
    private var actionForTransient: (() -> Void)?
    /// The Ask link's question the current pop-up offers. The pop-up's click action holds the only other copy, so
    /// opening the island by hovering (which dismisses the pop-up) puts it back on hold instead of losing it.
    private var offeredLinkQuestion: String?
    /// Tab to open when the user clicks the current pop-up (e.g. an agent finished).
    private var tabForTransient: NotchTab?
    /// The kind a pop-up was raised as, so a change of size can tell whether it is still allowed.
    private var kindForTransient: NotchActivityKind?
    private let keyTap = MediaKeyTap()

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.8)
    static let log = Logger(subsystem: "dev.notchisland.app", category: "island")

    private var bag = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var hoverWork: DispatchWorkItem?
    private var transientWork: DispatchWorkItem?
    private var trustTimer: Timer?
    private var isHovering = false
    /// A touch ended the pointer's say over hovering; the next pointer sample sets hovering afresh (see `setHovering`).
    private var hoverNeedsResync = false
    /// Touchscreen Macs: the current touch session, the swipe-up being tracked, and the close after you stop touching.
    private(set) var touch = TouchPresence()
    private var touchSwipe = TouchSwipe()
    private var touchIdleWork: DispatchWorkItem?
    /// How long the island stays open after the last touch (seconds). A finger can't "leave" the island, so this
    /// stands in for the pointer leaving; long enough to read what you opened.
    var touchCloseDelay: TimeInterval = 5
    /// Runs the close after the last touch. Tests replace it with a manual clock, so they never depend on wall time.
    var scheduleTouchWork: (TimeInterval, DispatchWorkItem) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    /// Where the pointer is, whether the primary button is down, and whether the pointer is over the island. The
    /// window controller fills in `onIsland`; tests replace all three so they never read this Mac's real mouse.
    struct PointerInput {
        var location: () -> CGPoint = { NSEvent.mouseLocation }
        var buttonDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
        var onIsland: () -> Bool = { false }
    }
    var pointerInput = PointerInput()
    private var menuOpen = false
    /// A text field in the island has focus (Claude or Agents composer): stay open until the user clicks elsewhere.
    var composerActive = false
    /// The island's panel currently has keyboard focus.
    var panelIsKey = false
    /// Frames of the drop-action tiles, in the island's coordinate space.
    var dropTileFrames: [DropAction: CGRect] = [:]

    /// Whether the model reads this Mac's battery, volume, brightness, Dark Mode and Keep Awake. The demo (`--demo`, `--snapshots`) and test
    /// fixtures show fixed sample readings instead.
    static func readsMac(demo: Bool, isolatedForTests: Bool) -> Bool { !demo && !isolatedForTests }

    /// A test fixture (see `init`): opening the island or switching tabs refreshes no services (calendar, music,
    /// weather, T3 Code, Bluetooth), so tests can sweep every tab without touching the Mac they run on.
    let isolatedForTests: Bool

    /// `isolatedForTests` builds a model that reads none of the person's saved settings and starts nothing (no weather,
    /// location, Bluetooth, key tap or timers): a fixture for tests that only need the model's own logic.
    /// `homeDefaults` is where the Home layout is saved (tests only; otherwise the person's settings, or nothing in tests
    /// and the demo).
    init(hasDynamicIsland: Bool, isolatedForTests: Bool = false, homeDefaults: UserDefaults? = nil) {
        // Set the display mode before any service decides whether to request Accessibility for media keys.
        self.hasDynamicIsland = hasDynamicIsland
        self.isolatedForTests = isolatedForTests
        files = FileShelf(persists: !isolatedForTests) // test fixtures never read or write your shelf
        google = GoogleTasksSync(todos: todos)
        // The demo and test fixtures show sample readings, never this Mac's battery, volume, brightness or music.
        let readsMac = Self.readsMac(demo: isDemoMode, isolatedForTests: isolatedForTests)
        music = MusicController(listensToPlayers: readsMac)
        battery = BatteryMonitor(readsMac: readsMac)
        volume = VolumeController(readsMac: readsMac)
        brightness = BrightnessController(readsMac: readsMac)
        toggles = SystemToggles(readsMac: readsMac) // Dark Mode and Keep Awake: sample switches in the demo
        shelf = AppShelf(persists: Self.savesHomeLayout(isolatedForTests: isolatedForTests, demo: isDemoMode), readsMac: readsMac)
        let defaults = AppDefaults.store
        homeLayoutDefaults = homeDefaults ?? (Self.savesHomeLayout(isolatedForTests: isolatedForTests, demo: isDemoMode) ? defaults : nil)
        let savedOrder = isolatedForTests ? [] : (defaults.stringArray(forKey: "tabOrder") ?? []).compactMap(NotchTab.init(rawValue:))
        tabOrder = savedOrder + NotchTab.allCases.filter { !savedOrder.contains($0) }
        if !isolatedForTests, let saved = defaults.stringArray(forKey: "enabledTabs") {
            enabledTabs = Set(saved.compactMap(NotchTab.init(rawValue:)))
        } else {
            enabledTabs = Set(NotchTab.defaultTabs)
        }
        if isolatedForTests { minimal = MinimalConfig(); dropActionsEnabled = true }
        // The demo always starts from the standard layout (sample data only), whatever layout this Mac has saved.
        homeLayouts = homeLayoutDefaults.map { HomeLayoutsStore.load(from: $0) } ?? .single(nil)
        homeLayout = homeLayouts.active.layout
        if enabledTabs.isEmpty { enabledTabs = [.home] }
        tab = tabs.first ?? .home

        // Re-render whenever any service changes. (Not Screen Time: only its own tab shows it, and that tab watches it
        // directly, so its tally never redraws the closed island.)
        let services: [AnyPublisher<Void, Never>] = [
            music.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            battery.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            calendar.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            toggles.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            shelf.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            volume.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            brightness.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            timer.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            notifications.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            files.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            weather.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            todos.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            lyrics.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            bluetooth.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            system.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            agents.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            sports.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            assistant.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            updater.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            brief.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            voice.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(services)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.servicesChanged() }
            .store(in: &bag)
        // A thread the person answers, or sees on the open Agents tab, needs no held pop-up (the thread list may not have
        // refreshed yet, and would still say it needs them).
        agents.onUserResponded = { [weak self] id, others in self?.heldNeedsYou.answered(id, othersStillPending: others) }
        agents.$selectedID.dropFirst().sink { [weak self] id in self?.agentThreadShown(id) }.store(in: &bag)
        // The composer closing uncovers the selected thread's detail (`$` publishes before the value changes: pass it on).
        agents.$showsComposer.dropFirst().sink { [weak self] showing in
            guard !showing else { return }
            self?.agentThreadShown(self?.agents.selectedID, composerShowing: false)
        }.store(in: &bag)
        // The display sleeps: a Home tile's service with its tab off stops checking (Home isn't on screen), and starts
        // again on wake. (`$` publishes before the value changes: pass it on.)
        if !isolatedForTests {
            Efficiency.shared.$isAwake.dropFirst().removeDuplicates().receive(on: DispatchQueue.main)
                .sink { [weak self] awake in self?.applyServiceRuns(awake: awake) }.store(in: &bag)
        }

        // Look up lyrics when the track changes.
        Publishers.CombineLatest3(music.$title, music.$artist, music.$duration)
            .debounce(for: .milliseconds(400), scheduler: DispatchQueue.main)
            .sink { [weak self] title, artist, duration in
                guard let self else { return }
                self.lyrics.update(title: title, artist: artist, album: self.music.album, duration: duration)
            }
            .store(in: &bag)

        battery.onPowerSourceChange = { [weak self] in
            // A loose cable flaps; the open pop-up shows the live state, so one per burst is enough.
            guard let self else { return }
            // Apple's island shows its charging pill right now: follow it at once, not at the next slow measurement.
            self.appleHUDChanged(self.battery.onAC ? .charger : .unplugged, key: false)
            // Combine only into a charger pop-up that is still on screen (the volume HUD may have replaced it).
            var open = false
            if case .battery = self.transient { open = true }
            guard self.powerPopup.shouldShow(onAC: self.battery.onAC, popUpOpen: open) else { return }
            self.show(.battery, for: 3)
        }
        // Event-driven (IOKit power notifications): nothing runs between battery changes.
        battery.onReading = { [weak self] in self?.checkBatteryReminder() }
        if !isolatedForTests { checkBatteryReminder() } // opening Notchy below 20% reminds once
        volume.onChange = { [weak self] in
            guard let self else { return }
            self.appleHUDChanged(.volume, key: false)
            self.showHUD(.volume)
        }
        // With our key tap active, key presses show the HUD directly; poll-detected changes are things like
        // auto-brightness drift, which shouldn't keep popping the HUD.
        brightness.onChange = { [weak self] in
            guard let self, !self.keyTapActive else { return }
            self.appleHUDChanged(.brightness, key: false)
            self.showHUD(.brightness)
        }
        timer.onFinish = { [weak self] in self?.show(.timerDone, for: 10) }
        timer.onPhaseChange = { [weak self] phase in
            let text = phase == .focus ? "Break's over — time to focus" : "Nice work! Take a \(phase == .longBreak ? "long " : "")break"
            self?.show(.toast(symbol: phase.symbol, text: text, tint: phase.color), for: 4, kind: .timer)
        }
        notifications.onNotification = { [weak self] item in self?.show(.notification(item), for: 5) }
        // AirPods and Beats: Apple's island shows its card as they connect, so follow it straight away (the pop-up
        // decision below waits 2.5 s for the battery level).
        bluetooth.onConnecting = { [weak self] device in self?.appleIslandAnnounces(device) }
        bluetooth.onConnect = { [weak self] device in
            // Only counts as announced if it's on screen: the open island has no room for this pop-up, and Apple's
            // island shows AirPods and Beats connections itself.
            guard let self, Self.showsDevicePopup(device, isExpanded: self.isExpanded, hasDynamicIsland: self.hasDynamicIsland,
                                                  native: self.native) else { return false }
            return self.show(.device(device), for: 3.5)
        }
        updater.onUpdateAvailable = { [weak self] release in
            self?.show(.toast(symbol: "arrow.down.circle.fill", text: "Notchy \(release.version) is available · Click to update", tint: .blue),
                       for: 10, kind: .updates, action: { [weak self] in self?.openSettings(page: .about) })
        }
        // After an update: older copies of Notchy in Applications go to the Trash (once per version, see OldCopies).
        if !isolatedForTests {
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                OldCopies.cleanUpOnce { [weak self] moved in
                    if moved > 0 { self?.showCleanupNotice(moved) }
                }
            }
        }
        // Pop-ups and the sound belong to the Agents tab: an Agents tile on Home with the tab off only shows the count.
        agents.onFinished = { [weak self] t in
            guard let self, Self.announcesAgents(tabOn: self.isTabEnabled(.agents)) else { return }
            self.show(.toast(symbol: "checkmark.circle.fill", text: "Agent finished · \(t.title)", tint: .green), for: 5, tab: .agents)
        }
        agents.onNeedsInput = { [weak self] t in
            guard let self, Self.announcesAgents(tabOn: self.isTabEnabled(.agents)) else { return }
            self.agentNeedsYou(t)
        }
        sports.onScore = { [weak self] text in
            // False when it isn't shown, so that score isn't counted as announced.
            guard let self, self.isTabEnabled(.sports), Self.canShowScorePopup(isExpanded: self.isExpanded) else { return false }
            self.show(.toast(symbol: "sportscourt.fill", text: text, tint: NotchTab.sports.tint), for: 5, tab: .sports)
            return true
        }
        voice.canListen = { [weak self] in self?.isTabEnabled(.claude) ?? true }
        voice.onBlocked = { [weak self] in self?.showAIOffNotice() }
        voice.onNoMicrophone = { [weak self] in _ = self?.showNoMicrophoneNotice() }
        voice.onTranscript = { [weak self] text in
            guard let self else { return }
            // The AI tab was turned off while you spoke: say so, instead of dropping what you said.
            guard self.isTabEnabled(.claude) else { self.showAIOffNotice(); return }
            if self.assistant.isStreaming {
                // Still answering: keep the question instead of dropping it.
                self.assistant.keepSpoken(text)
                self.show(.toast(symbol: "mic.fill", text: "Your question is waiting in the AI tab", tint: .claude), for: 4, tab: .claude, kind: .feedback)
            } else {
                self.assistant.send(text)
            }
        }
        assistant.onAnswer = { [weak self] firstLine in
            guard let self, !(self.isExpanded && self.tab == .claude) else { return }
            self.show(Self.answerToast(onDevice: self.assistant.activeEngine == .onDevice, firstLine: firstLine), for: 6, tab: .claude,
                      kind: Self.answerPopUpKind)
        }
        keyTap.handler = { [weak self] key, fine, isDown, isRepeat in
            self?.handleMediaKey(key, fine: fine, isDown: isDown, isRepeat: isRepeat) ?? false
        }
        if usesHUDReplacement, !isolatedForTests { enableKeyTap() }
        if !isolatedForTests { updateMediaKeyMonitor() }

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.menuOpen = true
        })
        observers.append(nc.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.menuOpen = false
        })
        observers.append(nc.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenTime.saveNow()
        })

        MainActor.assumeIsolated {
            // Starts the sync timer and wake observer only if signed in (never in a test fixture).
            if !isolatedForTests { google.resume() }
            assistant.actions.services = ActionCenter.Services(
                timer: timer, todos: todos, calendar: calendar, toggles: toggles, weather: weather,
                brief: { [weak self] in self.map { BriefService.text(BriefService.build($0.briefInputs())) } ?? "" })
        }
        if isolatedForTests { return }
        if isDemoMode { DemoData.apply(to: self) } else { applyFeatureState(); announceClaudeIfNew() }
    }

    /// Once, after updating to the version with AI actions: say the AI can act on your behalf and where to turn it off.
    private func announceActionsIfNew() {
        let d = AppDefaults.store
        guard !d.bool(forKey: "announcedActions") else { return }
        d.set(true, forKey: "announcedActions")
        guard d.stringArray(forKey: "enabledTabs") != nil else { return } // brand-new install: the welcome window covers it
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            // One stop for the new permissions (microphone, speech), so voice never has to ask mid-use.
            self?.show(.toast(symbol: "wand.and.stars", text: "New: the AI can act for you · Click to set up", tint: .claude),
                       for: 12, kind: .updates, action: { [weak self] in self?.openSettings(page: .permissions) })
        }
    }

    /// What the daily brief is made from (all local).
    func briefInputs(now: Date = Date()) -> BriefService.Inputs {
        let day = weather.day(at: now)
        return BriefService.Inputs(
            now: now, events: calendar.agenda, calendarAuthorized: calendar.authorized,
            weatherNow: weather.current.map { ($0.temperature, $0.code) },
            weatherToday: day.map { ($0.low, $0.high, $0.precipitation) },
            todos: todos.items.filter { !$0.done }.map(\.title),
            timerRemaining: timer.isActive ? timer.remaining(at: now) : nil,
            threads: isTabEnabled(.agents) ? agents.threads : [],
            notifications: notifications.history)
    }

    /// Opens the brief on demand (AI tab "Brief me").
    func showBrief() {
        if isTabEnabled(.home) { tab = .home }
        brief.show(briefInputs(), markShown: false)
        if !isolatedForTests { mail.refreshIfDue(.briefShown) }
    }

    /// Once, for people updating from 1.3: point at the new Claude tab.
    private func announceClaudeIfNew() {
        announceActionsIfNew()
        let d = AppDefaults.store
        guard !d.bool(forKey: "announcedClaude"), d.stringArray(forKey: "enabledTabs") != nil else {
            d.set(true, forKey: "announcedClaude")
            return
        }
        d.set(true, forKey: "announcedClaude")
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.show(.toast(symbol: "sparkle", text: "New: Claude in your notch · Click to set up", tint: .claude), for: 10, kind: .updates,
                       action: { [weak self] in self?.openSettings(page: .connections) })
        }
    }

    // MARK: Tabs & features

    /// The tabs shown in the header, in order.
    /// (At Medium and Small, the tabs picked for that size, in the order chosen in Settings → Tabs; see `MinimalConfig`.)
    var tabs: [NotchTab] { minimal.size.isMinimal ? minimal.tabs(for: minimal.size, largeTabs: Set(largeNotchTabs), order: tabOrder) : largeNotchTabs }

    /// The tabs of the Large notch, in the user's order.
    var largeNotchTabs: [NotchTab] { tabOrder.filter { enabledTabs.contains($0) } }

    func isTabEnabled(_ t: NotchTab) -> Bool { minimal.size.isMinimal ? tabs.contains(t) : enabledTabs.contains(t) }

    /// Turns a tab on or off for the size that's showing.
    func setTab(_ t: NotchTab, enabled: Bool) {
        if minimal.size.isMinimal {
            setMinimalTab(t, on: enabled, for: minimal.size)
        } else {
            setLargeTab(t, enabled: enabled)
        }
    }

    /// Turns a tab on or off for the Large notch (Settings → Tabs).
    func setLargeTab(_ t: NotchTab, enabled: Bool) {
        let wasOn = enabledTabs.contains(t)
        applyingSettingsChange {
            if enabled { enabledTabs.insert(t) } else if enabledTabs.count > 1 { enabledTabs.remove(t) }
            saveTabs()
            // Agents and Sports feed activities at Medium and Small too: keep them there so those never silently stop.
            if enabled, !wasOn, MinimalConfig.tabsActivitiesNeed.contains(t) {
                minimal.largeTabTurnedOn(t)
                saveMinimal()
            }
            if !tabs.contains(tab) { tab = tabs.first ?? .home }
        }
        applyFeatureState()
    }

    func moveTabs(from source: IndexSet, to destination: Int) {
        tabOrder.move(fromOffsets: source, toOffset: destination)
        saveTabs()
    }

    func setDemoTabs(_ t: [NotchTab]) {
        tabOrder = t + NotchTab.allCases.filter { !t.contains($0) }
        enabledTabs = Set(t)
    }

    func demoDrop(hover: DropAction) {
        dropPreview = true
        dropHover = hover
        expand()
    }

    func resetTabs() {
        applyingSettingsChange {
            tabOrder = NotchTab.allCases
            enabledTabs = Set(NotchTab.defaultTabs)
            saveTabs()
            tab = tabs.first ?? .home
        }
        applyFeatureState()
    }

    private func saveTabs() {
        guard !isDemoMode else { return }
        AppDefaults.store.set(tabOrder.map(\.rawValue), forKey: "tabOrder")
        AppDefaults.store.set(enabledTabs.map(\.rawValue), forKey: "enabledTabs")
    }

    /// The Bluetooth service runs for its tab, and at Medium and Small also for "Devices connecting" (which has no tab
    /// there). Apple's island still owns AirPods and Beats: that is decided when a pop-up is about to show.
    var needsBluetooth: Bool { isTabEnabled(.bluetooth) || (minimal.size.isMinimal && allowsActivity(.devices)) }

    /// Starts only the services the user's tabs need, so nothing asks for permission or uses the network unless it's wanted.
    func applyFeatureState() {
        guard !isDemoMode else { return }
        applyServiceRuns()
        bluetooth.pollsBatteries = isTabEnabled(.bluetooth) // the tab's battery levels; connection pop-ups need no polling
        needsBluetooth ? bluetooth.start() : bluetooth.stop()
        isTabEnabled(.screenTime) ? screenTime.start() : screenTime.stop()
        lyrics.isEnabled = isTabEnabled(.lyrics) || lyricsInNotch
        notifications.historyEnabled = isTabEnabled(.notifications)
        updateSystemMonitor()
    }

    /// The Agents tab is on screen: the agents service checks T3 Code more often and loads the open chat's messages.
    static func agentsTabShown(expanded: Bool, tab: NotchTab) -> Bool { expanded && tab == .agents }

    /// What the agents service was last told (tests read it; isolated models don't tell the service).
    private(set) var agentsShown = false

    private func updateAgentsShown() {
        agentsShown = Self.agentsTabShown(expanded: isExpanded, tab: tab)
        if !isolatedForTests { agents.setVisible(agentsShown) }
    }

    /// Starts and stops the services Home tiles and their tabs need (`featureServices`). A tile's service with its tab
    /// off keeps itself up to date only while Home is on screen, so nothing polls while the island is closed.
    func applyServiceRuns(awake: Bool = Efficiency.shared.isAwake) {
        guard !isDemoMode, !isolatedForTests else { return }
        let runs = featureServices
        let onScreen = Self.homeTilesOnScreen(expanded: isExpanded, tab: tab, awake: awake)
        if runs.weather == .off { if weather.isRunning { weather.stop() } } else { weather.start(polls: runs.weather.polls(homeOnScreen: onScreen)) }
        if runs.agents == .off { if agents.isRunning { agents.stop() } } else { agents.start(polls: runs.agents.polls(homeOnScreen: onScreen)) }
        if runs.sports == .off { if sports.isRunning { sports.stop() } } else { sports.start(polls: runs.sports.polls(homeOnScreen: onScreen)) }
    }

    private func tabDidChange() {
        MotionProbe.log("tab \(tab.rawValue)")
        homeGridShown()
        updateSystemMonitor()
        updateAgentsShown()
        guard !isolatedForTests else { return }
        applyServiceRuns()
        guard isExpanded else { return }
        agentThreadShown(agents.selectedID)
        if tab == .weather { weather.refreshIfStale() }
        if tab == .home { mail.refreshIfDue(.homeOpened) }
        if tab == .sports { sports.refreshIfStale() }
        if tab == .claude { assistant.refreshAvailability() }
        if tab == .bluetooth { bluetooth.refreshDetails() }
    }

    private func updateSystemMonitor() {
        if isExpanded && tab == .system { system.start() } else { system.stop() }
    }

    func setLyricsInNotch(_ on: Bool) {
        AppDefaults.store.set(on, forKey: "lyricsInNotch")
        withAnimation(Self.spring) { lyricsInNotch = on }
        applyFeatureState()
    }

    func setAgentsCompact(_ on: Bool) {
        AppDefaults.store.set(on, forKey: "agentsCompact")
        withAnimation(Self.spring) { agentsCompact = on }
    }

    /// Demo screenshots: switch the agents look without saving it.
    func demoSetAgentsCompact(_ on: Bool) { agentsCompact = on }

    /// The pop-up when a T3 Code agent starts waiting on you (one short line; the title is truncated on screen).
    static func needsInputToast(question: Bool, title: String) -> (symbol: String, text: String) {
        question ? ("questionmark.bubble.fill", "T3 has a question for you · \(title)")
                 : ("hand.raised.fill", "T3 is waiting for your approval · \(title)")
    }

    // MARK: Battery reminders

    func setBatteryReminders(_ on: Bool) {
        AppDefaults.store.set(on, forKey: "batteryReminders")
        batteryRemindersEnabled = on
        if !on { pendingBatteryReminder = nil } // turning it back on later doesn't bring back an old offer
    }

    /// Looks at the latest battery reading. The thresholds are tracked even while the setting is off, so turning it
    /// on later doesn't pop up for a level that was crossed long ago.
    private func checkBatteryReminder() {
        if battery.onAC { pendingBatteryReminder = nil } // a held reminder belongs to the discharge that's over
        guard !isDemoMode, // demo mode never reacts to the real battery
              let reminder = batteryReminder.update(level: battery.level, onAC: battery.onAC, hasBattery: battery.hasBattery,
                                                    lowPowerModeOn: LowPowerMode.isOn),
              batteryRemindersEnabled else { return }
        // Held while the island is open, or while another clickable pop-up (an update, say) is showing, so it never
        // replaces something you haven't had a chance to click.
        if isExpanded || showingClickableToast {
            pendingBatteryReminder = reminder
            return
        }
        showBatteryReminder(reminder)
    }

    /// A pop-up that does something when clicked: runs an action (an update) or opens a tab (an agent needing you).
    private var showingClickableToast: Bool {
        if case .toast = transient { return actionForTransient != nil || tabForTransient != nil }
        return false
    }

    /// Shows a held reminder once there's room for it, if it still holds (Low Power Mode may have been turned on, or
    /// the Mac plugged in, meanwhile).
    private func releaseHeldBatteryReminder() {
        guard pendingBatteryReminder != nil || pendingCleanupNotice != nil || pendingAIOffNotice || pendingNoMicrophoneNotice
                || !heldNeedsYou.isEmpty
                || assistant.heldLinkQuestion != nil else { return }
        // On the next turn of the run loop, so whatever closed the island or the pop-up can finish first (a drop
        // that shows its own "Copied" pop-up, say); the reminder only shows if there's still room for it.
        DispatchQueue.main.async { [weak self] in self?.showHeldBatteryReminderIfRoom() }
    }

    private func showHeldBatteryReminderIfRoom() {
        guard !isExpanded, transient == nil else { return }
        while let id = heldNeedsYou.takeFirst() {
            // Only if it still needs you: an answered request has nothing left to announce. An alert this size hides
            // leaves nothing on screen to release the next notice, so the next one is tried right away.
            if isTabEnabled(.agents), let t = agents.threads.first(where: { $0.id == id }), t.needsAttention,
               Self.agentAlertEndsDrain(showNeedsYouToast(t)) {
                return // the other held notices follow when this pop-up goes
            }
        }
        if assistant.heldLinkQuestion != nil {
            // The panel is closed: offer the question. With the AI tab switched off meanwhile it is dropped, not used.
            let question = assistant.takeHeldLinkQuestion()
            if isTabEnabled(.claude), let question {
                if present(.toast(symbol: "link", text: Self.askLinkNoticeText, tint: .claude), for: 8, kind: .feedback,
                           action: { [weak self] in self?.openAITab(prefill: question) }) == .shown {
                    offeredLinkQuestion = question
                    return
                }
            }
        }
        if pendingAIOffNotice {
            pendingAIOffNotice = false
            if !isTabEnabled(.claude) { showAIOffNotice(); return } // the other held notices follow when it goes
        }
        if pendingNoMicrophoneNotice {
            pendingNoMicrophoneNotice = false
            voice.refreshMicrophone()
            // (Plugged in meanwhile: nothing to say.) A notice this size hides leaves no pop-up whose dismissal would
            // release the next one, so the drain goes on.
            if !voice.hasMicrophone, showNoMicrophoneNotice() { return }
        }
        guard let reminder = pendingBatteryReminder else {
            if let moved = pendingCleanupNotice { showCleanupNotice(moved) }
            return
        }
        pendingBatteryReminder = nil
        var shown = false
        if !battery.onAC, batteryRemindersEnabled {
            shown = showBatteryReminderOutcome(.init(severity: reminder.severity, level: battery.level, lowPowerModeOn: LowPowerMode.isOn)) == .shown
        }
        // A reminder that didn't appear leaves no pop-up whose dismissal would release the next one: do it now.
        if !shown, let moved = pendingCleanupNotice { showCleanupNotice(moved) }
    }

    /// "Moved an older Notchy to the Trash", shown once the island is closed and no other pop-up is up. Clicking it
    /// opens the Trash, where the copy can be dragged back out.
    private func showCleanupNotice(_ moved: Int) {
        guard !isExpanded, transient == nil else { pendingCleanupNotice = moved; return }
        pendingCleanupNotice = nil
        let text = moved == 1 ? "Moved an older Notchy to the Trash" : "Moved \(moved) older Notchys to the Trash"
        show(.toast(symbol: "trash.fill", text: text, tint: .blue), for: 6, kind: .updates, action: {
            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash", isDirectory: true))
        })
    }

    /// The pop-up (also used by demo mode). Clicking it turns on Low Power Mode; if that's already on, a click
    /// just dismisses it.
    func showBatteryReminder(_ r: BatteryReminderState.Reminder) {
        showBatteryReminderOutcome(r)
    }

    /// Shows the reminder and says what happened. Its quiet period starts only when it's really on screen: one that
    /// this size hides, or Apple's island shows, mustn't silence the next real one.
    @discardableResult
    private func showBatteryReminderOutcome(_ r: BatteryReminderState.Reminder) -> PopUpOutcome {
        pendingBatteryReminder = nil // this one is newer than anything held
        let outcome = present(.toast(symbol: r.symbol, text: r.text, tint: r.tint), for: 10, kind: .battery,
                              action: r.offersLowPowerMode ? { [weak self] in self?.turnOnLowPowerMode() } : {})
        if outcome == .shown && !isDemoMode { batteryReminder.displayed(r) }
        return outcome
    }

    /// Asks macOS for permission (the standard password prompt) and turns on Low Power Mode. If that doesn't work
    /// or is cancelled, opens System Settings → Battery, where it's one switch.
    private func turnOnLowPowerMode() {
        // One request at a time (the password prompt waits for the person), and only if it's still needed.
        guard !isDemoMode, !lowPowerRequestPending, !LowPowerMode.isOn else { return }
        lowPowerRequestPending = true
        LowPowerMode.enable { [weak self] ok in
            self?.lowPowerRequestPending = false
            if ok {
                self?.show(.toast(symbol: "battery.50percent", text: "Low Power Mode is on", tint: .green), for: 3, kind: .feedback)
            } else {
                LowPowerMode.openBatterySettings()
                self?.show(.toast(symbol: "gearshape.fill", text: "Turn on Low Power Mode in System Settings", tint: .white), for: 5, kind: .feedback)
            }
        }
    }

    func setDropActions(_ on: Bool) {
        AppDefaults.store.set(on, forKey: "dropActions")
        dropActionsEnabled = on
    }

    // MARK: Activity & geometry

    /// Whether Notchy shows this itself right now, or leaves it to Apple's island (IslandOwnership).
    func shows(_ item: IslandOwnership.Item) -> Bool {
        IslandOwnership.shows(item, hasDynamicIsland: hasDynamicIsland, native: native)
    }

    static func admits(_ t: Transient, hasDynamicIsland: Bool, native: IslandOwnership.Native) -> Bool {
        IslandOwnership.admits(t, hasDynamicIsland: hasDynamicIsland, native: native)
    }

    /// Everything `activity` reads, so what shows can be tested without a running notch.
    struct ActivityInputs {
        var transient: Transient?
        var batteryLevel = 100
        var batteryOnAC = false
        var listening = false
        var hasNotch = true
        var showMenuBarActivities = true
        var hasDynamicIsland = false
        var native = IslandOwnership.Native()
        var timerActive = false
        var agentsWaiting = 0
        var agentsRunning = 0
        var claudeWorking = false
        var sports: SportsLine?
        var musicPlaying = false
        var lyricsInNotch = false
        var lyricSynced = false
        var eventMinutes: Int?
        /// The notch's size and what Medium and Small show. Applied after Apple's island takes its share.
        var minimal = MinimalConfig()
        var hudReplacesSystem = false
        var largeTabs: Set<NotchTab>? = nil
        /// What the pop-up was raised for (see `NotchActivityKind.of`): a size that leaves that kind out drops it.
        var transientTab: NotchTab?
        var transientKind: NotchActivityKind?
    }

    var activity: LiveActivity {
        var i = ActivityInputs(transient: transient, batteryLevel: battery.level, batteryOnAC: battery.onAC,
                               listening: voice.isListening, hasNotch: hasNotch, showMenuBarActivities: showMenuBarActivities,
                               hasDynamicIsland: hasDynamicIsland, native: native)
        i.timerActive = timer.isActive
        i.minimal = minimal
        i.hudReplacesSystem = usesHUDReplacement
        i.largeTabs = Set(largeNotchTabs)
        i.transientTab = tabForTransient
        i.transientKind = kindForTransient
        if isTabEnabled(.agents) {
            i.agentsWaiting = agents.attentionCount
            i.agentsRunning = agents.runningCount
        }
        // Claude working on an answer you're not looking at.
        i.claudeWorking = assistant.isStreaming && !(isExpanded && tab == .claude)
        if isTabEnabled(.sports), let live = sports.liveGame, let league = sports.league(of: live.game) {
            i.sports = SportsLine(symbol: league.symbol, text: live.game.liveLine, others: live.others, score: live.game.compactScore)
        }
        i.musicPlaying = music.isPlaying && music.hasTrack
        i.lyricsInNotch = lyricsInNotch
        i.lyricSynced = lyrics.state == .synced
        i.eventMinutes = CalendarService.minutesToNextStart(calendar.agenda, now: Date())
        return Self.activity(i)
    }

    /// What the collapsed island shows, in two layers. First Apple's island takes its share (IslandOwnership): a Live
    /// Activity hides Notchy's copy while macOS has it or is being handed it, and a rejected or dismissed one falls back
    /// to Notchy. Then, at Medium and Small, whatever the user left out of that size is dropped (`MinimalConfig.visible`)
    /// and the next activity in line takes its place. So nothing Apple's island shows ever appears here, at any size,
    /// and a size can only hide things, never bring back what Apple's island owns.
    static func activity(_ i: ActivityInputs) -> LiveActivity {
        func shows(_ item: IslandOwnership.Item) -> Bool {
            IslandOwnership.shows(item, hasDynamicIsland: i.hasDynamicIsland, native: i.native)
        }
        if let t = i.transient, admits(t, hasDynamicIsland: i.hasDynamicIsland, native: i.native),
           i.minimal.allows(NotchActivityKind.of(t, tab: i.transientTab, explicit: i.transientKind), hudReplacesSystem: i.hudReplacesSystem,
                            largeTabs: i.largeTabs, hasDynamicIsland: i.hasDynamicIsland) {
            switch t {
            case .notification(let n): return .notification(n)
            case .hud(let kind): return .hud(kind)
            case .battery: return .battery(level: i.batteryLevel, onAC: i.batteryOnAC)
            case .timerDone: return .timerDone
            case .device(let d): return .device(d)
            case .toast(let s, let t, let c): return .toast(symbol: s, text: t, tint: c)
            }
        }
        // Talking to the notch beats everything else that's ongoing.
        if i.listening && shows(.voice) { return .listening }
        // Without a notch, persistent activities sit in the menu bar; the user can turn that off.
        if !i.hasNotch && !i.showMenuBarActivities { return .none }
        var state = OngoingState()
        state.timer = i.timerActive && shows(.timer)
        if shows(.agentsNeedYou) { state.agentsWaiting = i.agentsWaiting }
        if shows(.agentsRunning) { state.agentsRunning = i.agentsRunning }
        state.claudeWorking = i.claudeWorking && shows(.aiWorking)
        if shows(.sports) { state.sports = i.sports }
        state.music = showsMusicActivity(playing: i.musicPlaying, dynamicIsland: i.hasDynamicIsland,
                                         lyricsInNotch: i.lyricsInNotch, lyricSynced: i.lyricSynced)
        if shows(.meetingSoon) { state.eventMinutes = i.eventMinutes }
        if i.minimal.size.isMinimal {
            state = i.minimal.visible(state, hudReplacesSystem: i.hudReplacesSystem, largeTabs: i.largeTabs,
                                      hasDynamicIsland: i.hasDynamicIsland)
            // With Apple's island, music here is only the lyric line, and Small has no row to draw it in: leave it
            // out so the next activity (a meeting about to start) isn't pushed aside by an empty extension.
            if i.minimal.size == .small && !shows(.music) { state.music = false }
        }
        return ongoingActivity(state)
    }

    /// What's going on beyond pop-ups, voice and the timer.
    struct OngoingState {
        var timer = false
        var agentsWaiting = 0
        var agentsRunning = 0
        var claudeWorking = false
        var sports: SportsLine?
        var music = false
        var eventMinutes: Int?
    }

    /// The priority of ongoing live activities: things that need you, then work being done for you, then a followed
    /// game that's live, music, and a meeting about to start.
    ///
    /// A live game goes after agents and AI (they're working for you, and one may need an answer) and before music:
    /// a game that's happening now is time-sensitive and what you chose to follow, while a song is background and
    /// Now Playing is on Home anyway. It stays one line tall.
    static func ongoingActivity(_ s: OngoingState) -> LiveActivity {
        if s.timer { return .timer }
        // Agents working in the background are a live activity (like T3 Code's on iOS), ahead of music.
        if s.agentsWaiting > 0 { return .agents(running: s.agentsRunning, waiting: s.agentsWaiting) }
        if s.claudeWorking { return .claude }
        if s.agentsRunning > 0 { return .agents(running: s.agentsRunning, waiting: 0) }
        if let line = s.sports { return .sports(line) }
        if s.music { return .music }
        if let minutes = s.eventMinutes, (0...10).contains(minutes) { return .event(minutes: minutes) }
        return .none
    }

    /// Show the current lyric line under the notch while music plays.
    var showsLyricLine: Bool { lyricsInNotch && activity == .music && lyrics.state == .synced }

    /// Whether music is a live activity. With a Dynamic Island, Apple's island already shows Now Playing, so music only
    /// shows to put the current lyric under it (without Notchy's own artwork and equalizer).
    static func showsMusicActivity(playing: Bool, dynamicIsland: Bool, lyricsInNotch: Bool, lyricSynced: Bool) -> Bool {
        guard playing else { return false }
        if IslandOwnership.shows(.music, hasDynamicIsland: dynamicIsland) { return true }
        return IslandOwnership.shows(.lyricLine, hasDynamicIsland: dynamicIsland) && lyricsInNotch && lyricSynced
    }

    /// The Claude tab is taller, so answers have room to breathe.
    var expandedSize: CGSize {
        if hasDynamicIsland { return islandExpandedSize }
        // The brief card's chips wrap onto up to two lines (then scroll), so Home makes room for both.
        var body: CGFloat = showsDropActions ? 162 : (tab == .claude ? 252 : (tab == .calendar ? 190 : (tab == .home && brief.isVisible ? 290 : 162)))
        if let grid = homeGridBody { body = grid } // Home: as tall as its packed rows
        if minimal.size.isMinimal {
            // Medium and Small have their own heights, and (when the tabs have a row of their own) their own tab row.
            let extra = MinimalLayout.bodyExtra(minimal.size, tab: tab, briefVisible: brief.isVisible, dropActions: showsDropActions,
                                                homeShortcutRow: mediumHomeShortcutOnItsOwnRow)
            return CGSize(width: expandedWidth, height: notchSize.height + extra + (tabRowBelow ? MinimalLayout.tabRowHeight : 0))
        }
        // Large tabs are taller than the notch's top band: the header grows, and the tabs may get a row of their own.
        return CGSize(width: expandedWidth, height: NotchSizing.height(headerHeight: headerHeight, tabsInOwnRow: tabsInOwnRow, body: body))
    }

    /// With a Dynamic Island the open island hugs its content: Home is exactly as tall as it is, and everything slides
    /// down while Apple's island hangs below the top band. The other tabs keep their heights and scroll.
    private var islandExpandedSize: CGSize {
        let body: CGFloat
        if let grid = homeGridBody {
            body = grid // Home's tiles: as tall as their packed rows (and the brief, when it shows)
        } else if tab == .home && !showsDropActions {
            let pad = MinimalLayout.contentPadding(minimal.size)
            body = (homeContentHeight > 0 ? homeContentHeight : (brief.isVisible ? 340 : 220)) + pad.top + pad.bottom
        } else if minimal.size.isMinimal {
            body = MinimalLayout.bodyExtra(minimal.size, tab: tab, briefVisible: false, dropActions: showsDropActions)
        } else {
            body = showsDropActions ? 162 : (tab == .claude ? 252 : (tab == .calendar ? 190 : 162)) // a six-week month needs the extra
        }
        let row = tabsInOwnRow ? Self.islandTabRowHeight : 0
        // Never taller than the window it's drawn in (leaving room for the shadow); the tab's content scrolls instead.
        let height = min(bandHeight + row + body, Self.islandCanvasHeight - panelOffsetY - 24)
        return CGSize(width: expandedWidth, height: height)
    }

    /// The most the island may take with a Dynamic Island: room for Apple's tallest island (about 320 pt), the tab row and
    /// the tallest Home. The window itself is only as big as what's drawn (see `islandWindowFrame`).
    static let islandCanvasHeight: CGFloat = 900
    static let canvasWidth: CGFloat = 780
    /// The full canvas: fixed with a Dynamic Island (used for hidden renders). Without one it's 370 pt, unless large
    /// tabs get a row of their own.
    var canvasHeight: CGFloat {
        hasDynamicIsland ? Self.islandCanvasHeight : NotchSizing.canvasHeight(headerHeight: headerHeight, tabsInOwnRow: tabsInOwnRow)
    }

    /// With a Dynamic Island the window covers only the island that's drawn, centered at the top of the screen, so the
    /// transparent canvas around it never takes clicks or touches meant for other apps. (WindowServer doesn't reliably
    /// pass clicks through transparent pixels of a SwiftUI window.) SwiftUI draws the island at the top center, so a
    /// window that keeps its top edge and its center keeps the island in place. The width is even so the center
    /// stays on a whole point.
    static func islandWindowFrame(screen: CGRect, body: CGSize, offsetY: CGFloat) -> CGRect {
        let width = min(2 * ceil(body.width / 2) + 2, 2 * ceil(canvasWidth / 2))
        let height = min(ceil(offsetY + body.height) + 2, islandCanvasHeight, screen.height)
        return CGRect(x: screen.midX - width / 2, y: screen.maxY - height, width: width, height: height)
    }

    /// The window frame for the island's current state (see `islandWindowFrame(screen:body:offsetY:)`).
    func islandWindowFrame(screenFrame: CGRect) -> CGRect {
        Self.islandWindowFrame(screen: screenFrame, body: shapeSize, offsetY: panelOffsetY)
    }

    /// While the island animates between sizes the window covers both, then settles on the new one. Growing adds room
    /// for the spring's overshoot (`spring` at damping 0.8 overshoots by about 1.5% of the change; this allows 3%), so
    /// the island's edges are never clipped mid-bounce; the delayed shrink then takes the window back to `target`.
    /// The change is measured from `smallest`, the smallest window the island has headed for since the window last fit
    /// it, not from the window: after a close the window keeps its open size until the delayed shrink, while the island
    /// springs back up from its closed size (#66). The room is never past `screen`, so a window can't reach onto a
    /// display beside or below it.
    static func islandWindowFrame(during current: CGRect, to target: CGRect, screen: CGRect, smallest: CGSize? = nil) -> CGRect {
        guard !current.isEmpty, !target.isEmpty else { return target }
        let covering = current.union(target)
        let fromWidth = min(current.width, smallest?.width ?? current.width)
        let fromHeight = min(current.height, smallest?.height ?? current.height)
        let growWidth = max(0, target.width - fromWidth), growHeight = max(0, target.height - fromHeight)
        let maxWidth = max(covering.width, min(2 * ceil(canvasWidth / 2), 2 * floor(screen.width / 2)))
        let maxHeight = max(covering.height, min(islandCanvasHeight, covering.maxY - screen.minY))
        // The room is added to the target, not to the window: the window may already hold room from the last change.
        let width = min(max(covering.width, target.width + 2 * ceil(growWidth * overshootAllowance / 2)), maxWidth)
        let height = min(max(covering.height, target.height + ceil(growHeight * overshootAllowance)), maxHeight)
        // Same top edge and center as the island, so nothing moves.
        return CGRect(x: covering.midX - width / 2, y: covering.maxY - height, width: width, height: height)
    }

    /// How much of a size change the window adds while growing, for the spring's overshoot.
    static let overshootAllowance: CGFloat = 0.03

    /// One step of keeping the Dynamic Island window as small as the island (`NotchWindowController.fitIslandWindow`):
    /// the frame to set right away (nil: leave the window as it is), whether to shrink to `target` once the island
    /// has settled, and the smallest window the island has headed for since the window last fit it (pass it back in
    /// next time; the caller clears it once the window fits its target). Nil when the target hasn't changed. Pure, so
    /// every animation step can be tested.
    struct IslandWindowStep: Equatable {
        var setNow: CGRect?
        var shrinkLater: Bool
        var smallest: CGSize
    }

    static func islandWindowStep(current: CGRect, lastTarget: CGRect, target: CGRect, screen: CGRect,
                                 smallest: CGSize? = nil) -> IslandWindowStep? {
        guard target != lastTarget else { return nil }
        // Where the island is springing from: the smallest it has headed for since the window last fit it. A window
        // that fits its last target holds an island that has settled there (or is about to).
        let from = smallest ?? (lastTarget.isNull ? current.size : lastTarget.size)
        let covering = islandWindowFrame(during: current, to: target, screen: screen, smallest: from)
        let shrinkLater = covering != target
        let next = shrinkLater ? CGSize(width: min(from.width, target.width), height: min(from.height, target.height))
                               : target.size
        return IslandWindowStep(setNow: covering != current ? covering : nil, shrinkLater: shrinkLater, smallest: next)
    }

    /// Switching desktops or full-screen apps: macOS slides the menu bar (and Apple's island with it) and may hide or
    /// show the menu bar, so for a moment Apple's island measures off-center, missing or mid-animation. Notchy keeps its
    /// last steady layout through that instead of copying every passing size (see `SpaceSwitchHold`).
    var spaceHold = SpaceSwitchHold()
    var spaceHoldTimer: Timer?

    /// The padding the open island puts around a tab's content (top 10, bottom 14).
    static let expandedContentPadding: CGFloat = 24

    /// Publishes Home's measured height. Only changes over 0.5 pt count, and it's kept within a sane range.
    func setHomeContentHeight(_ measured: CGFloat) {
        guard let h = IslandLayout.homeHeight(measured: measured, current: homeContentHeight > 0 ? homeContentHeight : nil,
                                              minimum: minimal.size.isMinimal ? 90 : IslandLayout.homeHeightRange.lowerBound) else { return }
        withAnimation(Self.spring) { homeContentHeight = h }
    }

    var panelOffsetY: CGFloat {
        hasDynamicIsland ? DynamicIsland.panelOffset(islandBottom: islandBottom, bandHeight: notchSize.height) : 0
    }
    var isFloating: Bool { panelOffsetY > 0 }
    /// A compact pill may extend slightly below the camera band. Keep even the next row clear of it.
    var bandHeight: CGFloat {
        guard hasDynamicIsland else { return notchSize.height }
        return max(Self.islandButtonSize + 6, notchSize.height, isFloating ? 0 : islandBottom)
    }

    /// With a Dynamic Island: the tabs sit in the top band beside Apple's island (like the notch layout) when they fit
    /// there at its current width, and Apple's island hasn't grown below the band. Otherwise they get their own row.
    var tabsBesideIsland: Bool {
        hasDynamicIsland && !isFloating
            && IslandLayout.tabsFitBeside(tabCount: tabs.count, slot: headerTabWidth + 2, gap: centerGap, maxWidth: IslandLayout.besideLimit(minimal.size))
    }

    /// Whether the open island shows the big tab buttons (Settings → Features → Notch → Tab buttons): on by default with
    /// a Dynamic Island, off otherwise (Medium and Small without an island have their own, smaller tab buttons). Only the tab bar follows this; the island's shape and position follow
    /// `hasDynamicIsland`.
    var largeTabs: Bool { !(minimal.size.isMinimal && !hasDynamicIsland) && tabStyle.isLarge(dynamicIsland: hasDynamicIsland) }

    /// Do the tabs get a row of their own, under the top band? With a Dynamic Island: when they don't fit beside Apple's
    /// island (or it has grown below the band). Otherwise: only large tabs that don't all fit beside the notch.
    var tabsInOwnRow: Bool {
        if hasDynamicIsland { return !(tabsBesideIsland || isFloating) }
        return NotchSizing.tabsInOwnRow(largeTabs: largeTabs, tabCount: tabs.count, notchWidth: notchSize.width)
    }

    /// The height of the header when the tabs sit in the top band (large tabs need more than the notch's own height).
    var headerHeight: CGFloat {
        NotchSizing.headerHeight(hasDynamicIsland: hasDynamicIsland, largeTabs: largeTabs, bandHeight: bandHeight)
    }

    /// With a Dynamic Island the tabs sit in their own row under Apple's island, so they're never covered by it.
    static let islandTabRowHeight: CGFloat = 40
    static let islandButtonSize: CGFloat = 38
    /// The space in the middle of the top band that Notchy keeps clear: the notch, or Apple's island.
    var centerGap: CGFloat { Self.centerGap(islandGap: islandGap, notchWidth: notchSize.width, dynamicIsland: hasDynamicIsland) }

    /// The open island's widest size.
    static let maxExpandedWidth: CGFloat = 740
    /// The widest gap kept for Apple's island, so the battery and the gear (and their padding) always fit beside it in
    /// the open island.
    static let maxCenterGap: CGFloat = maxExpandedWidth - 2 * (headerTrailingReserve + 22)

    static func centerGap(islandGap: CGFloat, notchWidth: CGFloat, dynamicIsland: Bool) -> CGFloat {
        guard dynamicIsland else { return notchWidth }
        return max(notchWidth, min(max(islandGap, notchWidth), maxCenterGap))
    }

    // MARK: Header layout (tabs either side of the notch, battery + ⚙︎ always visible on the right)

    var headerTabWidth: CGFloat {
        if minimal.size.isMinimal && !hasDynamicIsland { return MinimalLayout.headerTabWidth(minimal.size, tabCount: tabs.count) }
        return NotchSizing.buttonWidth(largeTabs: largeTabs, tabCount: tabs.count)
    }
    /// Space reserved on the right of the header for the battery readout and the gear.
    static let headerTrailingReserve: CGFloat = 96
    /// The same, at the size that's showing (Medium and Small show only the battery icon).
    var headerReserve: CGFloat { MinimalLayout.headerTrailingReserve(minimal.size) }
    /// Medium with many tabs, and Small, put the tabs in a row of their own under the notch.
    var tabRowBelow: Bool { !hasDynamicIsland && minimal.size.isMinimal && !MinimalLayout.tabsBesideNotch(minimal.size, tabCount: tabs.count, notchWidth: notchSize.width) }
    /// Medium Home shows the shortcut button on a row under the switches (there is no room beside them), so it is taller.
    var mediumHomeShortcutOnItsOwnRow: Bool {
        let content = expandedWidth - 2 * MinimalLayout.contentPadding(.medium).horizontal
        return minimal.size == .medium && homeShortcut.isAvailable(enabledTabs: Set(tabs), hasMicrophone: voice.hasMicrophone)
            && !MinimalLayout.homeShortcutFitsBeside(contentWidth: content)
    }
    /// The island grows a little wider when many tabs are on, instead of hiding the battery.
    var expandedWidth: CGFloat {
        if hasDynamicIsland {
            return IslandLayout.panelWidth(tabs: tabs, gap: centerGap, floating: isFloating, dropActions: showsDropActions,
                                           size: minimal.size, slot: headerTabWidth + 2)
        }
        if minimal.size.isMinimal { return MinimalLayout.panelWidth(minimal.size, tabCount: tabs.count, notchWidth: notchSize.width) }
        return NotchSizing.width(largeTabs: largeTabs, tabCount: tabs.count, notchWidth: notchSize.width)
    }
    var sideWidth: CGFloat { MinimalLayout.sideWidth(minimal.size, notchHeight: notchSize.height, dynamicIsland: hasDynamicIsland) }

    /// Small always-visible box to the left of the notch, so there's something to aim for when idle.
    var idleBadgeWidth: CGFloat { notchSize.height + 8 }
    private var showsIdleBadge: Bool { hasNotch && !hasDynamicIsland && !isExpanded && showIdleBadge && activity == .none }
    /// No notch and nothing to show: draw nothing at all, so no screen space is used. With a Dynamic Island, Apple's
    /// island is what you see when idle, so Notchy draws nothing either.
    var isHiddenIdle: Bool {
        guard !isExpanded && activity == .none else { return false }
        return hasDynamicIsland || (!hasNotch && !showIdleLogoNoNotch)
    }
    /// No notch, idle, but the user wants the small logo to click.
    var showsNoNotchLogo: Bool { !hasNotch && !hasDynamicIsland && !isExpanded && activity == .none && showIdleLogoNoNotch }
    /// Shifts the island left when only the left-hand idle badge is showing.
    var bodyOffsetX: CGFloat { showsIdleBadge ? -idleBadgeWidth / 2 : 0 }

    var collapsedSize: CGSize {
        let size = activitySize
        guard isFloating else { return size }
        // With no camera between the two sides, put the activity on one line. Button rows keep their height.
        return CGSize(width: size.width, height: max(bandHeight, size.height - bandHeight))
    }

    private var activitySize: CGSize {
        let n = CGSize(width: notchSize.width, height: bandHeight)
        let wide = (isFloating ? 8 : centerGap) + 2 * sideWidth
        if minimal.size.isMinimal && activity != .none {
            return MinimalLayout.collapsedSize(minimal.size, activity: activity, notch: n, centerGap: isFloating ? 8 : centerGap,
                                               showsLyric: showsLyricLine, dynamicIsland: hasDynamicIsland)
        }
        switch activity {
        case .none:
            if hasDynamicIsland { return n }
            if hasNotch { return showIdleBadge ? CGSize(width: n.width + idleBadgeWidth, height: n.height) : n }
            return showIdleLogoNoNotch ? CGSize(width: n.height + 16, height: n.height) : n
        case .hud: return CGSize(width: hasNotch ? wide : max(wide, 240), height: n.height + 26)
        case .notification: return CGSize(width: max(wide, 420), height: n.height + 62)
        case .timerDone: return CGSize(width: max(wide, 360), height: n.height + 44)
        case .toast(_, let text, _): return CGSize(width: max(wide, text.count > 44 ? 480 : 360), height: n.height + 34)
        case .device: return CGSize(width: max(wide, 300), height: n.height + 30)
        case .music where showsLyricLine: return CGSize(width: max(wide, 380), height: n.height + 26)
        case .agents: return Self.agentsCollapsedSize(compact: !showsLineBelow, notch: n, wide: wide)
        case .claude where showsLineBelow: return CGSize(width: max(wide, 400), height: n.height + 26)
        case .sports where showsLineBelow: return CGSize(width: max(wide, 360), height: n.height + 26)
        case .listening: return CGSize(width: max(wide, 420), height: n.height + 26)
        default: return CGSize(width: wide, height: n.height)
        }
    }

    /// Whether a steady activity (agents at work, the AI answering, a live score) adds a line of words under the notch
    /// at Large. With Apple's Dynamic Island they never do: an icon and a dot, count or score sit right beside Apple's
    /// pill in one black capsule as tall as it, like Apple's own Live Activities, with the details one hover away. Other
    /// Macs keep the line (agents only with "Keep agents small" off). Pop-ups, notifications, "Timer finished", a
    /// device, voice and the lyric aren't decided here: they always size their own slim line in `activitySize`.
    static func largeLineBelow(_ activity: LiveActivity, dynamicIsland: Bool, agentsCompact: Bool) -> Bool {
        switch activity {
        case .agents: return !agentsCompact && !dynamicIsland
        case .claude, .sports: return !dynamicIsland
        default: return false
        }
    }

    /// A steady activity at Large shows its line under the notch right now (see `largeLineBelow`).
    var showsLineBelow: Bool {
        Self.largeLineBelow(activity, dynamicIsland: hasDynamicIsland, agentsCompact: agentsCompact)
    }

    /// Agents show as an icon and a dot beside the notch, not a line under it: with "Keep agents small" (the default),
    /// and always beside Apple's Dynamic Island.
    var agentsKeptSmall: Bool { agentsCompact || hasDynamicIsland }

    /// The agents live activity. Compact (the default): a dot beside the notch at its normal height (green while
    /// working, orange when one needs you; the needs-you moment itself is a pop-up). Otherwise a line under the notch.
    static func agentsCollapsedSize(compact: Bool, notch: CGSize, wide: CGFloat) -> CGSize {
        compact ? CGSize(width: wide, height: notch.height) : CGSize(width: max(wide, 340), height: notch.height + 26)
    }

    /// The tab a click on the island opens: the showing pop-up's tab, and nothing once no pop-up is showing.
    static func tabForTap(transientShowing: Bool, tabForTransient: NotchTab?) -> NotchTab? {
        transientShowing ? tabForTransient : nil
    }

    /// Opening the island while an agent needs you (and the notch shows only a dot, or its pop-up) goes straight to
    /// the Agents tab, so the request is right there.
    static func opensAgentsOnOpen(compact: Bool, activity: LiveActivity, transientTab: NotchTab?, attention: Int) -> Bool {
        guard compact, attention > 0 else { return false }
        switch activity {
        case .agents(_, let waiting): return waiting > 0
        case .toast(_, _, let tint): return transientTab == .agents && tint == .orange // "needs you", not "finished"
        default: return false
        }
    }

    /// Switches to the Agents tab with a thread that needs you selected. `preferring` is the thread a pop-up was about.
    /// An open panel keeps its selection (see `selectsWaitingThread`).
    private func showWaitingAgent(preferring target: String? = nil) {
        guard isTabEnabled(.agents), let first = agents.waitingThreads.first else { return }
        let named = agents.waitingThreads.first { $0.id == target }
        let pick = named ?? first
        if Self.selectsWaitingThread(isExpanded: isExpanded, composerFocused: composerActive,
                                     selectedNeedsAttention: agents.selected?.needsAttention == true,
                                     namedByPopUp: named != nil) {
            agents.pickThread(pick.id)
        }
        tab = .agents
    }

    /// The background continues under the native pill. Controls and drop targets stay outside this area.
    var systemClearance: CGSize {
        guard hasDynamicIsland else { return .zero }
        return CGSize(width: isFloating ? Self.canvasWidth : centerGap, height: max(notchSize.height, islandBottom))
    }

    var bodySize: CGSize { isExpanded ? expandedSize : collapsedSize }
    var topRadius: CGFloat { hasDynamicIsland ? 0 : (isExpanded ? 14 : 6) }
    var bottomRadius: CGFloat {
        if hasDynamicIsland { return isExpanded ? 22 : min(20, collapsedSize.height / 2) }
        return isExpanded ? 26 : (collapsedSize.height > notchSize.height ? 20 : 10)
    }
    var shapeSize: CGSize { CGSize(width: bodySize.width + 2 * topRadius, height: bodySize.height) }

    /// Notifications and "timer done" have their own buttons, and a toast with an action (update, battery) is clicked
    /// where it is, so hovering them shouldn't expand the island and hide what's being clicked
    /// (unless the pointer goes on into the notch: see `hoverOpens`).
    private var transientIsInteractive: Bool {
        switch transient {
        case .notification, .timerDone: return true
        case .toast: return actionForTransient != nil
        default: return false
        }
    }

    /// The area (in global screen coordinates) that should receive the mouse.
    func interactiveRect(screenFrame: CGRect) -> CGRect {
        if isHiddenIdle {
            // Hidden: a strip along the top edge, so pushing the cursor to the top center opens the island.
            return CGRect(x: screenFrame.midX - 140, y: screenFrame.maxY - 3, width: 280, height: 7)
        }
        if hasDynamicIsland {
            let body = bodySize
            return CGRect(x: screenFrame.midX - body.width / 2, y: screenFrame.maxY - panelOffsetY - body.height,
                          width: body.width, height: body.height + 1)
        }
        let s = shapeSize
        let w = s.width + (isExpanded ? 0 : 24)
        let h = s.height + (isExpanded ? 10 : 8)
        // Extend a few points above the screen: with the cursor pushed to the very top, mouseLocation.y == maxY,
        // which a rect ending exactly at maxY wouldn't contain.
        return CGRect(x: screenFrame.midX + bodyOffsetX - w / 2, y: screenFrame.maxY - h, width: w, height: h + 4)
    }

    // MARK: Hover / expand

    func setHovering(_ hovering: Bool, overNotch: Bool = false) {
        if TouchLog.isOn, hovering != isHovering || hoverNeedsResync {
            TouchLog.log("hover \(hovering ? "on" : "off") pointer=\(TouchLog.point(pointerInput.location())) resync=\(hoverNeedsResync) expanded=\(isExpanded) \(TouchLog.pointerHistory())")
        }
        let wasOverNotch = isOverNotch
        isOverNotch = hovering && overNotch
        if hoverNeedsResync {
            // The pointer moved after a touch: from now on it decides again, wherever it is.
            hoverNeedsResync = false
            isHovering = hovering
            scheduleHover(hovering)
        } else if hovering != isHovering {
            isHovering = hovering
            scheduleHover(hovering)
        } else if isOverNotch && !wasOverNotch && hovering {
            scheduleHover(true) // moved from a notification's banner up into the notch
        }
    }

    /// The pointer is over the notch itself (the top strip), not just the pop-up hanging below it.
    private var isOverNotch = false

    /// Hovering normally opens the island. A notification or "timer done" pop-up has its own buttons, so hovering
    /// the pop-up leaves it alone; moving on up into the notch puts the pop-up away and opens the island.
    static func isInNotchBand(_ point: CGPoint, screenFrame: CGRect, notchHeight: CGFloat) -> Bool {
        point.y >= screenFrame.maxY - notchHeight
    }

    /// The question to put back on hold when hovering opens the island over the link pop-up (nothing if none was offered
    /// or the AI tab has been switched off meanwhile).
    static func linkQuestionToRestore(offered: String?, aiOn: Bool) -> String? {
        aiOn ? offered : nil
    }

    /// The pointer not being on the island closes it only when it isn't being used by touch.
    static func hoverMayClose(touchActive: Bool) -> Bool { !touchActive }

    static func hoverOpens(transientIsInteractive: Bool, overNotch: Bool) -> Bool {
        !transientIsInteractive || overNotch
    }

    private func scheduleHover(_ hovering: Bool) {
        hoverWork?.cancel()
        guard !openedFromMenuBar else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if hovering {
                guard Self.hoverOpens(transientIsInteractive: self.transientIsInteractive, overNotch: self.isOverNotch) else { return }
                // A held battery reminder stays held: the island is opening, so it's for when it closes again.
                // Read which thread the pop-up is about before dismissing it clears that.
                let target = self.agentTargetForTransient
                let offered = self.offeredLinkQuestion
                if self.transientIsInteractive { self.dismissTransient(releasingHeldReminder: false) }
                // A link's question the pop-up was offering waits again (it fills the AI tab if it is opened empty).
                if let q = Self.linkQuestionToRestore(offered: offered, aiOn: self.isTabEnabled(.claude)) { self.assistant.holdLinkQuestion(q) }
                self.expand(jumpToWaitingAgent: true, preferredThread: target)
            } else if self.keptOpenForNow {
                self.scheduleHover(false) // a menu is open or a drag is in progress: check again shortly
            } else if Self.hoverMayClose(touchActive: self.touch.isActive) {
                self.collapse(reason: "pointer left")
            } else {
                // Opened or used by touch: a finger can't hover, so the pointer being elsewhere (or the panel losing
                // the keyboard) isn't leaving. The close after the last touch decides.
                TouchLog.log("hover close ignored: touch session")
            }
        }
        hoverWork = work
        // When hidden on a notch-less screen, wait a bit longer so quick trips to the menu bar don't open it.
        let delay = hovering && (!isHiddenIdle || hasDynamicIsland) ? 0.12 : 0.3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Something that keeps the island open for now, whatever the pointer does: a menu, a press or drag in progress,
    /// a file being dropped, or typing in one of its text fields.
    private var keptOpenForNow: Bool {
        menuOpen || pointerInput.buttonDown() || dropPreview || (composerActive && panelIsKey)
    }

    // MARK: Touch

    /// One step of a finger on the island's window (see `TouchInput`). `onIsland`: it landed on the island itself.
    func handleTouch(_ sample: TouchInput.Sample, onIsland: Bool, pointer: CGPoint? = nil) {
        TouchLog.log("touch \(sample.phase) at=\(TouchLog.point(sample.location)) onIsland=\(onIsland) list=\(sample.inScrollingContent) expanded=\(isExpanded)")
        switch sample.phase {
        case .began:
            touch.began(at: sample.location, time: sample.time)
            touchIdleWork?.cancel()
            hoverWork?.cancel()
            isHovering = false
            isOverNotch = false
            touchSwipe.began(at: sample.location, time: sample.time,
                             eligible: TouchSwipe.canStart(expanded: isExpanded, onIsland: onIsland,
                                                           inScrollingContent: sample.inScrollingContent))
        case .moved:
            touch.moved(to: sample.location, time: sample.time)
            if touchSwipe.moved(to: sample.location, time: sample.time) { swipedUp() }
        case .ended, .cancelled:
            if sample.phase == .ended, touchSwipe.ended(at: sample.location, time: sample.time) { swipedUp() }
            touchSwipe.cancel()
            // Parked where the pointer is now and where the finger lifted: macOS may move the pointer there afterwards.
            touch.ended(pointer: pointer ?? pointerInput.location(), lift: sample.location)
            scheduleTouchIdleClose()
        }
    }

    /// A finger whose lift never arrived (a menu or a window change swallowed it): nothing has been heard from it for
    /// a while and no button is down, so treat it as lifted. Without this the pointer would stay "parked" forever and
    /// hovering, the timed close and later touches would all stop working. True when it ended one (the window
    /// controller then forgets the finger too). Called with the pointer samples, so it adds no timer of its own.
    @discardableResult
    /// `heldByRecognizer`: the finger pan recognizer is tracking a finger right now. It sends nothing while the
    /// finger rests (holding a slider), so silence then doesn't mean the finger lifted.
    func endStuckTouch(now: TimeInterval, heldByRecognizer: Bool = false) -> Bool {
        guard !heldByRecognizer, touch.looksStuck(now: now, buttonDown: pointerInput.buttonDown()) else { return false }
        TouchLog.log("touch stuck: treated as lifted")
        touchSwipe.cancel()
        touch.ended(pointer: pointerInput.location(), lift: touch.lastLocation)
        scheduleTouchIdleClose()
        return true
    }

    /// Swiped up with a finger: close, like Apple's Dynamic Island on iPhone.
    private func swipedUp() {
        touchIdleWork?.cancel()
        collapse(reason: "swiped up")
    }

    /// The pointer sample at `point` is left over from a touch and isn't hovering (see `TouchPresence`). When it has
    /// moved, the touch session is over and the next `setHovering` decides afresh.
    func pointerParkedByTouch(at point: CGPoint) -> Bool {
        guard touch.isActive else { return false }
        if touch.holds(point) { return true }
        TouchLog.log("pointer moved after touch: hover decides again at=\(TouchLog.point(point)) \(TouchLog.pointerHistory())")
        touchIdleWork?.cancel()
        hoverNeedsResync = true
        return false
    }

    /// A press in another app (a tap elsewhere) while you're using the island by touch closes it, like tapping away
    /// from it on iPhone. (With a mouse, the pointer leaving already closed it.)
    func pressedElsewhere() {
        guard touch.isActive, !touch.fingerDown else { return }
        touchIdleWork?.cancel()
        collapse(reason: "tap elsewhere")
    }

    private var touchClosePending: Bool { touchIdleWork.map { !$0.isCancelled } ?? false }

    private func scheduleTouchIdleClose(after delay: TimeInterval? = nil) {
        touchIdleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.touchIdleWork = nil // it has run: no close is pending any more
            switch Self.touchIdleStep(touchActive: self.touch.isActive, fingerDown: self.touch.fingerDown,
                                      openedFromMenuBar: self.openedFromMenuBar, keptOpen: self.keptOpenForNow) {
            case .close: self.collapse(reason: "touch timeout")
            case .wait: self.scheduleTouchIdleClose(after: 1) // typing or a menu: check again in a moment
            case .nothing: break
            }
        }
        touchIdleWork = work
        scheduleTouchWork(delay ?? touchCloseDelay, work)
    }

    /// `jumpToWaitingAgent`: opened by hovering, so show a waiting agent's request (compact mode). Opens that pick a
    /// tab themselves (links, shortcuts, drops) leave it false and keep their tab.
    /// Counts opens, so delayed work from an earlier open (like the daily brief) can't act on a later one.
    private(set) var openCount = 0

    func expand(jumpToWaitingAgent: Bool = false, allowBrief: Bool = true, preferredThread: String? = nil) {
        guard !isExpanded else { return }
        TouchLog.log("expand touchActive=\(touch.isActive) hovering=\(isHovering)")
        let jumped = jumpToWaitingAgent && Self.opensAgentsOnOpen(compact: agentsKeptSmall || minimal.size.isMinimal, activity: activity,
                                  transientTab: transient == nil ? nil : tabForTransient, attention: agents.attentionCount)
        if jumped { showWaitingAgent(preferring: preferredThread) }
        openCount += 1
        let thisOpen = openCount // callbacks below belong to this open only
        updateIsland()
        withAnimation(Self.spring) { isExpanded = true }
        homeGridShown()
        // Tell the agents service right away (not only in the delayed refresh below, which a later open can cancel),
        // so the Agents tab never shows with its checks slowed down.
        updateAgentsShown()
        agentThreadShown(agents.selectedID)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        guard !isDemoMode, !isolatedForTests else { return }
        // Refresh once the open animation has finished, so the work (and the redraws it causes) can't make it stutter.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.isExpanded, self.openCount == thisOpen else { return }
            self.music.refresh()
            self.calendar.refresh()
            self.toggles.refreshKeepAwake()
            self.tabDidChange()
            // First open of the day: the daily brief (after calendar and weather have had a moment to refresh).
            // (Not when this open went to an agent's request: the brief waits for the next open.)
            if allowBrief && !jumped && self.brief.shouldShowAutomatically() && self.isTabEnabled(.home) && !self.showsDropActions {
                self.weather.refreshIfStale()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    // Home may have been switched off meanwhile (another size picked in Settings).
                    guard let self, self.isExpanded, self.openCount == thisOpen, self.isTabEnabled(.home) else { return }
                    withAnimation(Self.spring) {
                        self.tab = .home
                        self.brief.show(self.briefInputs())
                    }
                    self.mail.refreshIfDue(.briefShown)
                }
            }
        }
    }

    /// The island lost keyboard focus (the user clicked another app): close it if the pointer isn't over it.
    func panelResignedKey() {
        TouchLog.log("panel resigned key hovering=\(isHovering)")
        panelIsKey = false
        if !isHovering { scheduleHover(false) }
    }

    /// A finger has no hover position. Keep the panel open until a second tap or a click elsewhere.
    func toggleFromMenuBar() {
        hoverWork?.cancel()
        if isExpanded {
            collapse()
        } else {
            openedFromMenuBar = true
            expand()
        }
    }

    /// Every close comes through here. With `NOTCHY_TOUCH_LOG` set, each one is logged with its reason and caller.
    func collapse(reason: String = "", file: StaticString = #fileID, line: UInt = #line) {
        if TouchLog.isOn, isExpanded {
            TouchLog.log("collapse reason=\(reason.isEmpty ? "-" : reason) from=\(file):\(line) touchActive=\(touch.isActive) fingerDown=\(touch.fingerDown)")
        }
        openedFromMenuBar = false
        touchIdleWork?.cancel() // a close that was waiting belongs to this opening, not the next one
        guard isExpanded else { return }
        withAnimation(Self.spring) { isExpanded = false }
        updateSystemMonitor()
        updateAgentsShown() // closed: the agents service slows its checks again (every close comes through here)
        applyServiceRuns() // closed: a Home tile's service with its tab off stops checking
        releaseHeldBatteryReminder()
    }

    func handleTap() {
        switch transient {
        case .notification(let n):
            if let url = n.appURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
            dismissTransient()
        case .timerDone:
            dismissTransient()
        default:
            if transient != nil, let action = actionForTransient {
                actionForTransient = nil
                dismissTransient()
                action()
                return
            }
            var toRequest = false
            if transient == nil, !isExpanded,
               Self.opensAgentsOnOpen(compact: agentsKeptSmall || minimal.size.isMinimal, activity: activity, transientTab: nil, attention: agents.attentionCount) {
                toRequest = true // the orange "needs you" dot opens the request (and keeps it on screen)
            } else if let t = Self.tabForTap(transientShowing: transient != nil, tabForTransient: tabForTransient),
                      isTabEnabled(t) {
                // A "needs you" pop-up opens the thread it is about, even if the selection was left alone while typing.
                if t == .agents,
                   let id = Self.popUpTargetSelection(target: agentTargetForTransient, threadIDs: agents.threads.map(\.id)) {
                    agents.pickThread(id)
                }
                tab = t
                dismissTransient()
            }
            // Opened with the pointer somewhere else: that was a finger (a mouse would be hovering the island). Close it
            // after a while like any touch, even if macOS didn't mark the touch as one.
            // (A mouse click on the island before the next hover sample is still a mouse: the pointer is on the island.)
            // Armed again for every opening, unless a finger is down or a touch already set this opening's close.
            // Demo mode too: on screen it's tried with a real finger (offscreen renders and scripted states never tap).
            let pointerOnIsland = pointerInput.onIsland()
            TouchLog.log("tap expanded=\(isExpanded) hovering=\(isHovering) pointerOnIsland=\(pointerOnIsland) pointer=\(TouchLog.point(pointerInput.location())) touchActive=\(touch.isActive) \(TouchLog.pointerHistory())")
            if !isHovering, !touch.fingerDown, !touchClosePending, !isExpanded, !pointerOnIsland {
                let pointer = pointerInput.location()
                touch.ended(pointer: pointer, lift: pointer)
                scheduleTouchIdleClose()
            }
            expand(jumpToWaitingAgent: toRequest)
        }
    }

    // MARK: Transients

    /// Something asked for the AI (a `notchy://ask` link, a spoken question) while the AI tab is off. Say so and where
    /// to turn it on, never nothing.
    /// `fromLink` is a `notchy://ask` link (any website can send one): it waits rather than replace any pop-up that is
    /// showing (an update, an agent that needs you, a notification, a finished timer, "Path copied"). One flag holds it;
    /// it shows once the notch is free.
    func showAIOffNotice(fromLink: Bool = false) {
        // The open panel draws no pop-ups, so the notice would expire unseen: hold it until the notch closes.
        guard !Self.aiOffNoticeWaits(isExpanded: isExpanded, fromLink: fromLink, popUpShowing: transient != nil,
                                     actionablePopUpShowing: showingClickableToast && !showingAIOffNotice) else {
            pendingAIOffNotice = true
            return
        }
        pendingAIOffNotice = false
        // Where the click goes is decided when it happens, for the size that is on then.
        show(.toast(symbol: "sparkle", text: Self.aiOffNoticeText, tint: .claude), for: 6, kind: .feedback,
             action: { [weak self] in self?.openAIOffSettings() })
    }

    /// The pop-up when someone tries to talk on a Mac with no microphone.
    static let noMicrophoneToast = "No microphone. Connect one to talk"

    /// Says there's no microphone: at once on a closed notch, or once the open panel (which draws no pop-ups) closes
    /// and no pop-up you can click (an agent that needs you, an update) is showing. True if the pop-up is on screen.
    @discardableResult
    func showNoMicrophoneNotice() -> Bool {
        guard !Self.noMicrophoneNoticeWaits(isExpanded: isExpanded, clickablePopUpShowing: showingClickableToast) else {
            pendingNoMicrophoneNotice = true
            return false
        }
        pendingNoMicrophoneNotice = false
        return present(.toast(symbol: "mic.slash.fill", text: Self.noMicrophoneToast, tint: .orange), for: 4,
                       kind: .feedback) == .shown
    }

    /// Holding the talk key is your own action, but "No microphone" never replaces a pop-up you can click to act on.
    static func noMicrophoneNoticeWaits(isExpanded: Bool, clickablePopUpShowing: Bool = false) -> Bool {
        isExpanded || clickablePopUpShowing
    }

    /// Whether "No microphone" is waiting for the panel to close (tests read it).
    var noMicrophoneNoticeHeld: Bool { pendingNoMicrophoneNotice }

    /// The notice is held while the panel is open, and (when a link asked) while any pop-up is showing, clickable or
    /// not: a website never takes the place of a real notice. Holding the talk key (your own action) shows it at once,
    /// but never over a pop-up you can click to act on (an agent that needs you, an update): that one stays, and the
    /// notice shows when it is gone. Why waiting, not re-offering: the held notice then goes out through the one path every
    /// other held notice uses, and the pop-up is never shown twice.
    static func aiOffNoticeWaits(isExpanded: Bool, fromLink: Bool, popUpShowing: Bool, actionablePopUpShowing: Bool = false) -> Bool {
        isExpanded || (fromLink && popUpShowing) || actionablePopUpShowing
    }

    /// The AI-off notice itself is on screen (asking again just shows it again).
    private var showingAIOffNotice: Bool {
        if case .toast(_, let text, _) = transient { return text == Self.aiOffNoticeText }
        return false
    }

    /// What clicking the notice does: the settings page for the size that is on now, or nothing once AI is back on.
    static func aiOffNoticeClick(aiOn: Bool, minimal: Bool) -> SettingsPage? {
        aiOn ? nil : aiOffSettingsPage(minimal: minimal)
    }

    private func openAIOffSettings() {
        guard let page = Self.aiOffNoticeClick(aiOn: isTabEnabled(.claude), minimal: minimal.size.isMinimal) else { return }
        openSettings(page: page)
    }

    /// The notice's words. A constant on purpose: nothing a link or a voice recording said ever goes into it.
    static let aiOffNoticeText = "The AI tab is off · Click to turn it on"

    static func aiOffSettingsPage(minimal: Bool) -> SettingsPage { minimal ? .size : .tabs }

    /// What a `notchy://ask` link does. `open` carries the only text that may reach the composer (to be reviewed, never
    /// sent); `showNotice` carries nothing: with the AI tab off the link's text is never read, and the tab isn't opened.
    enum AskLinkAction: Equatable {
        case open(prefill: String?)
        case showNotice
    }

    /// Decides what `notchy://ask?q=…` does, from the link and whether the AI tab is on. Any website can open this link,
    /// so with the AI tab off the answer is the notice and the question is never looked at.
    static func askLinkAction(for url: URL, aiOn: Bool) -> AskLinkAction {
        guard aiOn else { return .showNotice }
        let question = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
        return .open(prefill: question?.isEmpty == false ? question : nil)
    }

    /// The pop-up that shows an AI answer when the AI tab isn't open. It answers a question you just asked (spoken, typed,
    /// or from a dropped file), so it's `feedback`: it shows at every size, even if "AI is answering" is switched off.
    static let answerPopUpKind: NotchActivityKind = .feedback

    static func answerToast(onDevice: Bool, firstLine: String) -> Transient {
        .toast(symbol: "sparkle", text: "\(onDevice ? "AI" : "Claude") · \(firstLine.isEmpty ? "Answer ready" : firstLine)", tint: .claude)
    }

    /// What becomes of a pop-up, in two layers: Apple's island takes its share first (IslandOwnership), then, at Medium
    /// and Small, the size's choices (a kind the user left out there isn't shown). A size can only hide things; it never
    /// turns on something Apple's island owns, because the ownership check comes first.
    enum PopUpOutcome: Equatable {
        case shown
        /// Apple's island shows it instead.
        case ownedByAppleIsland
        /// The person turned this kind off at this size.
        case hiddenBySize
    }

    static func popUpOutcome(_ t: Transient, tab: NotchTab? = nil, kind: NotchActivityKind? = nil, hasDynamicIsland: Bool,
                             native: IslandOwnership.Native, minimal: MinimalConfig, hudReplacesSystem: Bool = false,
                             largeTabs: Set<NotchTab>? = nil) -> PopUpOutcome {
        guard admits(t, hasDynamicIsland: hasDynamicIsland, native: native) else { return .ownedByAppleIsland }
        guard minimal.allows(NotchActivityKind.of(t, tab: tab, explicit: kind), hudReplacesSystem: hudReplacesSystem,
                             largeTabs: largeTabs, hasDynamicIsland: hasDynamicIsland) else { return .hiddenBySize }
        return .shown
    }

    /// Whether a pop-up counts as *handled*, which is what lets a device or a score count as announced:
    /// - shown: yes, it went on screen.
    /// - hidden by the size: yes. The person turned that kind off, so it isn't retried: a score or device that kept
    ///   coming back would be announced again and again for something they chose not to see.
    /// - Apple's island owns it: no. Apple's island shows it, so Notchy never announced anything.
    static func countsAsHandled(_ outcome: PopUpOutcome) -> Bool { outcome != .ownedByAppleIsland }

    /// Puts a pop-up on screen unless Apple's island shows it or this size leaves it out. Returns whether it counts
    /// as handled (see `countsAsHandled`).
    @discardableResult
    func show(_ t: Transient, for seconds: Double, tab: NotchTab? = nil, kind: NotchActivityKind? = nil, action: (() -> Void)? = nil) -> Bool {
        Self.countsAsHandled(present(t, for: seconds, tab: tab, kind: kind, action: action))
    }

    /// Same as `show`, but says what happened, for the few callers that must know whether it really appeared.
    @discardableResult
    func present(_ t: Transient, for seconds: Double, tab: NotchTab? = nil, kind: NotchActivityKind? = nil,
                 action: (() -> Void)? = nil) -> PopUpOutcome {
        let outcome = Self.popUpOutcome(t, tab: tab, kind: kind, hasDynamicIsland: hasDynamicIsland, native: native,
                                        minimal: minimal, hudReplacesSystem: usesHUDReplacement, largeTabs: Set(largeNotchTabs))
        guard outcome == .shown else { return outcome }
        Self.log.info("show transient: \(String(describing: t), privacy: .private)")
        tabForTransient = tab
        kindForTransient = kind
        actionForTransient = action
        agentTargetForTransient = nil
        offeredLinkQuestion = nil
        withAnimation(Self.spring) { transient = t }
        scheduleTransientDismiss(after: seconds)
        return outcome
    }

    /// What happens when a T3 Code thread starts needing you.
    enum NeedsYouAlert: Equatable {
        /// This size hides the pop-up, or Apple's island owns it: no pop-up, no sound.
        case none
        /// The closed notch shows the pop-up now, with the sound.
        case showNow
        /// The open panel draws no pop-ups: the sound plays now (the cue), the pop-up is held until the panel closes.
        case holdUntilClosed
    }

    static func needsYouAlert(_ outcome: PopUpOutcome, isExpanded: Bool) -> NeedsYouAlert {
        guard outcome == .shown else { return .none }
        return isExpanded ? .holdUntilClosed : .showNow
    }

    static func needsYouPlaysSound(_ alert: NeedsYouAlert) -> Bool { alert != .none }

    /// Which thread clicking a "needs you" pop-up selects: the one it is about, if it is still in the list.
    static func popUpTargetSelection(target: String?, threadIDs: [String]) -> String? {
        target.flatMap { threadIDs.contains($0) ? $0 : nil }
    }

    /// What a `notchy://ask` link does with its question: open the AI tab now (panel closed), or keep it until the panel is
    /// closed (open panel: nothing on screen changes).
    enum AskLinkDelivery: Equatable { case openAITab, holdUntilClosed }

    static func askLinkDelivery(isExpanded: Bool) -> AskLinkDelivery { isExpanded ? .holdUntilClosed : .openAITab }

    /// The pop-up that offers a held link question. Constant words on purpose: the question itself is never shown here.
    static let askLinkNoticeText = "A link has a question for you"

    /// Opens the panel on the AI tab with a link's question in the composer (to be read and sent by the person, never
    /// sent by this). Only called with the panel closed, or from the pop-up the person clicked.
    private func openAITab(prefill: String?) {
        guard isTabEnabled(.claude) else { showAIOffNotice(); return }
        tab = .claude
        expand(allowBrief: false)
        if let question = prefill { assistant.prefill(fromLink: question) } else { assistant.focusRequest &+= 1 }
    }

    /// A `notchy://` link may change tabs only while the panel is closed: an open panel's content never moves under the
    /// pointer because of something a website opened.
    static func urlMayChangeTab(isExpanded: Bool) -> Bool { !isExpanded }

    /// Whether a thread that needs you may take over the Agents selection right away. Never while the panel is open (the
    /// card under the pointer must not change into another thread's request: a click would approve what wasn't seen),
    /// nor while the composer has keyboard focus, nor away from a thread that itself needs you. The pop-up (held until the
    /// panel closes) still opens that thread when clicked.
    /// Opening the closed notch onto a pop-up's own thread (`namedByPopUp`: still waiting) is the person choosing it, so it
    /// is opened even when another thread also needs you.
    /// A thread still being started keeps the selection too (`startPending`): a background alert must not move it, or the
    /// new thread could no longer take the selection when T3 Code finishes. The alert stays available (its pop-up).
    static func selectsWaitingThread(isExpanded: Bool, composerFocused: Bool, selectedNeedsAttention: Bool,
                                     namedByPopUp: Bool = false, startPending: Bool = false) -> Bool {
        if namedByPopUp { return !isExpanded }
        return !isExpanded && !composerFocused && !selectedNeedsAttention && !startPending
    }

    /// Drops that thread's held pop-up when it was just answered or is showing on the open Agents tab. Others stay held.
    func agentThreadHandled(_ id: String?) {
        heldNeedsYou.handled(id)
    }

    /// The Agents tab is open on `id`: the person can see that thread, so nothing is left to announce for it.
    private func agentThreadShown(_ id: String?, composerShowing: Bool? = nil) {
        // A new thread still starting brings its composer back when the tab is rebuilt, so it covers the detail even
        // before the (just-rebuilt) tab has said so.
        let covered = Self.composerCoversDetail(showing: composerShowing ?? agents.showsComposer,
                                                startPending: agents.startingProjectID != nil)
        guard Self.threadDetailVisible(isExpanded: isExpanded, tab: tab, composerShowing: covered,
                                       selectedID: id, thread: id) else { return }
        agentThreadHandled(id)
    }

    /// Whether a new-thread composer covers the selected thread's detail: it is open, or a start is still pending (the
    /// Agents tab shows it again as soon as it is rebuilt).
    static func composerCoversDetail(showing: Bool, startPending: Bool) -> Bool { showing || startPending }

    /// Whether the person can see this thread's own detail: the panel is open on the Agents tab with that thread selected,
    /// and no new-thread composer covers it.
    static func threadDetailVisible(isExpanded: Bool, tab: NotchTab, composerShowing: Bool, selectedID: String?, thread: String?) -> Bool {
        isExpanded && tab == .agents && !composerShowing && thread != nil && selectedID == thread
    }

    private func agentNeedsYou(_ t: AgentsService.AgentThread) {
        if Self.selectsWaitingThread(isExpanded: isExpanded, composerFocused: composerActive,
                                     selectedNeedsAttention: agents.selected?.needsAttention == true,
                                     startPending: agents.startingProjectID != nil) {
            agents.selectWaiting(t.id) // the notch did this, not the person: it is not a pick
        }
        let toast = Self.needsInputToast(question: t.isWaitingOnQuestion, title: t.title)
        let popUp = Transient.toast(symbol: toast.symbol, text: toast.text, tint: .orange)
        let outcome = Self.popUpOutcome(popUp, tab: .agents, hasDynamicIsland: hasDynamicIsland, native: native, minimal: minimal,
                                        hudReplacesSystem: usesHUDReplacement, largeTabs: Set(largeNotchTabs))
        let alert = Self.needsYouAlert(outcome, isExpanded: isExpanded)
        if Self.needsYouPlaysSound(alert) { NSSound(named: "Tink")?.play() }
        switch alert {
        case .none: break
        case .holdUntilClosed:
            // Its detail is on screen (not covered by a new-thread composer): nothing to hold for this thread. Other threads' holds stay.
            if Self.threadDetailVisible(isExpanded: isExpanded, tab: tab,
                                        composerShowing: Self.composerCoversDetail(showing: agents.showsComposer,
                                                                                   startPending: agents.startingProjectID != nil),
                                        selectedID: agents.selectedID, thread: t.id) {
                heldNeedsYou.handled(t.id)
            } else {
                heldNeedsYou.hold(t.id)
            }
        case .showNow: showNeedsYouToast(t)
        }
    }

    /// Releasing held notices stops after an agent alert only when it really went on screen (its dismissal releases the
    /// next one). One this size hides leaves nothing to do that, so the drain goes on to the next held notice.
    static func agentAlertEndsDrain(_ outcome: PopUpOutcome) -> Bool { outcome == .shown }

    /// Shows the pop-up for a thread that needs you, and says whether it really appeared (this size may hide it).
    @discardableResult
    private func showNeedsYouToast(_ t: AgentsService.AgentThread) -> PopUpOutcome {
        let toast = Self.needsInputToast(question: t.isWaitingOnQuestion, title: t.title)
        let outcome = present(.toast(symbol: toast.symbol, text: toast.text, tint: .orange), for: 8, tab: .agents)
        if outcome == .shown { agentTargetForTransient = t.id }
        return outcome
    }

    /// The device pop-up only exists on the closed island.
    static func canShowDevicePopup(isExpanded: Bool) -> Bool { !isExpanded }

    /// Whether a connection pop-up for this device would really be shown, which is what lets it count as announced.
    static func showsDevicePopup(_ device: BluetoothService.Device, isExpanded: Bool, hasDynamicIsland: Bool,
                                 native: IslandOwnership.Native) -> Bool {
        canShowDevicePopup(isExpanded: isExpanded) && admits(.device(device), hasDynamicIsland: hasDynamicIsland, native: native)
    }

    /// Score pop-ups need the closed island too: no tab shows a toast while open, so one "accepted" then would
    /// expire unseen and be recorded as announced.
    static func canShowScorePopup(isExpanded: Bool) -> Bool { !isExpanded }

    /// Volume/brightness feedback: brief pop-up when closed; when open, the level line lingers a little longer.
    func showHUD(_ kind: HUDKind, up: Bool? = nil) {
        // Apple's Dynamic Island shows volume and brightness; showing them here too would double up.
        guard shows(kind == .volume ? .volumeHUD : .brightnessHUD) else { return }
        let level = hudLevel(kind)
        if let up {
            hudUp = up
        } else if let old = lastHUDLevels[kind], abs(level - old) > 0.001 {
            hudUp = level > old
        } else if up == nil, lastHUDLevels[kind].map({ abs(level - $0) <= 0.001 }) == true {
            return // a duplicate notification for a change we've already shown
        }
        lastHUDLevels[kind] = level
        hudPulse &+= 1
        show(.hud(kind), for: isExpanded ? 2.5 : 1.6)
    }

    /// After a change of size or choices: a pop-up still on screen that the new settings wouldn't show is dismissed (and
    /// can no longer be clicked). Pop-ups the new settings allow, like feedback, stay.
    func dropTransientIfNotAllowed() {
        guard let t = transient else { return }
        let outcome = Self.popUpOutcome(t, tab: tabForTransient, kind: kindForTransient, hasDynamicIsland: hasDynamicIsland, native: native,
                                        minimal: minimal, hudReplacesSystem: usesHUDReplacement, largeTabs: Set(largeNotchTabs))
        if outcome != .shown { dismissTransient() }
    }

    /// Runs a change to the size, the tabs or the choices, then tidies up what it can leave behind: a recording that
    /// has nowhere to go once the AI tab is off, and a pop-up the new settings don't show.
    func applyingSettingsChange(_ change: () -> Void) {
        let aiWas = isTabEnabled(.claude)
        change()
        if Self.aiJustTurnedOff(was: aiWas, now: isTabEnabled(.claude)) {
            voice.cancel() // also drops a start still waiting on permission
            // A link's question waits for the AI tab; with it off, the question is dropped, never kept for later.
            _ = assistant.takeHeldLinkQuestion()
            assistant.linkDraft = nil // a question the (set-up) AI tab never took must not fill the composer after setup
            if offeredLinkQuestion != nil { offeredLinkQuestion = nil; dismissTransient() }
        }
        dropTransientIfNotAllowed()
    }

    /// AI went from on to off at the size that is showing (switching between sizes that both have it on is not that).
    static func aiJustTurnedOff(was: Bool, now: Bool) -> Bool { was && !now }

    func dismissTransient(releasingHeldReminder: Bool = true) {
        transientWork?.cancel()
        withAnimation(Self.spring) { transient = nil }
        if releasingHeldReminder { releaseHeldBatteryReminder() }
    }

    private func scheduleTransientDismiss(after seconds: Double) {
        transientWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.transientIsInteractive && self.isHovering {
                self.scheduleTransientDismiss(after: 1) // keep it while the user is pointing at it
                return
            }
            withAnimation(Self.spring) { self.transient = nil }
            self.releaseHeldBatteryReminder()
        }
        transientWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func muteNotifications(from item: NotificationItem) {
        notifications.mute(item.bundleID)
        dismissTransient()
    }

    // MARK: File drag & drop

    /// Whether dropping files on the notch does anything with the current settings.
    var acceptsDrops: Bool { dropActionsEnabled || isTabEnabled(.shelf) }
    var showsDropActions: Bool { dropPreview || ((isDropTargeted || fileDragActive) && dropActionsEnabled) }

    /// Called while a file drag hovers over the notch.
    func beginFileDrag() {
        if !dropActionsEnabled && isTabEnabled(.shelf) && tab != .shelf { tab = .shelf }
    }

    func dropTargetChanged(_ targeted: Bool) {
        isDropTargeted = targeted
        if !targeted { dropHover = nil }
        if targeted {
            if !dropActionsEnabled && isTabEnabled(.shelf) { tab = .shelf }
            expand()
        }
    }

    /// A nil point means the file is approaching or crossing the camera. Show the
    /// choices, but never keep a previous action highlighted in that area.
    func fileDragMoved(to local: CGPoint?) {
        if !fileDragActive {
            fileDragActive = true
            if !dropActionsEnabled && isTabEnabled(.shelf) { tab = .shelf }
            expand(allowBrief: false)
        }
        if let local { updateDropHover(local) }
        else if dropHover != nil { dropHover = nil }
    }

    func fileDragLeft() {
        guard fileDragActive else { return }
        fileDragActive = false
        if !isDropTargeted { dropHover = nil }
    }

    /// The mouse was released over the island during a file drag. If AppKit didn't deliver the drop to us
    /// (it can miss windows that only just started accepting the mouse), read the dragged files ourselves.
    func fileDragReleased(at local: CGPoint) {
        guard fileDragActive else { return }
        updateDropHover(local)
        let hover = dropHover
        fileDragActive = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, Date().timeIntervalSince(self.lastDropHandled) > 1 else { return } // the normal drop ran
            let urls = (NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self],
                                                              options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            guard !urls.isEmpty else { return }
            let action: DropAction? = self.dropActionsEnabled ? (hover ?? (self.isTabEnabled(.shelf) ? .shelf : nil))
                                                              : (self.isTabEnabled(.shelf) ? .shelf : nil)
            self.dropHover = nil
            if let action {
                self.lastDropHandled = Date()
                self.run(action, on: urls)
            }
        }
    }

    var availableDropActions: [DropAction] {
        DropAction.allCases.filter { ($0 != .shelf || isTabEnabled(.shelf)) && ($0 != .askClaude || isTabEnabled(.claude)) }
    }

    func updateDropHover(_ location: CGPoint) {
        let hit = dropTileFrames.first { $0.value.insetBy(dx: -4, dy: -4).contains(location) }?.key
        if hit != dropHover { dropHover = hit }
    }

    /// Finder supplies a session-specific pasteboard. Resolve the URLs before
    /// returning to AppKit, then dispatch the same action as a SwiftUI drop.
    func performFinderDrop(_ board: NSPasteboard, at location: CGPoint) -> Bool {
        guard acceptsDrops,
              let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return false }
        return performDrop(urls.map { NSItemProvider(object: $0 as NSURL) }, at: location)
    }

    func performDrop(_ providers: [NSItemProvider], at location: CGPoint) -> Bool {
        updateDropHover(location)
        let action: DropAction? = dropActionsEnabled ? dropHover : (isTabEnabled(.shelf) ? .shelf : nil)
        // Dropped on the island but not on a tile: keep it on the shelf if there is one.
        guard let chosen = action ?? (isTabEnabled(.shelf) ? .shelf : nil) else { return false }
        lastDropHandled = Date()
        fileDragActive = false
        FileShelf.loadURLs(providers) { [weak self] urls in
            guard let self, !urls.isEmpty else { return }
            self.run(chosen, on: urls)
        }
        isDropTargeted = false
        dropHover = nil
        return true
    }

    /// Whether a drop's destination is still there once its files have loaded: a size change meanwhile may have turned the
    /// AI or the Shelf off, and nothing is attached to (or opens) a tab the person can't see.
    static func dropDestinationAvailable(_ action: DropAction, aiOn: Bool, shelfOn: Bool) -> Bool {
        switch action {
        case .askClaude: aiOn
        case .shelf: shelfOn
        default: true
        }
    }

    /// What a drop that was accepted but can't be completed says: which destination is off, and that nothing was done.
    /// Nil when the destination is there.
    static func droppedFilesNotice(_ action: DropAction, aiOn: Bool, shelfOn: Bool) -> String? {
        guard !dropDestinationAvailable(action, aiOn: aiOn, shelfOn: shelfOn) else { return nil }
        switch action {
        case .askClaude: return "Ask AI is off at this size. Files not sent."
        case .shelf: return "Shelf is off at this size. Files not added."
        default: return nil
        }
    }

    private func run(_ action: DropAction, on urls: [URL]) {
        if let notice = Self.droppedFilesNotice(action, aiOn: isTabEnabled(.claude), shelfOn: isTabEnabled(.shelf)) {
            // The drop was accepted before its files loaded; a size change since then took its destination away.
            show(.toast(symbol: "tray.and.arrow.down.fill", text: notice, tint: .orange), for: 3, kind: .feedback)
            return
        }
        // The demo shows where a drop goes but never acts on the files: no zip next to them, no pasteboard, no sharing.
        if isDemoMode, [.airDrop, .compress, .copyPath, .mail].contains(action) { collapse(); return }
        switch action {
        case .askClaude:
            assistant.attach(urls)
            tab = .claude
            expand()
        case .shelf:
            files.add(urls)
            tab = .shelf
        case .airDrop:
            AppFocus.shared.share(.sendViaAirDrop, items: urls)
        case .compress:
            FileShelf.compress(urls)
            collapse()
            show(.toast(symbol: "doc.zipper", text: "Compressing \(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) items")…", tint: .orange), for: 2.5, kind: .feedback)
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
            collapse()
            show(.toast(symbol: "doc.on.doc.fill", text: urls.count == 1 ? "Path copied" : "\(urls.count) paths copied", tint: .mint), for: 2, kind: .feedback)
        case .mail:
            NSSharingService(named: .composeEmail)?.perform(withItems: urls) // opens Mail, which comes forward itself
        }
    }

    // MARK: Volume / brightness keys

    private func handleMediaKey(_ key: MediaKeyTap.Key, fine: Bool, isDown: Bool, isRepeat: Bool) -> Bool {
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard volume.canSetVolume else { return false } // e.g. HDMI: let the system handle it
            guard isDown else { return true }
            switch key {
            case .volumeUp: volume.step(up: true, fine: fine)
            case .volumeDown: volume.step(up: false, fine: fine)
            default: if !isRepeat { volume.toggleMute() }
            }
            showHUD(.volume, up: key == .mute ? !volume.muted : key == .volumeUp)
            return true
        case .brightnessUp, .brightnessDown:
            guard brightness.canSet else { return false }
            guard isDown else { return true }
            brightness.step(up: key == .brightnessUp, fine: fine)
            showHUD(.brightness, up: key == .brightnessUp)
            return true
        }
    }

    func setReplaceSystemHUD(_ on: Bool) {
        replaceSystemHUD = on
        AppDefaults.store.set(on, forKey: "replaceSystemHUD")
        if usesHUDReplacement { enableKeyTap() } else { stopKeyTap() }
        dropTransientIfNotAllowed() // a volume pop-up on screen that the size only shows while replacing Apple's goes with it
    }

    /// Notchy draws volume and brightness itself only where Apple's Dynamic Island doesn't.
    var usesHUDReplacement: Bool { replaceSystemHUD && !hasDynamicIsland }

    private func stopKeyTap() {
        trustTimer?.invalidate()
        trustTimer = nil
        keyTap.stop()
        keyTapActive = false
    }

    /// Whether the regular measurement reads Apple's island now: not while the display sleeps (nothing to lay out), not
    /// during a volume or brightness hand-over (its burst is measuring), and not while switching desktops (the last
    /// steady layout holds; see `SpaceSwitchHold`).
    static func measuresIsland(awake: Bool, handingOver: Bool, switchingSpaces: Bool) -> Bool {
        awake && !handingOver && !switchingSpaces
    }

    /// Re-read the system card on demand. Suppress redraws when nothing moves.
    func updateIsland() {
        guard hasDynamicIsland else {
            if islandGap != 0 { islandGap = 0 }
            if islandBottom != 0 { islandBottom = 0 }
            return
        }
        guard Self.measuresIsland(awake: Efficiency.shared.isAwake, handingOver: hudHandover.isActive,
                                  switchingSpaces: spaceHold.isActive) else { return }
        let measured = islandTracker.sample(measureIsland?())
        hudHandover.noteSteady(measured, at: ProcessInfo.processInfo.systemUptime)
        applyIsland(measured, animation: Self.spring)
    }

    /// Lays Notchy out around Apple's island as measured (nil: not found, so the usual estimate).
    func applyIsland(_ measured: DynamicIsland.Measurement?, animation: Animation) {
        let gap = DynamicIsland.reservedWidth(cutout: notchSize.width, measured: measured?.width,
                                              musicPlaying: music.isPlaying && music.hasTrack)
        // Whole points: Apple's island animates, and sub-point wobble isn't worth a redraw.
        let bottom = (measured?.bottom ?? notchSize.height).rounded()
        // Apple's pill doesn't move its top edge, so a reading without one (a hand-over burst) keeps the last one read.
        // No reading at all clears it: the bottom edge falls back too, and a capsule from the old top to the bottom of
        // the band would hang below Apple's pill.
        let top: CGFloat? = measured.map { $0.top.map { $0.rounded() } ?? islandTop } ?? nil
        guard gap != islandGap || bottom != islandBottom || top != islandTop else { return }
        withAnimation(animation) {
            islandGap = gap
            islandBottom = bottom
            islandTop = top
        }
    }

    /// How far the one-line capsule beside Apple's island sits inside the top band, above and below. It matches Apple's
    /// pill: the same top and bottom edges, so the two read as one island of the same height, with fully round ends.
    /// The edges are probed on whole points while Apple draws its pill on half points (8.5 to 39.5 pt on the MacBook
    /// Pro, read as 9 to 40), so the capsule starts half a point higher: black on black, it always covers Apple's pill
    /// and never shows a sliver of it above. Until Apple's pill has been measured (and in demo renders) it keeps a 3 pt
    /// inset at both edges.
    static func capsuleInsets(band: CGFloat, islandTop: CGFloat?, islandBottom: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        let fallback: (top: CGFloat, bottom: CGFloat) = (3, 3)
        guard let islandTop, islandTop >= 0, islandBottom < band else { return fallback }
        let top = max(0, islandTop - 0.5), bottom = band - islandBottom
        // Anything but a pill-sized reading (a card growing, a half-read frame) keeps the fallback.
        guard band - top - bottom >= minCapsuleHeight else { return fallback }
        return (top, bottom)
    }

    /// Apple's resting pill is about 31 pt tall; a reading much shorter than this isn't the pill.
    static let minCapsuleHeight: CGFloat = 24

    /// How far the island's shape sits inside its frame, above and below. Beside Apple's island: the capsule's insets
    /// while it's one line, 3 pt at the top while it's taller (open, or a line underneath). Nothing elsewhere.
    static func shapeInsets(dynamicIsland: Bool, floating: Bool, compact: Bool,
                            capsule: (top: CGFloat, bottom: CGFloat)) -> (top: CGFloat, bottom: CGFloat) {
        guard dynamicIsland, !floating else { return (0, 0) }
        return compact ? capsule : (3, 0)
    }

    /// The one-line capsule's insets in the top band right now (see `capsuleInsets(band:islandTop:islandBottom:)`).
    var capsuleInsets: (top: CGFloat, bottom: CGFloat) {
        guard hasDynamicIsland, !isFloating else { return (0, 0) }
        return Self.capsuleInsets(band: bandHeight, islandTop: islandTop, islandBottom: islandBottom)
    }

    /// Moves the icon and number beside Apple's island to the middle of the capsule (it needn't be centered in the band).
    var capsuleContentOffset: CGFloat {
        let insets = capsuleInsets
        return (insets.top - insets.bottom) / 2
    }

    /// Starts intercepting volume/brightness keys. Needs Accessibility permission: if it's missing,
    /// shows the system prompt and starts the tap as soon as permission is granted.
    private func enableKeyTap() {
        // The demo and test fixtures never take the Mac's volume and brightness keys (they show sample readings).
        guard Self.readsMac(demo: isDemoMode, isolatedForTests: isolatedForTests) else { return }
        trustTimer?.invalidate()
        trustTimer = nil
        if keyTap.start() {
            keyTapActive = true
            Self.log.info("media key tap started")
            return
        }
        keyTapActive = false
        Self.log.info("media key tap waiting for Accessibility permission")
        MediaKeyTap.requestTrust()
        trustTimer = Timer.every(2) { [weak self] t in
            guard let self, self.keyTap.start() else { return }
            t.invalidate()
            self.keyTapActive = true
            Self.log.info("media key tap started")
        }
    }

    /// Opens System Settings → Privacy & Security → Accessibility.
    func openAccessibilitySettings() {
        guard !isDemoMode else { return }
        MediaKeyTap.requestTrust()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func setShowMenuBarActivities(_ on: Bool) {
        AppDefaults.store.set(on, forKey: "showMenuBarActivities")
        withAnimation(Self.spring) { showMenuBarActivities = on }
    }

    func setShowIdleLogoNoNotch(_ on: Bool) {
        AppDefaults.store.set(on, forKey: "showIdleLogoNoNotch")
        withAnimation(Self.spring) { showIdleLogoNoNotch = on }
    }

    func setHomeShortcut(_ s: HomeShortcut) {
        AppDefaults.store.set(s.rawValue, forKey: HomeShortcut.defaultsKey)
        withAnimation(Self.spring) { homeShortcut = s }
    }

    func setTabStyle(_ style: TabStyle) {
        if !isDemoMode { AppDefaults.store.set(style.rawValue, forKey: TabStyle.defaultsKey) }
        withAnimation(Self.spring) { tabStyle = style }
    }

    func setIslandLook(_ look: IslandLook) {
        guard look != islandLook else { return }
        if !isDemoMode { AppDefaults.store.set(look.rawValue, forKey: IslandLook.defaultsKey) }
        withAnimation(Self.spring) { islandLook = look }
    }

    /// Tests: switch the look without saving it.
    func demoSetIslandLook(_ look: IslandLook) { islandLook = look }

    /// Height of the black strip at the top that Liquid Glass keeps (see `IslandLook.cameraBand`).
    var cameraBandHeight: CGFloat {
        IslandLook.cameraBand(hasNotch: hasNotch, hasDynamicIsland: hasDynamicIsland, floating: isFloating, bandHeight: bandHeight)
    }

    func setShowIdleBadge(_ on: Bool) {
        AppDefaults.store.set(on, forKey: "showIdleBadge")
        withAnimation(Self.spring) { showIdleBadge = on }
    }

    // MARK: Settings

    /// Off in the demo, which never reads or changes the Mac's login items.
    var launchAtLogin: Bool { isDemoMode ? false : SMAppService.mainApp.status == .enabled }
    /// Set when turning Launch at login on didn't stick (it's off in Login Items, or a profile blocks it).
    @Published private(set) var launchAtLoginFailed = false
    /// What to do when Launch at login can't turn on by itself, for under the switch; nil when it works (and in the demo).
    var launchAtLoginHint: String? {
        isDemoMode ? nil : Self.launchAtLoginHint(SMAppService.mainApp.status, failed: launchAtLoginFailed)
    }

    static func launchAtLoginHint(_ status: SMAppService.Status, failed: Bool) -> String? {
        switch status {
        case .enabled: nil
        case .requiresApproval: "Turn on Notchy in System Settings → General → Login Items to open it when you log in."
        default: failed ? "Couldn't turn on Launch at login. Add Notchy in System Settings → General → Login Items." : nil
        }
    }

    /// Turning it on can need your OK in System Settings (`requiresApproval`): it used to snap back off without a word.
    /// Now Login Items opens and Settings says what to do.
    func toggleLaunchAtLogin() {
        guard !isDemoMode else { return }
        let turningOn = !launchAtLogin
        do {
            if turningOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("[NotchIsland] Launch at login failed: %@", error.localizedDescription)
        }
        let status = SMAppService.mainApp.status
        launchAtLoginFailed = turningOn && status != .enabled
        if turningOn && status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        objectWillChange.send()
    }

    func openSettings(welcome: Bool = false, page: SettingsPage = .tabs) {
        collapse()
        lastOpenedSettingsPage = page
        guard !isolatedForTests else { return } // tests check where a button leads without opening a window
        SettingsWindowController.shared.show(vm: self, welcome: welcome, page: page)
    }

    /// Settings → Features → Weather, with the city picker open (for a Mac whose location can't be had).
    func openWeatherCityPicker() {
        weather.cityPickerRequested = true
        openSettings(page: .features)
    }

    /// Settings → Features → Sports, with the team picker open.
    func openSportsPicker() {
        sports.pickerRequested = true
        openSettings(page: .features)
    }

    // MARK: URL commands (notchy://…), handy for Shortcuts / Raycast

    func handle(_ url: URL) {
        guard url.scheme == "notchy" || url.scheme == "notchisland" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func q(_ name: String) -> String? { items.first { $0.name == name }?.value }
        switch url.host {
        case "activity":
            guard let destination = IslandStatus.destination(for: url),
                  let target = NotchTab(rawValue: destination.rawValue), isTabEnabled(target) else { return }
            guard Self.urlMayChangeTab(isExpanded: isExpanded) else { openCount += 1; return } // open panel: leave it alone
            dropPreview = false
            hoverWork?.cancel()
            openedFromMenuBar = true
            tab = target
            if target == .agents { showWaitingAgent() } // keeps the open panel's thread: see `selectsWaitingThread`
            expand(allowBrief: false)
        case "open":
            dropPreview = false
            // Only a tab this size offers; otherwise the open panel keeps the tab it has.
            if Self.urlMayChangeTab(isExpanded: isExpanded), let t = q("tab").flatMap(NotchTab.init(rawValue:)), isTabEnabled(t) { tab = t }
            expand()
        case "collapse":
            dropPreview = false
            collapse()
        case "settings":
            openSettings(welcome: q("welcome") == "1", page: q("page").flatMap(SettingsPage.init(rawValue:)) ?? .tabs)
        case "timer":
            if let m = q("minutes").flatMap(Double.init) { timer.start(seconds: m * 60) }
        case "update":
            // Any website can open a notchy:// link, so a link only checks and shows Settings → About. Installing (which
            // quits and relaunches Notchy) is always the person's click there; `install=1` is ignored.
            updater.check(userInitiated: true)
            openSettings(page: .about)
        case "pomodoro":
            timer.startPomodoro()
        case "ask":
            // notchy://ask?q=… opens the AI tab with the question filled in. It never sends by itself: any website can
            // open a notchy:// link, so a person has to read the text and press Send (see AssistantService.prefill).
            // With the AI tab off it only shows the notice: the link's text is never used.
            guard case .open(let prefill) = Self.askLinkAction(for: url, aiOn: isTabEnabled(.claude)) else { showAIOffNotice(fromLink: true); return }
            switch Self.askLinkDelivery(isExpanded: isExpanded) {
            case .holdUntilClosed:
                // An open panel never moves, takes focus or changes a draft because of a link. The question waits (it is
                // placed if the person opens the AI tab themselves, or offered in a pop-up once the panel closes).
                if let question = prefill { assistant.holdLinkQuestion(question) }
            case .openAITab:
                openAITab(prefill: prefill)
            }
        case "demo":
            DemoData.showState(q("state") ?? "", on: self, path: q("path"))
        default:
            break
        }
    }
}
