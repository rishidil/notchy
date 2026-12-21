import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// A small deterministic random source, so the edit sweeps are the same on every run.
private struct BuilderRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

/// What every draft must be after any edit: a layout the island can draw.
private func expectDrawable(_ draft: HomeBuilderDraft, _ context: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let tiles = draft.layout.tiles
    #expect(HomeLayout.validated(tiles) == tiles, "the draft is already valid: \(context)", sourceLocation: sourceLocation)
    #expect(Set(tiles.map(\.identity)).count == tiles.count, "no tile twice: \(context)", sourceLocation: sourceLocation)
    #expect(tiles.count <= HomeLayout.maxTiles, sourceLocation: sourceLocation)
    #expect(tiles.allSatisfy { $0.kind.sizes.contains($0.size) }, "only supported sizes: \(context)", sourceLocation: sourceLocation)
    if let s = draft.selection { #expect(draft.index(of: s) != nil, "the selection is on the grid: \(context)", sourceLocation: sourceLocation) }
    for width in [432.0, 620.0] as [CGFloat] {
        let arranged = HomeGrid.arrange(tiles, width: width)
        for item in arranged.items {
            #expect(item.frame.minX >= -0.01 && item.frame.maxX <= width + 0.01, "inside the grid: \(context)", sourceLocation: sourceLocation)
        }
    }
    if !tiles.isEmpty {
        #expect(draft.layout.encoded().flatMap(HomeLayout.decode) == draft.layout, "saves and loads back: \(context)",
                sourceLocation: sourceLocation)
    }
}

@Suite("Home builder: the draft")
struct HomeBuilderDraftTests {
    /// Every kind at every size it supports: added, resized to each size, and back. The size picker offers exactly the
    /// tile's sizes, and each one it enables really applies.
    @Test func everyTileTakesEverySizeItSupports() {
        for island in [true, false] {
            for kind in HomeTileKind.allCases {
                var d = HomeBuilderDraft(saved: HomeLayout(tiles: []), dynamicIsland: island)
                // An empty saved layout means the standard one; start from a single tile instead.
                d.resetToDefault()
                for tile in d.layout.tiles { d.remove(tile.identity) }
                #expect(d.layout.isEmpty && !d.canSave, "an empty Home can't be saved")
                d.add(kind)
                let id = try! #require(d.selection)
                #expect(d.layout.tiles.count == 1 && d.layout.tiles[0].kind == kind)
                #expect(d.sizeChoices(id).map(\.size) == kind.sizes, "only the sizes \(kind) supports")
                for size in kind.sizes {
                    let current = d.selection!
                    #expect(d.sizeChoices(current).first { $0.size == size }?.enabled == true, "\(kind) \(size)")
                    d.resize(current, to: size)
                    #expect(d.selectedTile?.size == size && d.selectedTile?.kind == kind, "\(kind) at \(size)")
                    expectDrawable(d, "\(kind) at \(size)")
                }
                // A size the tile doesn't support changes nothing.
                for size in HomeTileSize.allCases where !kind.sizes.contains(size) {
                    let before = d.layout
                    d.resize(d.selection!, to: size)
                    #expect(d.layout == before, "\(kind) never becomes \(size)")
                }
            }
        }
    }

    /// Seeded random edit sequences (add, drop, move, resize, switch, hide when empty, remove, revert, reset, save) keep
    /// the draft a valid, packable layout that saves and loads back, after every single edit.
    @Test func randomEditsKeepTheLayoutValid() {
        var rng = BuilderRandom(state: 2026)
        for run in 0..<60 {
            let island = run.isMultiple(of: 2)
            var d = HomeBuilderDraft(saved: run.isMultiple(of: 3) ? .demoSample : nil, dynamicIsland: island)
            for step in 0..<80 {
                let ids = d.layout.tiles.map(\.identity)
                let id = ids.randomElement(using: &rng) ?? "none"
                let kind = HomeTileKind.allCases.randomElement(using: &rng)!
                let op = Int.random(in: 0..<12, using: &rng)
                switch op {
                case 0: d.add(kind, at: Int.random(in: -2...30, using: &rng))
                case 1: d.drop(.palette(kind), at: Bool.random(using: &rng) ? nil : Int.random(in: 0...30, using: &rng))
                case 2: d.drop(.tile(id), at: Int.random(in: -1...30, using: &rng))
                case 3: d.move(id, by: Bool.random(using: &rng) ? 1 : -1)
                case 4: d.resize(id, to: HomeTileSize.allCases.randomElement(using: &rng)!)
                case 5: d.setToggle(id, HomeQuickToggle.allCases.randomElement(using: &rng)!)
                case 6: d.setHidesWhenEmpty(id, Bool.random(using: &rng))
                case 7, 8: d.remove(id)
                case 9: d.selection = Bool.random(using: &rng) ? id : nil
                case 10: if Int.random(in: 0..<6, using: &rng) == 0 { Bool.random(using: &rng) ? d.revert() : d.resetToDefault() }
                default: if d.canSave { d.markSaved() }
                }
                expectDrawable(d, "run \(run) step \(step) op \(op)")
            }
        }
    }

