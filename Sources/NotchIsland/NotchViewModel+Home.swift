import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// What a packed grid depends on: the layout, the tiles that show and the width. Same key, same arrangement.
struct HomeGridKey: Equatable {
    var layout: HomeLayout
    var tiles: [HomeTile]
    var width: CGFloat
}

struct HomeGridArrangement: Equatable {
    var items: [HomeGridItem]
    /// The packed rows' height (0 when no tile shows).
    var height: CGFloat
}

/// How a feature's service runs (`NotchViewModel.serviceRun`).
enum ServiceRun: Equatable {
    /// Neither its tab nor a tile on Home needs it.
    case off
    /// Only a tile on Home needs it: it loads once, then keeps itself up to date only while Home is on screen.
    case whileHomeIsOpen
    /// Its tab is on: it keeps itself up to date all the time, as it always has.
    case always

    /// Whether it keeps itself up to date by itself (timers) right now.
    func polls(homeOnScreen: Bool) -> Bool { self == .always || (self == .whileHomeIsOpen && homeOnScreen) }
}

/// How the services that fill Home tiles run (`NotchViewModel.featureServices`).
struct FeatureServices: Equatable {
    var weather: ServiceRun
    var agents: ServiceRun
    var sports: ServiceRun
}

// MARK: - Home tiles

extension NotchViewModel {
    /// Whether a layout change is saved: never in tests or the demo.
    static func savesHomeLayout(isolatedForTests: Bool, demo: Bool) -> Bool { !isolatedForTests && !demo }

    /// Uses a layout for Home (nil or empty: the standard one) and saves it into the layout in use (see
    /// `setHomeLayout(_:forLayout:)` for the others). Starts what a new tile needs (weather, agents, sports) and stops
    /// what no tile or tab needs any more.
    func setHomeLayout(_ layout: HomeLayout?) {
        setHomeLayout(layout, forLayout: homeLayouts.activeID)
    }

    /// The kinds of tile on the Home that shows now (the Home tab on, at Large), so their services run.
    var homeTileKindsShown: Set<HomeTileKind> {
        guard isTabEnabled(.home), let layout = activeHomeLayout else { return [] }
        return Set(layout.tiles.map(\.kind))
    }

    /// How a feature's service runs: for its tab (always), for a tile on Home with its tab off (loads once, then only
    /// while Home is open: tiles show only then, so nothing runs while the island is closed), or not at all.
    /// Without the tile case, a Weather, Agents or Sports tile added to Home with its tab off never got anything to show.
    static func serviceRun(tabOn: Bool, tileShown: Bool) -> ServiceRun {
        tabOn ? .always : tileShown ? .whileHomeIsOpen : .off
    }

    /// How the weather, agents and sports services run now (`applyFeatureState` starts and stops them by this).
    var featureServices: FeatureServices {
        let tiles = homeTileKindsShown
        func run(_ tab: NotchTab, _ tile: HomeTileKind) -> ServiceRun {
            Self.serviceRun(tabOn: isTabEnabled(tab), tileShown: tiles.contains(tile))
        }
        return FeatureServices(weather: run(.weather, .weather), agents: run(.agents, .agents), sports: run(.sports, .sports))
    }

    /// Home's tiles are on screen: the island is open on the Home tab and the display is awake.
    static func homeTilesOnScreen(expanded: Bool, tab: NotchTab, awake: Bool) -> Bool { expanded && tab == .home && awake }

    /// Whether agents' pop-ups and sound play: only with the Agents tab on, never for an Agents tile on Home alone.
    static func announcesAgents(tabOn: Bool) -> Bool { tabOn }

    /// The grid's height before it scrolls: its rows, and at least one row (the "nothing to show" line when every tile
    /// is hidden). Settings → Home's preview sizes itself the same way (`HomeBuilderDraft.previewGridHeight`).
    static func homeGridContentHeight(_ arrangedHeight: CGFloat) -> CGFloat { max(arrangedHeight, HomeGrid.cellHeight) }

