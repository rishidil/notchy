import CoreGraphics
import Foundation

// MARK: - Sizes

/// How much the notch shows. Large is the notch Notchy has always had. Medium and Small are rebuilt for people who
/// want less: fewer, smaller live activities, and a smaller open panel with only the things they picked.
enum NotchSize: String, CaseIterable, Identifiable, Codable {
    case large, medium, small

    var id: String { rawValue }
    var isMinimal: Bool { self != .large }

    var title: String {
        switch self {
        case .large: "Large"
        case .medium: "Medium"
        case .small: "Small"
        }
    }

    /// One plain sentence for Settings.
    var blurb: String {
        switch self {
        case .large: "Everything, with room to read. Live activities show a line of text, and every tab is available."
        case .medium: "Slimmer. Short text and small icons, and a narrower panel with only the tabs you pick."
        case .small: "Barely wider than the notch itself. Just icons and numbers, and a small panel with only what you need."
        }
    }
}

// MARK: - What can appear in the closed notch

/// The things that can show in the closed notch, in the words Settings uses. (Voice, "listening", is you talking to
/// Notchy, so it always shows.)
enum NotchActivityKind: String, CaseIterable, Identifiable, Codable {
    case timer, agentsNeedYou, agentsWorking, ai, meeting, music, sports, notifications, battery, devices, volume, updates
    /// A pop-up that answers something you just did ("Path copied", "Compressing…", "Low Power Mode is on"). Always
    /// shows, at every size, and isn't a choice in Settings: hiding it would leave you wondering whether it worked.
    case feedback

    /// The kinds Settings lists (feedback always shows, so it has no switch).
    static var choices: [NotchActivityKind] { allCases.filter { $0 != .feedback } }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timer: "Timer"
        case .agentsNeedYou: "An agent needs you"
        case .agentsWorking: "Agents working or done"
        case .ai: "AI is answering"
        case .meeting: "Meeting about to start"
        case .music: "Music playing"
        case .sports: "Live scores"
        case .notifications: "New notifications"
        case .battery: "Battery and charging"
        case .devices: "Devices connecting"
        case .volume: "Volume and brightness"
        case .updates: "Updates and notices"
        case .feedback: "Things you just did"
        }
    }

    var detail: String {
        switch self {
        case .timer: "Counts down in the notch and tells you when it's done"
        case .agentsNeedYou: "A T3 Code agent is waiting for an approval or an answer"
        case .agentsWorking: "T3 Code agents at work, and when one finishes"
        case .ai: "While Claude or the on-device AI writes an answer"
        case .meeting: "In the last 10 minutes before it starts"
        case .music: "Shows while a song is playing"
        case .sports: "A game you follow, while it's live"
        case .notifications: "A short preview when a notification arrives"
        case .battery: "Plugging in, unplugging and low battery"
        case .devices: "When headphones or other devices connect"
        case .volume: "When you change volume or brightness"
        case .updates: "When a new Notchy is ready, and other notices from Notchy"
        case .feedback: "Short confirmations, such as \"Path copied\""
        }
    }

    /// What the Settings checklist says at a size. Small has no room for the text of a notification, only the app's icon.
    func detail(at size: NotchSize) -> String {
        if self == .notifications, size == .small { return "The app's icon when a notification arrives" }
        return detail
    }

    var symbol: String {
        switch self {
        case .timer: "timer"
        case .agentsNeedYou: "hand.raised.fill"
        case .agentsWorking: "sparkles"
        case .ai: "sparkle"
        case .meeting: "calendar"
        case .music: "music.note"
        case .sports: "sportscourt.fill"
        case .notifications: "bell.fill"
        case .battery: "battery.75percent"
        case .devices: "headphones"
        case .volume: "speaker.wave.2.fill"
        case .updates: "arrow.down.circle.fill"
        case .feedback: "checkmark.circle.fill"
        }
    }

    /// Some activities only make sense when their tab is on (that's what starts the agents and sports services).
    var requiredTab: NotchTab? {
        switch self {
        case .agentsNeedYou, .agentsWorking: .agents
        case .sports: .sports
        default: nil
        }
    }

    /// What `IslandOwnership` decides for this kind of activity: the items a switch for it would control. Empty for
    /// kinds that never share the island with Apple's (the table says Notchy always shows them).
    var ownershipItems: [IslandOwnership.Item] {
        switch self {
        case .music: [.music]
        case .volume: [.volumeHUD, .brightnessHUD]
        case .devices: [.headphonesConnected, .deviceConnected]
        case .timer: [.timer]
        case .agentsNeedYou: [.agentsNeedYou]
        case .agentsWorking: [.agentsRunning]
        case .ai: [.aiWorking]
        case .sports: [.sports]
        case .meeting: [.meetingSoon]
        case .notifications: [.notification]
        case .battery: [.battery, .batteryReminder]
        case .updates, .feedback: [.otherPopUp]
        }
    }

    /// The kind of a pop-up. `explicit` is set where a pop-up is raised for a known reason (battery reminders, timer
    /// phases, notices about Notchy). Otherwise a pop-up that opens a tab belongs to that tab's feature, and anything
    /// else answers something you just did, so it always shows.
    static func of(_ transient: Transient, tab: NotchTab?, explicit: NotchActivityKind? = nil) -> NotchActivityKind {
        switch transient {
        case .battery: return .battery
        case .hud: return .volume
        case .notification: return .notifications
        case .timerDone: return .timer
        case .device: return .devices
        case .toast(_, _, let tint):
            if let explicit { return explicit }
            switch tab {
            case .agents: return tint == .orange ? .agentsNeedYou : .agentsWorking // "needs you" is orange, "finished" green
            case .claude: return .ai
            case .sports: return .sports
            case .timer: return .timer
            default: return .feedback
            }
        }
    }
}