    @Test func revertResetAndSave() {
        var d = HomeBuilderDraft(saved: nil, dynamicIsland: true)
        #expect(d.layout == .standard(dynamicIsland: true) && !d.hasChanges && !d.canReset && !d.canSave)
        #expect(d.layoutToSave == nil, "the standard layout is saved as nothing, so a better default still arrives")
        d.add(.weather)
        #expect(d.hasChanges && d.canSave && d.canReset)
        #expect(d.selectedTile?.kind == .weather, "a new tile is selected")
        d.revert()
        #expect(d.layout == .standard(dynamicIsland: true) && !d.hasChanges)
        #expect(d.selection == nil, "the reverted tile isn't selected any more")

        // From a saved custom layout: reset puts the standard layout in the draft, still to be saved.
        var c = HomeBuilderDraft(saved: .demoSample, dynamicIsland: false)
        #expect(c.layout == .demoSample && !c.hasChanges && c.canReset)
        c.resetToDefault()
        #expect(c.layout == .standard(dynamicIsland: false) && c.hasChanges && !c.canReset)
        #expect(c.layoutToSave == nil)
        c.markSaved()
        #expect(!c.hasChanges && c.saved == .standard(dynamicIsland: false))
        c.remove(HomeTile(.apps, .medium).identity)
        #expect(c.layoutToSave == c.layout && c.layout.tiles.count == HomeLayout.standard(dynamicIsland: false).tiles.count - 1)
    }

    /// Save → the store → load gives back exactly the draft, for the demo's layout and random drafts; the standard
    /// layout saves as nothing.
    @Test func savedDraftsLoadBack() {
        let defaults = UserDefaults(suiteName: "HomeBuilderTests-\(UUID())")!
        var rng = BuilderRandom(state: 9)
        for run in 0..<40 {
            var d = HomeBuilderDraft(saved: nil, dynamicIsland: run.isMultiple(of: 2))
            for _ in 0..<12 {
                let kind = HomeTileKind.allCases.randomElement(using: &rng)!
                if Bool.random(using: &rng) { d.add(kind) } else if let id = d.layout.tiles.randomElement(using: &rng)?.identity {
                    d.resize(id, to: HomeTileSize.allCases.randomElement(using: &rng)!)
                }
            }
            guard d.canSave else { continue }
            HomeLayoutStore.save(d.layoutToSave, to: defaults)
            let loaded = HomeLayoutStore.load(from: defaults)
            #expect(loaded == d.layoutToSave, "run \(run)")
            #expect((loaded ?? .standard(dynamicIsland: d.dynamicIsland)) == d.layout)
            d.markSaved()
            // Opening the builder again starts from what was saved, with nothing unsaved.
            let reopened = HomeBuilderDraft(saved: loaded, dynamicIsland: d.dynamicIsland)
            #expect(reopened.layout == d.layout && !reopened.hasChanges)
        }
    }

    /// Each kind is on Home once. Switches: the row first, then one Small tile per switch, then nothing more.
    @Test func thePaletteAddsEachTileOnce() {
        var d = HomeBuilderDraft(saved: HomeLayout(tiles: [HomeTile(.battery, .small)]), dynamicIsland: true)
        #expect(!d.canAdd(.battery), "already on Home")
        for kind in HomeTileKind.allCases where kind != .toggles && kind != .battery {
            #expect(d.canAdd(kind))
            d.add(kind)
            #expect(!d.canAdd(kind), "\(kind) once")
        }
        d.add(.toggles)
        #expect(d.layout.tiles.last == HomeTile(.toggles, .medium), "the switches row first")
        for t in HomeQuickToggle.allCases {
            #expect(d.canAdd(.toggles))
            d.add(.toggles)
            #expect(d.layout.tiles.last?.toggle == t)
        }
        #expect(!d.canAdd(.toggles), "every switch is on Home")
        expectDrawable(d, "every tile")
    }

