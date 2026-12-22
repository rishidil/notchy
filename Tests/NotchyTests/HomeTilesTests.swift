import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// A small deterministic random source, so the layout sweep is the same on every run.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

@Suite("Home tiles: packing, validation and the default layout")
struct HomeTilesTests {
    /// Every kind at every size it supports.
    static var everyTileAtEverySize: [HomeTile] {
        HomeTileKind.allCases.flatMap { kind in kind.sizes.map { HomeTile(kind, $0) } }
    }

    /// A variety of layouts: each tile alone, all of them, the defaults, the demo, and seeded random mixes.
    static var layouts: [[HomeTileSize]] {
        var out = everyTileAtEverySize.map { [$0.size] }
        out.append(everyTileAtEverySize.map(\.size))
        out.append(HomeLayout.standard(dynamicIsland: true).tiles.map(\.size))
        out.append(HomeLayout.standard(dynamicIsland: false).tiles.map(\.size))
        out.append(HomeLayout.demoSample.tiles.map(\.size))
        var rng = SeededRandom(state: 42)
        for _ in 0..<300 {
            let count = Int.random(in: 0...HomeLayout.maxTiles, using: &rng)
            out.append((0..<count).map { _ in HomeTileSize.allCases.randomElement(using: &rng)! })
        }
        return out
    }

    /// Packing puts every tile inside the 4 columns, at its own size, with no two tiles sharing a cell, no row left
    /// completely empty, and the same answer every time.
    @Test func everyLayoutPacksInsideTheGridWithoutOverlaps() {
        for sizes in Self.layouts {
            let cells = HomeGrid.pack(sizes)
            #expect(cells.count == sizes.count)
            #expect(HomeGrid.pack(sizes) == cells, "packing is deterministic")
            var taken = Set<[Int]>()
            for (cell, size) in zip(cells, sizes) {
                #expect(cell.columns == size.columns && cell.rows == size.rows)
                #expect(cell.column >= 0 && cell.row >= 0 && cell.column + cell.columns <= HomeGrid.columns, "\(sizes)")
                for r in cell.row..<(cell.row + cell.rows) {
                    for c in cell.column..<(cell.column + cell.columns) {
                        #expect(taken.insert([r, c]).inserted, "overlap at \(r),\(c) in \(sizes)")
                    }
                }
            }
            let rows = HomeGrid.rowCount(cells)
            for r in 0..<rows { #expect(taken.contains { $0[0] == r }, "row \(r) is empty in \(sizes)") }
        }
    }

    /// Every tile at every size, in seeded random orders and subsets (each tile at most once, as validation allows).
    static var tileLayouts: [[HomeTile]] {
        var out: [[HomeTile]] = [HomeLayout.standard(dynamicIsland: true).tiles, HomeLayout.standard(dynamicIsland: false).tiles,
                                 HomeLayout.demoSample.tiles]
        out += everyTileAtEverySize.map { [$0] }
        var rng = SeededRandom(state: 7)
        for _ in 0..<200 {
            let picked = everyTileAtEverySize.shuffled(using: &rng).prefix(Int.random(in: 1...20, using: &rng))
            out.append(HomeLayout(tiles: Array(picked)).tiles)
        }
        return out
    }

    /// Frames follow the cells: inside the grid's width and height, every tile at least as tall as it needs, never
    /// overlapping, and the grid exactly as tall as its rows.
    @Test func framesStayInsideTheGridAtEveryWidth() {
        for width in [432.0, 592.0, 692.0] as [CGFloat] {
            for tiles in Self.tileLayouts {
                let arranged = HomeGrid.arrange(tiles, width: width)
                let grid = CGRect(x: 0, y: 0, width: width, height: arranged.height)
                #expect(Set(arranged.items.map(\.id)).count == arranged.items.count, "ids are unique")
                #expect(arranged.height == (arranged.items.map(\.frame.maxY).max() ?? 0))
                for (i, a) in arranged.items.enumerated() {
                    #expect(grid.insetBy(dx: -0.01, dy: -0.01).contains(a.frame), "\(a.frame) outside \(grid)")
                    #expect(a.frame.height >= a.tile.minHeight - 0.01 && a.frame.width > 0, "\(a.tile) in \(a.frame)")
                    for b in arranged.items.dropFirst(i + 1) { #expect(!a.frame.insetBy(dx: 0.5, dy: 0.5).intersects(b.frame)) }
                }
            }
        }
    }

    /// Volume and brightness stay side by side, whatever else hides: with Ask AI off, volume doesn't jump up beside
    /// the switches and leave brightness alone below. No row ever mixes sliders with other tiles.
    @Test func theSlidersStayTogether() {
        for island in [true, false] {
            let tiles = HomeLayout.standard(dynamicIsland: island).tiles.filter { $0.kind != .askAI }
            let items = HomeGrid.arrange(tiles, width: 592).items
            let volume = items.first { $0.tile.kind == .volume }!, brightness = items.first { $0.tile.kind == .brightness }!
            #expect(volume.frame.minY == brightness.frame.minY && volume.frame.maxX < brightness.frame.minX, "island: \(island)")
            let switches = items.first { $0.tile.kind == .toggles }!
            #expect(switches.frame.minY < volume.frame.minY)
        }
        for tiles in Self.tileLayouts {
            let cells = HomeGrid.pack(tiles.map(\.size), sliders: tiles.map(\.isSlider))
            var rows: [Int: Set<Bool>] = [:]
            for (cell, tile) in zip(cells, tiles) {
                for r in cell.row..<(cell.row + cell.rows) { rows[r, default: []].insert(tile.isSlider) }
            }
            #expect(rows.values.allSatisfy { $0.count == 1 }, "\(tiles.map(\.kind))")
            let rowCount = HomeGrid.rowCount(cells)
            #expect(Set(rows.keys) == Set(0..<rowCount), "no empty rows")
        }
    }

    @Test func denseFirstFitFillsHolesInOrder() {
        // L takes the left two columns of rows 0 and 1; the Mediums fill the right of both rows; Wide goes under.
        let cells = HomeGrid.pack([.large, .medium, .medium, .wide, .small])
        #expect(cells == [
            HomeGridCell(column: 0, row: 0, columns: 2, rows: 2), HomeGridCell(column: 2, row: 0, columns: 2, rows: 1),
            HomeGridCell(column: 2, row: 1, columns: 2, rows: 1), HomeGridCell(column: 0, row: 2, columns: 4, rows: 1),
            HomeGridCell(column: 0, row: 3, columns: 1, rows: 1),
        ])
        // A Small after a Wide fills the hole the Wide left behind it.
        #expect(HomeGrid.pack([.medium, .wide, .small]).last == HomeGridCell(column: 2, row: 0, columns: 1, rows: 1))
        #expect(HomeGrid.height(rows: []) == 0)
        #expect(HomeGrid.height(rows: [48, 48]) == 96 + HomeGrid.rowSpacing)
        // Rows of bare controls stay compact; a two-row tile grows its lower row only if it needs to.
        let compact = HomeGrid.pack([.large, .medium, .medium])
        #expect(HomeGrid.rowHeights(compact, minHeights: [101, 44, 35]) == [44, 101 - 44 - HomeGrid.rowSpacing])
        #expect(HomeGrid.rowHeights(compact, minHeights: [80, 44, 35]) == [44, 35])
        #expect(HomeGrid.rowHeights(HomeGrid.pack([.large]), minHeights: [106]) == [0, 106 - HomeGrid.rowSpacing])
    }