// MARK: - The saved choices

/// Which size is on, and, for Medium and Small, which live activities and tabs they show. Pure and `Equatable`, so the
/// rules (defaults, what's visible, saving and loading) are tested without any UI.
struct MinimalConfig: Equatable {
    var size: NotchSize = .large
    private var activitiesBySize: [NotchSize: Set<NotchActivityKind>] = [:]
    private var tabsBySize: [NotchSize: [NotchTab]] = [:]
    /// Tabs the person switched off themselves at a size, so turning the same tab on at Large later doesn't bring it back.
    private var tabsTurnedOff: [NotchSize: Set<NotchTab>] = [:]

    // MARK: Defaults

    /// Small: the things worth a glance. Medium: a bit more. Large: everything (not configurable).
    static func defaultActivities(for size: NotchSize) -> Set<NotchActivityKind> {
        switch size {
        case .large: Set(NotchActivityKind.allCases)
        case .medium: [.timer, .agentsNeedYou, .agentsWorking, .ai, .meeting, .music, .notifications, .battery, .updates]
        case .small: [.timer, .agentsNeedYou, .ai, .meeting, .music, .updates]
        }
    }

    /// The tabs a size can offer. Small has room for one column, so only tabs that work that way.
    static func availableTabs(for size: NotchSize) -> [NotchTab] {
        switch size {
        case .large, .medium: NotchTab.allCases
        case .small: [.home, .claude, .calendar, .timer, .todo, .agents, .notifications, .sports]
        }
    }

    /// The starting tabs. A size still on them follows Large for AI: the AI tab is in only when Large has it (hold-to-talk,
    /// `notchy://ask` and dropping files on "Ask Claude" need it, so turning AI off at Large must not leave it on at Medium
    /// and Small). `largeTabs` is the tabs Large has on now; `nil` means Large on its starting tabs, which include AI.
    /// People who already use the Agents or Sports tabs keep them, so the activities that need them work from the start.
    /// Sizes the person has changed keep their own saved tabs and are not affected.
    static func defaultTabs(for size: NotchSize, largeTabs: Set<NotchTab>? = nil) -> [NotchTab] {
        let large = largeTabs ?? Set(NotchTab.defaultTabs)
        var tabs: [NotchTab]
        switch size {
        case .large: tabs = NotchTab.defaultTabs
        case .medium: tabs = [.home, .calendar, .timer]
        case .small: tabs = [.home, .timer, .calendar]
        }
        if size.isMinimal && large.contains(.claude) { tabs.append(.claude) }
        for t in [NotchTab.agents, .sports] where large.contains(t) && availableTabs(for: size).contains(t) { tabs.append(t) }
        return ordered(tabs)
    }

