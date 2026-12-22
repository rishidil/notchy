import AppKit
import Combine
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
        d.add(.todos)
        #expect(d.hasChanges && d.canSave && d.canReset)
        #expect(d.selectedTile?.kind == .todos, "a new tile is selected")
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

    /// Each kind is on Home once. Switches: the row first (every switch), then a Small tile only for a switch the row
    /// doesn't hold (each switch is in one place).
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
        #expect(d.layout.tiles.last?.shownToggles == [.keepAwake, .mute, .darkMode], "it holds three at Medium")
        // Then a Small tile per switch: first the ones the row doesn't hold, then the ones it lets go.
        for t in [HomeQuickToggle.screenshot, .sleepDisplay] {
            #expect(d.canAdd(.toggles))
            d.add(.toggles)
            #expect(d.layout.tiles.last?.toggle == t, "a switch the row doesn't hold")
        }
        #expect(!d.canAdd(.toggles), "the row holds the rest")
        for t in [HomeQuickToggle.mute, .darkMode] {
            d.removeSwitch(t)
            #expect(d.canAdd(.toggles))
            d.add(.toggles)
            #expect(d.layout.tiles.last?.toggle == t, "the switch the row let go")
        }
        #expect(!d.canAdd(.toggles), "every switch is on Home")
        expectDrawable(d, "every tile")
    }

    /// A Small switches tile can't become a second switches row, and only offers switches no other tile shows.
    @Test func switchesNeverClash() {
        var d = HomeBuilderDraft(saved: HomeLayout(tiles: [HomeTile(.toggles, .medium, switches: [.darkMode, .keepAwake]),
                                                           HomeTile(.toggles, .small, toggle: .mute)]),
                                 dynamicIsland: false)
        let small = HomeTile(.toggles, .small, toggle: .mute).identity
        let choices = d.sizeChoices(small)
        #expect(choices.first { $0.size == .medium }?.enabled == false && choices.first { $0.size == .wide }?.enabled == false)
        #expect(d.toggleChoices(small) == [.mute, .screenshot, .sleepDisplay], "not the row's switches")
        d.selection = small
        d.setToggle(small, .screenshot)
        #expect(d.selectedTile?.toggle == .screenshot, "the selection follows the tile")
        d.setToggle(d.selection!, .darkMode)
        #expect(d.selectedTile?.toggle == .screenshot, "a switch in the row can't be picked")
        // The row becomes a Small tile with its first switch.
        d.resize(HomeTile(.toggles, .medium).identity, to: .small)
        #expect(d.layout.tiles.compactMap(\.toggle) == [.darkMode, .screenshot])
        expectDrawable(d, "switches")
    }

    @Test func dropsAddAndMoveTiles() {
        var d = HomeBuilderDraft(saved: HomeLayout(tiles: [HomeTile(.weather, .small), HomeTile(.timer, .small), HomeTile(.battery, .small)]),
                                 dynamicIsland: true)
        let added = d.drop(.palette(.todos), at: 1)
        #expect(added)
        #expect(d.layout.tiles.map(\.kind) == [.weather, .todos, .timer, .battery])
        // A tile dropped on another tile takes that tile's place (later or earlier).
        let movedLater = d.drop(.tile("weather"), at: 3)
        #expect(movedLater)
        #expect(d.layout.tiles.map(\.kind) == [.todos, .timer, .battery, .weather])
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

    /// Dragging a tile onto the very next tile used to do nothing (and onto any later tile landed one short). Every
    /// drop of one tile on another puts the dragged tile exactly where the target was.
    @Test func droppingOnTheNextTileSwapsThem() {
        let tiles = [HomeTile(.weather, .small), HomeTile(.timer, .small), HomeTile(.battery, .small), HomeTile(.askAI, .small)]
        var swap = HomeBuilderDraft(saved: HomeLayout(tiles: tiles), dynamicIsland: false)
        let swapped = swap.drop(.tile("weather"), at: 1)
        #expect(swapped, "dropping on the next tile changes something")
        #expect(swap.layout.tiles.map(\.kind) == [.timer, .weather, .battery, .askAI])
        for from in tiles.indices {
            for target in tiles.indices where target != from {
                var d = HomeBuilderDraft(saved: HomeLayout(tiles: tiles), dynamicIsland: false)
                let moved = d.drop(.tile(tiles[from].identity), at: target)
                #expect(moved, "\(from) → \(target)")
                #expect(d.index(of: tiles[from].identity) == target, "\(from) → \(target) lands on the target's place")
            }
        }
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
            #expect(d.hasChanges && d.canSave && d.selectedTile?.kind == .todos)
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

    /// Switching Settings pages (or closing and opening Settings) used to throw away unsaved Home edits: the draft
    /// lived in the page. It lives in a store above the page now, so Home → Tabs → Home finds the edits still there.
    @Test @MainActor func switchingSettingsPagesKeepsTheHomeDraft() async {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        let store = HomeBuilderStore()
        let view = SettingsView(welcome: false, initialPage: .home, homeBuilder: store) {}.environmentObject(vm)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsView.width(for: .home, vm: vm), height: SettingsView.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        #expect(await waitUntil { store.draft != nil }, "the Home page starts a draft")
        store.draft?.add(.todos)
        let edited = store.draft
        #expect(edited?.hasChanges == true)
        #expect(await waitUntil { store.isShown })
        for page in [SettingsPage.tabs, .about, .home] {
            NotificationCenter.default.post(name: .showSettingsPage, object: page)
            host.layoutSubtreeIfNeeded()
            #expect(await waitUntil { host.layoutSubtreeIfNeeded(); return store.isShown == (page == .home) },
                    "Settings shows \(page)")
        }
        #expect(store.draft == edited, "unsaved edits survive switching pages")
        #expect(store.draft?.hasChanges == true)
        // Settings closed and opened again: a new window on the same store keeps them too.
        let again = NSHostingView(rootView: SettingsView(welcome: false, initialPage: .home, homeBuilder: store) {}.environmentObject(vm))
        window.contentView = again
        again.layoutSubtreeIfNeeded()
        #expect(await waitUntil { again.layoutSubtreeIfNeeded(); return store.isShown })
        #expect(store.draft == edited)
    }

    /// The loop behind the Settings → Home freeze, at the store: a fresh shelf subscription replays the current apps, and
    /// writing them into the draft, unchanged, published the store, which redrew the page, which subscribed again. The
    /// store now publishes only real changes, however often the same apps arrive.
    @Test @MainActor func theSameShelfAppsArrivingAgainDontRedrawThePage() {
        let store = HomeBuilderStore()
        store.draft = HomeBuilderDraft(saved: nil, dynamicIsland: true, weather: true, apps: ["com.apple.Safari", "com.apple.mail"])
        store.pageShown(true)
        defer { store.pageShown(false) }
        let shelf = PassthroughSubject<[String], Never>()
        store.watchShelf(shelf.eraseToAnyPublisher())
        var changes = 0
        let sub = store.objectWillChange.sink { changes += 1 }
        defer { sub.cancel() }
        for _ in 0..<50 { shelf.send(["com.apple.Safari", "com.apple.mail"]) }
        store.updateDraft { _ in }
        store.updateDraft { $0.savedLayoutChanged(nil, dynamicIsland: true, weather: true) }
        #expect(changes == 0, "unchanged apps and layouts published \(changes) times")
        shelf.send(["com.apple.Safari", "com.apple.mail", "com.apple.Notes"])
        #expect(changes == 1, "a real change publishes once")
        #expect(store.draft?.savedApps.contains("com.apple.Notes") == true)
        store.pageShown(false)
        shelf.send(["com.apple.Safari"])
        #expect(changes == 1, "a closed page stops following the shelf")
    }

    /// Settings → Home froze the whole app (100% CPU, no clicks or menus): the page re-subscribed to the app shelf on
    /// every redraw, the fresh subscription replayed the current apps, and writing them into the draft (even unchanged)
    /// published the store, which redrew the page again, forever. An open page with nothing changing stays quiet.
    @Test @MainActor func theHomePageSitsStillWhenNothingChanges() async {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        let store = HomeBuilderStore()
        let host = NSHostingView(rootView: SettingsView(welcome: false, initialPage: .home, homeBuilder: store) {}.environmentObject(vm))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsView.width(for: .home, vm: vm), height: SettingsView.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        #expect(await waitUntil { host.layoutSubtreeIfNeeded(); return store.isShown && store.draft != nil })
        await drainMainQueue(after: 0.2) // let the page settle
        var changes = 0
        let sub = store.objectWillChange.sink { changes += 1 }
        defer { sub.cancel() }
        for _ in 0..<20 {
            host.layoutSubtreeIfNeeded()
            await drainMainQueue(after: 0.02)
        }
        #expect(changes == 0, "the open Home page published \(changes) times with nothing changing")
        // The same while the rest of Notchy keeps updating (an agent at work, music): those redraw Settings too.
        changes = 0
        for _ in 0..<20 {
            vm.objectWillChange.send()
            host.layoutSubtreeIfNeeded()
            await drainMainQueue(after: 0.01)
        }
        #expect(changes == 0, "other updates set off \(changes) Home page updates")
    }

    /// The preview drew the whole layout at full height, though Home scrolls past `homeGridMaxHeight` (on a notch Mac,
    /// lower since the Edit row came). It marks that height with "Home scrolls below here", only when the layout is taller.
    @Test @MainActor func thePreviewMarksWhereHomeScrolls() {
        let tallest = HomeLayout(tiles: HomeTileKind.allCases.map { HomeTile($0, $0.sizes.last!, hidesWhenEmpty: false) })
        for config in IslandConfig.all where config.look == .black && config.screen == .offscreen {
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            let large = IslandSweep.model(IslandConfig(size: .large, dynamicIsland: config.dynamicIsland, look: .black, screen: .offscreen))
            defer { large.collapse() }
            IslandSweep.show("home-custom", on: large)
            large.brief.dismiss()
            #expect(large.showsHomeEditButton)
            #expect(vm.largeHomeGridMaxHeight == large.homeGridMaxHeight, "the line sits where Large Home scrolls: \(config)")
            let tall = HomeGrid.arrange(tallest.tiles, width: vm.largeHomeGridWidth).height
            #expect(tall > vm.largeHomeGridMaxHeight, "\(config)")
            #expect(HomeBuilderPage.scrollLineY(arrangedHeight: tall, maxHeight: vm.largeHomeGridMaxHeight) == large.homeGridMaxHeight)
            for layout in [HomeLayout.standard(dynamicIsland: config.dynamicIsland), .demoSample] {
                let h = HomeGrid.arrange(layout.tiles, width: vm.largeHomeGridWidth).height
                #expect(HomeBuilderPage.scrollLineY(arrangedHeight: h, maxHeight: vm.largeHomeGridMaxHeight) == nil,
                        "no line when the whole layout shows: \(config)")
            }
        }
    }

    /// Leaving Settings → Home shrank the window but left it where it had been shifted to fit the wider page. It goes
    /// back to where it was, and a window that never had to move doesn't move.
    @Test func theSettingsWindowGoesBackAfterHome() {
        let screen = CGRect(x: 0, y: 25, width: 1512, height: 920)
        let base = SettingsView.baseWidth, wide: CGFloat = 1000
        for x in stride(from: 0.0, through: screen.maxX - base, by: 37.0) {
            let start = CGRect(x: x, y: 100, width: base, height: 612)
            // Grows to the right (AppKit keeps the origin), then settles.
            var grown = start; grown.size.width = wide
            let shifted = SettingsView.settledFrame(grown, visible: screen, remembered: nil)
            #expect(shifted.frame.maxX <= screen.maxX && shifted.frame.width == wide)
            #expect(shifted.remembered == (grown.maxX > screen.maxX ? start.origin : nil), "x \(x)")
            // Shrinks back (origin kept), then settles: where it started.
            var shrunk = shifted.frame; shrunk.size.width = base
            let back = SettingsView.settledFrame(shrunk, visible: screen, remembered: shifted.remembered)
            #expect(back.frame == start, "x \(x)")
            #expect(back.remembered == nil)
        }
        // A smaller step back (Home's width changing) moves only as far as fits, and keeps the rest to come.
        let partial = SettingsView.settledFrame(CGRect(x: 512, y: 100, width: 900, height: 612), visible: screen,
                                                remembered: CGPoint(x: 700, y: 100))
        #expect(partial.frame.origin.x == screen.maxX - 900 && partial.remembered == CGPoint(x: 700, y: 100))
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

    /// A kept draft remembered the display it started on: after a Dynamic Island Mac moved to a regular display, Reset
    /// and Save used the old display's standard layout, so Save could forget a custom layout while the preview said
    /// "Saved". The draft follows the display Home is on now.
    @Test func theHomeDraftFollowsADisplayChange() {
        var draft = HomeBuilderDraft(saved: nil, dynamicIsland: true)
        draft.savedLayoutChanged(nil, dynamicIsland: false)
        #expect(draft.dynamicIsland == false)
        #expect(draft.standard == .standard(dynamicIsland: false))
        #expect(!draft.hasChanges, "with nothing saved, the draft is the new display's standard layout")
        draft.resetToDefault()
        #expect(draft.layout == .standard(dynamicIsland: false))
        #expect(draft.layoutToSave == nil)
        // Unsaved edits stay through a display change.
        draft.add(.todos)
        let edited = draft.layout
        draft.savedLayoutChanged(nil, dynamicIsland: true)
        #expect(draft.layout == edited && draft.hasChanges)
    }

    /// Closing the demo's Settings window marked onboarding done, so the next real launch skipped onboarding.
    @Test func closingDemoSettingsLeavesOnboardingAlone() {
        #expect(!SettingsWindowController.closingCompletesOnboarding(demo: true))
        #expect(SettingsWindowController.closingCompletesOnboarding(demo: false))
    }

    /// Only a sideways move counted as the person moving Settings, so after dragging it straight down, leaving Home
    /// still moved it back to the remembered spot. Any move that isn't Notchy's own shift now counts.
    @Test func movingSettingsStraightDownKeepsItWhereItIs() {
        let shifted = CGPoint(x: 100, y: 300)
        #expect(!SettingsWindowController.personMoved(shifted, shiftedTo: shifted))
        #expect(SettingsWindowController.personMoved(CGPoint(x: 100, y: 200), shiftedTo: shifted))
        #expect(SettingsWindowController.personMoved(CGPoint(x: 140, y: 300), shiftedTo: shifted))
    }
}

