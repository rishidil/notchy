import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

// The tiles that hold other things: the switches row (which switches, in what order) and the apps tile (which apps).

private struct ShelfRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

/// Every switch Home shows, on the row or on its own tile.
private func shownSwitches(_ layout: HomeLayout) -> Set<HomeQuickToggle> {
    Set(layout.tiles.flatMap { $0.switches + [$0.toggle].compactMap { $0 } })
}

private func expectValid(_ d: HomeBuilderDraft, _ context: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let tiles = d.layout.tiles
    #expect(HomeLayout.validated(tiles) == tiles, "valid: \(context)", sourceLocation: sourceLocation)
    #expect(tiles.filter(\.isSwitchesRow).allSatisfy { !$0.switches.isEmpty }, "a row holds a switch: \(context)",
            sourceLocation: sourceLocation)
    if let s = d.selection { #expect(d.index(of: s) != nil, "selection on the grid: \(context)", sourceLocation: sourceLocation) }
    if !tiles.isEmpty {
        #expect(d.layout.encoded().flatMap(HomeLayout.decode) == d.layout, "loads back: \(context)", sourceLocation: sourceLocation)
    }
    #expect(HomeAppList.validated(d.apps) == d.apps, "apps valid: \(context)", sourceLocation: sourceLocation)
}

@Suite("Home builder: the switches row and the apps tile")
struct HomeShelfTests {
    private static let row = HomeTile(.toggles, .medium).identity

    private func draft(_ tiles: [HomeTile], apps: [String] = []) -> HomeBuilderDraft {
        HomeBuilderDraft(saved: HomeLayout(tiles: tiles), dynamicIsland: false, apps: apps)
    }

    /// Dropping a Small switch tile on the switches row used to swap the two tiles. The switch joins the row, its own
    /// tile goes, and the row keeps its place.
    @Test func aSwitchDroppedOnTheSwitchesRowJoinsItInsteadOfSwapping() {
        var d = draft([HomeTile(.weather, .small), HomeTile(.toggles, .medium, switches: [.mute, .darkMode]),
                       HomeTile(.battery, .small), HomeTile(.toggles, .small, toggle: .keepAwake)])
        let joined = d.drop(.tile(HomeTile(.toggles, .small, toggle: .keepAwake).identity), at: 1)
        #expect(joined)
        #expect(d.layout.tiles.map(\.identity) == ["weather", "toggles", "battery"], "the row kept its place")
        #expect(d.rowSwitches == [.mute, .darkMode, .keepAwake], "joined at the end")
        #expect(d.selection == Self.row)

        // Onto one switch in the row: it takes that switch's place.
        var e = draft([HomeTile(.toggles, .wide, switches: [.mute, .darkMode]), HomeTile(.toggles, .small, toggle: .screenshot)])
        e.dropInRow(.tile(HomeTile(.toggles, .small, toggle: .screenshot).identity), at: 0)
        #expect(e.rowSwitches == [.screenshot, .mute, .darkMode] && e.layout.tiles.count == 1)

        // Switches from the palette, dropped on the row: the first switch it doesn't hold.
        var p = draft([HomeTile(.toggles, .medium, switches: [.darkMode]), HomeTile(.weather, .small)])
        let r1 = p.drop(.palette(.toggles), at: 0)
        #expect(r1)
        #expect(p.rowSwitches == [.darkMode, .keepAwake] && p.layout.tiles.count == 2)
        // A full row takes nothing more, and nothing else moves.
        var full = draft([HomeTile(.toggles, .medium), HomeTile(.weather, .small)])
        let before = full.layout
        let r2 = full.drop(.palette(.toggles), at: 0)
        #expect(!r2)
        #expect(full.layout == before)
        // A tile that isn't a switch still takes the row's place, as before.
        let r3 = full.drop(.tile("weather"), at: 0)
        #expect(r3)
        #expect(full.layout.tiles.map(\.identity) == ["weather", "toggles"])
        // A switch already in the row: its own tile goes, the row stays as it is.
        var dup = draft([HomeTile(.toggles, .medium), HomeTile(.toggles, .small, toggle: .mute)])
        let r4 = dup.drop(.tile(HomeTile(.toggles, .small, toggle: .mute).identity), at: 0)
        #expect(r4)
        #expect(dup.layout.tiles == [HomeTile(.toggles, .medium)])
    }

