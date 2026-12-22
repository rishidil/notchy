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

/// Every switch Home shows, on the row or on its own tile, sorted, duplicates kept (a switch in two places shows twice).
private func shownSwitches(_ layout: HomeLayout) -> [HomeQuickToggle] {
    layout.tiles.flatMap { $0.switches + [$0.toggle].compactMap { $0 } }.sorted { $0.rawValue < $1.rawValue }
}

private func expectValid(_ d: HomeBuilderDraft, _ context: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let tiles = d.layout.tiles
    #expect(HomeLayout.validated(tiles) == tiles, "valid: \(context)", sourceLocation: sourceLocation)
    #expect(tiles.filter(\.isSwitchesRow).allSatisfy { !$0.switches.isEmpty }, "a row holds a switch: \(context)",
            sourceLocation: sourceLocation)
    let switches = shownSwitches(d.layout)
    #expect(Set(switches).count == switches.count, "no switch in two places: \(context) \(switches)",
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
        // A switch with its own tile isn't in the row too: dropped on the row, it joins at the end and its tile goes.
        var dup = draft([HomeTile(.toggles, .wide), HomeTile(.toggles, .small, toggle: .mute)])
        #expect(!dup.rowSwitches.contains(.mute))
        let r4 = dup.drop(.tile(HomeTile(.toggles, .small, toggle: .mute).identity), at: 0)
        #expect(r4)
        #expect(dup.layout.tiles.count == 1 && dup.rowSwitches == [.keepAwake, .darkMode, .screenshot, .sleepDisplay, .mute])
        // A row holding all its size fits takes no more: the dropped switch keeps its own tile.
        var three = draft([HomeTile(.toggles, .medium), HomeTile(.toggles, .small, toggle: .screenshot)])
        let r9 = three.dropInRow(.tile(HomeTile(.toggles, .small, toggle: .screenshot).identity), at: 0)
        #expect(!r9)
        #expect(three.rowSwitches == [.keepAwake, .mute, .darkMode] && three.layout.tiles.count == 2)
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

        // A switch that has its own tile isn't in the row, so there's nothing to drag out: no second tile.
        var e = draft([HomeTile(.toggles, .medium, switches: [.mute, .darkMode]), HomeTile(.weather, .small),
                       HomeTile(.toggles, .small, toggle: .mute)])
        #expect(e.rowSwitches == [.darkMode])
        let r8 = e.drop(.rowSwitch(.mute), at: 1)
        #expect(!r8)
        #expect(e.layout.tiles.map(\.identity) == ["toggles", "weather", "toggles.mute"])
        // Dropped on the row itself (not on a switch): it moves to the row's end.
        var g = draft([HomeTile(.toggles, .medium, switches: [.mute, .darkMode])])
        let r10 = g.drop(.rowSwitch(.mute), at: 0)
        #expect(r10)
        #expect(g.rowSwitches == [.darkMode, .mute] && g.layout.tiles.count == 1)
    }

    /// The inspector's buttons do everything dragging does, one step at a time.
    @Test func theRowsSwitchesAddMoveAndRemoveWithoutDragging() {
        var d = draft([HomeTile(.toggles, .wide, switches: HomeQuickToggle.allCases)])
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
        // Resizing the row keeps its switches (shrinking doesn't put back the ones taken out).
        d.resize(Self.row, to: .medium)
        #expect(d.layout.tiles == [HomeTile(.toggles, .medium, switches: [.mute])])
        // Growing fills the new places with switches shown nowhere else, in Home's order.
        d.resize(Self.row, to: .wide)
        #expect(d.rowSwitches == [.mute, .keepAwake, .darkMode, .screenshot, .sleepDisplay])
        d.revert()
        #expect(d.rowSwitches == HomeQuickToggle.allCases && !d.hasChanges)
    }

    /// Making a Small Screenshot (or Sleep Display) tile Medium gave Keep Awake, Mute and Dark Mode: the switch the
    /// person had was gone. A Small switch growing into the row keeps its switch first, then fills in Home's order.
    @Test func enlargingASmallSwitchKeepsItsSwitchFirst() {
        for t in HomeQuickToggle.allCases {
            for size in HomeTileKind.toggles.sizes where size != .small {
                var d = draft([HomeTile(.toggles, .small, toggle: t)])
                d.resize(HomeTile(.toggles, .small, toggle: t).identity, to: size)
                #expect(d.rowSwitches.first == t, "\(t) → \(size): \(d.rowSwitches)")
                #expect(d.rowSwitches.count == size.switchCapacity)
            }
        }
    }

    /// A saved row with more switches than its size shows lost the rest when it was read (and the next save wrote the
    /// shorter list, in every layout). What's saved is kept whole and cut only when drawn, so making it bigger brings
    /// back the person's own picks in their order.
    @Test func switchesPastTheRowsSizeAreKeptNotDeleted() throws {
        let own: [HomeQuickToggle] = [.keepAwake, .mute, .darkMode, .sleepDisplay, .screenshot]
        let json = #"{"version":2,"tiles":[{"kind":"toggles","size":"medium","switches":["keepAwake","mute","darkMode","sleepDisplay","screenshot"]}]}"#
        let layout = try #require(HomeLayout.decode(Data(json.utf8)))
        #expect(layout.tiles[0].switches == own, "kept whole")
        #expect(layout.tiles[0].shownToggles == [.keepAwake, .mute, .darkMode], "Medium shows three")
        #expect(HomeLayout.decode(try #require(layout.encoded())) == layout, "and saved whole again")
        var d = draft(layout.tiles)
        #expect(d.layoutToSave?.tiles[0].switches == own, "opening the builder and saving keeps them")
        d.moveSwitch(.mute, by: 1)
        #expect(d.layout.tiles[0].switches == [.keepAwake, .darkMode, .mute, .sleepDisplay, .screenshot], "moving keeps the rest")
        d.resize(Self.row, to: .wide)
        #expect(d.rowSwitches == [.keepAwake, .darkMode, .mute, .sleepDisplay, .screenshot], "Wide: the person's own, in order")
        d.resize(Self.row, to: .medium)
        d.removeSwitch(.darkMode)
        #expect(d.layout.tiles[0].switches == [.keepAwake, .mute], "taking one out: the row holds what the list shows")
    }

    /// The switches list stops at what the row's size holds, and says so: Medium holds 3, so a full Medium row offers
    /// nothing to add and points to taking one out or making it Large.
    @Test func theSwitchesListStopsAtTheRowsSize() {
        var d = draft([HomeTile(.toggles, .medium)])
        #expect(d.rowSwitches == [.keepAwake, .mute, .darkMode] && d.rowCapacity == 3 && d.rowIsFull)
        #expect(d.switchesToAdd.isEmpty)
        #expect(d.rowCapacityNote == "Medium holds 3 switches. Take one out, or make it Large, to add another.")
        d.addSwitch(.screenshot)
        #expect(d.rowSwitches == [.keepAwake, .mute, .darkMode], "a full row takes no more")
        d.removeSwitch(.mute)
        #expect(d.switchesToAdd == [.mute, .screenshot, .sleepDisplay] && d.rowCapacityNote == "Medium holds 3 switches.")
        d.addSwitch(.sleepDisplay)
        #expect(d.rowSwitches == [.keepAwake, .darkMode, .sleepDisplay])
        d.resize(Self.row, to: .large)
        #expect(d.rowCapacity == 4 && d.rowSwitches == [.keepAwake, .darkMode, .sleepDisplay, .mute], "grown: the next free switch")
        #expect(d.rowCapacityNote == "Large holds 4 switches. Take one out, or make it Wide, to add another.")
        d.resize(Self.row, to: .wide)
        #expect(d.rowCapacity == 5 && d.rowSwitches.count == 5 && d.rowCapacityNote == "Wide holds 5 switches.")
        // Every size, every pick: never more than the size holds, and the tile shows exactly the row's list.
        for size in HomeTileKind.toggles.sizes where size != .small {
            for n in 0...HomeQuickToggle.allCases.count {
                let tile = HomeTile(.toggles, size, switches: Array(HomeQuickToggle.allCases.prefix(n)))
                #expect(tile.switches == Array(HomeQuickToggle.allCases.prefix(n)), "kept whole")
                #expect(tile.shownToggles == Array(tile.switches.prefix(size.switchCapacity)), "drawn up to what fits")
            }
        }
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
        #expect(std.layoutToSave == nil && std.rowSwitches == [.keepAwake, .mute, .darkMode])
    }

    /// Layouts saved by 1.27 (version 1, no `switches`) load with the row's first switches in Home's order (Keep Awake,
    /// Mute, Dark Mode, …), as many as its size holds.
    @Test func version1LayoutsLoadWithTheRowFilledInHomesOrder() {
        func decode(_ json: String) -> HomeLayout? { HomeLayout.decode(Data(json.utf8)) }
        let old = decode(#"{"version":1,"tiles":[{"kind":"toggles","size":"medium","hidesWhenEmpty":false},{"kind":"toggles","size":"small","toggle":"mute"},{"kind":"apps","size":"wide","hidesWhenEmpty":false}]}"#)
        // …except a switch with its own Small tile, which stays there only (a switch is in one place).
        #expect(old?.tiles.map(\.identity) == ["toggles", "toggles.mute", "apps"])
        // The row holds the rest in Home's order; Medium shows the first three.
        #expect(old?.tiles.first?.switches == [.keepAwake, .darkMode, .screenshot, .sleepDisplay])
        #expect(old?.tiles.first?.shownToggles == [.keepAwake, .darkMode, .screenshot])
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
        #expect(d.apps == ["com.apple.Notes"] && !d.hasChanges, "removed here and there, and the outside add joins")
        // Never junk.
        #expect(HomeAppList.validated(["../../etc", "a b", "com.apple.Safari\n", String(repeating: "a", count: 300),
                                       "com.evil:app", "a\u{0}b"]).isEmpty)
    }

    /// A switch could be both on its own Small tile and in the switches row (adding a Small tile while the row held
    /// that switch, adding a row while Small tiles were out, resizing, 1.27 layouts). Every way in keeps one place.
    @Test func aSwitchIsNeverOnItsOwnTileAndInTheRow() {
        // Validation itself: the Small tile keeps the switch, the row lets it go (and goes when that was its last).
        #expect(HomeLayout(tiles: [HomeTile(.toggles, .wide, switches: [.mute, .darkMode]), HomeTile(.toggles, .small, toggle: .mute)])
            .tiles == [HomeTile(.toggles, .wide, switches: [.darkMode]), HomeTile(.toggles, .small, toggle: .mute)])
        #expect(HomeLayout(tiles: [HomeTile(.toggles, .wide, switches: [.mute]), HomeTile(.toggles, .small, toggle: .mute)])
            .tiles == [HomeTile(.toggles, .small, toggle: .mute)])

        // The palette's Switches with the row on Home: a Small tile for a switch the row doesn't hold, or nothing.
        var d = draft([HomeTile(.toggles, .medium, switches: [.darkMode, .keepAwake])])
        d.add(.toggles)
        #expect(d.layout.tiles.last?.toggle == .mute, "the first switch shown nowhere")
        #expect(d.rowSwitches == [.darkMode, .keepAwake])
        var full = draft([HomeTile(.toggles, .wide)])
        #expect(!full.canAdd(.toggles), "every switch is in the row already")
        full.add(.toggles)
        #expect(full.layout.tiles.count == 1)

        // The palette's Switches with Small tiles out and no row: the row holds the others.
        var r = draft([HomeTile(.toggles, .small, toggle: .mute), HomeTile(.weather, .small)])
        r.add(.toggles)
        #expect(r.rowSwitches == [.keepAwake, .darkMode, .screenshot], "as many as a Medium row holds")

        // The row's Add menu offers a switch on its own tile: it moves into the row and its tile goes.
        var m = draft([HomeTile(.toggles, .medium, switches: [.darkMode]), HomeTile(.toggles, .small, toggle: .mute)])
        m.selection = HomeTile(.toggles, .small, toggle: .mute).identity
        #expect(m.switchesToAdd.contains(.mute) && m.hasOwnTile(.mute))
        m.addSwitch(.mute)
        #expect(m.layout.tiles == [HomeTile(.toggles, .medium, switches: [.darkMode, .mute])])
        #expect(m.selection == Self.row, "the selection follows the switch into the row")

        // A Small switch becoming the row (no row yet): every switch except the ones on other Small tiles.
        var s = draft([HomeTile(.toggles, .small, toggle: .keepAwake), HomeTile(.toggles, .small, toggle: .mute)])
        s.resize(HomeTile(.toggles, .small, toggle: .keepAwake).identity, to: .medium)
        #expect(s.layout.tiles.first?.shownToggles == [.keepAwake, .darkMode, .screenshot])
        #expect(s.layout.tiles.last == HomeTile(.toggles, .small, toggle: .mute))
        // And back: the row becoming one switch keeps one shown nowhere else.
        s.resize(Self.row, to: .small)
        #expect(s.layout.tiles.compactMap(\.toggle).count == 2 && s.rowIndex == nil)

        // A Small tile's switch picker never offers a switch in the row.
        let p = draft([HomeTile(.toggles, .medium, switches: [.darkMode, .keepAwake]), HomeTile(.toggles, .small, toggle: .mute)])
        #expect(p.toggleChoices(HomeTile(.toggles, .small, toggle: .mute).identity) == [.mute, .screenshot, .sleepDisplay])

        // Every palette add and every resize from every start keeps one place per switch.
        let starts: [[HomeTile]] = [
            [HomeTile(.toggles, .medium)], [HomeTile(.toggles, .wide, switches: [.mute])],
            HomeQuickToggle.allCases.map { HomeTile(.toggles, .small, toggle: $0) },
            [HomeTile(.toggles, .small, toggle: .darkMode), HomeTile(.weather, .small)],
            HomeLayout.demoSample.tiles, HomeLayout.standard(dynamicIsland: false).tiles,
        ]
        for (n, start) in starts.enumerated() {
            for tile in HomeLayout(tiles: start).tiles {
                for size in HomeTileSize.allCases {
                    var e = draft(start)
                    e.resize(tile.identity, to: size)
                    expectValid(e, "start \(n) resize \(tile.identity) to \(size)")
                }
            }
            var e = draft(start)
            for _ in 0..<7 { e.add(.toggles); expectValid(e, "start \(n) add switches") }
        }
    }

    /// The apps tile's list stopped at 40, but the shelf didn't: with 45 apps, any apps edit and Save quietly deleted 5
    /// (and apps with an unusual bundle identifier). Nothing already on the shelf is lost; adding past 40 says so.
    @Test func appsPastFortyAreNeverDroppedOnSave() {
        let many = (0..<45).map { "com.example.app\($0)" } + ["com.example.under_score", "com.exämple.app"]
        var d = draft([HomeTile(.apps, .wide)], apps: many)
        #expect(d.apps == many, "the whole shelf is in the draft")
        d.moveApp("com.example.app3", by: -1)
        #expect(d.appsToSave?.count == many.count, "an edit saves every app")
        #expect(Set(d.appsToSave ?? []) == Set(many))
        // Adding when full: nothing added, and how many didn't fit comes back for the page to say.
        #expect(d.addApps(["com.example.new"]) == 1)
        #expect(d.apps.count == many.count)
        // Below the limit: what fits goes in, the rest is counted.
        var e = draft([HomeTile(.apps, .wide)], apps: Array(many.prefix(38)))
        #expect(e.addApps(["a.one", "a.two", "a.three", "a.four", many[0]]) == 2)
        #expect(e.apps.count == HomeAppList.maxApps && e.apps.suffix(2) == ["a.one", "a.two"])
        // The shelf's own add obeys the same limit.
        let added = HomeAppList.adding(["x.a", "x.b", "x.c"], to: Array(many.prefix(39)))
        #expect(added.ids.count == HomeAppList.maxApps && added.skipped == 2)
    }

    /// Save wrote only the layout: the apps were marked saved but never reached the app shelf. Save hands each part
    /// to its own writer, and only the parts that changed.
    @Test func saveWritesTheAppsThroughTheStore() {
        let store = HomeBuilderStore()
        store.draft = draft([HomeTile(.apps, .wide), HomeTile(.weather, .small)], apps: ["com.apple.Safari"])
        var layouts: [HomeLayout?] = [], appLists: [[String]] = []
        func save() {
            store.save(liveApps: store.draft?.savedApps ?? [], saveLayout: { layouts.append($0) },
                       saveApps: { appLists.append($0); return $0 })
        }

        store.draft?.addApps(["com.apple.Notes"])
        save()
        #expect(appLists == [["com.apple.Safari", "com.apple.Notes"]], "the apps are written")
        #expect(layouts.isEmpty, "an apps-only Save leaves the unchanged layout alone")
        #expect(store.draft?.hasChanges == false)

        store.draft?.remove("weather")
        save()
        #expect(layouts.count == 1 && appLists.count == 1, "a layout-only Save leaves the apps alone")

        store.draft?.add(.battery)
        store.draft?.removeApp("com.apple.Safari")
        save()
        #expect(layouts.count == 2 && appLists.last == ["com.apple.Notes"])
        save()
        #expect(layouts.count == 2 && appLists.count == 2, "nothing to save, nothing written")
    }

    /// Settings → Home's Save replaced the shelf with the draft: an app added with the island's + button (or removed
    /// in Settings → Connections) after the draft started came back or vanished. Outside changes merge into the edits.
    @Test func saveNeverUndoesAnAppAddedOrRemovedElsewhere() {
        let a = "com.apple.Safari", b = "com.apple.Notes", c = "com.apple.mail", d = "com.apple.Music"
        let store = HomeBuilderStore()
        store.draft = draft([HomeTile(.apps, .wide)], apps: [a, b, c])
        store.draft?.moveApp(c, before: a) // the person's edit: [c, a, b]
        // While the page is open: the island adds d, Connections removes b.
        store.draft?.savedAppsChanged([a, b, c, d])
        store.draft?.savedAppsChanged([a, c, d])
        #expect(store.draft?.apps == [c, a, d], "their add and removal are in, the person's order stays")
        // While the page is away (no notification): the shelf drops a and puts d first. Save merges what the shelf
        // holds now: a stays gone, the person's order wins.
        var written: [[String]] = []
        store.save(liveApps: [d, c], saveLayout: { _ in }, saveApps: { written.append($0); return $0 })
        #expect(written == [[c, d]], "Save never brings back a or b")
        #expect(store.draft?.hasChanges == false)
        // A removal of the person's own stays removed even when the shelf changes; an app they re-added stays.
        var e = draft([HomeTile(.apps, .wide)], apps: [a, b])
        e.removeApp(a)
        e.addApps([c])
        e.savedAppsChanged([a, b, d])
        #expect(e.apps == [b, c, d])
        // When the outside change matches the edit, nothing is left to save.
        var f = draft([HomeTile(.apps, .wide)], apps: [a, b])
        f.addApps([d])
        f.savedAppsChanged([a, b, d])
        #expect(f.apps == [a, b, d] && !f.hasChanges)
    }

    /// With only the apps edited, moving Home to a display with a different default (a Dynamic Island Mac to an
    /// external display) kept the old display's tiles, and Save then wrote them as a custom layout.
    @Test func editingOnlyAppsStillLetsTheLayoutFollowTheDisplay() {
        let store = HomeBuilderStore()
        store.draft = HomeBuilderDraft(saved: nil, dynamicIsland: false, apps: ["com.apple.Safari"])
        store.draft?.addApps(["com.apple.Notes"])
        store.draft?.savedLayoutChanged(nil, dynamicIsland: true)
        #expect(store.draft?.layout == .standard(dynamicIsland: true), "the untouched layout follows the new display")
        #expect(store.draft?.apps == ["com.apple.Safari", "com.apple.Notes"], "the app edits stay")
        var layouts: [HomeLayout?] = []
        store.save(liveApps: ["com.apple.Safari"], saveLayout: { layouts.append($0) }, saveApps: { $0 })
        #expect(layouts.isEmpty, "no layout written: the display's default stays the default")
        // An edited layout still keeps its edits when the saved one changes.
        var d = HomeBuilderDraft(saved: nil, dynamicIsland: false)
        d.add(.todos)
        let edited = d.layout
        d.savedLayoutChanged(nil, dynamicIsland: true)
        #expect(d.layout == edited && d.hasChanges)
    }

    /// Save marked the requested list as saved even when the shelf left an app out (uninstalled before Save): the page
    /// showed an app Home didn't have, with Save switched off. The draft shows what the shelf kept.
    @Test func saveShowsTheAppsTheShelfKeptNotTheOnesAskedFor() {
        let store = HomeBuilderStore()
        store.draft = draft([HomeTile(.apps, .wide)], apps: ["com.apple.Safari"])
        store.draft?.addApps(["com.example.uninstalled"])
        store.save(liveApps: ["com.apple.Safari"], saveLayout: { _ in },
                   saveApps: { ids in ids.filter { $0 != "com.example.uninstalled" } })
        #expect(store.draft?.apps == ["com.apple.Safari"] && store.draft?.savedApps == ["com.apple.Safari"])
        #expect(store.draft?.hasChanges == false)
    }

    /// The preview hides tiles by the island's rule. The apps tile always shows on the island (its + button, even with
    /// no apps), so it shows in the preview whatever the draft's list holds.
    @Test func theAppsTileShowsInThePreviewEvenWithNoApps() {
        var d = draft([HomeTile(.apps, .wide), HomeTile(.weather, .small)], apps: ["com.apple.Safari"])
        d.removeApp("com.apple.Safari")
        let now = HomeTilesNow(kinds: [.weather: HomeTileNow(content: .empty, reason: "The weather hasn't loaded yet")])
        #expect(d.shownTiles(now).map(\.kind) == [.apps])
        #expect(d.hiddenTiles(now).map(\.tile.kind) == [.weather])
    }
}