    /// Tabs in the order given (the notch's usual order, or the one you chose in Settings → Tabs).
    static func ordered(_ tabs: [NotchTab], by order: [NotchTab] = NotchTab.allCases) -> [NotchTab] {
        let known = order.filter { tabs.contains($0) }
        return known + NotchTab.allCases.filter { tabs.contains($0) && !known.contains($0) }
    }

    // MARK: What Settings offers

    /// What Apple's own Dynamic Island already shows on a Mac that has one, so Notchy stays out of the way and a switch
    /// for it here would do nothing: music, and volume and brightness. Read from `IslandOwnership`, the one table
    /// that decides who shows what, so a kind is covered only when every pop-up or activity in it is Apple's.
    /// "Devices connecting" is not covered: Apple's island announces AirPods and Beats only, and every other
    /// device still pops up in Notchy (that switch stays).
    static var coveredByAppleIsland: Set<NotchActivityKind> {
        Set(NotchActivityKind.choices.filter { kind in
            let items = kind.ownershipItems
            return !items.isEmpty && items.allSatisfy { IslandOwnership.owner(of: $0, hasDynamicIsland: true, native: .init()) == .apple }
        })
    }

    /// The switches Settings → Notch size lists for the closed notch.
    static func availableActivities(hasDynamicIsland: Bool) -> [NotchActivityKind] {
        let covered = coveredByAppleIsland
        return NotchActivityKind.choices.filter { !(hasDynamicIsland && covered.contains($0)) }
    }

    /// The plain line that replaces the hidden switches, or nil when every switch is listed. It says everything
    /// `IslandOwnership` gives to Apple's island (a test keeps the two in step).
    static func appleIslandNote(hasDynamicIsland: Bool) -> String? {
        hasDynamicIsland ? "On this Mac, Apple's Dynamic Island shows music, volume and brightness, charging, and AirPods or Beats connecting." : nil
    }

    /// Settings → Tab buttons does nothing at Medium or Small on a Mac without a Dynamic Island (they use their own
    /// compact tabs); this is the line that says so.
    static func tabButtonsNote(size: NotchSize, hasDynamicIsland: Bool) -> String? {
        size.isMinimal && !hasDynamicIsland ? "Medium and Small use their own compact tabs, so this only changes Large." : nil
    }

    /// Where to turn a tab on for the size that's showing: Settings → Tabs at Large, the size's own list at Medium and Small.
    static func turnOnTabHelp(tab: NotchTab, size: NotchSize) -> String {
        size.isMinimal
            ? "Turn on the \(tab.title) tab in Settings → Notch size, under “Show in \(size.title) · open panel”, to see this button."
            : "Turn on the \(tab.title) tab in Settings → Tabs to see this button."
    }

    // MARK: Reading

    func activities(for size: NotchSize) -> Set<NotchActivityKind> {
        size == .large ? Set(NotchActivityKind.allCases) : (activitiesBySize[size] ?? Self.defaultActivities(for: size))
    }

    /// The tabs shown at a size. For Large this isn't used (the tab settings own it).
    func tabs(for size: NotchSize, largeTabs: Set<NotchTab>? = nil, order: [NotchTab] = NotchTab.allCases) -> [NotchTab] {
        Self.ordered(tabsBySize[size] ?? Self.defaultTabs(for: size, largeTabs: largeTabs), by: order)
    }

    /// Whether this kind of live activity may appear in the closed notch right now. Volume and brightness always show
    /// while Notchy replaces Apple's own pop-up, since hiding them would leave no feedback at all.
    func allows(_ kind: NotchActivityKind?, hudReplacesSystem: Bool = false, largeTabs: Set<NotchTab>? = nil,
                hasDynamicIsland: Bool = false) -> Bool {
        guard let kind, kind != .feedback else { return true }
        guard size.isMinimal else { return true }
        if kind == .volume && hudReplacesSystem { return true }
        // Not a choice on a Mac with a Dynamic Island (Settings doesn't list it), so a switch left off earlier can't
        // hide, say, the lyric line under Apple's island.
        if hasDynamicIsland && Self.coveredByAppleIsland.contains(kind) { return true }
        guard activities(for: size).contains(kind) else { return false }
        if let tab = kind.requiredTab { return tabs(for: size, largeTabs: largeTabs).contains(tab) }
        return true
    }