    @Test func aSwitchDraggedOutOfTheRowGetsItsOwnSmallTile() {
        var d = draft([HomeTile(.weather, .small), HomeTile(.toggles, .medium, switches: [.mute, .darkMode, .keepAwake]),
                       HomeTile(.battery, .small)])
        let r5 = d.drop(.rowSwitch(.darkMode), at: 0)
        #expect(r5, "dropped on weather: takes its place")
        #expect(d.layout.tiles.map(\.identity) == ["toggles.darkMode", "weather", "toggles", "battery"])
        #expect(d.rowSwitches == [.mute, .keepAwake])
        #expect(d.selectedTile == HomeTile(.toggles, .small, toggle: .darkMode))
        let r6 = d.drop(.rowSwitch(.mute), at: nil)
        #expect(r6, "dropped on the island: at the end")
        #expect(d.layout.tiles.last == HomeTile(.toggles, .small, toggle: .mute) && d.rowSwitches == [.keepAwake])
        // The last switch: the row becomes its Small tile.
        let r7 = d.drop(.rowSwitch(.keepAwake), at: 1)
        #expect(r7)
        #expect(d.rowIndex == nil)
        #expect(d.layout.tiles.compactMap(\.toggle) == [.darkMode, .keepAwake, .mute])
        // On the palette (the page): a switch dragged there leaves the row (`removeSwitch`).

        // A switch that already has its own tile: that tile moves, no second one.
        var e = draft([HomeTile(.toggles, .medium, switches: [.mute, .darkMode]), HomeTile(.weather, .small),
                       HomeTile(.toggles, .small, toggle: .mute)])
        let r8 = e.drop(.rowSwitch(.mute), at: 1)
        #expect(r8)
        #expect(e.layout.tiles.map(\.identity) == ["toggles", "toggles.mute", "weather"] && e.rowSwitches == [.darkMode])
        // Dropped on its own tile: the tile stays put.
        var f = draft([HomeTile(.toggles, .medium, switches: [.mute, .darkMode]), HomeTile(.weather, .small),
                       HomeTile(.toggles, .small, toggle: .mute)])
        let r9 = f.drop(.rowSwitch(.mute), at: 2)
        #expect(r9)
        #expect(f.layout.tiles.map(\.identity) == ["toggles", "weather", "toggles.mute"])
        // Dropped on the row itself (not on a switch): it moves to the row's end.
        var g = draft([HomeTile(.toggles, .medium, switches: [.mute, .darkMode])])
        let r10 = g.drop(.rowSwitch(.mute), at: 0)
        #expect(r10)
        #expect(g.rowSwitches == [.darkMode, .mute] && g.layout.tiles.count == 1)
    }

    /// The inspector's buttons do everything dragging does, one step at a time.
    @Test func theRowsSwitchesAddMoveAndRemoveWithoutDragging() {
        var d = draft([HomeTile(.toggles, .wide)])
        #expect(d.rowSwitches == HomeQuickToggle.allCases && d.switchesToAdd.isEmpty)
        d.removeSwitch(.screenshot)
        d.removeSwitch(.mute)
        #expect(d.rowSwitches == [.darkMode, .keepAwake, .sleepDisplay] && d.switchesToAdd == [.mute, .screenshot])
        #expect(d.hasChanges && d.canSave)
        d.addSwitch(.mute)
        #expect(d.rowSwitches.last == .mute)
        #expect(!d.canMoveSwitch(.darkMode, by: -1) && d.canMoveSwitch(.darkMode, by: 1) && !d.canMoveSwitch(.mute, by: 1))
        d.moveSwitch(.mute, by: -1)
        d.moveSwitch(.darkMode, by: 1)
        #expect(d.rowSwitches == [.keepAwake, .darkMode, .mute, .sleepDisplay])
        d.dropInRow(.rowSwitch(.sleepDisplay), at: 0)
        #expect(d.rowSwitches == [.sleepDisplay, .keepAwake, .darkMode, .mute], "dropped on the first switch: first")
        d.dropInRow(.rowSwitch(.sleepDisplay), at: 2)
        #expect(d.rowSwitches == [.keepAwake, .darkMode, .sleepDisplay, .mute], "dropped on a later switch: its place")
        for t in d.rowSwitches.dropLast() { d.removeSwitch(t) }
        #expect(d.rowSwitches == [.mute] && !d.canRemoveSwitch(.mute))
        d.removeSwitch(.mute)
        #expect(d.rowSwitches == [.mute], "the row keeps its last switch")
        // Resizing the row keeps its switches.
        d.resize(Self.row, to: .medium)
        #expect(d.layout.tiles == [HomeTile(.toggles, .medium, switches: [.mute])])
        d.revert()
        #expect(d.rowSwitches == HomeQuickToggle.allCases && !d.hasChanges)
    }