/// Settings → Home's Save, end to end: the builder's store, the real view model, the saved settings and the layout the
/// open island packs. The person's report: "when I press Save the changes don't reflect, or if they do it's messed up".
/// The island did follow the saved layout, but the preview drew every tile with sample data, while the notch leaves out
/// tiles with nothing to show (and packs the rest up), and a Weather, Agents or Sports tile with its tab off never got
/// anything to show at all.
@Suite("Home builder: Save reaches the notch", .serialized)
struct HomeBuilderSaveTests {
    /// A scratch settings store for one test, removed afterwards.
    private static func scratchDefaults() -> (UserDefaults, String) {
        let name = "notchy.tests.home-save.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @MainActor private static func openHome(_ vm: NotchViewModel) {
        if !vm.isExpanded { vm.expand(allowBrief: false) }
        vm.tab = .home
        IslandSweep.measure(vm)
    }

    /// What the island packs on Home right now (what `HomeGridView` draws).
    @MainActor private static func island(_ vm: NotchViewModel) -> [HomeGridItem] {
        vm.homeGridArrangement(vm.activeHomeLayout!).items
    }

    /// What Settings → Home's preview draws for `draft` on this Mac right now.
    @MainActor private static func preview(_ draft: HomeBuilderDraft, _ vm: NotchViewModel) -> [HomeGridItem] {
        draft.previewArrangement(vm.homeTilesNow, width: vm.largeHomeGridWidth).items
    }