    /// The weather tile's state when it has nothing to show, in plain words: what brings it back.
    /// `locationOff`: Location is off for Notchy, so turning it on is one fix (with it on, that advice would go nowhere).
    static func weatherHiddenReason(_ status: WeatherService.Status, locationOff: Bool = true) -> String {
        switch status {
        case .needsLocation where !locationOff:
            return "Notchy can't find where this Mac is right now. Pick a city in Settings → Features → Weather"
        case .needsLocation: return "Notchy can't see your location. Pick a city in Settings → Features → Weather, or allow Location in Settings → Permissions"
        case .failed: return "The weather couldn't load. Notchy tries again when you open Home"
        case .idle, .loading, .ready: return "The weather hasn't loaded yet"
        }
    }

    /// Every tile's state on the notch right now, by kind and size, for Settings → Home's preview: whether it has
    /// something to show and, when it hides, why (in plain words). Worked out with the very check the island uses
    /// (`homeTileContent`) for each size, since some depend on it (a Small calendar shows today's date on a free day, a
    /// Medium one hides), so the preview shows exactly what the island does.
    var homeTilesNow: HomeTilesNow {
        var states: [HomeTilesNow.Key: HomeTileNow] = [:]
        for kind in HomeTileKind.allCases {
            for size in kind.sizes {
                let content = homeTileContent(HomeTile(kind, size))
                states[HomeTilesNow.Key(kind: kind, size: size)] =
                    HomeTileNow(content: content, reason: content == .content ? nil : homeTileHiddenReason(kind, content))
            }
        }
        return HomeTilesNow(states)
    }

    /// Why a tile with nothing to show hides, said so the person knows what brings it back.
    func homeTileHiddenReason(_ kind: HomeTileKind, _ content: HomeTileContent) -> String {
        switch kind {
        case .nowPlaying: return "Nothing is playing"
        case .nextEvent: return "No more events today"
        case .weather: return Self.weatherHiddenReason(weather.status, locationOff: WeatherService.locationOff(weather.locationStatus))
        case .timer: return "No timer is set"
        case .todos: return "Every to-do is done"
        case .agents: return "No agent is at work"
        case .sports:
            return content == .unavailable ? "Follow a team in Settings → Features → Sports" : "Your teams don't play today"
        case .askAI:
            if let tab = homeShortcut.tab, homeShortcut != .off { return "Turn on the \(tab.title) tab in Settings → Tabs" }
            return "Pick a shortcut button in Settings → Features → Home"
        case .battery:
            // Unavailable only with no battery in this Mac and no connected device reporting one.
            return isTabEnabled(.bluetooth) ? "This Mac has no battery and no device reports one"
                : "No battery here. Turn on Bluetooth in Settings → Tabs"
        case .toggles, .volume, .brightness, .apps: return "Nothing to show right now"
        }
    }

    /// Uses these apps on the apps tile, in order (Settings → Home's Save). The list is the app shelf's own, so the
    /// tile, its + button and Settings → Connections → App shelf stay in step. Never saved in tests or the demo
    /// (`AppShelf.persists`). Returns the apps the shelf kept (ones no longer installed are left out).
    @discardableResult func setHomeApps(_ ids: [String]) -> [String] {
        shelf.setApps(ids)
    }

    /// The demo's layout (one, in use): shown, never saved.
    func demoSetHomeLayout(_ layout: HomeLayout?) {
        demoSetHomeLayouts(.single(layout))
    }

    /// The layout Home draws: the saved one or the standard one (today's Home), at Large only (Medium and Small keep
    /// their compact Home).
    var activeHomeLayout: HomeLayout? {
        minimal.size.isMinimal ? nil : (homeLayout ?? homeStandardLayout)
    }

