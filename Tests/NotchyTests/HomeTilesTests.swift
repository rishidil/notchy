import CoreGraphics
import Foundation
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

    /// Frames follow the cells: inside the grid's width and height, apart by the spacing, never overlapping.
    @Test func framesStayInsideTheGridAtEveryWidth() {
        for width in [432.0, 592.0, 692.0] as [CGFloat] {
            for sizes in Self.layouts.prefix(60) {
                let tiles = sizes.map { size in HomeTile(HomeTileKind.allCases.first { $0.sizes.contains(size) }!, size) }
                let arranged = HomeGrid.arrange(tiles, width: width)
                let grid = CGRect(x: 0, y: 0, width: width, height: arranged.height)
                for (i, a) in arranged.items.enumerated() {
                    #expect(grid.insetBy(dx: -0.01, dy: -0.01).contains(a.frame), "\(a.frame) outside \(grid)")
                    #expect(a.frame.height >= HomeGrid.cellHeight && a.frame.width > 0)
                    for b in arranged.items.dropFirst(i + 1) { #expect(!a.frame.insetBy(dx: 0.5, dy: 0.5).intersects(b.frame)) }
                }
            }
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
        #expect(HomeGrid.height(rows: 0) == 0)
        #expect(HomeGrid.height(rows: 2) == 2 * HomeGrid.cellHeight + HomeGrid.spacing)
    }

    /// The default layouts are today's Home, tile for tile, in its reading order.
    @Test func theDefaultLayoutIsTodaysHome() {
        #expect(HomeLayout.standard(dynamicIsland: true).tiles.map(\.kind) == [.nextEvent, .toggles, .askAI, .volume, .brightness, .apps])
        #expect(HomeLayout.standard(dynamicIsland: false).tiles.map(\.kind)
                == [.nowPlaying, .nextEvent, .toggles, .volume, .brightness, .apps, .askAI])
        // Today's Home always shows the next event row and (without an island) the now playing card, even when empty.
        #expect(HomeLayout.standard(dynamicIsland: false).tiles.filter { [.nowPlaying, .nextEvent].contains($0.kind) }
            .allSatisfy { !$0.hidesWhenEmpty })
        for island in [true, false] {
            let layout = HomeLayout.standard(dynamicIsland: island)
            #expect(HomeLayout(tiles: layout.tiles) == layout, "valid as it is")
            #expect(layout.tiles.allSatisfy { $0.toggle == nil }, "the switches tile holds all the switches")
        }
    }

    @Test func everyTileDeclaresSizesItCanUse() {
        for kind in HomeTileKind.allCases {
            #expect(!kind.sizes.isEmpty)
            #expect(Set(kind.sizes).count == kind.sizes.count)
            // XL tall only where a tile needs it.
            if kind.sizes.contains(.tallWide) { #expect(kind == .agents) }
        }
    }

    @Test func savedLayoutsRoundTrip() throws {
        for layout in [HomeLayout.demoSample, .standard(dynamicIsland: true), .standard(dynamicIsland: false)] {
            let data = try #require(layout.encoded())
            #expect(HomeLayout.decode(data) == layout)
        }
        let d = UserDefaults(suiteName: "HomeTilesTests-\(UUID())")!
        #expect(HomeLayoutStore.load(from: d) == nil, "nothing saved: the classic Home")
        HomeLayoutStore.save(.demoSample, to: d)
        #expect(HomeLayoutStore.load(from: d) == .demoSample)
        HomeLayoutStore.save(nil, to: d)
        #expect(d.data(forKey: HomeLayoutStore.key) == nil)
    }

    /// Bad saved data never crashes: unknown tiles and sizes are dropped, and unreadable data is the classic Home.
    @Test func validationDropsBadData() {
        func decode(_ json: String) -> HomeLayout? { HomeLayout.decode(Data(json.utf8)) }
        #expect(decode("") == nil)
        #expect(decode("not json") == nil)
        #expect(decode("[]") == nil)
        #expect(decode(#"{"tiles":[{"kind":"weather","size":"small"}]}"#) == nil, "no version")
        #expect(decode(#"{"version":0,"tiles":[{"kind":"weather","size":"small"}]}"#) == nil)
        #expect(decode(#"{"version":1,"tiles":[]}"#) == nil, "nothing to show")
        #expect(decode(#"{"version":1,"tiles":[{"kind":"rocket","size":"small"}]}"#) == nil)
        let mixed = decode("""
        {"version":7,"future":true,"tiles":[
          {"kind":"weather","size":"small","hidesWhenEmpty":false},
          {"kind":"aiCatchUp","size":"tallWide"},
          {"kind":"weather","size":"medium"},
          {"kind":"battery","size":"huge"},
          {"kind":"todos","size":"small"},
          {"kind":"toggles","size":"small","toggle":"mute"},
          {"kind":"toggles","size":"small","toggle":"selfDestruct"},
          {"kind":"toggles","size":"wide","toggle":"mute"},
          {"size":"small"}, {"kind":"apps"}, 42
        ]}
        """)
        // 42 isn't a tile at all: the whole list is unreadable, so this is the classic Home.
        #expect(mixed == nil)
        let ok = decode("""
        {"version":7,"tiles":[
          {"kind":"weather","size":"small","hidesWhenEmpty":false},
          {"kind":"aiCatchUp","size":"tallWide"},
          {"kind":"weather","size":"medium"},
          {"kind":"battery","size":"huge"},
          {"kind":"todos","size":"small"},
          {"kind":"toggles","size":"small","toggle":"mute"},
          {"kind":"toggles","size":"small","toggle":"selfDestruct"},
          {"kind":"toggles","size":"wide","toggle":"mute"},
          {"size":"small"}, {"kind":"apps"}
        ]}
        """)
        #expect(ok?.tiles == [
            HomeTile(.weather, .small, hidesWhenEmpty: false),
            HomeTile(.toggles, .small, toggle: .mute),
            HomeTile(.toggles, .small, toggle: .keepAwake), // an unknown switch falls back to Keep Awake
            HomeTile(.toggles, .wide), // only a Small tile holds a single switch
        ])
        // Far too many tiles: only the first `maxTiles` are kept.
        let many = "{\"version\":1,\"tiles\":[" + Array(repeating: #"{"kind":"toggles","size":"small"}"#, count: 500).joined(separator: ",") + "]}"
        #expect(decode(many)?.tiles.count == HomeLayout.maxTiles)
        #expect(HomeLayout.decode(Data(count: 100_000)) == nil, "oversized data isn't read")
    }

    @Test func editingIsPureAndNeverBreaksALayout() {
        var layout = HomeLayout(tiles: [])
        layout = layout.adding(.weather)
        #expect(layout.tiles == [HomeTile(.weather, .small)])
        #expect(layout.adding(.weather) == layout, "one weather tile")
        layout = layout.adding(.nowPlaying, size: .tallWide) // unsupported size: its smallest
        #expect(layout.tiles.last == HomeTile(.nowPlaying, .medium))
        layout = layout.adding(.toggles, toggle: .mute).adding(.toggles, toggle: .darkMode)
        #expect(layout.tiles.count == 4)
        layout = layout.moving(from: 3, to: 0)
        #expect(layout.tiles.first == HomeTile(.toggles, .small, toggle: .darkMode))
        #expect(layout.moving(from: 99, to: 0) == layout)
        #expect(layout.moving(from: 0, to: 99).tiles.last == layout.tiles.first)
        #expect(layout.resizing(at: 1, to: .large) == layout, "weather can't be Large")
        #expect(layout.resizing(at: 1, to: .medium).tiles[1].size == .medium)
        #expect(layout.resizing(at: 0, to: .wide).tiles[0] == HomeTile(.toggles, .wide), "a wide switches tile holds them all")
        #expect(layout.removing(at: -1) == layout && layout.removing(at: 4) == layout)
        #expect(layout.removing(at: 0).tiles.count == 3)
        #expect(layout.settingHidesWhenEmpty(at: 2, false).tiles[2].hidesWhenEmpty == false)
        #expect(layout.settingHidesWhenEmpty(at: 9, false) == layout)
        var full = HomeLayout(tiles: [])
        for _ in 0..<40 { full = full.adding(.toggles) }
        #expect(full.tiles.count == HomeLayout.maxTiles)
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
        #expect(HomeGrid.arrange(shown, width: 600).height == HomeGrid.cellHeight, "the island shrinks to one row")
    }
}

