import AppKit
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// A small deterministic random source, so the sweep is the same on every run.
private struct LayoutsRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

/// Several named Home layouts: the list's own rules, saving and moving an older single layout over, switching from
/// Settings and Home, and the Shortcuts action and Focus filter (which may only pick one of your own layouts).
@Suite struct HomeLayoutSetTests {
    private let work = HomeLayout(tiles: [HomeTile(.todos, .medium), HomeTile(.timer, .small)])
    private let school = HomeLayout(tiles: [HomeTile(.nextEvent, .wide)])

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "HomeLayoutsTests-\(UUID())")! }

    /// Whatever goes in, the list comes out valid: never empty, ids well formed and unique, names clean, unique and
    /// short, at most `maxLayouts`, and the layout in use one of them.
    private func expectValid(_ set: HomeLayoutSet, _ context: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!set.layouts.isEmpty && set.layouts.count <= HomeLayoutSet.maxLayouts, "\(context)", sourceLocation: sourceLocation)
        #expect(set.layouts.allSatisfy { HomeLayoutSet.isValidID($0.id) }, "\(context)", sourceLocation: sourceLocation)
        #expect(Set(set.layouts.map(\.id)).count == set.layouts.count, "unique ids \(context)", sourceLocation: sourceLocation)
        #expect(Set(set.layouts.map { $0.name.lowercased() }).count == set.layouts.count, "unique names \(context)", sourceLocation: sourceLocation)
        #expect(set.layouts.allSatisfy { !$0.name.isEmpty && $0.name.count <= HomeLayoutSet.maxNameLength && HomeLayoutSet.cleanName($0.name) == $0.name },
                "clean names \(context)", sourceLocation: sourceLocation)
        #expect(set.layout(id: set.activeID) != nil, "\(context)", sourceLocation: sourceLocation)
        #expect(set.layouts.allSatisfy { $0.layout?.isEmpty != true }, "an empty layout is the standard one \(context)", sourceLocation: sourceLocation)
        if let before = set.beforeFocusID { #expect(set.layout(id: before) != nil && before != set.activeID, sourceLocation: sourceLocation) }
    }

    @Test func everyoneStartsWithOneEverydayLayout() {
        let set = HomeLayoutSet.single(nil)
        #expect(set.layouts.count == 1 && set.active.name == "Everyday" && set.active.layout == nil)
        #expect(set.activeID == HomeLayoutSet.firstID, "a fixed id, so a Focus filter set up before any save still finds it")
        #expect(!set.canDelete)
        expectValid(set)
    }

    @Test func addingDuplicatingRenamingAndDeleting() throws {
        var set = HomeLayoutSet.single(nil)
        let wAdded = set.add(name: "  Work\n", layout: work)
        let w = try #require(wAdded)
        #expect(set.layout(id: w)?.name == "Work" && set.layout(id: w)?.layout == work)
        #expect(set.activeID == HomeLayoutSet.firstID, "adding doesn't switch Home")
        let copyAdded = set.duplicate(w)
        let copy = try #require(copyAdded)
        #expect(set.layout(id: copy)?.name == "Work copy" && set.layout(id: copy)?.layout == work)
        #expect(set.layouts.map(\.id) == [HomeLayoutSet.firstID, w, copy], "the copy sits right after the original")
        do { let ok = set.duplicate(w); #expect(ok.flatMap { set.layout(id: $0)?.name } == "Work copy 2") }

        do { let ok = set.rename(copy, to: "work"); #expect(!ok, "names are unique, ignoring case") }
        do { let ok = set.rename(copy, to: "   "); #expect(!ok, "a name can't be blank") }
        #expect(set.renameProblem(copy, to: "WORK") != nil && set.renameProblem(copy, to: "") == "Type a name.")
        do { let ok = set.rename(copy, to: "School"); #expect(ok) }
        do { let ok = set.rename(copy, to: "School"); #expect(ok, "keeping its own name is fine") }
        #expect(set.layout(id: copy)?.name == "School")
        do { let ok = set.rename("no-such-layout", to: "X"); #expect(!ok) }

        do { let ok = set.activate(w); #expect(ok) }
        do { let ok = set.delete(w); #expect(ok) }
        #expect(set.layout(id: w) == nil && set.activeID == HomeLayoutSet.firstID, "deleting the one in use switches to the first")
        while set.layouts.count > 1 { let ok = set.delete(set.layouts.last!.id); #expect(ok) }
        do { let ok = set.delete(set.activeID); #expect(!ok, "the last layout can't be deleted") }
        do { let ok = set.delete("no-such-layout"); #expect(!ok) }
        expectValid(set)
    }

    @Test func theListIsCappedAndNamesAreCleanedAndShort() {
        var set = HomeLayoutSet.single(nil)
        for i in 0..<20 { set.add(name: "Layout", layout: i.isMultiple(of: 2) ? work : nil) }
        #expect(set.layouts.count == HomeLayoutSet.maxLayouts && !set.canAdd)
        let extra = set.add(name: "One more", layout: nil), extraCopy = set.duplicate(set.activeID)
        #expect(extra == nil && extraCopy == nil)
        expectValid(set, "full")

        let long = String(repeating: "Très long nom ", count: 10)
        var named = HomeLayoutSet.single(nil)
        named.add(name: long + "\u{0007}\t\r\n", layout: nil)
        named.add(name: long, layout: nil)
        #expect(named.layouts[1].name.count <= HomeLayoutSet.maxNameLength)
        #expect(named.layouts[2].name.hasSuffix(" 2") && named.layouts[2].name.count <= HomeLayoutSet.maxNameLength)
        #expect(HomeLayoutSet.cleanName("a\u{0000}b\u{200B}") != nil)
        #expect(HomeLayoutSet.cleanName("\n\t ") == nil)
        expectValid(named, "names")
    }

    @Test func badIdsAreRefused() {
        for id in ["", "../x", "has space", "emoji😀", String(repeating: "a", count: 65), "x;rm"] {
            #expect(!HomeLayoutSet.isValidID(id), "\(id)")
            var set = HomeLayoutSet.single(nil)
            let added = set.add(name: "A", layout: nil, id: id), activated = set.activate(id), focused = set.applyFocus(id)
            #expect(added == nil && !activated && !focused && set.activeID == HomeLayoutSet.firstID)
        }
        // Built from anything, the list drops bad and repeated ids and falls back to the first layout.
        let set = HomeLayoutSet(layouts: [
            SavedHomeLayout(id: "bad id", name: "Bad", layout: nil),
            SavedHomeLayout(id: "a", name: "", layout: HomeLayout(tiles: [])),
            SavedHomeLayout(id: "a", name: "Again", layout: nil),
            SavedHomeLayout(id: "b", name: "A", layout: work),
        ], activeID: "missing", beforeFocusID: "also-missing")
        #expect(set.layouts.map(\.id) == ["a", "b"] && set.activeID == "a" && set.beforeFocusID == nil)
        #expect(set.layouts[0].name == "Layout 1" && set.layouts[0].layout == nil)
        expectValid(set)
        expectValid(HomeLayoutSet(layouts: [], activeID: nil), "empty")
    }

    @Test func randomEditsAlwaysLeaveAValidList() {
        var rng = LayoutsRandom(state: 17)
        for run in 0..<30 {
            var set = HomeLayoutSet.single(nil)
            for _ in 0..<40 {
                let id = set.layouts.randomElement(using: &rng)!.id
                switch Int.random(in: 0..<8, using: &rng) {
                case 0: set.add(name: ["Work", "work", "", " School ", "A\nB"].randomElement(using: &rng)!, layout: Bool.random(using: &rng) ? work : nil)
                case 1: set.duplicate(id)
                case 2: set.rename(id, to: ["Work", "Gym", "", "x"].randomElement(using: &rng)!)
                case 3: set.delete(id)
                case 4: set.activate(id)
                case 5: set.applyFocus(id)
                case 6: set.endFocus()
                default: set.setTiles(Bool.random(using: &rng) ? school : HomeLayout(tiles: []), for: id)
                }
                expectValid(set, "run \(run)")
                #expect(set.encoded().flatMap(HomeLayoutSet.decode) == set, "saves and loads back, run \(run)")
            }
        }
    }

    // MARK: Focus

    @Test func aFocusSwitchesHomeAndPutsItBackWhenItEnds() throws {
        var set = HomeLayoutSet.single(nil)
        let wAdded = set.add(name: "Work", layout: work)
        let w = try #require(wAdded)
        let sAdded = set.add(name: "School", layout: school)
        let s = try #require(sAdded)
        set.applyFocus(w)
        #expect(set.activeID == w && set.beforeFocusID == HomeLayoutSet.firstID)
        set.applyFocus(s) // straight from one Focus to another
        #expect(set.activeID == s && set.beforeFocusID == HomeLayoutSet.firstID, "still goes back to the original")
        set.endFocus()
        #expect(set.activeID == HomeLayoutSet.firstID && set.beforeFocusID == nil)

        set.applyFocus(w)
        set.activate(s) // the person picks one meanwhile: their choice stays
        set.endFocus()
        #expect(set.activeID == s)

        set.applyFocus(w)
        set.delete(s) // the layout to go back to is gone
        set.endFocus()
        #expect(set.activeID == w, "nothing to go back to: Home stays")

        var plain = HomeLayoutSet.single(nil)
        plain.endFocus()
        #expect(plain == .single(nil), "a Focus ending that never switched Home changes nothing")
    }

    // MARK: Saving and moving over

    @Test func anOlderSingleLayoutBecomesEveryday() {
        let d = defaults()
        HomeLayoutStore.save(work, to: d) // what Notchy 1.28 saved
        let set = HomeLayoutsStore.load(from: d)
        #expect(set.layouts.count == 1 && set.active.name == "Everyday" && set.active.layout == work)
        #expect(set.activeID == HomeLayoutSet.firstID)
        #expect(HomeLayoutsStore.load(from: d) == set, "the same every time, before anything is saved")
        #expect(HomeLayoutsStore.load(from: defaults()) == .single(nil), "nothing saved: Everyday with the standard tiles")
    }

    @Test func savingKeepsTheLayoutInUseReadableByOlderVersions() throws {
        let d = defaults()
        var set = HomeLayoutsStore.load(from: d)
        let wAdded = set.add(name: "Work", layout: work)
        let w = try #require(wAdded)
        set.activate(w)
        HomeLayoutsStore.save(set, to: d)
        #expect(HomeLayoutsStore.load(from: d) == set)
        #expect(HomeLayoutStore.load(from: d) == work, "an older Notchy shows the layout in use")
        set.activate(HomeLayoutSet.firstID)
        HomeLayoutsStore.save(set, to: d)
        #expect(d.data(forKey: HomeLayoutStore.key) == nil, "the standard tiles save as nothing under the old key")
        #expect(HomeLayoutsStore.load(from: d).activeID == HomeLayoutSet.firstID, "the list wins over the old key")
    }

    @Test func damagedSavedDataNeverLosesEverything() throws {
        let d = defaults()
        HomeLayoutStore.save(school, to: d)
        for junk in [Data("nope".utf8), Data("{}".utf8), Data(#"{"version":1,"layouts":[]}"#.utf8),
                     Data(#"{"version":1,"layouts":[{"id":"bad id"}]}"#.utf8), Data(count: 300 * 1024)] {
            d.set(junk, forKey: HomeLayoutsStore.key)
            #expect(HomeLayoutsStore.load(from: d) == .single(school), "unreadable: falls back to the older layout")
        }
        // One bad entry (wrong types, bad tiles) never loses the rest, and a newer version's extra fields are ignored.
        let json = #"""
        {"version":7,"active":"w","future":true,"layouts":[
          {"id":"w","name":"Work","layout":null},
          42,
          {"id":"x","name":"Broken tiles","layout":"bm9wZQ=="},
          {"id":5,"name":"Wrong id type"}
        ]}
        """#
        d.set(Data(json.utf8), forKey: HomeLayoutsStore.key)
        let set = HomeLayoutsStore.load(from: d)
        #expect(set.layouts.map(\.id) == ["w", "x"] && set.activeID == "w")
        #expect(set.layout(id: "x")?.layout == nil, "tiles that can't be read show the standard tiles")
    }
}

/// The view model: switching layouts changes what Home draws, saving into one layout leaves the others alone, and
/// nothing is written in tests or the demo.
@Suite @MainActor struct HomeLayoutSwitchingTests {
    private let work = HomeLayout(tiles: [HomeTile(.todos, .medium), HomeTile(.timer, .small)])

    @Test func switchingTheLayoutInUseUpdatesTheIsland() throws {
        let before = UserDefaults.standard.data(forKey: HomeLayoutsStore.key)
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let wAdded = vm.updateHomeLayouts { $0.add(name: "Work", layout: work) }
        let w = try #require(wAdded)
        #expect(vm.homeLayout == nil, "adding a layout doesn't change Home")
        #expect(vm.selectHomeLayout(w))
        #expect(vm.homeLayout == work && vm.activeHomeLayout == work)
        #expect(!vm.selectHomeLayout("not-a-layout") && vm.homeLayouts.activeID == w)

        // Saving into a layout that isn't in use leaves Home alone; saving into the one in use updates it.
        let school = HomeLayout(tiles: [HomeTile(.nextEvent, .wide)])
        vm.setHomeLayout(school, forLayout: HomeLayoutSet.firstID)
        #expect(vm.homeLayout == work)
        vm.setHomeLayout(school)
        #expect(vm.homeLayout == school && vm.homeLayouts.layout(id: w)?.layout == school)
        #expect(vm.homeLayouts.layout(id: HomeLayoutSet.firstID)?.layout == school)

        #expect(vm.applyFocusHomeLayout(HomeLayoutSet.firstID) && vm.homeLayouts.activeID == HomeLayoutSet.firstID)
        #expect(vm.applyFocusHomeLayout(nil) && vm.homeLayouts.activeID == w, "the Focus ended: back to Work")

        // Deleting the layout in use: Home shows the first remaining one.
        vm.updateHomeLayouts { $0.delete(w) }
        #expect(vm.homeLayout == school && vm.homeLayouts.activeID == HomeLayoutSet.firstID)
        #expect(UserDefaults.standard.data(forKey: HomeLayoutsStore.key) == before, "nothing written in tests")
    }

    @Test func theEditRowShowsTheLayoutMenuOnlyWithMoreThanOneLayout() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        DemoData.apply(to: vm)
        DemoData.apply(state: "home", on: vm)
        #expect(vm.homeLayouts.layouts.count == 1)
        DemoData.apply(state: "home-custom", on: vm)
        #expect(vm.homeLayouts.layouts.count == 3 && vm.homeLayouts.active.name == "Work")
        #expect(vm.homeLayout == .demoSample, "the demo's custom Home is the Work layout")
        DemoData.apply(state: "home", on: vm)
        #expect(vm.homeLayouts.layouts.count == 1 && vm.homeLayout == nil, "later shots don't show the menu")
        vm.collapse()
    }

    @Test func theBuilderEditsThePickedLayout() throws {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let wAdded = vm.updateHomeLayouts { $0.add(name: "Work", layout: work) }
        let w = try #require(wAdded)
        let store = HomeBuilderStore()
        #expect(store.editedID(in: vm.homeLayouts) == HomeLayoutSet.firstID, "nothing picked: the layout in use")
        store.edit(w, in: vm.homeLayouts, dynamicIsland: false, apps: [])
        #expect(store.editedID(in: vm.homeLayouts) == w && store.draft?.layout == work)
        vm.updateHomeLayouts { $0.delete(w) }
        #expect(store.editedID(in: vm.homeLayouts) == HomeLayoutSet.firstID, "the picked layout is gone: the one in use")
    }
}

/// Review findings on layouts after merging the Home builder's tile services and switches/apps editing: each test is
/// named for what went wrong.
@Suite @MainActor struct HomeLayoutsReviewTests {
    private let weather = HomeLayout(tiles: [HomeTile(.weather, .medium), HomeTile(.todos, .medium)])
    private let plain = HomeLayout(tiles: [HomeTile(.todos, .medium), HomeTile(.timer, .small)])

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "HomeLayoutsReview-\(UUID())")! }

    /// Switching to a layout with a Weather tile (Settings, the island's menu, Shortcuts or a Focus) didn't start the
    /// weather service with the Weather tab off, because only the builder's Save went through `setHomeLayout`.
    @Test func switchingToALayoutWithAWeatherTileStartsItsService() throws {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        vm.setDemoTabs([.home, .calendar]) // the Weather tab off (never saved)
        vm.setHomeLayout(plain)
        let wAdded = vm.updateHomeLayouts { $0.add(name: "Outside", layout: weather) }
        let w = try #require(wAdded)
        #expect(vm.featureServices.weather == .off)
        for pick in ["Settings", "Focus"] {
            if pick == "Focus" { #expect(vm.applyFocusHomeLayout(w)) } else { #expect(vm.selectHomeLayout(w)) }
            #expect(vm.featureServices.weather != .off, "\(pick)")
            if pick == "Focus" { vm.applyFocusHomeLayout(nil) } else { vm.selectHomeLayout(HomeLayoutSet.firstID) }
            #expect(vm.featureServices.weather == .off, "\(pick): back to a layout without one")
        }
    }

    /// Every switch saves where the view model's Home layouts are saved (never the person's settings in tests), as the
    /// current tile format (the switches row's own switches, version 2), and reads back through the same validation.
    @Test func switchingSavesThroughTheViewModelsDefaultsInTheCurrentFormat() throws {
        let d = defaults()
        let before = UserDefaults.standard.data(forKey: HomeLayoutsStore.key)
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true, homeDefaults: d)
        let row = HomeLayout(tiles: [HomeTile(.toggles, .medium, switches: [.mute, .darkMode]), HomeTile(.todos, .medium)])
        let wAdded = vm.updateHomeLayouts { $0.add(name: "Work", layout: row) }
        let w = try #require(wAdded)
        #expect(vm.selectHomeLayout(w))
        #expect(UserDefaults.standard.data(forKey: HomeLayoutsStore.key) == before, "the person's settings untouched")

        let saved = HomeLayoutsStore.load(from: d)
        #expect(saved == vm.homeLayouts && saved.active.layout == row)
        #expect(saved.active.layout?.tiles.first?.switches == [.mute, .darkMode], "the row keeps its switches, in order")
        let tiles = try #require(row.encoded())
        let json = try #require(try JSONSerialization.jsonObject(with: tiles) as? [String: Any])
        #expect(json["version"] as? Int == HomeLayout.currentVersion && HomeLayout.currentVersion >= 2)
        #expect(HomeLayoutStore.load(from: d) == row, "the old key holds the layout in use, for older versions")

        // A relaunch reads the same layouts back.
        let relaunched = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true, homeDefaults: d)
        #expect(relaunched.homeLayouts == vm.homeLayouts && relaunched.homeLayout == row)
    }

    /// A layout saved with a switch both in the row and on its own tile (as 1.27 could) is read back with the switch in
    /// one place, like a single saved layout.
    @Test func savedLayoutsAreValidatedLikeASingleLayout() throws {
        let twice = HomeLayout(tiles: [HomeTile(.toggles, .small, toggle: .mute), HomeTile(.toggles, .medium)])
        let data = try #require(twice.encoded())
        let raw = #"{"version":1,"active":"w","layouts":[{"id":"w","name":"Work","layout":"\#(data.base64EncodedString())"}]}"#
        let set = try #require(HomeLayoutSet.decode(Data(raw.utf8)))
        #expect(set.active.layout == HomeLayout.decode(data))
        let row = try #require(set.active.layout?.tiles.first { $0.isSwitchesRow })
        #expect(!row.switches.contains(.mute), "mute has its own tile, so it isn't in the row too")
    }

    /// Duplicate copied the saved layout and threw away the editor's unsaved changes without asking.
    @Test func duplicateKeepsTheEditorsUnsavedChanges() throws {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        vm.setHomeLayout(plain)
        let store = HomeBuilderStore()
        store.edit(HomeLayoutSet.firstID, in: vm.homeLayouts, dynamicIsland: false, apps: ["com.apple.Safari"])
        store.draft?.add(.battery)
        store.draft?.addApps(["com.apple.mail"])
        let edited = try #require(store.draft?.layout)
        #expect(edited != plain)

        let copy = try #require(store.duplicateEdited(on: vm))
        #expect(vm.homeLayouts.layout(id: copy)?.layout == edited, "the copy holds what the editor showed")
        #expect(vm.homeLayouts.layout(id: copy)?.name == "Everyday copy")
        #expect(vm.homeLayouts.layout(id: HomeLayoutSet.firstID)?.layout == plain, "the original keeps its saved tiles")
        #expect(store.editedID(in: vm.homeLayouts) == copy && store.draft?.layout == edited)
        #expect(store.draft?.layoutChanged == false, "the copy's tiles are saved")
        #expect(store.draft?.apps == ["com.apple.Safari", "com.apple.mail"] && store.draft?.appsChanged == true,
                "unsaved app changes stay unsaved, not lost")

        // New Layout does the same.
        store.draft?.add(.volume)
        let edited2 = try #require(store.draft?.layout)
        let new = try #require(store.addLayout(named: "School", on: vm))
        #expect(vm.homeLayouts.layout(id: new)?.layout == edited2 && store.editedID(in: vm.homeLayouts) == new)
        #expect(vm.homeLayouts.layout(id: copy)?.layout == edited, "the copy keeps its saved tiles")
    }

    /// Home's Edit button could open Settings → Home on a layout picked there earlier, not the one Home showed.
    @Test func theEditButtonOpensTheLayoutInUse() throws {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let wAdded = vm.updateHomeLayouts { $0.add(name: "Work", layout: plain) }
        let w = try #require(wAdded)
        let store = HomeBuilderStore()
        store.edit(w, in: vm.homeLayouts, dynamicIsland: false, apps: []) // picked in Settings, then closed
        #expect(vm.homeLayouts.activeID == HomeLayoutSet.firstID)
        store.pageOpened(in: vm.homeLayouts) // Edit on Home: no unsaved changes
        #expect(store.editedID(in: vm.homeLayouts) == HomeLayoutSet.firstID, "the layout Home shows")

        // With unsaved changes the page stays on the layout they belong to, so they're never lost.
        store.edit(w, in: vm.homeLayouts, dynamicIsland: false, apps: [])
        store.draft?.add(.battery)
        store.pageOpened(in: vm.homeLayouts)
        #expect(store.editedID(in: vm.homeLayouts) == w)
    }

    /// Save in Settings → Home acts on the layout being edited: its tiles (switches row included) go into that layout
    /// only, and the apps go to the one shared app list.
    @Test func saveActsOnTheLayoutBeingEdited() throws {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let wAdded = vm.updateHomeLayouts { $0.add(name: "Work", layout: plain) }
        let w = try #require(wAdded)
        let store = HomeBuilderStore()
        store.edit(w, in: vm.homeLayouts, dynamicIsland: false, apps: vm.homeBuilderApps)
        store.draft?.add(.toggles)
        store.draft?.removeSwitch(.mute)
        let edited = try #require(store.draft?.layout)
        store.save(liveApps: vm.homeBuilderApps,
                   saveLayout: { vm.setHomeLayout($0, forLayout: store.editedID(in: vm.homeLayouts)) },
                   saveApps: { vm.setHomeApps($0) })
        #expect(vm.homeLayouts.layout(id: w)?.layout == edited)
        #expect(vm.homeLayouts.layout(id: w)?.layout?.tiles.first { $0.isSwitchesRow }?.switches.contains(.mute) == false)
        #expect(vm.homeLayout == nil && vm.homeLayouts.activeID == HomeLayoutSet.firstID, "Home (Everyday) unchanged")
        #expect(store.draft?.hasChanges == false)
    }

    /// A layout edited in an older Notchy (after a downgrade) was lost on upgrading again: the list's saved copy won.
    @Test func aLayoutEditedInAnOlderVersionIsKept() throws {
        let d = defaults()
        var set = HomeLayoutSet.single(plain)
        let wAdded = set.add(name: "Work", layout: weather)
        let w = try #require(wAdded)
        set.activate(w)
        HomeLayoutsStore.save(set, to: d)
        #expect(HomeLayoutsStore.load(from: d) == set, "nothing changed elsewhere: read as saved")

        let older = HomeLayout(tiles: [HomeTile(.battery, .small), HomeTile(.nextEvent, .wide)])
        HomeLayoutStore.save(older, to: d) // the older Notchy saves its one layout
        let loaded = HomeLayoutsStore.load(from: d)
        #expect(loaded.activeID == w && loaded.active.layout == older, "adopted into the layout in use")
        #expect(loaded.layout(id: HomeLayoutSet.firstID)?.layout == plain, "the others are untouched")

        HomeLayoutStore.save(nil, to: d) // Reset to Default there
        #expect(HomeLayoutsStore.load(from: d).active.layout == nil)
    }

    /// The island's layout menu ("Work ⌄") made the Edit row taller, so Home jumped when a second layout was added.
    @Test func theLayoutMenuKeepsTheEditRowsHeight() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        vm.demoSetHomeLayouts(HomeLayoutSet.demoSample)
        #expect(vm.homeLayouts.layouts.count > 1)
        let row = HomeEditRow().environmentObject(vm).frame(width: 300).fixedSize(horizontal: false, vertical: true)
        #expect(NSHostingView(rootView: row).fittingSize.height == NotchViewModel.homeEditRowHeight)
        let menu = HomeLayoutMenu().environmentObject(vm).fixedSize()
        #expect(NSHostingView(rootView: menu).fittingSize.height <= NotchViewModel.homeEditRowHeight)
    }
}

/// "Set Notchy Home layout" and the "Notchy Home layout" Focus filter. They share `HomeLayoutIntentTarget`'s static
/// state, so they run one at a time.
@Suite(.serialized) @MainActor struct HomeLayoutIntentTests {
    private let work = HomeLayout(tiles: [HomeTile(.todos, .medium)])

    private func setUp() throws -> (NotchViewModel, String) {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let wAdded = vm.updateHomeLayouts { $0.add(name: "Work", layout: work) }
        let w = try #require(wAdded)
        HomeLayoutIntentTarget.viewModel = vm
        return (vm, w)
    }

    @Test func theShortcutsActionSelectsTheLayout() async throws {
        let (vm, w) = try setUp()
        defer { HomeLayoutIntentTarget.viewModel = nil }
        var intent = SetHomeLayoutIntent()
        intent.layout = HomeLayoutEntity(id: w, name: "Work")
        _ = try await intent.perform()
        #expect(vm.homeLayouts.activeID == w && vm.homeLayout == work)
        #expect(vm.homeLayouts.beforeFocusID == nil, "a shortcut is the person's own pick")
    }

    @Test func unknownLayoutsAreRefusedAndChangeNothing() async throws {
        let (vm, _) = try setUp()
        defer { HomeLayoutIntentTarget.viewModel = nil }
        let before = vm.homeLayouts
        for id in ["deleted-layout", "", "../../etc", String(repeating: "x", count: 500)] {
            var intent = SetHomeLayoutIntent()
            intent.layout = HomeLayoutEntity(id: id, name: "Work") // a matching name doesn't help
            await #expect(throws: HomeLayoutIntentError.self) { _ = try await intent.perform() }
            var filter = HomeLayoutFocusFilter()
            filter.layout = HomeLayoutEntity(id: id, name: "Work")
            await #expect(throws: HomeLayoutIntentError.self) { _ = try await filter.perform() }
        }
        #expect(vm.homeLayouts == before)
    }

    @Test func theFocusFilterSwitchesAndRestores() async throws {
        let (vm, w) = try setUp()
        defer { HomeLayoutIntentTarget.viewModel = nil }
        var filter = HomeLayoutFocusFilter()
        filter.layout = HomeLayoutEntity(id: w, name: "Work")
        _ = try await filter.perform()
        #expect(vm.homeLayouts.activeID == w && vm.homeLayouts.beforeFocusID == HomeLayoutSet.firstID)
        // The Focus ends: the system runs the filter again with no layout.
        _ = try await HomeLayoutFocusFilter().perform()
        #expect(vm.homeLayouts.activeID == HomeLayoutSet.firstID && vm.homeLayout == nil)
    }

    @Test func thePickersListOnlyYourOwnLayouts() async throws {
        let (vm, w) = try setUp()
        defer { HomeLayoutIntentTarget.viewModel = nil }
        let query = HomeLayoutQuery()
        let suggested = try await query.suggestedEntities()
        #expect(suggested.map(\.id) == vm.homeLayouts.layouts.map(\.id))
        #expect(suggested.map(\.name) == ["Everyday", "Work"])
        let found = try await query.entities(for: [w, "made-up", HomeLayoutSet.firstID])
        #expect(found.map(\.id) == [w, HomeLayoutSet.firstID], "unknown ids find nothing")
    }

    /// Before the view model exists (the system launched Notchy just to run the action), the action changes the saved
    /// layouts, which the view model then loads.
    @Test func withoutTheViewModelTheSavedLayoutsChange() async throws {
        let d = UserDefaults(suiteName: "HomeLayoutIntentTests-\(UUID())")!
        var set = HomeLayoutSet.single(nil)
        let wAdded = set.add(name: "Work", layout: work)
        let w = try #require(wAdded)
        HomeLayoutsStore.save(set, to: d)
        HomeLayoutIntentTarget.viewModel = nil
        HomeLayoutIntentTarget.defaults = d
        defer { HomeLayoutIntentTarget.defaults = .standard }
        var intent = SetHomeLayoutIntent()
        intent.layout = HomeLayoutEntity(id: w, name: "Work")
        _ = try await intent.perform()
        #expect(HomeLayoutsStore.load(from: d).activeID == w)
        intent.layout = HomeLayoutEntity(id: "gone", name: "Gone")
        await #expect(throws: HomeLayoutIntentError.self) { _ = try await intent.perform() }
        #expect(HomeLayoutsStore.load(from: d).activeID == w)
    }

    @Test func everyAppIntentsTypeIsKeptForTheSystem() {
        #expect(NotchyAppIntents.types.count == 4)
        #expect(SetHomeLayoutIntent.title.key == "Set Notchy Home layout")
        #expect(HomeLayoutFocusFilter.title.key == "Notchy Home layout")
    }
}
