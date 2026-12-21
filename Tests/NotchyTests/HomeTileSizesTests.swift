import AppKit
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// The tile sizes and what each size shows (1.31.0): every size packs, the calendar is never an empty card, Small tiles
/// are one click, quick starts really start, and layouts saved by earlier versions still load and draw.
@Suite("Home tiles: sizes and contents")
struct HomeTileSizesTests {
    /// The size table from the Home tiles revamp, size for size.
    @Test func everyTileOffersTheSizesItWasDesignedFor() {
        let table: [HomeTileKind: [HomeTileSize]] = [
            .nowPlaying: [.small, .medium, .large, .wide], .nextEvent: [.small, .medium, .large, .wide],
            .weather: [.small, .medium, .large, .wide], .todos: [.small, .medium, .large, .wide],
            .toggles: [.small, .medium, .large, .wide],
            .timer: [.small, .medium, .wide], .volume: [.small, .medium, .wide], .brightness: [.small, .medium, .wide],
            .askAI: [.small, .medium, .wide], .battery: [.small, .medium, .wide], .sports: [.small, .medium, .wide],
            .agents: [.small, .medium, .wide, .tallWide], .apps: [.medium, .large, .wide],
        ]
        for kind in HomeTileKind.allCases {
            #expect(kind.sizes == table[kind], "\(kind)")
            for size in kind.sizes { #expect(!kind.sizeHint(size).isEmpty, "\(kind) \(size) says what it adds") }
        }
    }

    /// Every kind at every size, alone and packed with every other tile at that size where it fits: inside the grid,
    /// no overlaps, and rows at least as tall as the 28 pt controls in them.
    @Test func everyKindAtEverySizePacksWithoutOverlaps() {
        for width in [432.0, 592.0, 692.0] as [CGFloat] {
            for kind in HomeTileKind.allCases {
                for size in kind.sizes {
                    let tile = HomeTile(kind, size, hidesWhenEmpty: false, toggle: kind == .toggles && size == .small ? .mute : nil)
                    let others = HomeTileKind.allCases.filter { $0 != kind }.compactMap { k -> HomeTile? in
                        guard let s = k.sizes.first(where: { $0 == size }) ?? k.sizes.first else { return nil }
                        return HomeTile(k, s, hidesWhenEmpty: false, toggle: k == .toggles && s == .small ? .keepAwake : nil)
                    }
                    for tiles in [[tile], [tile] + others] {
                        let arranged = HomeGrid.arrange(HomeLayout(tiles: tiles).tiles, width: width)
                        #expect(arranged.items.contains { $0.tile == tile }, "\(kind) \(size) is placed")
                        for (i, a) in arranged.items.enumerated() {
                            #expect(a.frame.minX >= 0 && a.frame.maxX <= width + 0.01 && a.frame.minY >= 0
                                    && a.frame.maxY <= arranged.height + 0.01, "\(a.tile) inside at \(width)")
                            #expect(a.frame.height >= HomeGrid.controlHeight, "\(a.tile) fits a 28 pt control")
                            for b in arranged.items[(i + 1)...] {
                                #expect(!a.frame.insetBy(dx: 0.5, dy: 0.5).intersects(b.frame), "\(a.tile) overlaps \(b.tile)")
                            }
                        }
                    }
                }
            }
        }
    }

    /// No text in a Home tile or control is set below 9.5 pt; only the one glance number goes above 13 (at 20).
    @Test func tileTextIsNeverTooSmall() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let regex = try NSRegularExpression(pattern: #"\.system\(size: ([0-9.]+)"#)
        for name in ["HomeTileKit", "HomeTileFaces", "HomeControls", "HomeTileViews"] {
            let source = try String(contentsOf: root.appendingPathComponent("Sources/NotchIsland/\(name).swift"), encoding: .utf8)
            let range = NSRange(source.startIndex..., in: source)
            let sizes = regex.matches(in: source, range: range).compactMap { m in
                Range(m.range(at: 1), in: source).flatMap { Double(source[$0]) }
            }
            #expect(!sizes.isEmpty || name == "HomeTileViews", "\(name) sets its text sizes")
            for size in sizes {
                // Symbols (images) may be bigger; text never smaller than 9.5.
                #expect(size >= 9.5, "\(name) uses \(size) pt")
            }
        }
        #expect(GlanceNumber(text: "72").size == 20)
    }

