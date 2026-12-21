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

// MARK: - Home tiles

extension NotchViewModel {
    /// The layout to start with: the saved one, except in tests and the demo (sample data only), which never read it.
    static func initialHomeLayout(isolatedForTests: Bool, demo: Bool, defaults: UserDefaults = .standard) -> HomeLayout? {
        isolatedForTests || demo ? nil : HomeLayoutStore.load(from: defaults)
    }

    /// Whether a layout change is saved: never in tests or the demo.
    static func savesHomeLayout(isolatedForTests: Bool, demo: Bool) -> Bool { !isolatedForTests && !demo }

    /// Uses a layout for Home (nil or empty: the standard one) and saves it. For the Home builder.
    func setHomeLayout(_ layout: HomeLayout?) {
        let new = layout.flatMap { $0.isEmpty ? nil : $0 }
        guard new != homeLayout else { return }
        if Self.savesHomeLayout(isolatedForTests: isolatedForTests, demo: isDemoMode) { HomeLayoutStore.save(new) }
        homeLayout = new
    }

    /// The demo's layouts: shown, never saved.
    func demoSetHomeLayout(_ layout: HomeLayout?) {
        if layout != homeLayout { homeLayout = layout }
    }

    /// The layout Home draws: the saved one or the standard one (today's Home), at Large only (Medium and Small keep
    /// their compact Home).
    var activeHomeLayout: HomeLayout? {
        minimal.size.isMinimal ? nil : (homeLayout ?? .standard(dynamicIsland: hasDynamicIsland))
    }

    /// The grid's width: the open island less its content padding.
    var homeGridWidth: CGFloat { expandedWidth - 2 * MinimalLayout.contentPadding(minimal.size).horizontal }

    /// What the brief card takes above the grid while it shows: its tallest, and the gap under it.
    static let briefReserve: CGFloat = BriefCard.maxHeight + 10

    /// The most of the grid that shows before it scrolls: Home's tallest with a Dynamic Island, otherwise what the
    /// notch Mac's canvas leaves for Home (its content padding taken off); less the brief card while it shows.
    var homeGridMaxHeight: CGFloat {
        let home = hasDynamicIsland ? IslandLayout.homeHeightRange.upperBound : NotchSizing.tallestBody - Self.expandedContentPadding
        return home - (brief.isVisible ? Self.briefReserve : 0)
    }

    /// Whether a tile has something to show (see `HomeTileContent`).
    func homeTileContent(_ tile: HomeTile) -> HomeTileContent {
        switch tile.kind {
        case .nowPlaying: return music.hasTrack ? .content : .empty
        case .nextEvent: return calendar.authorized && calendar.nextEvent == nil ? .empty : .content
        case .weather: return weather.current == nil ? .empty : .content
        case .timer: return timer.isActive ? .content : .empty
        case .todos: return todos.items.contains { !$0.done } ? .content : .empty
        case .agents: return agents.runningCount + agents.waitingThreads.count > 0 ? .content : .empty
        case .toggles, .volume, .brightness, .apps: return .content
        case .askAI: return homeShortcut.isAvailable(enabledTabs: Set(tabs)) ? .content : .unavailable
        case .battery: return battery.hasBattery ? .content : .unavailable
        case .sports:
            if sports.followed.isEmpty { return .unavailable }
            return sports.liveGame != nil || !sports.todaysGames().isEmpty ? .content : .empty
        }
    }

    /// `layout` packed for the open island. Worked out again only when the layout, the tiles that show or the width
    /// change, and while the island is closed not at all (the last packing stands until it opens).
    func homeGridArrangement(_ layout: HomeLayout) -> HomeGridArrangement {
        let width = homeGridWidth
        if !isExpanded, let cache = homeGridCache, cache.key.layout == layout, cache.key.width == width { return cache.value }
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
        min(max(arrangement.height, HomeGrid.cellHeight), homeGridMaxHeight)
    }

    /// Home's body height (grid, brief and content padding); nil for other tabs, the drop tiles, and Medium and Small.
    /// - Without the brief: exactly the packed rows, worked out rather than measured.
    /// - With it, on a notch Mac: the tallest body, as before (the grid scrolls in what the brief leaves).
    /// - With it and a Dynamic Island: the measured height, or until it's measured the brief's tallest and the grid.
    var homeGridBody: CGFloat? {
        guard tab == .home, !showsDropActions, let layout = activeHomeLayout else { return nil }
        let pad = MinimalLayout.contentPadding(minimal.size)
        let grid = homeGridVisibleHeight(homeGridArrangement(layout))
        guard brief.isVisible else { return grid + pad.top + pad.bottom }
        guard hasDynamicIsland else { return NotchSizing.tallestBody }
        return (homeContentHeight > 0 ? homeContentHeight : Self.briefReserve + grid) + pad.top + pad.bottom
    }

    /// A service changed. While Home is open, a tile hiding or showing changes the grid's height: that change springs
    /// (on every Mac; with a Dynamic Island the island's own resize spring does the same). Nothing is packed while
    /// Home is closed.
    func servicesChanged() {
        guard isExpanded, tab == .home, !showsDropActions, let layout = activeHomeLayout else {
            lastHomeGridHeight = nil
            objectWillChange.send()
            return
        }
        let height = homeGridArrangement(layout).height
        defer { lastHomeGridHeight = height }
        if let last = lastHomeGridHeight, last != height {
            withAnimation(Self.spring) { objectWillChange.send() }
        } else {
            objectWillChange.send()
        }
    }
}
