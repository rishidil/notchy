import AppKit
import CoreGraphics
import SwiftUI
import Testing
@testable import NotchIsland

@Suite("Home controls: labelled switches and fill sliders")
struct HomeControlsTests {
    /// The grid widths Home is drawn at: every Large screen kind's real width, and the Dynamic Island width the design
    /// was drawn at (640).
    @MainActor static var gridWidths: [CGFloat] {
        var widths: Set<CGFloat> = [640]
        for config in IslandConfig.all where config.size == .large && config.look == .black {
            let vm = IslandSweep.model(config)
            widths.insert(vm.homeGridWidth)
            vm.collapse()
        }
        return widths.sorted()
    }

    /// Each switch says what it is and whether it's on, in words: a label and a state line. Screenshot and Sleep Display
    /// are actions, so they never show "On" or a filled disc, whatever state they're handed.
    @Test func everySwitchSaysWhatItIsAndWhetherItsOn() {
        for t in HomeQuickToggle.allCases {
            for on in [false, true] {
                let face = t.face(isOn: on)
                #expect(!face.label.isEmpty && !face.state.isEmpty && !face.symbol.isEmpty)
                #expect(face.label == t.title)
                if t.isAction {
                    #expect(!face.isOn, "\(t) is an action and never on")
                    #expect(face.state != "On" && face.state != "Off", "\(t)'s state names what it does")
                } else {
                    #expect(face.isOn == on)
                    #expect(face.state == (on ? "On" : "Off"))
                }
            }
        }
        #expect(HomeQuickToggle.allCases.filter(\.isAction) == [.screenshot, .sleepDisplay])
        #expect(HomeQuickToggle.mute.face(isOn: true).symbol == "speaker.slash.fill")
    }