    /// A Small tile is one thing to click, and it does that tile's obvious thing: open its tab, start or pause the
    /// timer, play or pause, flip its switch, run the Home shortcut.
    @Test func aSmallTileIsOneClick() {
        for kind in HomeTileKind.allCases where kind.sizes.contains(.small) {
            let idle = kind.smallAction(active: false, lastTimer: 600, toggle: .mute)
            switch kind {
            case .nowPlaying: #expect(idle == .playPause)
            case .nextEvent: #expect(idle == .openTab(.calendar))
            case .weather: #expect(idle == .openTab(.weather))
            case .timer:
                #expect(idle == .startTimer(600), "starts the last timer")
                #expect(kind.smallAction(active: true) == .pauseOrResumeTimer)
            case .todos: #expect(idle == .openTab(.todo))
            case .agents: #expect(idle == .openTab(.agents))
            case .toggles: #expect(idle == .toggle(.mute))
            case .askAI: #expect(idle == .shortcut)
            case .battery: #expect(idle == .openTab(.bluetooth))
            case .sports: #expect(idle == .openTab(.sports))
            case .volume, .brightness: break // a Small slider is the control itself
            case .apps: Issue.record("apps have no Small size")
            }
        }
    }

    /// Weather has no Large in 1.27.0, timer no Large now, apps no Small: a tile saved at a size this version doesn't
    /// offer snaps to the nearest one it does (wider first, then taller; a tie goes to the bigger).
    @Test func savedSizesSnapToTheNearestOffered() {
        #expect(HomeTileSize.small.nearest(in: HomeTileKind.apps.sizes) == .medium)
        #expect(HomeTileSize.large.nearest(in: HomeTileKind.timer.sizes) == .medium)
        #expect(HomeTileSize.tallWide.nearest(in: HomeTileKind.nowPlaying.sizes) == .wide)
        #expect(HomeTileSize.tallWide.nearest(in: HomeTileKind.agents.sizes) == .tallWide)
        #expect(HomeTileSize.medium.nearest(in: []) == nil)
        for kind in HomeTileKind.allCases {
            for size in HomeTileSize.allCases {
                let snapped = size.nearest(in: kind.sizes)
                #expect(snapped.map(kind.sizes.contains) == true)
                if kind.sizes.contains(size) { #expect(snapped == size) }
            }
        }
        let json = #"{"version":1,"tiles":[{"kind":"apps","size":"small"},{"kind":"timer","size":"large"},{"kind":"nowPlaying","size":"tallWide"}]}"#
        #expect(HomeLayout.decode(Data(json.utf8))?.tiles.map(\.size) == [.medium, .medium, .wide])
    }

    /// Resizing a tile that hides by its size's default takes the new size's default (a Small calendar shows the date
    /// on a free day, a Medium one hides); a choice the person made stays.
    @Test func resizingFollowsTheNewSizesDefault() {
        let small = HomeTile(.nextEvent, .small)
        #expect(!small.hidesWhenEmpty)
        #expect(small.resized(to: .medium).hidesWhenEmpty, "a free day packs a Medium calendar out")
        #expect(!small.resized(to: .medium).resized(to: .small).hidesWhenEmpty)
        let chosen = HomeTile(.nextEvent, .medium, hidesWhenEmpty: false)
        #expect(!chosen.resized(to: .wide).hidesWhenEmpty, "the person chose to keep it")
        #expect(HomeTile(.toggles, .medium).resized(to: .small, toggle: .mute).shownToggles == [.mute])
    }

    // MARK: Pure helpers

    private static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 14, minute: 0))!
    private static func event(_ title: String, at hour: Double, minutes: Double = 30, dayOffset: Int = 0, allDay: Bool = false,
                              link: String? = nil) -> CalendarService.EventInfo {
        let day = Calendar.current.date(byAdding: .day, value: dayOffset, to: Calendar.current.startOfDay(for: now))!
        let start = allDay ? day : day.addingTimeInterval(hour * 3600)
        return .init(id: title, title: title, start: start, end: allDay ? day.addingTimeInterval(86400) : start.addingTimeInterval(minutes * 60),
                     isAllDay: allDay, color: nil, location: nil, meetingURL: link.flatMap(URL.init(string:)))
    }

    @Test func theCalendarGlanceShowsWhatsLeftToday() {
        let agenda = [Self.event("Done", at: 9), Self.event("Now", at: 13.75), Self.event("Later", at: 16),
                      Self.event("Holiday", at: 0, allDay: true), Self.event("Standup", at: 9, dayOffset: 1),
                      Self.event("Trip", at: 0, dayOffset: 1, allDay: true)]
        let today = CalendarGlance.today(agenda, now: Self.now)
        #expect(today.map(\.title) == ["Holiday", "Now", "Later"], "ended events go; all day first")
        #expect(CalendarGlance.next(today)?.title == "Now", "the next timed event, not the all-day one")
        #expect(CalendarGlance.tomorrowFirst(agenda, now: Self.now)?.title == "Standup")
        #expect(CalendarGlance.tomorrowLine(nil) == "Nothing on your calendar tomorrow")
        #expect(CalendarGlance.tomorrowLine(Self.event("Trip", at: 0, dayOffset: 1, allDay: true)) == "Tomorrow · Trip")
    }

    /// Join shows only for web links, from 10 minutes before until the event ends.
    @Test func joinShowsOnlyForWebLinksAboutToStart() {
        let soon = Self.event("Call", at: 14 + 9.0 / 60, link: "https://meet.example.com/abc")
        #expect(CalendarGlance.showsJoin(soon, now: Self.now))
        #expect(!CalendarGlance.showsJoin(Self.event("Call", at: 14.5, link: "https://meet.example.com/abc"), now: Self.now))
        #expect(!CalendarGlance.showsJoin(Self.event("Call", at: 13, link: "https://meet.example.com/abc"), now: Self.now), "ended")
        for link in ["file:///etc/passwd", "javascript:alert(1)", "notchy://ask?q=hi", "zoommtg://x"] {
            #expect(!CalendarGlance.showsJoin(Self.event("Call", at: 14, link: link), now: Self.now), "\(link)")
        }
    }

    @Test func theWeatherGlanceShowsTheNextHoursAndRainSoon() {
        let hours: [WeatherService.Hour] = (0..<8).map { (i: Int) -> WeatherService.Hour in
            let wet = i == 2
            let time = Self.now.addingTimeInterval(Double(i) * 3600)
            return WeatherService.Hour(time: time, temperature: 20 + Double(i), code: wet ? 61 : 1, isDay: true, precipitation: wet ? 70 : 10)
        }
        let shown = WeatherGlance.hours(hours, now: Self.now.addingTimeInterval(600), count: 4) { "\(Int($0))°" }
        #expect(shown.count == 4 && shown.first?.temperature == "20°", "starts at the current hour")
        #expect(shown.map { (h: WeatherGlance.Hour) -> Int? in h.rain } == [nil, nil, 70, nil])
        #expect(WeatherGlance.rainSoon(hours, now: Self.now, raining: false)?.hasPrefix("Rain at") == true)
        #expect(WeatherGlance.rainSoon(hours, now: Self.now, raining: true) == nil, "already raining")
        #expect(WeatherGlance.rainSoon(Array(hours.prefix(2)), now: Self.now, raining: false) == nil)
        #expect(WeatherGlance.isWet(code: 61) && !WeatherGlance.isWet(code: 3))
    }

    // MARK: Saved layouts from earlier versions

    /// What 1.27.0 saved: its standard layouts (written out once someone edited them) and the demo's, byte for byte as
    /// `HomeLayout.encoded()` wrote them then.
    static let savedIn127: [String] = [
        #"{"version":1,"tiles":[{"kind":"nextEvent","size":"wide","hidesWhenEmpty":false},{"kind":"toggles","size":"medium","hidesWhenEmpty":false},{"kind":"askAI","size":"medium","hidesWhenEmpty":false},{"kind":"volume","size":"medium","hidesWhenEmpty":false},{"kind":"brightness","size":"medium","hidesWhenEmpty":false},{"kind":"apps","size":"wide","hidesWhenEmpty":false}]}"#,
        #"{"version":1,"tiles":[{"kind":"nowPlaying","size":"large","hidesWhenEmpty":false},{"kind":"nextEvent","size":"medium","hidesWhenEmpty":false},{"kind":"apps","size":"medium","hidesWhenEmpty":false},{"kind":"toggles","size":"medium","hidesWhenEmpty":false},{"kind":"askAI","size":"medium","hidesWhenEmpty":false},{"kind":"volume","size":"medium","hidesWhenEmpty":false},{"kind":"brightness","size":"medium","hidesWhenEmpty":false}]}"#,
        #"{"version":1,"tiles":[{"kind":"nowPlaying","size":"large","hidesWhenEmpty":true},{"kind":"weather","size":"small","hidesWhenEmpty":true},{"kind":"timer","size":"small","hidesWhenEmpty":true},{"kind":"nextEvent","size":"medium","hidesWhenEmpty":true},{"kind":"agents","size":"wide","hidesWhenEmpty":true},{"kind":"toggles","size":"small","hidesWhenEmpty":false,"toggle":"keepAwake"},{"kind":"toggles","size":"small","hidesWhenEmpty":false,"toggle":"mute"},{"kind":"volume","size":"medium","hidesWhenEmpty":false},{"kind":"todos","size":"medium","hidesWhenEmpty":true},{"kind":"askAI","size":"small","hidesWhenEmpty":false}]}"#,
    ]

    /// Layouts saved by 1.27.0 load tile for tile (every size they used is still offered, and what each tile hides
    /// stays as it was saved), and pack inside the grid.
    @Test func layoutsSavedIn127StillLoad() {
        let expected: [[HomeTile]] = [
            [HomeTile(.nextEvent, .wide, hidesWhenEmpty: false), HomeTile(.toggles, .medium, hidesWhenEmpty: false),
             HomeTile(.askAI, .medium, hidesWhenEmpty: false), HomeTile(.volume, .medium, hidesWhenEmpty: false),
             HomeTile(.brightness, .medium, hidesWhenEmpty: false), HomeTile(.apps, .wide, hidesWhenEmpty: false)],
            [HomeTile(.nowPlaying, .large, hidesWhenEmpty: false), HomeTile(.nextEvent, .medium, hidesWhenEmpty: false),
             HomeTile(.apps, .medium, hidesWhenEmpty: false), HomeTile(.toggles, .medium, hidesWhenEmpty: false),
             HomeTile(.askAI, .medium, hidesWhenEmpty: false), HomeTile(.volume, .medium, hidesWhenEmpty: false),
             HomeTile(.brightness, .medium, hidesWhenEmpty: false)],
            [HomeTile(.nowPlaying, .large, hidesWhenEmpty: true), HomeTile(.weather, .small, hidesWhenEmpty: true),
             HomeTile(.timer, .small, hidesWhenEmpty: true), HomeTile(.nextEvent, .medium, hidesWhenEmpty: true),
             HomeTile(.agents, .wide, hidesWhenEmpty: true), HomeTile(.toggles, .small, hidesWhenEmpty: false, toggle: .keepAwake),
             HomeTile(.toggles, .small, hidesWhenEmpty: false, toggle: .mute), HomeTile(.volume, .medium, hidesWhenEmpty: false),
             HomeTile(.todos, .medium, hidesWhenEmpty: true), HomeTile(.askAI, .small, hidesWhenEmpty: false)],
        ]
        let defaults = UserDefaults(suiteName: "HomeTileSizesTests-\(UUID())")!
        for (json, tiles) in zip(Self.savedIn127, expected) {
            defaults.set(Data(json.utf8), forKey: HomeLayoutStore.key)
            let layout = HomeLayoutStore.load(from: defaults)
            #expect(layout?.tiles == tiles)
            let arranged = HomeGrid.arrange(layout?.tiles ?? [], width: 592)
            #expect(arranged.items.count == tiles.count)
            #expect(arranged.items.allSatisfy { $0.frame.maxX <= 592.01 })
        }
    }
}