@Suite("Home builder: shelves on the island", .serialized)
struct HomeShelfIslandTests {
    /// The island draws the switches the row holds, in its order (fewer switches, a narrower row).
    @Test @MainActor func theIslandDrawsTheRowsOwnSwitches() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        let two = HomeTile(.toggles, .wide, switches: [.mute, .darkMode])
        #expect(two.shownToggles == [.mute, .darkMode])
        #expect(HomeTile(.toggles, .wide).shownToggles == HomeQuickToggle.homeOrder)
        // Rendered: two segments, each half of the tile, with nothing drawn in the gap between them.
        let image = try! #require(HomeRender.bitmap(HomeTileView(tile: two).environmentObject(vm), width: 640, height: HomeGrid.cellHeight))
        let half = (640 - HomeSwitchMetrics.segmentSpacing) / 2
        #expect(HomeRender.brightPixels(image, in: CGRect(x: 0, y: 0, width: half, height: HomeGrid.cellHeight)) > 20)
        #expect(HomeRender.brightPixels(image, in: CGRect(x: half + HomeSwitchMetrics.segmentSpacing, y: 0, width: half, height: HomeGrid.cellHeight)) > 20)
        #expect(HomeRender.brightPixels(image, in: CGRect(x: half + 1, y: 0, width: HomeSwitchMetrics.segmentSpacing - 2, height: HomeGrid.cellHeight)) == 0)
        // Five picked on a Medium row: it holds the first three.
        #expect(HomeTile(.toggles, .medium, switches: HomeQuickToggle.allCases).shownToggles == [.darkMode, .keepAwake, .mute])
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

    /// In the demo and tests only Settings → Home's Save skipped the disk: a later remove or reset on the same shelf
    /// wrote the whole list, demo replacement included, into the person's settings.
    @Test @MainActor func aShelfThatNeverSavesStaysOffDiskAfterLaterChanges() {
        let before = UserDefaults.standard.object(forKey: "shelfBundleIDs") as? [String]
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        #expect(!vm.shelf.persists)
        let ids = ["com.apple.Safari", "com.apple.finder", "com.apple.Notes"].filter { AppShelf.makeApp($0) != nil }
        vm.setHomeApps(ids)
        if let first = vm.shelf.apps.first { vm.shelf.remove(first) }
        #expect(vm.shelf.apps.map(\.id) == Array(ids.dropFirst()))
        vm.shelf.reset()
        #expect(UserDefaults.standard.object(forKey: "shelfBundleIDs") as? [String] == before, "nothing written")
        let accepted = vm.setHomeApps(["com.apple.finder", "com.example.notInstalled"])
        #expect(accepted == vm.shelf.apps.map(\.id) && !accepted.contains("com.example.notInstalled"))
    }
}
