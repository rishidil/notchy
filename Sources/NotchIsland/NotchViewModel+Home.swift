import CoreGraphics
import Foundation

/// What a packed grid depends on: the tiles that show and the width. Same key, same arrangement.
struct HomeGridKey: Equatable {
    var tiles: [HomeTile]
    var width: CGFloat
}

/// One tile on the packed grid.
struct HomeGridItem: Identifiable, Equatable {
    /// The tile's place among the tiles that show (two Small switches can otherwise look alike).
    let id: Int
    let tile: HomeTile
    let frame: CGRect
}

struct HomeGridArrangement: Equatable {
    var items: [HomeGridItem]
    /// The packed rows' height (0 when no tile shows).
    var height: CGFloat
}

// MARK: - Home tiles

extension NotchViewModel {
    /// Saves a layout for Home (nil goes back to the classic Home). For the Home builder.
    func setHomeLayout(_ layout: HomeLayout?) {
        let new = layout.flatMap { $0.isEmpty ? nil : $0 }
        guard new != homeLayout else { return }
        HomeLayoutStore.save(new)
        homeLayout = new
    }

    /// The demo's layouts: shown, never saved.
    func demoSetHomeLayout(_ layout: HomeLayout?) {
        if layout != homeLayout { homeLayout = layout }
    }

    /// The layout Home draws right now: the saved one, at Large only (Medium and Small keep their compact Home).
    var activeHomeLayout: HomeLayout? { minimal.size.isMinimal ? nil : homeLayout }

    /// The grid's width: the open island less its content padding.
    var homeGridWidth: CGFloat { expandedWidth - 2 * MinimalLayout.contentPadding(minimal.size).horizontal }

    /// The most of the grid that shows before it scrolls: Home's tallest with a Dynamic Island, otherwise what the
    /// notch Mac's canvas leaves for Home (its content padding taken off).
    var homeGridMaxHeight: CGFloat {
        hasDynamicIsland ? IslandLayout.homeHeightRange.upperBound : NotchSizing.tallestBody - Self.expandedContentPadding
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

    /// The saved layout packed for the open island. Worked out again only when the tiles that show or the width change.
    func homeGridArrangement(_ layout: HomeLayout) -> HomeGridArrangement {
        let key = HomeGridKey(tiles: HomeGrid.visibleTiles(layout, content: homeTileContent), width: homeGridWidth)
        if let cache = homeGridCache, cache.key == key { return cache.value }
        let packed = HomeGrid.arrange(key.tiles, width: key.width)
        let value = HomeGridArrangement(items: packed.items.enumerated().map { HomeGridItem(id: $0.offset, tile: $0.element.tile, frame: $0.element.frame) },
                                        height: packed.height)
        homeGridCache = (key, value)
        return value
    }

    /// The grid's height on screen: its rows up to `homeGridMaxHeight` (then it scrolls), and one row for the
    /// "nothing to show" line when every tile is hidden.
    func homeGridVisibleHeight(_ arrangement: HomeGridArrangement) -> CGFloat {
        min(max(arrangement.height, HomeGrid.cellHeight), homeGridMaxHeight)
    }

    /// Home's body height (grid and content padding) while a saved layout shows; nil for the classic Home, other
    /// tabs, the drop tiles, and Medium and Small.
    var customHomeGridBody: CGFloat? {
        guard tab == .home, !showsDropActions, let layout = activeHomeLayout else { return nil }
        let pad = MinimalLayout.contentPadding(minimal.size)
        return homeGridVisibleHeight(homeGridArrangement(layout)) + pad.top + pad.bottom
    }
}