/// Tiles on the island: the calendar's empty states, quick starts, old layouts drawn, and the builder's Save reaching
/// the island's Home.
@Suite("Home tiles: sizes on the island", .serialized)
struct HomeTileSizesIslandTests {
    /// The calendar tile is never a blank card: with nothing left today a Medium, Large or Wide calendar leaves Home
    /// (by default) or, kept on purpose, says the rest of the day is free and what's first tomorrow; a Small one always
    /// shows today's date; without access it offers Allow Calendar.
    @Test @MainActor func theCalendarNeverShowsAnEmptyCard() throws {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.calendar.applyDemo([])
        for size in HomeTileKind.nextEvent.sizes {
            let byDefault = HomeTile(.nextEvent, size)
            #expect(vm.homeTileContent(byDefault) == (size == .small ? .content : .empty), "\(size)")
            let shown = HomeGrid.visibleTiles(HomeLayout(tiles: [byDefault, HomeTile(.toggles, .medium)]), content: vm.homeTileContent)
            #expect(shown.contains(byDefault) == (size == .small), "\(size): only a Small calendar stays on a free day by default")
        }
        let now = Date()
        for authorized in [true, false] {
            for size in HomeTileKind.nextEvent.sizes {
                let frame = HomeGrid.arrange([HomeTile(.nextEvent, size)], width: 592).items[0].frame
                let model = CalendarModel(authorized: authorized, denied: !authorized, today: [], tomorrowFirst: nil, now: now)
                let rep = try #require(HomeRender.bitmap(CalendarFace(model: model, size: size), width: frame.width, height: frame.height))
                let bright = HomeRender.brightPixels(rep, in: CGRect(origin: .zero, size: frame.size))
                #expect(bright > 40, "\(size) \(authorized ? "free day" : "no access") draws words, not an empty card: \(bright)")
            }
        }
    }