    /// The standard layout on this Mac: for its notch or Dynamic Island, with weather only while the Weather tab is on.
    var homeStandardLayout: HomeLayout { .standard(dynamicIsland: hasDynamicIsland, weather: homeStandardHasWeather) }

    /// Whether the standard layout holds a Weather tile: only with the Weather tab on at Large, the size Home shows tiles
    /// at (see `HomeLayout.standard`).
    var homeStandardHasWeather: Bool { enabledTabs.contains(.weather) }

    /// The grid's width: the open island less its content padding.
    var homeGridWidth: CGFloat { expandedWidth - 2 * MinimalLayout.contentPadding(minimal.size).horizontal }

    /// What the brief card takes above the grid while it shows, until it's measured: its tallest, and the gap under it.
    static let briefReserve: CGFloat = BriefCard.maxHeight + 10

    /// What the brief card takes above the grid right now (0 when it's hidden): its measured height (never more than its
    /// tallest) and the gap under it.
    var briefSpace: CGFloat {
        guard brief.isVisible else { return 0 }
        return briefIsCompact ? BriefCard.compactHeight + 10 : briefFullSpace
    }

    /// What the whole brief card takes with its gap: its measured height (never more than its tallest), or its tallest
    /// until it's been measured.
    var briefFullSpace: CGFloat {
        briefCardHeight > 0 ? min(briefCardHeight, BriefCard.maxHeight) + 10 : Self.briefReserve
    }

    /// Whether Home draws the brief as one line: while it shows above the tile grid and the whole card would leave the
    /// grid too little room, so it would scroll (on a notch Mac, the standard layout under the whole card). One line
    /// leaves room for every tile; the whole card is back once the grid fits under it, and dismissing it frees the room.
    var briefIsCompact: Bool {
        guard brief.isVisible, let layout = activeHomeLayout else { return false }
        return homeGridArrangement(layout).height > homeContentMax - briefFullSpace
    }

    /// Home's tallest content (padding taken off): with a Dynamic Island its measured range's top, otherwise what the
    /// notch Mac's canvas holds. Both leave room for the standard layout under the brief at its tallest.
    var homeContentMax: CGFloat {
        hasDynamicIsland ? IslandLayout.homeHeightRange.upperBound : NotchSizing.tallestBody - Self.expandedContentPadding
    }

    /// The Edit button's row under the grid (opens Settings → Home): its height, and the gap above it.
    static let homeEditRowHeight: CGFloat = 24
    static let homeEditRowGap: CGFloat = 6

    /// Whether Home shows its Edit button: on the tile grid, unless the morning brief is showing (the brief needs the
    /// room on a notch Mac; Edit is back once it's dismissed, and Settings → Home is always there).
    var showsHomeEditButton: Bool { activeHomeLayout != nil && !brief.isVisible }

    /// What the Edit row takes under the grid right now (0 when it's hidden).
    var homeEditSpace: CGFloat { showsHomeEditButton ? Self.homeEditRowHeight + Self.homeEditRowGap : 0 }

    /// The most of the grid that shows before it scrolls: Home's tallest less the brief (or the Edit row) while it shows.
    var homeGridMaxHeight: CGFloat { homeContentMax - briefSpace - homeEditSpace }

    /// The most of the grid that shows before Home scrolls at the Large size, with the Edit row under it (the morning
    /// brief dismissed): where Settings → Home's preview draws "Home scrolls below here". The same at every notch size.
    var largeHomeGridMaxHeight: CGFloat { homeContentMax - Self.homeEditRowHeight - Self.homeEditRowGap }

    /// Home's Edit button: Settings → Home, where the layout is built.
    func openHomeBuilder() { openSettings(page: .home) }