    @Test @MainActor func theNotchShowsWhatThePreviewShowedAfterSave() {
        for island in [true, false] {
            let (defaults, name) = Self.scratchDefaults()
            defer { UserDefaults().removePersistentDomain(forName: name) }
            let vm = NotchViewModel(hasDynamicIsland: island, isolatedForTests: true, homeDefaults: defaults)
            DemoData.apply(to: vm)
            vm.calendar.applyDemo([]) // a free day: a Medium calendar has nothing to show (a Small one still would)
            defer { vm.timer.cancel(); vm.collapse() }
            Self.openHome(vm)

            // The person's edits in Settings → Home (the standard layout, plus now playing and to-dos).
            let store = HomeBuilderStore()
            store.draft = HomeBuilderDraft(saved: vm.homeLayout, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather)
            store.draft?.add(.nowPlaying, at: 4)
            store.draft?.add(.todos)
            let draft = store.draft!
            #expect(draft.hiddenTiles(vm.homeTilesNow).map(\.tile.kind) == [.nextEvent], "the preview says the calendar is hidden")
            #expect(draft.hiddenTiles(vm.homeTilesNow).first?.reason == "No more events today")
            let shown = Self.preview(draft, vm)
            #expect(!shown.contains { $0.tile.kind == .nextEvent }, "the preview leaves it out, as the notch does: \(island)")

            // Save while the island is open: the notch springs to exactly what the preview showed.
            store.save(liveApps: vm.shelf.apps.map(\.id), saveLayout: vm.setHomeLayout, saveApps: vm.setHomeApps)
            #expect(store.draft?.hasChanges == false, "Saved")
            #expect(Self.island(vm) == shown, "the open island matches the preview: \(island)")
            #expect(HomeLayoutStore.load(from: defaults) == draft.layout, "the layout is saved")

            // An event is under way (today at any time of day): the calendar shows on both, in the same place.
            let now = Date()
            vm.calendar.applyDemo([.init(id: "on", title: "Review", start: now.addingTimeInterval(-60), end: now.addingTimeInterval(3600),
                                         isAllDay: false, color: .systemBlue, location: nil, meetingURL: nil)])
            #expect(Self.island(vm).contains { $0.tile.kind == .nextEvent })
            #expect(Self.island(vm) == Self.preview(store.draft!, vm), "they still agree with an event coming up: \(island)")
            vm.calendar.applyDemo([])

            // Saved while the island is closed: the next open shows the new layout, not the last one it packed.
            vm.collapse()
            store.draft?.remove(HomeTile(.toggles, .medium).identity)
            store.save(liveApps: vm.shelf.apps.map(\.id), saveLayout: vm.setHomeLayout, saveApps: vm.setHomeApps)
            Self.openHome(vm)
            #expect(Self.island(vm) == Self.preview(store.draft!, vm), "reopened after a save: \(island)")
            #expect(!Self.island(vm).contains { $0.tile.kind == .toggles })

            // Notchy quits and starts again: the saved layout comes back.
            let relaunched = NotchViewModel(hasDynamicIsland: island, isolatedForTests: true, homeDefaults: defaults)
            DemoData.apply(to: relaunched)
            relaunched.calendar.applyDemo([])
            defer { relaunched.collapse() }
            #expect(relaunched.homeLayout == store.draft?.layout)
            Self.openHome(relaunched)
            #expect(Self.island(relaunched) == Self.island(vm), "the same Home after a relaunch: \(island)")
        }
    }