    /// What's going on, minus what this size leaves out. The next activity in line takes its place: with the timer and
    /// agents hidden, music shows instead.
    func visible(_ state: NotchViewModel.OngoingState, hudReplacesSystem: Bool = false,
                 largeTabs: Set<NotchTab>? = nil, hasDynamicIsland: Bool = false) -> NotchViewModel.OngoingState {
        func ok(_ kind: NotchActivityKind) -> Bool {
            allows(kind, hudReplacesSystem: hudReplacesSystem, largeTabs: largeTabs, hasDynamicIsland: hasDynamicIsland)
        }
        var s = state
        if !ok(.timer) { s.timer = false }
        if !ok(.agentsNeedYou) { s.agentsWaiting = 0 }
        if !ok(.agentsWorking) { s.agentsRunning = 0 }
        if !ok(.ai) { s.claudeWorking = false }
        if !ok(.sports) { s.sports = nil }
        if !ok(.music) { s.music = false }
        if !ok(.meeting) { s.eventMinutes = nil }
        return s
    }

    // MARK: Changing

    /// Turns a kind on or off for Medium or Small. Turning on one that needs a tab adds that tab.
    mutating func set(_ kind: NotchActivityKind, on: Bool, for size: NotchSize, largeTabs: Set<NotchTab>? = nil) {
        guard size.isMinimal else { return }
        var set = activities(for: size)
        if on { set.insert(kind) } else { set.remove(kind) }
        activitiesBySize[size] = set
        if on, let tab = kind.requiredTab, Self.availableTabs(for: size).contains(tab) {
            setTab(tab, on: true, for: size, largeTabs: largeTabs)
        }
    }

    /// Turns a tab on or off for Medium or Small. At least one tab always stays on. A size still on its starting tabs
    /// stays on them (and so keeps following Large for AI) when nothing would change, e.g. an activity is ticked whose
    /// tab is already there; it keeps its own list only once a tab really was added or removed.
    mutating func setTab(_ tab: NotchTab, on: Bool, for size: NotchSize, largeTabs: Set<NotchTab>? = nil) {
        guard size.isMinimal, Self.availableTabs(for: size).contains(tab) else { return }
        let before = tabs(for: size, largeTabs: largeTabs)
        var current = before
        if on {
            if !current.contains(tab) { current.append(tab) }
            tabsTurnedOff[size]?.remove(tab)
        } else if current.count > 1, current.contains(tab) {
            current.removeAll { $0 == tab }
            tabsTurnedOff[size, default: []].insert(tab)
        }
        let after = Self.ordered(current)
        if tabsBySize[size] == nil, after == before { return } // nothing changed: keep following Large
        tabsBySize[size] = after
    }

    /// The tabs an activity can need (what starts the agents and sports services).
    static var tabsActivitiesNeed: Set<NotchTab> { Set(NotchActivityKind.allCases.compactMap(\.requiredTab)) }

    /// Called when a tab is turned on at Large (Settings → Tabs). Medium and Small that already keep their own tab list
    /// get the tab too, if they offer it, the person hasn't switched it off there, and an activity ticked there needs it. Without this, turning on Agents
    /// or Sports at Large would leave an "agent needs you" activity ticked at Small with no Agents tab behind it, so
    /// the agents service would stay off and approvals would never show. (A size still on its starting tabs follows
    /// Large by itself, see `defaultTabs`.)
    mutating func largeTabTurnedOn(_ tab: NotchTab) {
        guard Self.tabsActivitiesNeed.contains(tab) else { return }
        for size in [NotchSize.medium, .small] {
            // Only where something ticked at that size needs the tab; otherwise Large's tab would just add clutter.
            guard Self.availableTabs(for: size).contains(tab), var saved = tabsBySize[size], !saved.contains(tab),
                  !(tabsTurnedOff[size] ?? []).contains(tab),
                  activities(for: size).contains(where: { $0.requiredTab == tab }) else { continue }
            saved.append(tab)
            tabsBySize[size] = Self.ordered(saved)
        }
    }