    /// Every switch dragged out of the row onto every tile, and every Small switch dropped back on the row (and on
    /// each switch in it): the layout stays valid, no switch is lost or doubled, and the grid gains or loses at most
    /// the one tile.
    @Test func everyDragInAndOutOfTheRowKeepsEverySwitch() {
        let start = [HomeTile(.weather, .small), HomeTile(.toggles, .medium, switches: [.mute, .darkMode, .keepAwake]),
                     HomeTile(.toggles, .small, toggle: .screenshot), HomeTile(.battery, .small)]
        for toggle in [HomeQuickToggle.mute, .darkMode, .keepAwake] {
            for target in [nil] + start.indices.map(Optional.some) {
                var d = draft(start)
                let before = shownSwitches(d.layout)
                d.drop(.rowSwitch(toggle), at: target)
                expectValid(d, "\(toggle) out onto \(String(describing: target))")
                #expect(shownSwitches(d.layout) == before, "\(toggle) out onto \(String(describing: target))")
                #expect(abs(d.layout.tiles.count - start.count) <= 1)
                // And back in, on the row or on any of its switches.
                guard let single = d.layout.tiles.first(where: { $0.toggle == toggle }), let row = d.rowIndex else { continue }
                for position in [nil] + d.rowSwitches.indices.map(Optional.some) {
                    var back = d
                    if let position { back.dropInRow(.tile(single.identity), at: position) } else { back.drop(.tile(single.identity), at: row) }
                    expectValid(back, "\(toggle) back at \(String(describing: position))")
                    #expect(back.rowSwitches.contains(toggle) && back.index(of: single.identity) == nil)
                    #expect(shownSwitches(back.layout) == before)
                }
            }
        }
    }

    /// Seeded random edits mixing the row's and the apps tile's edits with the rest keep the draft valid throughout.
    @Test func randomShelfEditsKeepTheDraftValid() {
        var rng = ShelfRandom(state: 128)
        let ids = ["com.apple.Safari", "com.apple.mail", "com.apple.Notes", "bad id", "", "com.apple.finder"]
        for run in 0..<30 {
            var d = HomeBuilderDraft(saved: run.isMultiple(of: 2) ? .demoSample : nil, dynamicIsland: run.isMultiple(of: 3),
                                     apps: Array(ids.prefix(run % 5)))
            for step in 0..<60 {
                let t = HomeQuickToggle.allCases.randomElement(using: &rng)!
                let id = d.layout.tiles.randomElement(using: &rng)?.identity ?? "none"
                let at = Bool.random(using: &rng) ? nil : Int.random(in: -1...12, using: &rng)
                switch Int.random(in: 0..<12, using: &rng) {
                case 0: d.drop(.rowSwitch(t), at: at)
                case 1: d.dropInRow(.rowSwitch(t), at: at)
                case 2: d.dropInRow(.tile(id), at: at)
                case 3: d.drop(.tile(id), at: at)
                case 4: d.addSwitch(t, at: at)
                case 5: d.removeSwitch(t)
                case 6: d.moveSwitch(t, by: Bool.random(using: &rng) ? 1 : -1)
                case 7: d.add(.toggles, at: at)
                case 8: d.resize(id, to: HomeTileSize.allCases.randomElement(using: &rng)!)
                case 9: d.addApps([ids.randomElement(using: &rng)!])
                case 10: if let a = d.apps.randomElement(using: &rng) { Bool.random(using: &rng) ? d.removeApp(a) : d.moveApp(a, by: -1) }
                default: d.remove(id)
                }
                expectValid(d, "run \(run) step \(step)")
            }
        }
    }