    /// A Weather, Agents or Sports tile on Home ran no service while its tab was off, so it never had anything to show
    /// and stayed hidden: Save seemed to do nothing. Its service runs while the tile is on Home (at Large, where Home
    /// shows tiles), and stops again when it's taken off. `applyFeatureState` starts and stops them by `featureServices`.
    @Test @MainActor func aTileOnHomeGetsItsDataWithItsTabOff() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        let off = FeatureServices(weather: .off, agents: .off, sports: .off)
        vm.setDemoTabs([.home, .calendar]) // their tabs off (never saved)
        for tab in [NotchTab.weather, .agents, .sports] { #expect(!vm.isTabEnabled(tab), "\(tab) is off by default") }
        #expect(vm.featureServices == off)
        vm.setHomeLayout(HomeLayout.standard(dynamicIsland: true).adding(.agents).adding(.sports).adding(.weather))
        #expect(vm.featureServices == FeatureServices(weather: .whileHomeIsOpen, agents: .whileHomeIsOpen, sports: .whileHomeIsOpen))
        vm.setDemoTabs([.home, .agents]) // its tab on: as it always ran
        #expect(vm.featureServices.agents == .always)
        vm.setDemoTabs([.home])
        vm.demoSetSize(.medium) // Medium keeps its own Home: no tiles, so no services for them
        #expect(vm.featureServices == off)
        vm.demoSetSize(.large)
        vm.setHomeLayout(nil)
        #expect(vm.featureServices == off)
    }