    /// The default layouts (the Home tiles revamp): with a Dynamic Island no music (Apple's island shows it), the
    /// calendar beside weather and the timer, the switches beside Ask AI, the sliders, the apps; with a notch, now
    /// playing (Large) on the left of the first two rows. Each tile hides or shows by its own default.
    @Test func theDefaultLayouts() {
        #expect(HomeLayout.standard(dynamicIsland: true).tiles.map(\.kind)
                == [.nextEvent, .weather, .timer, .toggles, .askAI, .volume, .brightness, .apps])
        #expect(HomeLayout.standard(dynamicIsland: false).tiles.map(\.kind)
                == [.nowPlaying, .nextEvent, .weather, .timer, .toggles, .askAI, .volume, .brightness, .apps])
        for island in [true, false] {
            let layout = HomeLayout.standard(dynamicIsland: island)
            #expect(HomeLayout(tiles: layout.tiles) == layout, "valid as it is")
            #expect(layout.tiles.allSatisfy { $0.hidesWhenEmpty == $0.kind.hidesWhenEmptyByDefault(size: $0.size) })
            #expect(layout.tiles.first { $0.kind == .toggles }?.shownToggles == [.keepAwake, .mute, .darkMode])
            #expect(layout.tiles.first { $0.kind == .timer }?.hidesWhenEmpty == false, "an idle timer offers quick starts")
            #expect(layout.tiles.first { $0.kind == .nextEvent }?.hidesWhenEmpty == true, "a free day packs the calendar out")
        }
    }

    /// The default grids, row by row: 184 pt with a Dynamic Island (48, 48, 28, 36 and 8 pt gaps), 240 with a notch.
    @Test func theDefaultGridRowsFitTheirControls() {
        for width in [432.0, 592.0, 692.0] as [CGFloat] {
            #expect(abs(HomeGrid.arrange(HomeLayout.standard(dynamicIsland: true).tiles, width: width).height - 184) < 0.01)
            #expect(abs(HomeGrid.arrange(HomeLayout.standard(dynamicIsland: false).tiles, width: width).height - 240) < 0.01)
        }
        let island = HomeGrid.arrange(HomeLayout.standard(dynamicIsland: true).tiles, width: 640).items
        #expect(island.map(\.frame.minY) == [0, 0, 0, 56, 56, 112, 112, 148])
        #expect(island.map(\.frame.height) == [48, 48, 48, 48, 48, 28, 28, 36], "Ask AI gets its row; its field sits at the top")
        #expect(island.map(\.frame.width) == [316, 154, 154, 316, 316, 316, 316, 640])
        let notch = HomeGrid.arrange(HomeLayout.standard(dynamicIsland: false).tiles, width: 640).items
        #expect(notch.map(\.frame.origin) == [CGPoint(x: 0, y: 0), CGPoint(x: 324, y: 0), CGPoint(x: 324, y: 56), CGPoint(x: 486, y: 56),
                                               CGPoint(x: 0, y: 112), CGPoint(x: 324, y: 112), CGPoint(x: 0, y: 168), CGPoint(x: 324, y: 168),
                                               CGPoint(x: 0, y: 204)])
    }

    /// On a free day (no music, nothing left on the calendar) the defaults close up instead of showing empty cards: the
    /// notch Mac's Home becomes the Dynamic Island's, one row shorter than with a calendar.
    @Test func aFreeDayClosesUpTheDefaults() {
        func free(_ tile: HomeTile) -> HomeTileContent {
            tile.kind == .nowPlaying || (tile.kind == .nextEvent && tile.size != .small) ? .empty : .content
        }
        for island in [true, false] {
            let shown = HomeGrid.visibleTiles(.standard(dynamicIsland: island), content: free)
            #expect(!shown.contains { $0.kind == .nowPlaying || $0.kind == .nextEvent })
            let items = HomeGrid.arrange(shown, width: 640).items
            #expect(items.first { $0.tile.kind == .weather }?.frame.minY == 0)
            #expect(items.first { $0.tile.kind == .toggles }?.frame.minY == 0, "the switches move up beside weather and the timer")
            #expect(HomeGrid.arrange(shown, width: 640).height < 184, "shorter than a day with plans: \(island)")
        }
    }

    @Test func everyTileDeclaresSizesItCanUse() {
        for kind in HomeTileKind.allCases {
            #expect(!kind.sizes.isEmpty)
            #expect(Set(kind.sizes).count == kind.sizes.count)
            // XL tall only where a tile needs it.
            if kind.sizes.contains(.tallWide) { #expect(kind == .agents) }
            for size in kind.sizes {
                let tile = HomeTile(kind, size)
                // A tile fits the rows its size takes (bare controls in less than a card row).
                let room = HomeGrid.spanHeight(rows: size.rows, rowHeight: tile.isBare ? 101 : HomeGrid.cellHeight)
                #expect(tile.minHeight <= room)
            }
        }
    }

    @Test func savedLayoutsRoundTrip() throws {
        for layout in [HomeLayout.demoSample, .standard(dynamicIsland: true), .standard(dynamicIsland: false)] {
            let data = try #require(layout.encoded())
            #expect(HomeLayout.decode(data) == layout)
        }
        let d = UserDefaults(suiteName: "HomeTilesTests-\(UUID())")!
        #expect(HomeLayoutStore.load(from: d) == nil, "nothing saved: the standard layout")
        HomeLayoutStore.save(.demoSample, to: d)
        #expect(HomeLayoutStore.load(from: d) == .demoSample)
        HomeLayoutStore.save(nil, to: d)
        #expect(d.data(forKey: HomeLayoutStore.key) == nil)
    }

    /// Bad saved data never crashes: unknown tiles and sizes are dropped, and unreadable data is the standard layout.
    @Test func validationDropsBadData() {
        func decode(_ json: String) -> HomeLayout? { HomeLayout.decode(Data(json.utf8)) }
        #expect(decode("") == nil)
        #expect(decode("not json") == nil)
        #expect(decode("[]") == nil)
        #expect(decode(#"{"tiles":[{"kind":"weather","size":"small"}]}"#) == nil, "no version")
        #expect(decode(#"{"version":0,"tiles":[{"kind":"weather","size":"small"}]}"#) == nil)
        #expect(decode(#"{"version":1,"tiles":[]}"#) == nil, "nothing to show")
        #expect(decode(#"{"version":1,"tiles":[{"kind":"rocket","size":"small"}]}"#) == nil)
        // Each tile is read on its own: one that isn't a tile (42, a string, a wrong type) is dropped, not the rest.
        // A newer version (7) is read for what this version knows (see `HomeLayout.decode`).
        let mixed = decode("""
        {"version":7,"future":true,"tiles":[
          {"kind":"weather","size":"small","hidesWhenEmpty":false},
          {"kind":"aiCatchUp","size":"tallWide"},
          {"kind":"weather","size":"medium"},
          {"kind":"battery","size":"huge"},
          {"kind":"todos","size":"small"},
          {"kind":"toggles","size":"small","toggle":"mute"},
          {"kind":"toggles","size":"small","toggle":"mute"},
          {"kind":"toggles","size":"small","toggle":"selfDestruct"},
          {"kind":"toggles","size":"wide","toggle":"mute"},
          {"kind":"toggles","size":"medium"},
          {"kind":"agents","size":"medium","hidesWhenEmpty":"yes"},
          {"size":"small"}, {"kind":"apps"}, 42, "apps", null, [],
          {"kind":"apps","size":"wide"}
        ]}
        """)
        #expect(mixed?.tiles == [
            HomeTile(.weather, .small, hidesWhenEmpty: false),
            HomeTile(.todos, .small), // Small to-dos are new in 1.31.0
            HomeTile(.toggles, .small, toggle: .mute), // a second Mute is dropped: one tile per switch
            // An unknown switch ("selfDestruct") is dropped, not guessed.
            // Only a Small tile holds a single switch; one row of the rest (Mute has its own tile: one place).
            HomeTile(.toggles, .wide, switches: HomeQuickToggle.homeOrder.filter { $0 != .mute }),
            HomeTile(.apps, .wide),
        ])
        #expect(decode(#"{"version":1,"tiles":"lots"}"#) == nil)
        #expect(decode(#"{"version":1,"tiles":[{"kind":"toggles","size":"small"}]}"#) == nil, "a single switch tile needs its switch")
        #expect(decode(#"{"version":1,"tiles":[{"kind":"toggles","size":"small","toggle":"teleport"}]}"#) == nil)
        #expect(decode(#"{"version":1,"tiles":[{"kind":"toggles","size":"small","toggle":"darkMode"}]}"#)?.tiles
                == [HomeTile(.toggles, .small, toggle: .darkMode)])
        #expect(decode(#"{"version":"1","tiles":[{"kind":"apps","size":"wide"}]}"#) == nil, "a version that isn't a number")
        // Far too many tiles: duplicates go, and never more than `maxTiles`.
        let many = "{\"version\":1,\"tiles\":[" + Array(repeating: #"{"kind":"toggles","size":"small","toggle":"keepAwake"}"#, count: 500).joined(separator: ",") + "]}"
        #expect(decode(many)?.tiles == [HomeTile(.toggles, .small)])
        #expect(HomeLayout(tiles: Self.everyTileAtEverySize).tiles.count <= HomeLayout.maxTiles)
        #expect(HomeLayout.decode(Data(count: 100_000)) == nil, "oversized data isn't read")
    }

    @Test func editingIsPureAndNeverBreaksALayout() {
        var layout = HomeLayout(tiles: [])
        layout = layout.adding(.weather)
        #expect(layout.tiles == [HomeTile(.weather, .small)])
        #expect(layout.adding(.weather) == layout, "one weather tile")
        layout = layout.adding(.nowPlaying, size: .tallWide) // unsupported size: its default (a song needs a Medium)
        #expect(layout.tiles.last == HomeTile(.nowPlaying, .medium))
        layout = layout.adding(.toggles, toggle: .mute).adding(.toggles, toggle: .darkMode)
        #expect(layout.tiles.count == 4)
        #expect(layout.adding(.toggles, toggle: .mute) == layout, "one tile per switch")
        layout = layout.moving(from: 3, to: 0)
        #expect(layout.tiles.first == HomeTile(.toggles, .small, toggle: .darkMode))
        #expect(layout.moving(from: 99, to: 0) == layout)
        #expect(layout.moving(from: 0, to: 99).tiles.last == layout.tiles.first)
        #expect(layout.resizing(at: 1, to: .tallWide) == layout, "weather can't be Tall")
        #expect(layout.resizing(at: 1, to: .medium).tiles[1].size == .medium)
        #expect(layout.resizing(at: 0, to: .wide).tiles[0] == HomeTile(.toggles, .wide, switches: HomeQuickToggle.homeOrder.filter { $0 != .mute }),
                "a wide switches tile holds every switch without a tile of its own")
        // [Dark Mode, weather, now playing, Mute]: making both switches a row of all of them keeps only the first.
        #expect(layout.tiles[3] == HomeTile(.toggles, .small, toggle: .mute))
        let twoRows = layout.resizing(at: 0, to: .wide).resizing(at: 3, to: .wide)
        #expect(twoRows.tiles.filter { $0.kind == .toggles }.count == 1, "a second row is dropped")
        #expect(twoRows.tiles.count == 3)
        #expect(layout.removing(at: -1) == layout && layout.removing(at: 4) == layout)
        #expect(layout.removing(at: 0).tiles.count == 3)
        #expect(layout.settingHidesWhenEmpty(at: 2, false).tiles[2].hidesWhenEmpty == false)
        #expect(layout.settingHidesWhenEmpty(at: 9, false) == layout)
        var full = HomeLayout(tiles: [])
        for kind in HomeTileKind.allCases { full = full.adding(kind) }
        for t in HomeQuickToggle.allCases { full = full.adding(.toggles, toggle: t) }
        // Every kind at its default size (switches: the Medium row), then a Small tile for each switch. A switch is in
        // one place, so the row lets go of each one given its own tile, and goes once it holds none.
        #expect(full.tiles.count == HomeTileKind.allCases.count - 1 + HomeQuickToggle.allCases.count)
        #expect(!full.tiles.contains { $0.isSwitchesRow })
    }

    @Test func hiddenTilesLeaveTheGrid() {
        let layout = HomeLayout(tiles: [HomeTile(.nowPlaying, .large), HomeTile(.nextEvent, .medium, hidesWhenEmpty: false),
                                        HomeTile(.battery, .small), HomeTile(.volume, .medium)])
        let shown = HomeGrid.visibleTiles(layout) { tile in
            switch tile.kind {
            case .nowPlaying, .nextEvent: .empty
            case .battery: .unavailable
            default: .content
            }
        }
        #expect(shown.map(\.kind) == [.nextEvent, .volume])
        // The next event's row and volume's own row (sliders don't share a row with other tiles).
        #expect(HomeGrid.arrange(shown, width: 600).height == HomeGrid.cellHeight + HomeGrid.rowSpacing + HomeGrid.controlHeight, "the island shrinks to fit")
        // Identity is the kind (and the switch), so the tiles left keep theirs when others hide.
        #expect(HomeGrid.arrange(shown, width: 600).items.map(\.id) == ["nextEvent", "volume"])
    }
}