    /// The grid's width on this Mac at the Large size (where Home is drawn from tiles), for the builder's true-size
    /// preview. The same as `homeGridWidth` when the notch is Large.
    var largeHomeGridWidth: CGFloat {
        guard minimal.size.isMinimal else { return homeGridWidth }
        let large = largeNotchTabs
        let largeButtons = tabStyle.isLarge(dynamicIsland: hasDynamicIsland) // `largeTabs` at the Large size
        let width = hasDynamicIsland
            ? IslandLayout.panelWidth(tabs: large, gap: centerGap, floating: isFloating, dropActions: false, size: .large,
                                      slot: NotchSizing.buttonWidth(largeTabs: largeButtons, tabCount: large.count) + 2)
            : NotchSizing.width(largeTabs: largeButtons, tabCount: large.count, notchWidth: notchSize.width)
        return width - 2 * MinimalLayout.contentPadding(.large).horizontal
    }

    /// Publishes the brief card's measured height (changes of half a point or less are noise).
    func setBriefCardHeight(_ measured: CGFloat) {
        let h = max(0, measured)
        guard abs(h - briefCardHeight) > 0.5 else { return }
        briefCardHeight = h
    }

    /// Whether a tile has something to show (see `HomeTileContent`).
    func homeTileContent(_ tile: HomeTile) -> HomeTileContent {
        switch tile.kind {
        case .nowPlaying: return music.hasTrack ? .content : .empty
        case .nextEvent:
            // Small always has today's date; without access the tile says how to allow it.
            guard calendar.authorized, tile.size != .small else { return .content }
            return CalendarGlance.today(calendar.agenda, now: Date()).isEmpty ? .empty : .content
        case .weather: return weather.current == nil ? .empty : .content
        case .timer: return timer.isActive ? .content : .empty
        case .todos: return todos.items.contains { !$0.done } ? .content : .empty
        case .agents: return agents.runningCount + agents.waitingThreads.count > 0 ? .content : .empty
        case .toggles, .volume, .brightness, .apps: return .content
        case .askAI: return homeShortcut.isAvailable(enabledTabs: Set(tabs), hasMicrophone: voice.hasMicrophone) ? .content : .unavailable
        case .battery:
            return battery.hasBattery || bluetooth.devices.contains { $0.isConnected && $0.battery?.isEmpty == false } ? .content : .unavailable
        case .sports:
            if sports.followed.isEmpty { return .unavailable }
            return sports.liveGame != nil || !sports.todaysGames().isEmpty ? .content : .empty
        }
    }

    /// Runs what a Home tile asks for (`HomeTileAction`). Tabs open only when they're on (a tab with no button would be
    /// a dead end); Review only opens the Agents tab, where the request and its guards are; meeting links open only
    /// when they're http(s).
    func performHomeTileAction(_ action: HomeTileAction) {
        func open(_ t: NotchTab) { if isTabEnabled(t) { withAnimation(Self.spring) { tab = t } } }
        switch action {
        case .openTab(let t): open(t)
        case .playPause: music.hasTrack ? music.playPause() : (music.player ?? music.installedPlayers.first).map { music.launch($0) }
        case .previousTrack: music.previous()
        case .nextTrack: music.next()
        case .openPlayer: music.openPlayer()
        case .startTimer(let seconds): if !timer.isActive { timer.start(seconds: max(1, min(seconds, 24 * 3600))) }
        case .pauseOrResumeTimer:
            if timer.isRunning { timer.pause() } else if timer.isActive { timer.resume() }
        case .stopTimer: timer.cancel()
        case .addTimerMinute: if timer.isActive { timer.addMinute() }
        case .startFocus: if HomeShortcut.startsNewFocus(timerActive: timer.isActive) { timer.startPomodoro() }
        case .completeTodo(let id):
            if let item = todos.items.first(where: { $0.id == id && !$0.done }) { withAnimation(Self.spring) { todos.toggle(item) } }
        case .addTodo:
            open(.todo)
            if tab == .todo { todos.focusRequest &+= 1 }
        case .review(let id):
            // Selects that thread (only one Notchy already lists) and opens the tab. Nothing is approved here.
            guard isTabEnabled(.agents) else { return }
            if agents.threads.contains(where: { $0.id == id }) { agents.pickThread(id) }
            open(.agents)
        case .toggle(let t): t.run(toggles: toggles, volume: volume, vm: self)
        case .join(let url):
            guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
            openHomeLink(url)
            collapse()
        case .askAI: runHomeShortcut(.askAI)
        case .talk: runHomeShortcut(.talk)
        case .prefillAI(let text):
            guard AskAIFace.suggestions.contains(text) else { return } // only Notchy's own suggestions
            runHomeShortcut(.askAI)
            assistant.prefill(fromLink: text)
        case .shortcut: runHomeShortcut(homeShortcut)
        case .allowCalendar:
            if calendar.denied || !calendar.authorized { openSettings(page: .permissions) }
        }
    }