    /// Back to the starting choices for one size.
    mutating func reset(_ size: NotchSize) {
        activitiesBySize[size] = nil
        tabsBySize[size] = nil
        tabsTurnedOff[size] = nil
    }

    // MARK: Saving

    static let sizeKey = "notchSize"
    static func activitiesKey(_ size: NotchSize) -> String { "minimalActivities.\(size.rawValue)" }
    static func tabsKey(_ size: NotchSize) -> String { "minimalTabs.\(size.rawValue)" }
    static func tabsOffKey(_ size: NotchSize) -> String { "minimalTabsOff.\(size.rawValue)" }

    static func load(from defaults: UserDefaults = AppDefaults.store) -> MinimalConfig {
        var config = MinimalConfig()
        config.size = defaults.string(forKey: sizeKey).flatMap(NotchSize.init(rawValue:)) ?? .large
        for size in [NotchSize.medium, .small] {
            // A saved empty list is a real choice ("nothing"); only a missing key means "use the defaults".
            if let saved = defaults.stringArray(forKey: activitiesKey(size)) {
                config.activitiesBySize[size] = Set(saved.compactMap(NotchActivityKind.init(rawValue:)))
            }
            if let saved = defaults.stringArray(forKey: tabsKey(size)) {
                let tabs = ordered(saved.compactMap(NotchTab.init(rawValue:)).filter { availableTabs(for: size).contains($0) })
                if !tabs.isEmpty { config.tabsBySize[size] = tabs }
            }
            if let off = defaults.stringArray(forKey: tabsOffKey(size)) {
                config.tabsTurnedOff[size] = Set(off.compactMap(NotchTab.init(rawValue:)))
            }
        }
        return config
    }

    /// Saves everything the user chose (and nothing they didn't).
    func save(to defaults: UserDefaults = AppDefaults.store) {
        defaults.set(size.rawValue, forKey: Self.sizeKey)
        for size in [NotchSize.medium, .small] {
            if let set = activitiesBySize[size] {
                defaults.set(NotchActivityKind.choices.filter { set.contains($0) }.map(\.rawValue), forKey: Self.activitiesKey(size))
            } else {
                defaults.removeObject(forKey: Self.activitiesKey(size))
            }
            if let tabs = tabsBySize[size] {
                defaults.set(tabs.map(\.rawValue), forKey: Self.tabsKey(size))
            } else {
                defaults.removeObject(forKey: Self.tabsKey(size))
            }
            if let off = tabsTurnedOff[size], !off.isEmpty {
                defaults.set(NotchTab.allCases.filter { off.contains($0) }.map(\.rawValue), forKey: Self.tabsOffKey(size))
            } else {
                defaults.removeObject(forKey: Self.tabsOffKey(size))
            }
        }
    }
}

// MARK: - Layout

/// Sizes for the closed notch and the open panel at each size. Large's numbers live where they always did
/// (`NotchViewModel`); this is Medium and Small, plus a few helpers shared by all three.
enum MinimalLayout {
    // MARK: Closed notch

    /// The width of the space on each side of the notch for the icon (left) and the number (right). Beside Apple's
    /// Dynamic Island, Large uses Medium's snugger sides, so the icon and the number sit right next to Apple's pill.
    static func sideWidth(_ size: NotchSize, notchHeight: CGFloat, dynamicIsland: Bool = false) -> CGFloat {
        switch size {
        case .large: dynamicIsland ? notchHeight + 6 : notchHeight + 14
        case .medium: notchHeight + 6
        case .small: max(24, notchHeight - 8)
        }
    }