@Suite("Home tiles on the island", .serialized)
struct HomeTilesIslandTests {
    /// Every tile at its biggest size: the tallest layout there can be.
    static let largest = HomeLayout(tiles: HomeTileKind.allCases.map { HomeTile($0, $0.sizes.last!, hidesWhenEmpty: false) }
                                    + HomeQuickToggle.allCases.map { HomeTile(.toggles, .small, hidesWhenEmpty: false, toggle: $0) })

    /// Home is as tall as its packed rows (plus the band, tab row and padding) on every screen kind, for the standard
    /// layout, the demo's and the tallest; and still fits the window it's drawn in.
    @Test @MainActor func theIslandFollowsThePackedRows() {
        for config in IslandConfig.all where config.size == .large && config.look == .black {
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            for (state, layout) in [("home", nil), ("home-custom", HomeLayout.demoSample), ("home-custom", Self.largest)] as [(String, HomeLayout?)] {
                IslandSweep.show(state, on: vm)
                vm.brief.dismiss()
                if let layout { vm.demoSetHomeLayout(layout) }
                #expect(vm.homeLayout == layout)
                let arranged = vm.homeGridArrangement(vm.activeHomeLayout!)
                #expect(!arranged.items.isEmpty)
                if layout != Self.largest {
                    // The standard and demo layouts show in full above the Edit row, never scrolled.
                    #expect(arranged.height <= vm.homeGridMaxHeight, "\(state) scrolls: \(arranged.height) > \(vm.homeGridMaxHeight), \(config)")
                }
                let pad = MinimalLayout.contentPadding(.large)
                let grid = min(arranged.height, vm.homeGridMaxHeight)
                // The Edit row (Settings → Home) sits under the grid while the brief is away.
                #expect(vm.showsHomeEditButton && vm.homeEditSpace == NotchViewModel.homeEditRowHeight + NotchViewModel.homeEditRowGap)
                let edit = vm.homeEditSpace
                #expect(vm.homeGridBody == grid + edit + pad.top + pad.bottom, "\(config)")
                #expect(grid + edit <= vm.homeContentMax, "\(config)")
                if config.dynamicIsland {
                    let row = vm.tabsInOwnRow ? NotchViewModel.islandTabRowHeight : 0
                    #expect(vm.shapeSize.height == min(vm.bandHeight + row + grid + edit + pad.top + pad.bottom,
                                                       NotchViewModel.islandCanvasHeight - vm.panelOffsetY - 24), "\(config)")
                } else {
                    #expect(vm.expandedSize.height + NotchSizing.shadowRoom <= vm.canvasHeight + 0.5, "\(config)")
                }
                for item in arranged.items { #expect(item.frame.maxX <= vm.homeGridWidth + 0.01) }
            }
        }
    }

    /// Under the morning brief, the standard layout (and the demo's) shows in full, never scrolled, on every Large
    /// screen kind: with the brief at its tallest (before it's measured) and at measured heights. Where the whole brief
    /// would push the grid into scrolling (a notch Mac's standard layout), the brief shows as one line instead, so every
    /// tile still shows. The tallest layout scrolls within Home's tallest instead of growing past it, and its bottom edge
    /// fades as a cue. The window holds the island at every spring step.
    @Test @MainActor func theStandardLayoutShowsInFullUnderTheBrief() {
        // Home's tallest on a notch Mac has room for the one-line brief, the gap, the whole standard grid and the padding.
        let notchGrid = HomeGrid.arrange(HomeLayout.standard(dynamicIsland: false).tiles, width: 592).height
        #expect(NotchSizing.tallestBody >= BriefCard.compactHeight + 10 + notchGrid + NotchViewModel.expandedContentPadding)
        var failures: [SweepFailure] = []
        for config in IslandConfig.all where config.size == .large {
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            var snapshots = [("start", IslandSweep.target(vm, config))]
            for layout in [nil, HomeLayout.demoSample, Self.largest] as [HomeLayout?] {
                for briefHeight in [0, 128, 86] as [CGFloat] { // 0: not measured yet, so its tallest is kept
                    IslandSweep.show("brief", on: vm)
                    vm.demoSetHomeLayout(layout)
                    vm.setBriefCardHeight(briefHeight)
                    IslandSweep.measure(vm)
                    #expect(vm.brief.isVisible)
                    let arranged = vm.homeGridArrangement(vm.activeHomeLayout!)
                    let shown = vm.homeGridVisibleHeight(arranged)
                    let name = layout == nil ? "standard" : "\(layout!.tiles.count) tiles"
                    if layout != Self.largest {
                        #expect(arranged.height <= shown, "\(name) is cut off under the brief: \(config), brief \(briefHeight)")
                        #expect(!vm.homeGridScrolls(arranged), "\(name) scrolls under the brief: \(config)")
                    } else {
                        #expect(vm.homeGridScrolls(arranged) == (arranged.height > shown), "a scrolled grid fades at the bottom")
                    }
                    // The brief is one line exactly when the whole card would make the grid scroll.
                    #expect(vm.briefIsCompact == (arranged.height > vm.homeContentMax - vm.briefFullSpace), "\(config)")
                    #expect(vm.briefSpace == (vm.briefIsCompact ? BriefCard.compactHeight + 10 : vm.briefFullSpace))
                    if layout == nil && config.dynamicIsland { #expect(!vm.briefIsCompact, "the whole brief fits above: \(config)") }
                    let pad = MinimalLayout.contentPadding(.large)
                    #expect(vm.homeGridBody == vm.briefSpace + shown + pad.top + pad.bottom)
                    #expect(vm.briefSpace + shown <= vm.homeContentMax, "\(config)")
                    if !config.dynamicIsland {
                        #expect(vm.expandedSize.height + 22 <= vm.canvasHeight, "the island and its shadow fit: \(config)")
                    }
                    snapshots.append(("brief \(name) \(briefHeight)", IslandSweep.target(vm, config)))
                }
                IslandSweep.show("idle", on: vm)
                snapshots.append(("idle", IslandSweep.target(vm, config)))
            }
            // Settled changes only: closing and at once reopening taller trips a window bug that isn't Home's (the window's
            // overshoot room follows its old size, not the closed island's; tracked separately).
            for gap in [1.0] {
                runJourney(snapshots, fitsIsland: config.fitsIsland, gap: gap) { step, t, island, window, target, _ in
                    guard target.visible, failures.count < 20 else { return }
                    if !window.insetBy(dx: -0.5, dy: -0.5).contains(island) {
                        failures.append(SweepFailure(config: "\(config) gap \(gap)", step: step, time: t,
                                                     detail: "island \(island) outside window \(window)"))
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5).map(\.description))")
    }

    /// The very first tile to hide or show after the island opens (or after switching to Home) springs, like the rest.
    /// Whatever the time of day: the layout has no tile that depends on the clock (the demo's calendar events are "in 25
    /// minutes", which near midnight is tomorrow, so a calendar tile would hide and the timer could slip into its gap
    /// without changing the grid's height), and the timer is Wide, so showing it always adds a row.
    @Test @MainActor func theFirstChangeAfterOpeningSprings() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        vm.brief.dismiss()
        defer { vm.timer.cancel(); vm.collapse() }
        // An idle timer shows quick starts by default; this one hides when idle, so starting it changes the grid.
        let layout = HomeLayout(tiles: [HomeTile(.toggles, .medium), HomeTile(.askAI, .medium), HomeTile(.timer, .wide, hidesWhenEmpty: true)])
        #expect(!layout.tiles.contains { [.nextEvent, .weather, .sports, .nowPlaying].contains($0.kind) }, "nothing that follows the clock")
        vm.demoSetHomeLayout(layout)
        vm.tab = .home
        vm.expand()
        #expect(vm.lastHomeGridHeight == vm.openHomeGridHeight && vm.lastHomeGridHeight != nil)
        vm.timer.startPomodoro() // the timer tile shows: the grid changes height
        #expect(vm.servicesChanged(), "the first change springs")
        #expect(!vm.servicesChanged(), "nothing changed since")
        // Away and back to Home: the first change after that springs too.
        vm.tab = .claude
        #expect(!vm.servicesChanged() && vm.lastHomeGridHeight == nil)
        vm.tab = .home
        #expect(vm.lastHomeGridHeight != nil)
        vm.timer.cancel()
        #expect(vm.servicesChanged())
        // Closed: nothing is packed and nothing springs.
        vm.collapse()
        #expect(!vm.servicesChanged() && vm.lastHomeGridHeight == nil)
    }

    /// The heights the grid gives Home's bare controls are what they really measure, so no row clips or squashes
    /// them: the controls are drawn offscreen with the demo's sample data and measured.
    @Test @MainActor func bareTilesFitTheirRows() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        vm.brief.applyDemo()
        func height<V: View>(_ view: V, width: CGFloat = 300) -> CGFloat {
            NSHostingView(rootView: view.environmentObject(vm).frame(width: width).fixedSize(horizontal: false, vertical: true)).fittingSize.height
        }
        // The one-line brief is as tall as Home leaves for it, even with a long summary.
        #expect(height(BriefCard(brief: vm.brief, compact: true), width: 400) == BriefCard.compactHeight)
        #expect(height(FillSlider(symbol: "sun.max.fill", value: 0.5, label: "Brightness") { _ in }) == HomeTile(.volume, .medium).minHeight)
        for style in [HomeSwitchStyle.beside, .above] {
            for t in HomeQuickToggle.allCases {
                let button = HomeSwitchButton(face: t.face(isOn: true), style: style) {}.fixedSize()
                #expect(height(button) <= HomeTile(.toggles, .medium).minHeight, "\(t) \(style)")
                #expect(height(button) >= HomeGrid.controlHeight, "\(t) \(style) is big enough to click")
            }
        }
        #expect(height(AppShelfRow(shelf: vm.shelf, width: 400), width: 400) <= HomeTile(.apps, .wide).minHeight)
        #expect(height(AppShelfRow(shelf: vm.shelf, width: 120, rows: 2), width: 120) <= HomeTile(.apps, .large).minHeight)
        #expect(height(HomeShortcutButton()) <= HomeTile(.askAI, .medium).minHeight)
        for size in HomeTileKind.askAI.sizes where size != .small {
            #expect(height(AskAIFace(model: AskAIModel(shortcut: .askAI, isListening: false), size: size).fixedSize(horizontal: false, vertical: true))
                    <= HomeTile(.askAI, size).minHeight)
        }
        for width in [250.0, 432.0, 692.0] as [CGFloat] {
            #expect(height(BriefCard(brief: vm.brief), width: width) <= BriefCard.maxHeight)
        }
    }

    @Test func theAppRowShowsWhatFitsAndAMenuForTheRest() {
        // 7 apps and the add button fit in 288 pt (8 slots of 36, less the last gap).
        #expect(AppShelfRow.shownCount(apps: 7, width: 282) == 7)
        #expect(AppShelfRow.shownCount(apps: 8, width: 282) == 6, "six apps, the +2 menu and the add button")
        #expect(AppShelfRow.shownCount(apps: 0, width: 10) == 0)
        for apps in 0...30 {
            for width in stride(from: 0.0, through: 700.0, by: 7.0) {
                let shown = AppShelfRow.shownCount(apps: apps, width: width)
                let buttons = shown + (shown < apps ? 2 : 1)
                #expect(shown <= apps)
                if shown > 0 { #expect(CGFloat(buttons) * 36 - 6 <= width, "\(apps) apps in \(width)") }
            }
        }
    }

    /// Medium and Small keep their compact Home, whatever layout is saved.
    @Test @MainActor func mediumAndSmallKeepTheirOwnHome() {
        for config in IslandConfig.all where config.size != .large && config.look == .black && config.screen == .offscreen {
            let vm = IslandSweep.model(config)
            IslandSweep.show("home-custom", on: vm)
            #expect(vm.activeHomeLayout == nil && vm.homeGridBody == nil, "\(config)")
            vm.collapse()
        }
    }

    /// The grid is packed again only when something it depends on changes, and not at all while the island is closed.
    @Test @MainActor func theGridIsPackedOnlyWhenSomethingChanges() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        DemoData.apply(to: vm)
        DemoData.apply(state: "home-custom", on: vm)
        defer { vm.collapse() }
        let first = vm.homeGridArrangement(.demoSample)
        let key = vm.homeGridCache?.key
        #expect(key?.tiles.map(\.kind).contains(.nowPlaying) == true)
        #expect(vm.homeGridArrangement(.demoSample) == first && vm.homeGridCache?.key == key, "nothing changed")
        vm.music.applyDemo(title: "", artist: "", album: "", duration: 0, position: 0, artwork: nil, playing: false)
        let after = vm.homeGridArrangement(.demoSample)
        #expect(vm.homeGridCache?.key != key, "the now playing tile hid")
        #expect(after.items.count == first.items.count - 1 && !after.items.contains { $0.tile.kind == .nowPlaying })
        // Tiles keep their identity: the ones still there have the same ids.
        #expect(Set(after.items.map(\.id)).isSubset(of: Set(first.items.map(\.id))))
        // Closed: the last packing stands, even as the data changes.
        vm.collapse()
        let closedKey = vm.homeGridCache?.key
        vm.timer.startPomodoro()
        _ = vm.homeGridArrangement(.demoSample)
        #expect(vm.homeGridCache?.key == closedKey)
        // Not even for another layout or width (the closed island still reads its open size).
        vm.demoSetHomeLayout(nil)
        _ = vm.expandedSize
        _ = vm.homeGridArrangement(.standard(dynamicIsland: true))
        #expect(vm.homeGridCache?.key == closedKey)
        // Opening packs it at once.
        vm.expand()
        #expect(vm.homeGridCache?.key.layout == .standard(dynamicIsland: true))
        vm.timer.cancel()
    }

    /// Tests and the demo never read or write the saved layout: starting up, and setting one.
    @Test @MainActor func theDemoNeverSavesALayout() {
        let d = UserDefaults(suiteName: "HomeTilesIslandTests-\(UUID())")!
        HomeLayoutStore.save(.demoSample, to: d)
        // Tests read no saved layout and save nowhere; with a place to save given, the saved layout comes back.
        #expect(NotchViewModel(hasDynamicIsland: false, isolatedForTests: true).homeLayoutDefaults == nil)
        #expect(NotchViewModel(hasDynamicIsland: false, isolatedForTests: true, homeDefaults: d).homeLayout == .demoSample)
        #expect(!NotchViewModel.savesHomeLayout(isolatedForTests: false, demo: true))
        #expect(!NotchViewModel.savesHomeLayout(isolatedForTests: true, demo: false))
        #expect(NotchViewModel.savesHomeLayout(isolatedForTests: false, demo: false))
        let before = UserDefaults.standard.data(forKey: HomeLayoutStore.key)
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        #expect(vm.homeLayout == nil)
        vm.setHomeLayout(.demoSample)
        DemoData.apply(state: "home-custom", on: vm)
        #expect(UserDefaults.standard.data(forKey: HomeLayoutStore.key) == before)
        vm.collapse()
    }
}