    /// `layout` packed for the open island. Worked out again only when the layout, the tiles that show or the width
    /// change, and never while the island is closed: the last packing stands (empty before the first) until it opens.
    func homeGridArrangement(_ layout: HomeLayout) -> HomeGridArrangement {
        let width = homeGridWidth
        if !isExpanded { return homeGridCache?.value ?? HomeGridArrangement(items: [], height: 0) }
        let key = HomeGridKey(layout: layout, tiles: HomeGrid.visibleTiles(layout, content: homeTileContent), width: width)
        if let cache = homeGridCache, cache.key == key { return cache.value }
        let packed = HomeGrid.arrange(key.tiles, width: width)
        let value = HomeGridArrangement(items: packed.items, height: packed.height)
        homeGridCache = (key, value)
        return value
    }

    /// The grid's height on screen: its rows up to `homeGridMaxHeight` (then it scrolls), and one row for the
    /// "nothing to show" line when every tile is hidden.
    func homeGridVisibleHeight(_ arrangement: HomeGridArrangement) -> CGFloat {
        min(Self.homeGridContentHeight(arrangement.height), homeGridMaxHeight)
    }

    /// Whether the grid is taller than what shows, so it scrolls: then its bottom edge fades out, a cue that there's more.
    func homeGridScrolls(_ arrangement: HomeGridArrangement) -> Bool {
        !arrangement.items.isEmpty && arrangement.height > homeGridVisibleHeight(arrangement) + 0.5
    }

    /// Home's body height: the brief while it shows (measured; its tallest until then), the packed rows, the Edit row
    /// (while it shows) and the content padding. Nil for other tabs, the drop tiles, and Medium and Small.
    var homeGridBody: CGFloat? {
        guard tab == .home, !showsDropActions, let layout = activeHomeLayout else { return nil }
        let pad = MinimalLayout.contentPadding(minimal.size)
        return briefSpace + homeGridVisibleHeight(homeGridArrangement(layout)) + homeEditSpace + pad.top + pad.bottom
    }

    /// The open Home grid's height right now, or nil when Home's grid isn't open.
    var openHomeGridHeight: CGFloat? {
        guard isExpanded, tab == .home, !showsDropActions, let layout = activeHomeLayout else { return nil }
        return homeGridArrangement(layout).height
    }

    /// Home's grid has just come on screen (the island opened, or Home was picked): remember its height, so the very
    /// first tile to hide or show after that springs too.
    func homeGridShown() {
        lastHomeGridHeight = openHomeGridHeight
    }

    /// A service changed. While Home is open, a tile hiding or showing changes the grid's height: that change springs
    /// (on every Mac; with a Dynamic Island the island's own resize spring does the same). Nothing is packed while
    /// Home is closed.
    /// Returns whether the change springs.
    @discardableResult func servicesChanged() -> Bool {
        guard let height = openHomeGridHeight else {
            lastHomeGridHeight = nil
            objectWillChange.send()
            return false
        }
        defer { lastHomeGridHeight = height }
        if let last = lastHomeGridHeight, last != height {
            withAnimation(Self.spring) { objectWillChange.send() }
            return true
        }
        objectWillChange.send()
        return false
    }
}