    /// Keep Awake started for a duration says how long is left ("1 hr left"), rounded up to whole minutes and short
    /// enough to sit beside its disc; indefinitely (or Amphetamine's default) it just says "On". The countdown redraws
    /// exactly when the minute left changes, and stops at the end.
    @Test func keepAwakeShowsTheTimeLeft() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func left(_ seconds: TimeInterval) -> String? { HomeQuickToggle.keepAwakeTimeLeft(until: now.addingTimeInterval(seconds), now: now) }
        #expect(left(3600) == "1 hr left")
        #expect(left(3599) == "1 hr left")
        #expect(left(3601) == "1h 1m left")
        #expect(left(2 * 3600 + 30 * 60) == "2h 30m left")
        #expect(left(45 * 60) == "45 min left")
        #expect(left(10) == "1 min left")
        #expect(left(0) == nil && left(-5) == nil)
        #expect(HomeQuickToggle.keepAwakeTimeLeft(until: nil, now: now) == nil)
        #expect(SystemToggles.keepAwakeEnd(minutes: 60, now: now) == now.addingTimeInterval(3600))
        #expect(SystemToggles.keepAwakeEnd(minutes: 0, now: now) == nil && SystemToggles.keepAwakeEnd(minutes: nil, now: now) == nil)
        // The face: the time left while on, "Off" while off, and other switches never show it.
        #expect(HomeQuickToggle.keepAwake.face(isOn: true, timeLeft: "1 hr left").state == "1 hr left")
        #expect(HomeQuickToggle.keepAwake.face(isOn: true, timeLeft: nil).state == "On")
        #expect(HomeQuickToggle.keepAwake.face(isOn: false, timeLeft: "1 hr left").state == "Off")
        #expect(HomeQuickToggle.mute.face(isOn: true, timeLeft: "1 hr left").state == "On")
        // Every state it can show fits beside the disc wherever "Sleep Display" does (the widest label).
        let widest = HomeSwitchMetrics.besideWidth(HomeQuickToggle.sleepDisplay.face(isOn: false))
        for minutes in 1...(4 * 60) {
            let face = HomeQuickToggle.keepAwake.face(isOn: true, timeLeft: left(TimeInterval(minutes * 60)))
            #expect(HomeSwitchMetrics.besideWidth(face) <= widest, "\(face.state)")
        }
        // The countdown's redraws: now, then each moment the minute left changes, ending at the end.
        let until = now.addingTimeInterval(150) // 2.5 min: "3 min left"
        let dates = Array(KeepAwakeCountdown(until: until).entries(from: now, mode: .normal).prefix(10))
        #expect(dates == [now, now.addingTimeInterval(30), now.addingTimeInterval(90), until])
        #expect(left(150) == "3 min left" && left(150 - 30) == "2 min left" && left(150 - 90) == "1 min left")
    }

    /// The actions name what a click does ("Capture now", "Sleep now"), not a riddle ("Takes one").
    @Test func actionSwitchesSayWhatAClickDoes() {
        #expect(HomeQuickToggle.screenshot.face(isOn: false).state == "Capture now")
        #expect(HomeQuickToggle.sleepDisplay.face(isOn: false).state == "Sleep now")
    }

    /// Scrolling over a slider moves it: up raises it under either scroll direction setting, a wheel notch is a volume
    /// key's step, and sideways swipes (the tab swipe) and a trackpad's glide after lifting the fingers leave it alone.
    /// A scroll's direction was read event by event: a sideways swipe with one stray up-and-down event, (30, 0),
    /// (0, 10), (35, 0), moved the slider on the middle one while the same swipe switched tabs. A gesture is read once,
    /// from its start, and a sideways one never moves the slider or is kept from the tab swipe.
    @Test func aSidewaysSwipeOverASliderNeverMovesIt() {
        typealias E = FillSliderGesture.Event
        var g = FillSliderGesture()
        var moved = 0.0, kept = 0
        for (i, d) in [(30.0, 0.0), (0, 10), (35, 0), (0, 12)].enumerated() {
            let r = g.feed(E(began: i == 0, inside: true, deltaX: d.0, deltaY: d.1))
            moved += r.change; kept += r.consume ? 1 : 0
        }
        #expect(g.axis == .sideways && moved == 0 && kept == 0, "every event goes on to the tab swipe")
        // Its glide after the fingers lift too.
        #expect(g.feed(E(momentum: true, inside: true, deltaX: 20, deltaY: 6)) == (0, false))
    }

    /// The slider moved and the Home grid under it scrolled too, so the slider slid out from under the pointer. The
    /// up-and-down scrolls it uses (and their glide) are kept from the grid; the ones it doesn't use pass on.
    @Test func aSliderKeepsTheScrollsItUses() {
        typealias E = FillSliderGesture.Event
        var g = FillSliderGesture()
        // The first points decide: up-and-down.
        let first = g.feed(E(began: true, inside: true, deltaX: 1, deltaY: 2))
        #expect(g.axis == .undecided && first == (0, false), "too little to tell yet: passed on")
        let up = g.feed(E(inside: true, deltaX: 1, deltaY: 20))
        #expect(g.axis == .vertical && up.change == 0.1 && up.consume)
        // Later sideways wobble in the same gesture doesn't switch it, and stays the slider's.
        #expect(g.feed(E(inside: false, deltaX: 30, deltaY: 0)) == (0, true))
        #expect(g.feed(E(momentum: true, deltaY: 40)) == (0, true), "the glide is kept but doesn't move it")
        // A gesture that starts off the slider is never its.
        #expect(g.feed(E(began: true, inside: false, deltaY: 20)) == (0, false))
        #expect(g.feed(E(inside: true, deltaY: 20)) == (0, false))
        // A mouse wheel over it is up-and-down by nature; off it, or sideways, passes on.
        #expect(g.feed(E(isWheel: true, inside: true, deltaY: 1, precise: false)) == (0.0625, true))
        #expect(g.feed(E(isWheel: true, inside: false, deltaY: 1, precise: false)) == (0, false))
        #expect(g.feed(E(isWheel: true, inside: true, deltaX: 3, deltaY: 1, precise: false)) == (0, false))
    }

    /// Keep Awake's countdown never showed on a Medium switches tile (its discs sit above the labels, with no state
    /// line), so picking a duration on the standard Home showed no time left. The label line carries it where it fits.
    @Test @MainActor func theMediumSwitchesShowKeepAwakesCountdown() {
        let now = Date()
        for minutes in [1, 45, 60, 99, 100, 90 * 60, 24 * 60] {
            let until = now.addingTimeInterval(TimeInterval(minutes * 60))
            let face = HomeQuickToggle.keepAwake.face(isOn: true, timeLeft: HomeQuickToggle.keepAwakeTimeLeft(until: until, now: now),
                                                      countdown: HomeQuickToggle.keepAwakeCountdown(until: until, now: now))
            #expect(face.aboveLabelWithCountdown?.hasPrefix("Keep Awake ") == true)
            for width in Self.gridWidths {
                let tile = (width - HomeGrid.columnSpacing) / 2 // a Medium tile on that grid
                let item = HomeSwitchMetrics.itemWidth(size: .medium, count: 3, width: tile)
                #expect(HomeSwitchMetrics.aboveShowsCountdown(face, width: item), "\(minutes) min at \(width): \(face.aboveLabelWithCountdown!)")
            }
        }
        #expect(HomeQuickToggle.keepAwakeCountdown(until: now.addingTimeInterval(99 * 60), now: now) == "99m")
        #expect(HomeQuickToggle.keepAwakeCountdown(until: now.addingTimeInterval(100 * 60), now: now) == "2h", "rounded up, like the state line")
        #expect(HomeQuickToggle.keepAwake.face(isOn: false, countdown: "45m").countdown == nil, "off: no countdown")
        #expect(HomeQuickToggle.mute.face(isOn: true, countdown: "45m").countdown == nil)
        #expect(!HomeSwitchMetrics.aboveShowsCountdown(HomeQuickToggle.keepAwake.face(isOn: true, countdown: "99m"), width: 60),
                "too narrow: the label alone (VoiceOver reads the time left)")
    }

    @Test func scrollingOverASliderMovesIt() {
        // Traditional scrolling: up is a positive delta. Natural: the device reports it inverted.
        #expect(FillSlider.scrollChange(deltaX: 0, deltaY: 20, precise: true, inverted: false, momentum: false) == 0.1)
        #expect(FillSlider.scrollChange(deltaX: 0, deltaY: -20, precise: true, inverted: true, momentum: false) == 0.1)
        #expect(FillSlider.scrollChange(deltaX: 0, deltaY: 20, precise: true, inverted: true, momentum: false) == -0.1)
        #expect(FillSlider.scrollChange(deltaX: 0, deltaY: 1, precise: false, inverted: false, momentum: false) == 0.0625)
        #expect(FillSlider.scrollChange(deltaX: 0, deltaY: -1, precise: false, inverted: false, momentum: false) == -0.0625)
        #expect(FillSlider.scrollChange(deltaX: 30, deltaY: 10, precise: true, inverted: false, momentum: false) == 0, "sideways: the tab swipe")
        #expect(FillSlider.scrollChange(deltaX: 0, deltaY: 20, precise: true, inverted: false, momentum: true) == 0, "the glide")
        #expect(FillSlider.scrollChange(deltaX: 0, deltaY: 0, precise: true, inverted: false, momentum: false) == 0)
    }

    /// A switches tile holds as many switches as its size fits, each once: Small its own switch, Medium three (Keep
    /// Awake, Mute and Dark Mode by default), Large four and Wide all five.
    @Test func aSwitchesTileHoldsWhatItsSizeFits() {
        #expect(HomeTile(.toggles, .medium).shownToggles == [.keepAwake, .mute, .darkMode])
        #expect(Set(HomeQuickToggle.homeOrder) == Set(HomeQuickToggle.allCases) && HomeQuickToggle.homeOrder.count == 5)
        for size in HomeTileKind.toggles.sizes {
            for t in HomeQuickToggle.allCases {
                let tile = HomeTile(.toggles, size, toggle: t)
                let shown = tile.shownToggles
                #expect(Set(shown).count == shown.count, "no switch twice")
                #expect(shown.count == size.switchCapacity, "\(size)")
                if size == .small { #expect(shown == [t]) }
            }
        }
        #expect(HomeTileSize.allCases.map(\.switchCapacity) == [1, 3, 4, 5, 5])
        for kind in HomeTileKind.allCases where kind != .toggles {
            for size in kind.sizes { #expect(HomeTile(kind, size).shownToggles.isEmpty) }
        }
    }

    /// No switch's label is ever cut off: at every grid width Home is drawn at, for every switch on every switches tile
    /// size, the layout the tile picks fits each label in the width it gets. (The mockup's Wide tile clipped "Sleep
    /// Display" beside its disc; here it's measured, and a tile too narrow for that draws its discs above the labels.)
    @Test @MainActor func noSwitchLabelIsEverCutOff() {
        for width in Self.gridWidths {
            let column = HomeGrid.columnWidth(width)
            for size in HomeTileKind.toggles.sizes {
                let tileWidth = CGFloat(size.columns) * column + CGFloat(size.columns - 1) * HomeGrid.columnSpacing
                for first in HomeQuickToggle.allCases {
                    // Every switch at every position (Small holds any one; the bigger sizes hold the default set and,
                    // once people can pick them, any of them: try each switch in each place).
                    var faces = HomeTile(.toggles, size, toggle: first).shownToggles.map { $0.face(isOn: false) }
                    if size != .small, let i = faces.firstIndex(where: { $0.toggle == first }) { faces.swapAt(0, i) }
                    for t in HomeQuickToggle.allCases where size != .small {
                        faces[0] = t.face(isOn: false)
                        check(faces, size: size, tileWidth: tileWidth, width: width)
                    }
                    if size == .small { check(faces, size: size, tileWidth: tileWidth, width: width) }
                }
            }
        }
        // At a Dynamic Island Mac's width, the Wide tile shows every switch with its state, as designed.
        let wide = HomeQuickToggle.homeOrder.map { $0.face(isOn: false) }
        #expect(HomeSwitchMetrics.style(size: .wide, faces: wide, width: 640) == .beside)
        #expect(HomeSwitchMetrics.style(size: .small, faces: [HomeQuickToggle.sleepDisplay.face(isOn: false)], width: 154) == .beside)
        #expect(HomeSwitchMetrics.style(size: .medium, faces: wide.prefix(3).map { $0 }, width: 316) == .above)
    }

    private func check(_ faces: [HomeSwitchFace], size: HomeTileSize, tileWidth: CGFloat, width: CGFloat) {
        let style = HomeSwitchMetrics.style(size: size, faces: faces, width: tileWidth)
        let item = HomeSwitchMetrics.itemWidth(size: size, count: faces.count, width: tileWidth)
        for face in faces {
            let need = style == .beside ? HomeSwitchMetrics.besideWidth(face) : HomeSwitchMetrics.aboveWidth(face)
            #expect(need <= item + 0.01, "\(face.label) needs \(need) of \(item) (\(size), \(style), grid \(width))")
        }
        #expect(item >= HomeGrid.controlHeight, "each switch is big enough to click")
    }

    /// Text on the switches is never smaller than 9.5 pt, and every disc is at least 24 pt in a hit area of 28 or more.
    @Test func switchTextAndTargetsAreBigEnough() {
        #expect(HomeSwitchMetrics.labelSize >= 9.5 && HomeSwitchMetrics.stateSize >= 9.5 && HomeSwitchMetrics.aboveLabelSize >= 9.5)
        #expect(HomeSwitchMetrics.disc >= HomeGrid.controlHeight && HomeSwitchMetrics.smallDisc >= 24)
        // A card row is exactly a 28 pt control and the card's padding on both sides.
        #expect(HomeGrid.cardPadding * 2 + HomeGrid.controlHeight == HomeGrid.cellHeight)
        #expect(HomeGrid.rowSpacing == HomeGrid.columnSpacing, "even gutters")
    }

    /// The fill slider: a click or drag anywhere sets the level under the pointer, clamped to 0…1, and the symbol and
    /// percentage turn dark only where the white fill is under them.
    @Test func theFillSliderFollowsThePointer() {
        for width in [60.0, 154.0, 316.0, 640.0] as [CGFloat] {
            #expect(FillSlider.level(atX: -20, width: width) == 0)
            #expect(FillSlider.level(atX: width + 50, width: width) == 1)
            for x in stride(from: 0.0, through: Double(width), by: 7) {
                let level = FillSlider.level(atX: x, width: width)
                #expect(abs(level - x / Double(width)) < 1e-9)
                #expect(abs(FillSlider.fillWidth(value: level, width: width) - x) < 1e-6, "the fill ends under the pointer")
            }
        }
        #expect(FillSlider.level(atX: 10, width: 0) == 0, "no width: nothing to set")
        #expect(FillSlider.fillWidth(value: 2, width: 100) == 100 && FillSlider.fillWidth(value: -1, width: 100) == 0)
        #expect(FillSlider.percent(0.604) == 60 && FillSlider.percent(1.4) == 100 && FillSlider.percent(-3) == 0)
        #expect(FillSlider.covers(fill: 40, upTo: FillSlider.inset + FillSlider.glyphWidth))
        #expect(!FillSlider.covers(fill: 0, upTo: FillSlider.inset + FillSlider.glyphWidth), "muted: the symbol stays light on the track")
    }

    /// The switches and sliders are drawn at the height their row gives them: a switches row is a card row (48 pt),
    /// a row of sliders 28 pt, at every switches size.
    @Test func controlRowsAreAsTallAsTheirControls() {
        for size in HomeTileKind.toggles.sizes {
            #expect(HomeTile(.toggles, size).minHeight == HomeGrid.spanHeight(rows: size.rows, rowHeight: HomeGrid.cellHeight))
        }
        for kind in [HomeTileKind.volume, .brightness] {
            for size in kind.sizes { #expect(HomeTile(kind, size).minHeight == HomeGrid.controlHeight) }
        }
    }

    /// The demo's gallery (`--demo --snapshots <folder> --home-tiles`) shows every tile at every size exactly once, in
    /// pages that each fit Home without scrolling, so an offscreen check of every tile is one command.
    @Test func theDemoGalleryShowsEveryTileAtEverySize() {
        for width in [432.0, 592.0, 640.0, 692.0] as [CGFloat] {
            let pages = HomeLayout.demoGallery(width: width)
            let shown = pages.flatMap(\.tiles).map { "\($0.kind.rawValue).\($0.size.rawValue)" }
            let all = HomeTileKind.allCases.flatMap { kind in kind.sizes.map { "\(kind.rawValue).\($0.rawValue)" } }
            #expect(shown.sorted() == all.sorted(), "width \(width)")
            for page in pages {
                #expect(HomeLayout(tiles: page.tiles) == page, "each page is a valid layout")
                #expect(HomeGrid.arrange(page.tiles, width: width).height <= 270 || page.tiles.count == 1)
            }
        }
    }

    /// The switches tile on the island draws every switch it holds, each in its own place: rendered offscreen with the
    /// demo's sample data, each switch's share of the tile has its label drawn in it (bright text on the dark card).
    @Test @MainActor func theSwitchesTileDrawsEachOfItsSwitches() throws {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        DemoData.apply(to: vm)
        defer { vm.collapse() }
        for size in HomeTileKind.toggles.sizes {
            let tile = HomeTile(.toggles, size, toggle: .darkMode)
            let width: CGFloat = size.columns == 1 ? 154 : (size.columns == 2 ? 316 : 640)
            let height = HomeGrid.spanHeight(rows: size.rows, rowHeight: HomeGrid.cellHeight)
            let image = try #require(HomeRender.bitmap(HomeTileView(tile: tile).environmentObject(vm), width: width, height: height))
            let count = tile.shownToggles.count
            let item = HomeSwitchMetrics.itemWidth(size: size, count: count, width: width)
            for i in 0..<count {
                let rect: CGRect
                if size == .large {
                    rect = CGRect(x: CGFloat(i % 2) * (item + HomeGrid.columnSpacing), y: CGFloat(i / 2) * (HomeGrid.cellHeight + HomeGrid.rowSpacing),
                                  width: item, height: HomeGrid.cellHeight)
                } else {
                    let spacing = size == .small ? 0 : HomeSwitchMetrics.segmentSpacing
                    rect = CGRect(x: CGFloat(i) * (item + spacing), y: 0, width: item, height: height)
                }
                #expect(HomeRender.brightPixels(image, in: rect) > 20, "\(size): switch \(i) (\(tile.shownToggles[i])) draws nothing in \(rect)")
            }
        }
    }
}

/// Draws a view offscreen into a bitmap (the way `--demo --snapshots` does), for checks on what a tile really draws.
enum HomeRender {
    @MainActor static func bitmap<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSBitmapImageRep? {
        let host = NSHostingView(rootView: view.frame(width: width, height: height).background(Color.black).environment(\.colorScheme, .dark))
        host.frame = CGRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    /// Pixels in `rect` (points, from the top left) bright enough to be text or a filled control (over 60% white).
    static func brightPixels(_ rep: NSBitmapImageRep, in rect: CGRect) -> Int {
        let scale = CGFloat(rep.pixelsWide) / rep.size.width
        var n = 0
        let x0 = max(0, Int(rect.minX * scale)), x1 = min(rep.pixelsWide, Int(rect.maxX * scale))
        let y0 = max(0, Int(rect.minY * scale)), y1 = min(rep.pixelsHigh, Int(rect.maxY * scale))
        guard x0 < x1, y0 < y1 else { return 0 }
        for y in y0..<y1 {
            for x in x0..<x1 {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.brightnessComponent > 0.6 { n += 1 }
            }
        }
        return n
    }
}