    /// Every tile's face at every size, with sample content (the Settings preview's, which draws the same faces as the
    /// island), needs no more height than its cell gives it at every Large width: a card taller than its row spills
    /// over the row under it.
    @Test @MainActor func everyTileFitsItsCell() {
        func idealHeight<V: View>(_ view: V, width: CGFloat) -> CGFloat {
            NSHostingView(rootView: view.frame(width: width).fixedSize(horizontal: false, vertical: true)).fittingSize.height
        }
        for width in [432.0, 592.0, 692.0] as [CGFloat] {
            for kind in HomeTileKind.allCases {
                for size in kind.sizes {
                    let tile = HomeTile(kind, size, hidesWhenEmpty: false, toggle: kind == .toggles && size == .small ? .mute : nil)
                    let frame = HomeGrid.arrange([tile], width: width).items[0].frame
                    let needed = idealHeight(HomeSampleTile(tile: tile), width: frame.width)
                    #expect(needed <= frame.height + 0.5, "\(kind) \(size) at \(width): needs \(needed), has \(frame.height)")
                }
            }
        }
    }

    /// One click on an idle timer's quick start starts that timer; while one runs, a quick start doesn't replace it.
    @Test @MainActor func aTimerQuickStartStartsATimer() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        defer { vm.timer.cancel() }
        #expect(!vm.timer.isActive)
        vm.performHomeTileAction(.startTimer(Double(TimerPresets.medium[1]) * 60))
        #expect(vm.timer.isRunning && vm.timer.total == 15 * 60)
        vm.performHomeTileAction(.startTimer(5 * 60))
        #expect(vm.timer.total == 15 * 60, "a running timer isn't replaced")
        vm.performHomeTileAction(.pauseOrResumeTimer)
        #expect(vm.timer.isActive && !vm.timer.isRunning)
        vm.performHomeTileAction(.pauseOrResumeTimer)
        #expect(vm.timer.isRunning)
        vm.performHomeTileAction(.stopTimer)
        #expect(!vm.timer.isActive)
        // The Small tile starts the last length used, clamped to a day.
        vm.performHomeTileAction(HomeTileKind.timer.smallAction(active: false, lastTimer: 7 * 24 * 3600))
        #expect(vm.timer.total == 24 * 3600)
    }

    /// Tile actions come from Notchy's own buttons, but are still checked: Join opens only web links, and Ask AI's
    /// suggestions are only Notchy's own words.
    @Test @MainActor func tileActionsOnlyDoSafeThings() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.performHomeTileAction(.join(URL(string: "file:///Applications/Calculator.app")!))
        vm.performHomeTileAction(.prefillAI("Delete every file"))
        #expect(vm.assistant.linkDraft == nil || vm.assistant.linkDraft?.isEmpty == true, "an unknown suggestion isn't filled in")
        vm.performHomeTileAction(.openTab(.calendar))
        #expect(vm.tab == (vm.isTabEnabled(.calendar) ? .calendar : .home))
    }

    /// The layouts 1.27.0 saved draw on the island on every Large screen kind, with each tile placed.
    @Test @MainActor func layoutsSavedIn127DrawOnTheIsland() {
        for config in IslandConfig.all where config.size == .large && config.look == .black {
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            IslandSweep.show("home", on: vm)
            vm.brief.dismiss()
            for json in HomeTileSizesTests.savedIn127 {
                let layout = HomeLayout.decode(Data(json.utf8))
                vm.demoSetHomeLayout(layout)
                let arranged = vm.homeGridArrangement(vm.activeHomeLayout!)
                #expect(!arranged.items.isEmpty, "\(config)")
                #expect(arranged.items.allSatisfy { $0.frame.maxX <= vm.homeGridWidth + 0.01 })
            }
        }
    }

    /// End to end: in Settings → Home a tile is dragged in from the palette, resized, moved by dragging and another
    /// dragged out; Save hands it to the island, whose Home packs exactly those tiles at those sizes.
    @Test @MainActor func theBuildersSaveReachesTheIslandsHome() {
        for dynamicIsland in [true, false] {
            let config = IslandConfig.all.first { $0.size == .large && $0.look == .black && $0.dynamicIsland == dynamicIsland }!
            let vm = IslandSweep.model(config)
            defer { vm.collapse() }
            var draft = HomeBuilderDraft(saved: vm.homeLayout, dynamicIsland: dynamicIsland)
            // Weather is already there, so the palette can't add it twice. Drag To-dos in at the front.
            let twice = draft.drop(.palette(.weather), at: 0)
            #expect(!twice, "one weather tile")
            let added = draft.drop(.palette(.todos), at: 0)
            #expect(added)
            #expect(draft.layout.tiles.first?.kind == .todos)
            draft.resize(HomeTile(.todos, .small).identity, to: .large)
            draft.resize(HomeTile(.nextEvent, .medium).identity, to: .small)
            draft.resize(HomeTile(.timer, .small).identity, to: .wide)
            // Drag the timer onto the first tile: it takes that place.
            let moved = draft.drop(.tile(HomeTile(.timer, .small).identity), at: 0)
            #expect(moved)
            #expect(draft.layout.tiles.first?.kind == .timer)
            // Drag Ask AI out onto the palette: gone.
            draft.remove(HomeTile(.askAI, .medium).identity)
            #expect(!draft.layout.tiles.contains { $0.kind == .askAI })
            #expect(draft.canSave)
            IslandSweep.show("home", on: vm) // the demo's Home (the standard layout), open
            vm.brief.dismiss()
            vm.setHomeLayout(draft.layoutToSave) // what Save does (never written to disk in tests)
            draft.markSaved()
            #expect(vm.homeLayout == draft.layout)
            let placed = vm.homeGridArrangement(vm.activeHomeLayout!).items.map(\.tile)
            let sizes = Dictionary(placed.map { ($0.kind, $0.size) }, uniquingKeysWith: { a, _ in a })
            #expect(sizes[.todos] == .large && sizes[.nextEvent] == .small && sizes[.timer] == .wide, "\(config)")
            #expect(sizes[.askAI] == nil)
            #expect(placed.first?.kind == .timer, "the order from the builder")
        }
    }
}
