import Foundation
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
        store.edit(w, in: vm.homeLayouts, dynamicIsland: false)
        #expect(store.editedID(in: vm.homeLayouts) == w && store.draft?.layout == work)
        vm.updateHomeLayouts { $0.delete(w) }
        #expect(store.editedID(in: vm.homeLayouts) == HomeLayoutSet.firstID, "the picked layout is gone: the one in use")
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