    /// Idle means idle: a tile's service with its tab off kept polling (agents every 3 s, weather every 15 min) while
    /// the island was closed, though tiles show only while Home is open. It keeps itself up to date only then.
    @Test func aTileOnlyServiceDoesntPollWhileTheIslandIsClosed() {
        #expect(NotchViewModel.serviceRun(tabOn: false, tileShown: true) == .whileHomeIsOpen)
        #expect(NotchViewModel.serviceRun(tabOn: true, tileShown: true) == .always)
        #expect(NotchViewModel.serviceRun(tabOn: true, tileShown: false) == .always)
        #expect(NotchViewModel.serviceRun(tabOn: false, tileShown: false) == .off)
        for tab in NotchTab.allCases {
            for expanded in [false, true] {
                let onScreen = NotchViewModel.homeTilesOnScreen(expanded: expanded, tab: tab, awake: true)
                #expect(onScreen == (expanded && tab == .home))
                #expect(!ServiceRun.off.polls(homeOnScreen: onScreen))
                #expect(ServiceRun.always.polls(homeOnScreen: onScreen), "a tab's service polls as it always has")
                #expect(ServiceRun.whileHomeIsOpen.polls(homeOnScreen: onScreen) == onScreen, "\(tab) expanded: \(expanded)")
            }
        }
    }