@Suite("Home tiles on the island", .serialized)
struct HomeTilesIslandTests {
    /// A saved layout's island is exactly as tall as its packed rows (plus the band, tab row and padding), on every
    /// screen kind, and still fits the window it's drawn in.
    @Test @MainActor func theIslandFollowsThePackedRows() {
        for config in IslandConfig.all where config.size == .large && config.look == .black {
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            IslandSweep.show("home-custom", on: vm)
            #expect(vm.homeLayout == HomeLayout.demoSample)
            let arranged = vm.homeGridArrangement(.demoSample)
            #expect(!arranged.items.isEmpty)
            let pad = MinimalLayout.contentPadding(.large)
            let grid = min(arranged.height, vm.homeGridMaxHeight)
            #expect(vm.customHomeGridBody == grid + pad.top + pad.bottom, "\(config)")
            if config.dynamicIsland {
                let row = vm.tabsInOwnRow ? NotchViewModel.islandTabRowHeight : 0
                #expect(vm.shapeSize.height == min(vm.bandHeight + row + grid + pad.top + pad.bottom,
                                                   NotchViewModel.islandCanvasHeight - vm.panelOffsetY - 24), "\(config)")
            } else {
                #expect(vm.expandedSize.height + NotchSizing.shadowRoom <= vm.canvasHeight + 0.5, "\(config)")
            }
            // Every tile's frame is inside the grid's width.
            for item in arranged.items { #expect(item.frame.maxX <= vm.homeGridWidth + 0.01) }
            // Back to the classic Home: the saved layout is the demo's alone and never saved.
            IslandSweep.show("home", on: vm)
            #expect(vm.homeLayout == nil && vm.customHomeGridBody == nil)
        }
    }

    /// Medium and Small keep their compact Home, whatever layout is saved.
    @Test @MainActor func mediumAndSmallKeepTheirOwnHome() {
        for config in IslandConfig.all where config.size != .large && config.look == .black && config.screen == .offscreen {
            let vm = IslandSweep.model(config)
            IslandSweep.show("home-custom", on: vm)
            #expect(vm.activeHomeLayout == nil && vm.customHomeGridBody == nil, "\(config)")
            vm.collapse()
        }
    }

    /// The packed grid is worked out once per change, not on every redraw.
    @Test @MainActor func theGridIsPackedOnlyWhenSomethingChanges() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        DemoData.apply(to: vm)
        vm.demoSetHomeLayout(.demoSample)
        let first = vm.homeGridArrangement(.demoSample)
        let key = vm.homeGridCache?.key
        #expect(vm.homeGridArrangement(.demoSample) == first && vm.homeGridCache?.key == key)
        vm.timer.cancel() // the timer tile hides when no timer is set
        _ = vm.homeGridArrangement(.demoSample)
        #expect(vm.homeGridCache?.key != nil)
    }

    /// The test fixture and the demo never read or write the saved layout.
    @Test @MainActor func theDemoNeverSavesALayout() {
        let before = UserDefaults.standard.data(forKey: HomeLayoutStore.key)
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        #expect(vm.homeLayout == nil)
        DemoData.apply(state: "home-custom", on: vm)
        #expect(UserDefaults.standard.data(forKey: HomeLayoutStore.key) == before)
        vm.collapse()
    }
}