    /// A Small switches tile can't become a second switches row, and only offers switches no other tile shows.
    @Test func switchesNeverClash() {
        var d = HomeBuilderDraft(saved: HomeLayout(tiles: [HomeTile(.toggles, .medium), HomeTile(.toggles, .small, toggle: .mute)]),
                                 dynamicIsland: false)
        let small = HomeTile(.toggles, .small, toggle: .mute).identity
        let choices = d.sizeChoices(small)
        #expect(choices.first { $0.size == .medium }?.enabled == false && choices.first { $0.size == .wide }?.enabled == false)
        #expect(d.toggleChoices(small) == HomeQuickToggle.allCases, "no other Small switch yet")
        d.selection = small
        d.setToggle(small, .darkMode)
        #expect(d.selectedTile?.toggle == .darkMode, "the selection follows the tile")
        // The row becomes a Small tile with the first switch that's free.
        d.resize(HomeTile(.toggles, .medium).identity, to: .small)
        #expect(d.layout.tiles.compactMap(\.toggle) == [.keepAwake, .darkMode])
        expectDrawable(d, "switches")
    }

    @Test func dropsAddAndMoveTiles() {
        var d = HomeBuilderDraft(saved: HomeLayout(tiles: [HomeTile(.weather, .small), HomeTile(.timer, .small), HomeTile(.battery, .small)]),
                                 dynamicIsland: true)
        let added = d.drop(.palette(.todos), at: 1)
        #expect(added)
        #expect(d.layout.tiles.map(\.kind) == [.weather, .todos, .timer, .battery])
        // A tile dropped on a later tile takes its place; on an earlier one, goes before it.
        let movedLater = d.drop(.tile("weather"), at: 3)
        #expect(movedLater)
        #expect(d.layout.tiles.map(\.kind) == [.todos, .timer, .weather, .battery])
        let movedEarlier = d.drop(.tile("battery"), at: 0)
        #expect(movedEarlier)
        #expect(d.layout.tiles.map(\.kind) == [.battery, .todos, .timer, .weather])
        let movedToEnd = d.drop(.tile("battery"), at: nil)
        #expect(movedToEnd, "dropped on the island: at the end")
        #expect(d.layout.tiles.last?.kind == .battery)
        let unknown = d.drop(.tile("nope"), at: 0), second = d.drop(.palette(.todos), at: 0)
        #expect(!unknown && !second, "unknown tiles and second copies change nothing")
        #expect(d.canMove("battery", by: -1) && !d.canMove("battery", by: 1))
    }

    /// Only the builder's own drags are read; anything else dropped on it (text from another app) is ignored.
    @Test func dragsAreReadStrictly() {
        for kind in HomeTileKind.allCases {
            #expect(HomeBuilderDrag(text: HomeBuilderDrag.palette(kind).text) == .palette(kind))
        }
        for tile in HomeLayout.demoSample.tiles {
            #expect(HomeBuilderDrag(text: HomeBuilderDrag.tile(tile.identity).text) == .tile(tile.identity))
        }
        for junk in ["", "weather", "notchy.home.palette:", "notchy.home.palette:rocket", "notchy.home.tile:",
                     "https://example.com", "notchy.home.tile:" + String(repeating: "a", count: 200)] {
            #expect(HomeBuilderDrag(text: junk) == nil, "\(junk.prefix(40))")
        }
    }

    /// A layout saved elsewhere reaches an untouched draft, and never overwrites unsaved edits.
    @Test func outsideChangesRespectUnsavedEdits() {
        var d = HomeBuilderDraft(saved: nil, dynamicIsland: true)
        d.savedLayoutChanged(.demoSample)
        #expect(d.layout == .demoSample && !d.hasChanges)
        d.remove("weather")
        let edited = d.layout
        d.savedLayoutChanged(nil)
        #expect(d.layout == edited && d.hasChanges && d.saved == .standard(dynamicIsland: true))
    }

    /// The demo's editing state: real, valid edits with a tile selected, ready to save (never saved in the demo).
    @Test func theDemoDraftIsValid() {
        for island in [true, false] {
            let d = HomeBuilderDraft.demoEditing(dynamicIsland: island)
            #expect(d.hasChanges && d.canSave && d.selectedTile?.kind == .weather)
            expectDrawable(d, "demo")
        }
    }
}