    /// A Weather tile on Home with the Weather tab off starts the weather service, which asks for Location, but
    /// Settings → Permissions said Location wasn't needed and Allow All skipped it. Both follow the service's rule.
    @Test @MainActor func aWeatherTileNeedsLocation() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.setDemoTabs([.home, .calendar])
        #expect(!vm.isTabEnabled(.weather) && !Permissions.needsLocation(vm))
        vm.setHomeLayout(HomeLayout.standard(dynamicIsland: true).adding(.weather))
        #expect(Permissions.needsLocation(vm))
        vm.setHomeLayout(nil)
        vm.setDemoTabs([.home, .weather])
        #expect(Permissions.needsLocation(vm))
    }

    /// With Location denied and no city picked, the Weather tile said "The weather hasn't loaded yet", which never
    /// changes by itself. It says how to bring the weather back.
    @Test func aWeatherTileWithoutLocationSaysHowToFixIt() {
        let reason = NotchViewModel.weatherHiddenReason(.needsLocation)
        #expect(reason.contains("Settings → Permissions") && reason.contains("Settings → Features → Weather"))
        #expect(!NotchViewModel.weatherHiddenReason(.failed("x")).contains("hasn't loaded"))
        #expect(NotchViewModel.weatherHiddenReason(.loading) == "The weather hasn't loaded yet")
    }

    /// Every tile kind says, in plain words, why it's hidden when it is (never an empty reason, never jargon).
    @Test @MainActor func everyHiddenTileSaysWhy() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        for kind in HomeTileKind.allCases {
            for content in [HomeTileContent.empty, .unavailable] {
                let reason = vm.homeTileHiddenReason(kind, content)
                #expect(!reason.isEmpty && reason.count <= 60 && !reason.hasSuffix("."), "\(kind) \(content): \(reason)")
            }
        }
        let now = vm.homeTilesNow
        #expect(Set(now.states.keys) == Set(HomeTileKind.allCases.flatMap { k in k.sizes.map { HomeTilesNow.Key(kind: k, size: $0) } }),
                "every kind at every size it offers")
        #expect(now.states.values.allSatisfy { ($0.content == .content) == ($0.reason == nil) })
    }
}