    // MARK: Saving

    @Test func theRowsSwitchesSaveAndLoadBack() {
        let layout = HomeLayout(tiles: [HomeTile(.toggles, .wide, switches: [.sleepDisplay, .mute]), HomeTile(.apps, .medium)])
        let data = try! #require(layout.encoded())
        let json = try! #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["version"] as? Int == 2)
        #expect(HomeLayout.decode(data) == layout)
        let d = UserDefaults(suiteName: "HomeShelfTests-\(UUID())")!
        HomeLayoutStore.save(layout, to: d)
        #expect(HomeLayoutStore.load(from: d)?.tiles.first?.switches == [.sleepDisplay, .mute])
        // The standard layout's row holds every switch, so it still saves as nothing.
        let std = HomeBuilderDraft(saved: nil, dynamicIsland: true)
        #expect(std.layoutToSave == nil && std.rowSwitches == HomeQuickToggle.allCases)
    }

    /// Layouts saved by 1.27 (version 1, no `switches`) load as they looked: the row holds every switch.
    @Test func version1LayoutsLoadWithEverySwitchInTheRow() {
        func decode(_ json: String) -> HomeLayout? { HomeLayout.decode(Data(json.utf8)) }
        let old = decode(#"{"version":1,"tiles":[{"kind":"toggles","size":"medium","hidesWhenEmpty":false},{"kind":"toggles","size":"small","toggle":"mute"},{"kind":"apps","size":"wide","hidesWhenEmpty":false}]}"#)
        #expect(old?.tiles == [HomeTile(.toggles, .medium), HomeTile(.toggles, .small, toggle: .mute), HomeTile(.apps, .wide)])
        #expect(old?.tiles.first?.switches == HomeQuickToggle.allCases)
        // Version 2: the switches listed, unknown ones (from a later Notchy) left out, each once.
        #expect(decode(#"{"version":2,"tiles":[{"kind":"toggles","size":"wide","switches":["mute","teleport","mute","darkMode"]}]}"#)?
            .tiles == [HomeTile(.toggles, .wide, switches: [.mute, .darkMode])])
        // A row left with no switch it knows is dropped, not guessed; an empty list too.
        #expect(decode(#"{"version":2,"tiles":[{"kind":"toggles","size":"wide","switches":["teleport"]},{"kind":"apps","size":"wide"}]}"#)?
            .tiles == [HomeTile(.apps, .wide)])
        #expect(decode(#"{"version":2,"tiles":[{"kind":"toggles","size":"wide","switches":[]}]}"#) == nil)
        // Switches on a tile that isn't the row are ignored.
        #expect(decode(#"{"version":2,"tiles":[{"kind":"apps","size":"wide","switches":["mute"]}]}"#)?.tiles.first?.switches == [])
        // A switches list of the wrong type drops just that tile.
        #expect(decode(#"{"version":2,"tiles":[{"kind":"toggles","size":"wide","switches":"mute"},{"kind":"apps","size":"wide"}]}"#)?
            .tiles == [HomeTile(.apps, .wide)])
    }

    /// Only the builder's own drags are read: text from another app that looks almost like one is ignored.
    @Test func switchAndAppDragsAreReadStrictly() {
        for t in HomeQuickToggle.allCases {
            #expect(HomeBuilderDrag(text: HomeBuilderDrag.rowSwitch(t).text) == .rowSwitch(t))
        }
        for junk in ["notchy.home.switch:", "notchy.home.switch:teleport", "notchy.home.switch:mute ", "notchy.home.switches:mute"] {
            #expect(HomeBuilderDrag(text: junk) == nil, "\(junk)")
        }
        let apps = ["com.apple.Safari", "com.apple.Notes"]
        #expect(HomeAppList.dragged(HomeAppList.dragText("com.apple.Notes"), in: apps) == "com.apple.Notes")
        for junk in ["com.apple.Notes", "notchy.home.app:com.evil.App", "notchy.home.app:", "file:///Applications/Safari.app",
                     "notchy.home.app:" + String(repeating: "a", count: 400)] {
            #expect(HomeAppList.dragged(junk, in: apps) == nil, "\(junk.prefix(40))")
        }
    }

    // MARK: Apps

    @Test func theAppsListAddsMovesAndRemovesUntilSave() {
        var d = draft([HomeTile(.apps, .wide)], apps: ["com.apple.Safari", "com.apple.Notes"])
        #expect(!d.hasChanges && d.appsToSave == nil)
        d.addApps(["com.apple.mail", "com.apple.Safari", "not an id", "", "com.apple.Music"])
        #expect(d.apps == ["com.apple.Safari", "com.apple.Notes", "com.apple.mail", "com.apple.Music"], "new ones at the end, each once")
        #expect(d.hasChanges && d.canSave && d.appsToSave == d.apps)
        d.moveApp("com.apple.Music", by: -1)
        d.moveApp("com.apple.Safari", by: -1) // already first
        #expect(d.apps == ["com.apple.Safari", "com.apple.Notes", "com.apple.Music", "com.apple.mail"])
        d.moveApp("com.apple.mail", before: "com.apple.Safari")
        #expect(d.apps.first == "com.apple.mail")
        d.moveApp("com.apple.mail", before: nil)
        #expect(d.apps.last == "com.apple.mail")
        d.removeApp("com.apple.Notes")
        #expect(!d.apps.contains("com.apple.Notes"))
        d.revert()
        #expect(d.apps == ["com.apple.Safari", "com.apple.Notes"] && !d.hasChanges)
        d.addApps(["com.apple.mail"])
        d.markSaved()
        #expect(!d.hasChanges && d.appsToSave == nil)
        // Changed somewhere else (the island's + button): an untouched list follows, edits stay.
        d.savedAppsChanged(["com.apple.Music"])
        #expect(d.apps == ["com.apple.Music"] && !d.hasChanges)
        d.removeApp("com.apple.Music")
        d.savedAppsChanged(["com.apple.Notes"])
        #expect(d.apps.isEmpty && d.hasChanges)
        // Never more than the most that fits, never junk.
        #expect(HomeAppList.validated((0..<100).map { "com.example.app\($0)" }).count == HomeAppList.maxApps)
        #expect(HomeAppList.validated(["../../etc", "a b", "com.apple.Safari\n", String(repeating: "a", count: 300)]).isEmpty)
    }
}