@Suite("Home builder: Settings and the island", .serialized)
struct HomeBuilderIslandTests {
    /// Home's Edit button opens Settings → Home (and closes the island).
    @Test @MainActor func theEditButtonOpensSettingsHome() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        DemoData.apply(to: vm)
        DemoData.apply(state: "home-custom", on: vm)
        #expect(vm.isExpanded && vm.showsHomeEditButton)
        vm.openHomeBuilder()
        #expect(vm.lastOpenedSettingsPage == .home && !vm.isExpanded)
        #expect(SettingsPage.allCases.contains(.home) && SettingsPage.home.title == "Home")
    }

    /// The Edit row shows under the grid at Large (not under the morning brief, which needs the room), never at
    /// Medium and Small, and Home's height includes it.
    @Test @MainActor func theEditRowIsPartOfHomesHeight() {
        for config in IslandConfig.all where config.look == .black && config.screen == .offscreen {
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            IslandSweep.show("home-custom", on: vm)
            let pad = MinimalLayout.contentPadding(config.size)
            if config.size == .large {
                #expect(vm.showsHomeEditButton, "\(config)")
                let shown = vm.homeGridVisibleHeight(vm.homeGridArrangement(vm.activeHomeLayout!))
                #expect(vm.homeGridBody == shown + NotchViewModel.homeEditRowHeight + NotchViewModel.homeEditRowGap + pad.top + pad.bottom)
                IslandSweep.show("brief", on: vm)
                #expect(vm.brief.isVisible && !vm.showsHomeEditButton && vm.homeEditSpace == 0, "\(config)")
            } else {
                #expect(!vm.showsHomeEditButton, "\(config)")
            }
        }
    }

    /// The Edit button fits its row: the pill is drawn offscreen and measured.
    @Test @MainActor func theEditButtonFitsItsRow() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let view = HomeEditRow().environmentObject(vm).frame(width: 300).fixedSize(horizontal: false, vertical: true)
        #expect(NSHostingView(rootView: view).fittingSize.height == NotchViewModel.homeEditRowHeight)
        let pill = PillButton(title: "Edit", symbol: "square.grid.2x2") {}.fixedSize()
        #expect(NSHostingView(rootView: pill).fittingSize.height <= NotchViewModel.homeEditRowHeight)
    }

    /// Settings → Home is wide enough to show the island at its real size on every screen kind (the rest of Settings
    /// keeps its width), and its preview is as wide as the island's own grid at Large.
    @Test @MainActor func thePreviewIsTrueSize() {
        for config in IslandConfig.all where config.look == .black && config.screen == .offscreen {
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            let large = IslandSweep.model(IslandConfig(size: .large, dynamicIsland: config.dynamicIsland, look: .black, screen: .offscreen))
            defer { large.collapse() }
            if config.size == .large { #expect(vm.largeHomeGridWidth == vm.homeGridWidth) }
            #expect(vm.largeHomeGridWidth == large.homeGridWidth, "the Large grid's width at every size: \(config)")
            let width = SettingsView.width(for: .home, vm: vm)
            let content = width - SettingsView.sidebarWidth - 1 - 2 * SettingsView.pagePadding
            #expect(content >= vm.largeHomeGridWidth + 2 * MinimalLayout.contentPadding(.large).horizontal, "\(config)")
            // Wider than the other pages, the window stays on its screen when it grows.
            let screen = CGRect(x: 0, y: 0, width: 1512, height: 950)
            for x in stride(from: 0.0, through: 1400.0, by: 100.0) {
                let kept = SettingsView.keptOnScreen(CGRect(x: x, y: 100, width: width, height: 612), visible: screen)
                #expect(kept.maxX <= screen.maxX + 0.01 && kept.minX >= 0 && kept.width == width)
            }
            for page in SettingsPage.allCases where page != .home {
                #expect(SettingsView.width(for: page, vm: vm) == SettingsView.baseWidth)
            }
        }
    }

    /// The builder page draws offscreen with the demo's sample data (as it opens and while editing), within the
    /// Settings window's width.
    @Test @MainActor func theBuilderPageDraws() {
        for island in [true, false] {
            let vm = NotchViewModel(hasDynamicIsland: island, isolatedForTests: true)
            DemoData.apply(to: vm)
            for editing in [false, true] {
                let width = SettingsView.width(for: .home, vm: vm)
                let view = SettingsView(welcome: false, initialPage: .home, homeDemoEditing: editing) {}.environmentObject(vm)
                let host = NSHostingView(rootView: view)
                host.frame = NSRect(x: 0, y: 0, width: width, height: SettingsView.height)
                host.layoutSubtreeIfNeeded()
                #expect(host.fittingSize.width <= width + 0.5, "island \(island), editing \(editing)")
            }
        }
    }

    /// The demo never saves: its builder states open nothing in tests and leave the saved layout alone, and saving
    /// from the builder in tests or the demo only changes what's showing.
    @Test @MainActor func theBuilderNeverSavesInTheDemo() {
        let before = UserDefaults.standard.data(forKey: HomeLayoutStore.key)
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        DemoData.apply(to: vm)
        for state in ["settings-home", "settings-home-editing"] {
            DemoData.apply(state: state, on: vm)
            #expect(!vm.isExpanded, "\(state) closes the island")
        }
        let d = HomeBuilderDraft.demoEditing(dynamicIsland: true)
        vm.setHomeLayout(d.layoutToSave)
        #expect(vm.homeLayout == d.layout, "Home shows the saved draft")
        #expect(UserDefaults.standard.data(forKey: HomeLayoutStore.key) == before, "nothing written")
        vm.collapse()
    }
}