    /// The height of the line under the notch for an activity, or 0 when everything fits beside the notch.
    /// Medium keeps a slim line only where words are the point (a pop-up's text, the score, the lyric, what you're saying).
    /// Small keeps icons and numbers, except for the pop-ups whose words are the point (a toast, "Timer finished"): an
    /// icon alone can't tell "Path copied" from "AI is answering", and some of them are buttons. Beside Apple's Dynamic
    /// Island a live score is one line too: the score sits beside Apple's pill ("3–2"), like Large.
    static func rowHeight(_ size: NotchSize, activity: LiveActivity, showsLyric: Bool = false, dynamicIsland: Bool = false) -> CGFloat {
        switch size {
        case .large: return 0
        case .small:
            switch activity {
            case .toast, .timerDone: return 20
            default: return 0
            }
        case .medium:
            switch activity {
            case .notification: return 44
            case .timerDone: return 34
            case .toast: return 24
            case .device: return 22
            case .sports: return dynamicIsland ? 0 : 22
            case .listening: return 22
            case .music: return showsLyric ? 22 : 0
            default: return 0
            }
        }
    }

    /// The closed notch's size for a live activity (never `.none`: idle is drawn by the caller).
    static func collapsedSize(_ size: NotchSize, activity: LiveActivity, notch: CGSize, centerGap: CGFloat,
                              showsLyric: Bool = false, dynamicIsland: Bool = false) -> CGSize {
        let wide = centerGap + 2 * sideWidth(size, notchHeight: notch.height, dynamicIsland: dynamicIsland)
        let row = rowHeight(size, activity: activity, showsLyric: showsLyric, dynamicIsland: dynamicIsland)
        guard row > 0 else { return CGSize(width: wide, height: notch.height) }
        let width: CGFloat
        switch activity {
        case .notification: width = 340
        case .timerDone: width = size == .small ? 240 : 300
        case .toast(_, let text, _):
            // Small's line is one short sentence at 10 pt: as wide as the words need, no wider than the small panel.
            width = size == .small ? min(300, max(240, CGFloat(text.count) * 5.5 + 64)) : (text.count > 40 ? 380 : 300)
        case .device: width = 240
        case .sports, .music: width = 320
        default: width = 340 // listening
        }
        return CGSize(width: max(wide, width), height: notch.height + row)
    }

    // MARK: Open panel

    /// Medium puts the tabs beside the notch (like Large) while they fit there, in the widest panel Medium ever gets (the
    /// notch's own width counts: a wide notch leaves less room beside it); otherwise, and always at Small, they get their
    /// own row under the notch. The panel's width and its height both follow this one answer.
    static func tabsBesideNotch(_ size: NotchSize, tabCount: Int, notchWidth: CGFloat) -> Bool {
        switch size {
        case .large: true
        case .medium: tabCount <= 8 && mediumTabsFit(tabCount: tabCount, notchWidth: notchWidth)
        case .small: false
        }
    }

    static let mediumWidthRange: ClosedRange<CGFloat> = 460...560

    /// Medium's panel width with its tabs beside the notch: as wide as they need, within `mediumWidthRange`.
    private static func mediumBesideWidth(tabCount: Int, notchWidth: CGFloat) -> CGFloat {
        let slot = headerTabWidth(.medium, tabCount: tabCount) + 2
        let side = ceil((CGFloat(tabCount) * slot + headerTrailingReserve(.medium)) / 2) + slot
        return min(mediumWidthRange.upperBound, max(mediumWidthRange.lowerBound, notchWidth + 2 * (side + TabBarLayout.sideMargin)))
    }

    /// Whether every tab fits beside the notch in that panel (the right side also holds the battery and the gear).
    private static func mediumTabsFit(tabCount: Int, notchWidth: CGFloat) -> Bool {
        let room = TabBarLayout.capacity(width: mediumBesideWidth(tabCount: tabCount, notchWidth: notchWidth), notchWidth: notchWidth,
                                         slot: headerTabWidth(.medium, tabCount: tabCount) + 2,
                                         trailingReserve: headerTrailingReserve(.medium))
        return room.left + room.right >= tabCount
    }

    static let tabRowHeight: CGFloat = 30

    /// One tab button's width in the header.
    static func headerTabWidth(_ size: NotchSize, tabCount: Int) -> CGFloat {
        switch size {
        case .large: tabCount > 9 ? 25 : (tabCount > 7 ? 27 : 30)
        case .medium: tabCount > 6 ? 25 : 28
        case .small: 30
        }
    }