@Suite("Home builder: shelves on the island", .serialized)
struct HomeShelfIslandTests {
    /// The island draws the switches the row holds, in its order (fewer switches, a narrower row).
    @Test @MainActor func theIslandDrawsTheRowsOwnSwitches() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        func width<V: View>(_ view: V) -> CGFloat {
            NSHostingView(rootView: view.environmentObject(vm).fixedSize()).fittingSize.width
        }
        let all = HomeTile(.toggles, .wide), two = HomeTile(.toggles, .wide, switches: [.mute, .darkMode])
        let rowAll = width(TogglesRow(toggles: vm.toggles, volume: vm.volume))
        let rowTwo = width(TogglesRow(toggles: vm.toggles, volume: vm.volume, switches: two.switches))
        #expect(rowTwo < rowAll)
        #expect(width(HomeTileView(tile: two)) == rowTwo, "the tile draws exactly its two switches")
        #expect(width(HomeTileView(tile: all)) == rowAll)
        // And the saved layout reaches the island's grid with the row's switches intact.
        vm.setHomeLayout(HomeLayout(tiles: [two, HomeTile(.apps, .wide)]))
        #expect(vm.activeHomeLayout?.tiles.first?.switches == [.mute, .darkMode])
    }

    /// Save hands the apps to the app shelf the tile draws, in order. Tests and the demo never write them.
    @Test @MainActor func savedAppsReachTheAppsTileButNeverDiskInTests() {
        let before = UserDefaults.standard.object(forKey: "shelfBundleIDs") as? [String]
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let ids = ["com.apple.Safari", "com.apple.finder"].filter { AppShelf.makeApp($0) != nil }
        vm.setHomeApps(Array(ids.reversed()) + ["com.example.notInstalled"])
        #expect(vm.shelf.apps.map(\.id) == Array(ids.reversed()), "installed apps, in order")
        #expect(UserDefaults.standard.object(forKey: "shelfBundleIDs") as? [String] == before, "nothing written")
    }
}