    /// The right end of the header: the battery icon and the gear. (Large also shows the percentage.)
    static func headerTrailingReserve(_ size: NotchSize) -> CGFloat { size == .large ? 96 : 62 }

    /// The open panel's width.
    static func panelWidth(_ size: NotchSize, tabCount: Int, notchWidth: CGFloat) -> CGFloat {
        switch size {
        case .large:
            let slot = headerTabWidth(.large, tabCount: tabCount) + 2
            let side = ceil((CGFloat(tabCount) * slot + headerTrailingReserve(.large)) / 2) + slot
            return min(740, max(640, notchWidth + 2 * (side + 34)))
        case .medium:
            guard tabsBesideNotch(.medium, tabCount: tabCount, notchWidth: notchWidth) else { return 480 }
            return mediumBesideWidth(tabCount: tabCount, notchWidth: notchWidth)
        case .small:
            return max(360, notchWidth + 2 * 88)
        }
    }

    /// Medium Home's two columns: the right one (five switches, a divider and the gaps around it) needs this much.
    static let homeRightColumnNeeds: CGFloat = 227
    /// The left column (what's playing, the sliders) is at most this wide, and shrinks, down to its floor, in a narrow panel.
    static let homeLeftColumnRange: ClosedRange<CGFloat> = 190...224

    /// How wide Home's left column is in a panel of this content width, so the switches always have the room they need.
    static func homeLeftColumn(contentWidth: CGFloat) -> CGFloat {
        min(homeLeftColumnRange.upperBound, max(homeLeftColumnRange.lowerBound, contentWidth - homeRightColumnNeeds))
    }

    /// The padding around a tab's content: horizontal, top, bottom.
    static func contentPadding(_ size: NotchSize) -> (horizontal: CGFloat, top: CGFloat, bottom: CGFloat) {
        switch size {
        case .large: (24, 10, 14)
        case .medium: (18, 8, 12)
        case .small: (14, 6, 10)
        }
    }

    /// The height of the open panel below the notch band for a tab (a tab row under the band, when there is one, is extra).
    /// Medium Home's two columns leave the right one exactly the five switches (202 pt) up to a 451 pt content width and
    /// 275 pt at most, never enough for the shortcut button beside them, so it has a row of its own under the switches.
    static let homeShortcutRowHeight: CGFloat = 30

    /// Whether Medium Home's right column has room for the shortcut button beside the switches (a button is at least 100 pt).
    static func homeShortcutFitsBeside(contentWidth: CGFloat) -> Bool {
        let switches: CGFloat = 202            // five 34 pt switches and four 8 pt gaps
        let dividerAndGaps: CGFloat = homeRightColumnNeeds - switches
        let left: CGFloat = homeLeftColumn(contentWidth: contentWidth)
        let right: CGFloat = contentWidth - left - dividerAndGaps
        let needed: CGFloat = switches + 8 + 100
        return right >= needed
    }

    static func bodyExtra(_ size: NotchSize, tab: NotchTab, briefVisible: Bool, dropActions: Bool,
                          homeShortcutRow: Bool = false) -> CGFloat {
        switch size {
        case .large:
            return dropActions ? 162 : (tab == .claude ? 252 : (tab == .calendar ? 190 : (tab == .home && briefVisible ? 290 : 162)))
        case .medium:
            if dropActions { return 150 }
            switch tab {
            case .claude: return 240
            case .calendar: return 184
            case .home: return (briefVisible ? 256 : 112) + (homeShortcutRow ? homeShortcutRowHeight : 0)
            case .agents: return 180
            case .timer: return 126
            default: return 150
            }
        case .small:
            if dropActions { return 150 }
            switch tab {
            case .claude: return 240
            case .calendar: return 140
            case .home: return briefVisible ? 296 : 160 // plus the tab row and the band: stays inside the 370 pt window
            case .agents: return 170
            case .timer: return 118
            case .todo, .notifications, .sports: return 160
            default: return 130
            }
        }
    }
}

extension NotchTab {
    /// A short name for the title in the small panel's top band.
    var shortTitle: String {
        switch self {
        case .timer: "Timer"
        case .agents: "Agents"
        case .shelf: "Shelf"
        case .system: "System"
        default: title
        }
    }
}
