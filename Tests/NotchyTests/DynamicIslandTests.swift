import CoreGraphics
import Foundation
import Testing
import SwiftUI
@testable import NotchIsland

@Suite("Dynamic Island Macs")
struct DynamicIslandTests {
    private func defaults() -> UserDefaults {
        let name = "NotchyTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private let external = DynamicIsland.Display(builtIn: false, menuBar: 24)
    private let builtIn = DynamicIsland.Display(builtIn: true)

    @Test func detectsThePROLEDMacBookPros() throws {
        let d = defaults()
        for model in ["Mac17,10", "Mac17,11", "Mac17,12", "Mac17,13"] {
            // The external screen is primary and has keyboard focus. AppKit reports no safe area on the laptop.
            let p = try #require(DynamicIsland.placement(displays: [external, builtIn], mainIndex: 0, model: model, defaults: d))
            #expect(p.index == 1 && p.detection == .model && p.hasNotch)
            #expect(p.size == CGSize(width: 126, height: 32))
        }
        let notch = DynamicIsland.Display(builtIn: true, safeTop: 32, cameraWidth: 185)
        for model in ["MacBookPro18,3", "Mac17,6", "Mac17,7", "Mac17,8", "Mac17,9", "Mac18,1", "Mac15,3", ""] {
            let p = try #require(DynamicIsland.placement(displays: [external, notch], mainIndex: 0, model: model, defaults: d))
            #expect(p.index == 1 && p.detection == .none && p.hasNotch)
            #expect(p.size == CGSize(width: 185, height: 32))
        }
    }

    @Test func unlistedHardwareRequiresBuiltInTouchAndACameraBand() throws {
        let d = defaults()
        var panel = DynamicIsland.Display(builtIn: true, multiTouch: true, safeTop: 37, cameraWidth: 24, menuBar: 41)
        let p = try #require(DynamicIsland.placement(displays: [external, panel], mainIndex: 0, model: "new", defaults: d))
        #expect(p.index == 1 && p.detection == .touchAndCamera)
        #expect(p.size == CGSize(width: 126, height: 41))
        panel.builtIn = false
        #expect(panel.detection(model: "new", mode: .auto) == .none)
        panel.builtIn = true
        panel.cameraWidth = 0
        #expect(panel.detection(model: "new", mode: .auto) == .none)
        panel.cameraWidth = 24
        panel.multiTouch = false
        #expect(panel.detection(model: "new", mode: .auto) == .none)
    }

    @Test func lidClosedAndTransientlyEmptyDisplayList() throws {
        let d = defaults()
        #expect(DynamicIsland.placement(displays: [], mainIndex: nil, model: "Mac17,11", defaults: d) == nil)
        for mode in ["auto", "on", "off"] {
            d.set(mode, forKey: "dynamicIsland")
            let p = try #require(DynamicIsland.placement(displays: [external, external], mainIndex: 1, model: "Mac17,11", defaults: d))
            #expect(p.index == 1 && p.detection == .none && !p.hasNotch)
            #expect(p.size == CGSize(width: 36, height: 24))
        }
    }

    @Test func overrideWinsOverTheModel() throws {
        let d = defaults()
        d.set("on", forKey: "dynamicIsland")
        #expect(builtIn.detection(model: "MacBookPro18,3", mode: .load(d)) == .manual)
        d.set("off", forKey: "dynamicIsland")
        #expect(builtIn.detection(model: "Mac17,11", mode: .load(d)) == .none)
        d.set("auto", forKey: "dynamicIsland")
        #expect(builtIn.detection(model: "Mac17,11", mode: .load(d)) == .model)
        d.set(true, forKey: "simulateDynamicIsland")
        let simulated = try #require(DynamicIsland.placement(displays: [external], mainIndex: 0, defaults: d))
        #expect(simulated.detection == .simulated)
        d.set(true, forKey: "simulateNoNotch")
        let plain = try #require(DynamicIsland.placement(displays: [builtIn], mainIndex: nil, model: "Mac17,13", defaults: d))
        #expect(plain.detection == .none && !plain.hasNotch)
    }

    @Test func gapFollowsTheMeasuredIsland() {
        // Measured: exactly that, plus a margin either side.
        #expect(DynamicIsland.reservedWidth(cutout: 120, measured: 260, musicPlaying: false) == 260 + 2 * DynamicIsland.margin)
        // Never narrower than the cutout, even if a measurement comes back small.
        #expect(DynamicIsland.reservedWidth(cutout: 120, measured: 80, musicPlaying: false) == 120 + 2 * DynamicIsland.margin)
        // With no measurement reserve at least a closed pill, even if the camera is narrower.
        #expect(DynamicIsland.reservedWidth(cutout: 59, measured: nil, musicPlaying: false)
                == DynamicIsland.closedWidth + 2 * DynamicIsland.margin)
        #expect(DynamicIsland.reservedWidth(cutout: 120, measured: nil, musicPlaying: true)
                == DynamicIsland.estimatedNowPlayingWidth + 2 * DynamicIsland.margin)
    }

    @Test func findsOnlyAnIslandShapedWindowAtTheTopCenter() {
        let mid: CGFloat = 756, width: CGFloat = 1512, me: pid_t = 42
        func w(_ x: CGFloat, _ y: CGFloat, _ wd: CGFloat, _ h: CGFloat, layer: Int = 1000, pid: pid_t = 7, alpha: Double = 1) -> DynamicIsland.WindowInfo {
            .init(pid: pid, layer: layer, bounds: CGRect(x: x, y: y, width: wd, height: h), alpha: alpha)
        }
        let island = w(mid - 115, 4, 230, 30)
        let windows = [
            island,
            w(mid - 300, 0, 600, 300, pid: me),        // Notchy's own panel
            w(0, 0, width, 37, layer: 24),             // the menu bar
            w(1300, 0, 30, 24, layer: 25),             // a status item
            w(mid - 60, 4, 120, 30, layer: 0),         // an ordinary window at the top
            w(mid - 60, 200, 120, 30),                 // centered, but far below the top
            w(mid - 60, 4, 120, 30, alpha: 0),         // invisible
            w(mid - 60, 4, 120, 600),                  // far too tall
        ]
        let found = DynamicIsland.islandCandidates(windows, screenTopCG: 0, screenMidX: mid, screenWidth: width, ownPID: me)
        #expect(found == [island])
    }

    @Test func ignoresCenteredWindowsTooWideToBeTheIsland() {
        let mid: CGFloat = 756, width: CGFloat = 1512
        let wide = DynamicIsland.WindowInfo(pid: 7, layer: 1000,
                                            bounds: CGRect(x: mid - 400, y: 0, width: 800, height: 40), alpha: 1)
        let call = DynamicIsland.WindowInfo(pid: 7, layer: 1000,
                                            bounds: CGRect(x: mid - 180, y: 4, width: 360, height: 40), alpha: 1)
        let found = DynamicIsland.islandCandidates([wide, call], screenTopCG: 0, screenMidX: mid, screenWidth: width, ownPID: 1)
        #expect(found == [call])
        // The widest island Notchy accepts still leaves room for the battery and the gear.
        #expect(DynamicIsland.maxIslandWidth + 2 * DynamicIsland.margin <= NotchViewModel.maxCenterGap)
    }

    @Test func gearAlwaysFitsBesideTheIsland() {
        // However wide the measured gap, it's capped so the battery and the gear stay inside the open island.
        for gap: CGFloat in [0, 200, 504, 700, 1200] {
            let center = NotchViewModel.centerGap(islandGap: gap, notchWidth: 180, dynamicIsland: true)
            #expect(center >= 180 && center <= NotchViewModel.maxCenterGap)
            let band = IslandTopBand.gap(centerGap: center, width: NotchViewModel.maxExpandedWidth)
            #expect(band + 2 * 22 + NotchViewModel.headerTrailingReserve <= NotchViewModel.maxExpandedWidth)
        }
        // Even a gap wider than the band can't push the controls out.
        #expect(IslandTopBand.gap(centerGap: 900, width: 640) == 640 - 44 - NotchViewModel.headerTrailingReserve)
        // Without a Dynamic Island, the notch is the gap.
        #expect(NotchViewModel.centerGap(islandGap: 400, notchWidth: 180, dynamicIsland: false) == 180)
    }

    @Test func musicOnlyShowsForTheLyricWithADynamicIsland() {
        // Other Macs: music is a live activity whenever it plays.
        #expect(NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: false, lyricsInNotch: false, lyricSynced: false))
        // Dynamic Island: Apple's island shows Now Playing, so not a second time...
        #expect(!NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: true, lyricsInNotch: false, lyricSynced: true))
        #expect(!NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: true, lyricsInNotch: true, lyricSynced: false))
        // ...unless the lyric is turned on and there's a synced line to show.
        #expect(NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: true, lyricsInNotch: true, lyricSynced: true))
        #expect(!NotchViewModel.showsMusicActivity(playing: false, dynamicIsland: true, lyricsInNotch: true, lyricSynced: true))
    }

    @Test func diagnosticsOnlyListTheTopBandOfThatScreen() {
        // Built-in screen at x 0...1512; a second screen to its right.
        func w(_ x: CGFloat, _ y: CGFloat, _ wd: CGFloat, _ h: CGFloat, pid: pid_t = 7) -> DynamicIsland.WindowInfo {
            .init(pid: pid, layer: 1000, bounds: CGRect(x: x, y: y, width: wd, height: h), alpha: 1)
        }
        let island = w(756 - 115, 4, 230, 30)
        let windows = [
            island,
            w(1600, 0, 300, 30),          // top of the other screen
            w(1400, 0, 300, 30),          // straddles both screens
            w(100, 300, 300, 200),        // lower down the screen
            w(0, -900, 300, 30),          // above the screen (another display stacked on top)
            w(0, 0, 1512, 37),            // the full-width menu bar
            w(600, 0, 300, 30, pid: 42),  // Notchy's own window
        ]
        let found = DynamicIsland.topBandWindows(windows, screenTopCG: 0, screenMinX: 0, screenWidth: 1512, ownPID: 42)
        #expect(found == [island])
    }

    @Test func worksOnASecondScreenBelowThePrimary() {
        // The built-in screen's top edge is at y = 1080 in CoreGraphics coordinates.
        let island = DynamicIsland.WindowInfo(pid: 7, layer: 1000,
                                              bounds: CGRect(x: 2000 - 100, y: 1082, width: 200, height: 30), alpha: 1)
        let found = DynamicIsland.islandCandidates([island], screenTopCG: 1080, screenMidX: 2000, screenWidth: 1512, ownPID: 1)
        #expect(found.count == 1)
    }
}

@Suite("Open island fits around Apple's island")
struct IslandFitTests {
    private let mid: CGFloat = 756, screenWidth: CGFloat = 1512

    private func window(_ w: CGFloat, _ h: CGFloat, y: CGFloat = 0) -> DynamicIsland.WindowInfo {
        .init(pid: 7, layer: 1000, bounds: CGRect(x: mid - w / 2, y: y, width: w, height: h), alpha: 1)
    }

    @Test func findsAnOpenNowPlayingIslandButNotATallOverlay() {
        let open = window(330, 190), overlay = window(330, 400)
        let found = DynamicIsland.islandCandidates([open, overlay], screenTopCG: 0, screenMidX: mid,
                                                   screenWidth: screenWidth, ownPID: 1)
        #expect(found == [open])
        #expect(DynamicIsland.maxIslandHeight >= 190 && DynamicIsland.maxIslandHeight <= 320)
    }

    @Test func measuresWidthAndBottomFromTheDisplayOrigin() {
        let pill = window(236, 37), open = window(330, 190, y: 2)
        let m = DynamicIsland.island(in: [pill, open], screenTopCG: 0, screenMidX: mid)
        #expect(m == DynamicIsland.Measurement(width: 330, bottom: 192))
        // Another screen's top edge is the origin.
        #expect(DynamicIsland.island(in: [window(236, 37, y: 1080)], screenTopCG: 1080, screenMidX: mid)?.bottom == 37)
        #expect(DynamicIsland.island(in: [], screenTopCG: 0, screenMidX: mid) == nil)
    }

    @Test func coversAnOffsetPillAndASeparateTallerWindow() {
        var pill = window(330, 37)
        pill.bounds.origin.x -= 18
        let card = window(300, 196, y: 4)
        let measured = DynamicIsland.measuredFrame(frame: CGRect(x: 0, y: 0, width: screenWidth, height: 982),
                                                    screenTopCG: 0, bandHeight: 37, windows: [pill, card])
        #expect(measured == .init(width: 366, bottom: 200))
    }

    @Test func measuresTheClickableIslandInsideATransparentMenuBarWindow() throws {
        let display = DynamicIsland.Display(builtIn: true, multiTouch: true, safeTop: 40, cameraWidth: 59, menuBar: 45)
        let placement = try #require(DynamicIsland.placement(displays: [display], mainIndex: 0, model: "Mac17,12",
                                                             defaults: UserDefaults(suiteName: UUID().uuidString)!))
        #expect(placement.size == CGSize(width: 59, height: 45))
        // AppKit and Core Graphics use opposite origins. Exercise a screen below and to the left of the primary.
        let frame = CGRect(x: -800, y: -1133, width: 1736, height: 1133)
        let overlay = DynamicIsland.WindowInfo(pid: 7, layer: 26,
            bounds: CGRect(x: -800, y: 1080, width: 1736, height: 1133), alpha: 1, number: 42)
        func measure(_ area: CGRect, rounded: Bool = false) -> DynamicIsland.Measurement? {
            var probes = 0
            let value = DynamicIsland.measuredFrame(frame: frame, screenTopCG: 1080, bandHeight: 45, windows: [overlay]) { point in
                probes += 1
                if rounded && point.y > -30 && abs(point.x - frame.midX) > 145 { return 19 }
                return area.contains(point) ? 42 : 19
            }
            #expect(probes <= 36) // a handful more find the pill's top edge
            return value
        }
        let compact = measure(CGRect(x: frame.midX - 29.5, y: -39.5, width: 59, height: 32))
        #expect(compact == .init(width: 60, bottom: 40, top: 8))
        let expanded = measure(CGRect(x: frame.midX - 151.5, y: -99.5, width: 303, height: 94), rounded: true)
        #expect(expanded == .init(width: 304, bottom: 100, top: 6))
        #expect(DynamicIsland.panelOffset(islandBottom: try #require(expanded).bottom, bandHeight: 45) == 108)
        #expect(measure(frame) == nil)
        #expect(measure(.zero) == nil)
        #expect(measure(CGRect(x: frame.minX, y: -45, width: frame.width, height: 45)) == nil)
    }

    @Test func includesAnAdjacentMinimalActivityButNotOtherMenuExtras() {
        let main = window(180, 32)
        var small = window(32, 32)
        small.bounds.origin.x = main.bounds.maxX + 6
        var unrelated = small
        unrelated.pid += 1
        var distant = small
        distant.bounds.origin.x += 60
        let found = DynamicIsland.islandCandidates([main, small, unrelated, distant], screenTopCG: 0,
                                                   screenMidX: mid, screenWidth: screenWidth, ownPID: 42)
        #expect(found == [main, small])
        #expect(DynamicIsland.island(in: found, screenTopCG: 0, screenMidX: mid)?.width == 256)
    }

    @Test func aSecondPillInTheMenuBarOverlayAlsoGetsSpace() {
        let frame = CGRect(x: 0, y: 0, width: 1736, height: 1133)
        let overlay = DynamicIsland.WindowInfo(pid: 7, layer: 26, bounds: frame, alpha: 1, number: 42)
        for direction: CGFloat in [-1, 1] {
            let result = DynamicIsland.measuredFrame(frame: frame, screenTopCG: 0, bandHeight: 45, windows: [overlay]) { p in
                let x = (p.x - frame.midX) * direction
                let y = frame.maxY - p.y
                return (5..<41).contains(y) && (abs(x) < 55 || (64..<100).contains(x)) ? 42 : 31
            }
            #expect(result == .init(width: 200, bottom: 41, top: 5))
        }
    }

    @Test func holdsThroughOneMissingMeasurementThenRecovers() {
        let card = DynamicIsland.Measurement(width: 346, bottom: 208)
        var tracker = DynamicIsland.Tracker()
        #expect(tracker.sample(nil) == nil)
        #expect(tracker.sample(card) == card)
        #expect(tracker.sample(nil) == card)
        #expect(tracker.sample(nil) == nil)
        #expect(tracker.sample(card) == card)
        let pill = DynamicIsland.Measurement(width: 126, bottom: 30)
        #expect(tracker.sample(pill) == pill)
    }

    @Test func ignoresSmallCardJitterButFollowsRealMovement() {
        var tracker = DynamicIsland.Tracker()
        let card = DynamicIsland.Measurement(width: 300, bottom: 100)
        #expect(tracker.sample(card) == card)
        #expect(tracker.sample(.init(width: 298, bottom: 98)) == card)
        #expect(tracker.sample(.init(width: 302, bottom: 99)) == .init(width: 302, bottom: 100))
        #expect(tracker.sample(.init(width: 300, bottom: 110)) == .init(width: 302, bottom: 110))
        let closed = DynamicIsland.Measurement(width: 60, bottom: 40)
        #expect(tracker.sample(closed) == closed)
    }

    @Test func onlyMeasuresWhileVisibleAndAwake() {
        #expect(DynamicIsland.refreshInterval(awake: true, island: true, expanded: false, activity: false) == nil)
        #expect(DynamicIsland.refreshInterval(awake: false, island: true, expanded: true, activity: true) == nil)
        #expect(DynamicIsland.refreshInterval(awake: true, island: false, expanded: true, activity: true) == nil)
        #expect(DynamicIsland.refreshInterval(awake: true, island: true, expanded: true, activity: false) == 0.4)
        #expect(DynamicIsland.refreshInterval(awake: true, island: true, expanded: false, activity: true) == 0.8)
    }

    @Test func pushingToTheTopOpensNotchyButTheCardStaysClickable() {
        func target(_ x: CGFloat, _ y: CGFloat, hidden: Bool = false, expanded: Bool = false) -> DynamicIsland.PointerTarget {
            DynamicIsland.pointerTarget(at: CGPoint(x: x, y: y), gap: 256, bottom: 33, bandHeight: 37,
                                        hidden: hidden, expanded: expanded, overPanel: true)
        }
        #expect(target(0, 0, hidden: true) == .topCenter)
        #expect(target(120, 1, hidden: true) == .topCenter)
        #expect(target(0, 3, hidden: true) == .topCenter)
        #expect(target(0, 4, hidden: true) == .outside)
        #expect(target(0, 0, expanded: true) == .passThrough)
        #expect(target(-145, 0, hidden: true) == .edge)
        #expect(target(145, 3, hidden: true) == .edge)
        #expect(target(145, 4, hidden: true) == .outside)
        #expect(target(230, 0, hidden: true) == .outside)
        #expect(target(145, -1, hidden: true) == .outside)
        #expect(target(0, 22) == .outside)
        #expect(target(0, 22, expanded: true) == .passThrough)
        #expect(target(0, 43, expanded: true) == .panel)
        #expect(target(-154, 20) == .panel)
        #expect(target(154, 20, expanded: true) == .panel)
    }

    @Test func theHitMaskLeavesAppleClear() {
        let canvas = CGRect(x: 0, y: 0, width: NotchViewModel.canvasWidth, height: NotchViewModel.islandCanvasHeight)
        let mask = SystemIslandClearance(size: CGSize(width: 256, height: 37)).path(in: canvas)
        for x: CGFloat in [-118, 0, 118] {
            for y: CGFloat in [1, 16, 36] {
                #expect(!mask.contains(CGPoint(x: canvas.midX + x, y: y)))
            }
        }
        #expect(mask.contains(CGPoint(x: canvas.midX + 160, y: 16)))
        #expect(mask.contains(CGPoint(x: canvas.midX, y: 40)))
        let floating = SystemIslandClearance(size: CGSize(width: canvas.width, height: 193)).path(in: canvas)
        #expect(!floating.contains(CGPoint(x: canvas.midX, y: 192)))
        #expect(floating.contains(CGPoint(x: canvas.midX, y: 202)))
    }

    @Test func compactAndOpenIslandsHaveOneRoundedBackground() {
        for compact in [false, true] {
            let rect = CGRect(x: 0, y: 0, width: 360, height: compact ? 45 : 240)
            let shape = NotchShape(topRadius: 0, bottomRadius: 22, topInset: 3, bottomInset: compact ? 3 : 0, compact: compact).path(in: rect)
            for x: CGFloat in [26, 105, 180, 255, 334] {
                #expect(shape.contains(CGPoint(x: x, y: 22)))
            }
            #expect(!shape.contains(CGPoint(x: rect.midX, y: 1)))
            #expect(!shape.contains(CGPoint(x: 1, y: 4)))
        }
    }

    @Test func buttonsSitAboveTheMenuBarAndFitWithoutShrinking() {
        #expect(NotchWindowController.panelLevel(dynamicIsland: true) == .statusBar)
        #expect(NotchWindowController.panelLevel(dynamicIsland: true).rawValue > NSWindow.Level.mainMenu.rawValue)
        let slot = NotchViewModel.islandButtonSize + 2
        let count = NotchTab.allCases.count
        #expect(NotchViewModel.islandButtonSize >= 38)
        #expect(NotchViewModel.islandTabRowHeight >= NotchViewModel.islandButtonSize)
        #expect(!IslandLayout.tabsFitBeside(tabCount: count, slot: slot, gap: 140, maxWidth: NotchViewModel.maxExpandedWidth))
        let floating = IslandLayout.panelWidth(tabs: NotchTab.allCases, gap: 320, floating: true, dropActions: false)
        #expect(floating >= CGFloat(count) * slot + IslandLayout.controlsWidth + 60)
        #expect(floating <= NotchViewModel.maxExpandedWidth)
    }

    @Test func tabPositionsStayPutAsCompactActivitiesChange() {
        let slot = NotchViewModel.islandButtonSize + 2
        let tabs = NotchTab.defaultTabs
        let split = IslandLayout.split(tabCount: tabs.count, slot: slot)
        #expect(split.left == 4 && split.right == 2)
        // Closed camera, T3, and T3 with a second activity. Home, other tabs and drops use the same width.
        for gap: CGFloat in [80, 154, 184] {
            for dropping in [false, true] {
                let width = IslandLayout.panelWidth(tabs: tabs, gap: gap, floating: false, dropActions: dropping)
                #expect(width == IslandLayout.contentMinWidth)
                #expect(IslandLayout.besideWidth(tabCount: tabs.count, slot: slot, gap: gap) <= width)
            }
        }
        #expect(IslandLayout.panelWidth(tabs: [.home], gap: 80, floating: false, dropActions: false) == IslandLayout.minWidth)
    }

    @Test func slidingOnlySelectsWithinTheSameGroup() {
        let tabs = Array(NotchTab.allCases.reversed())
        let size = NotchViewModel.islandButtonSize
        func target(_ x: CGFloat, _ y: CGFloat, dx: CGFloat = 70, dy: CGFloat = 0) -> NotchTab? {
            IslandLayout.slideTarget(at: .init(x: x, y: y), translation: .init(width: dx, height: dy), tabs: tabs)
        }
        for (index, tab) in tabs.enumerated() {
            let x = CGFloat(index) * (size + 2)
            #expect(target(x, 0) == tab)
            #expect(target(x + size - 1, size - 1, dx: -70) == tab)
        }
        #expect(target(-1, 19) == nil)
        #expect(target(5, size) == nil)
        #expect(target(5, -1) == nil)
        #expect(target(5, 19, dx: 5, dy: 16) == nil)
        #expect(target(CGFloat(tabs.count) * (size + 2) - 2, 19) == nil)
        #expect(IslandLayout.slideTarget(at: .zero, translation: .init(width: 30, height: 0), tabs: []) == nil)
    }

    @Test func anExpandedCardAndTheGapBelowItNeverTakeClicksOrDrops() {
        func target(_ x: CGFloat, _ y: CGFloat, expanded: Bool) -> DynamicIsland.PointerTarget {
            DynamicIsland.pointerTarget(at: CGPoint(x: x, y: y), gap: 350, bottom: 193, bandHeight: 37,
                                        hidden: false, expanded: expanded, overPanel: true)
        }
        #expect(target(0, 0, expanded: false) == .topCenter)
        #expect(target(0, 0, expanded: true) == .passThrough)
        for y: CGFloat in [4, 20, 192, 193, 200] {
            #expect(target(100, y, expanded: true) == .passThrough)
            #expect(target(-100, y, expanded: false) == .outside)
        }
        #expect(target(185, 0, expanded: false) == .edge)
        #expect(target(0, 201, expanded: true) == .panel)
        #expect(target(0, 221, expanded: false) == .panel)
    }

    @Test func contentSlidesBelowAGrowingIslandAndBackUp() {
        let band: CGFloat = 32
        // A closed pill, or one a few points taller than the band: nothing moves.
        #expect(DynamicIsland.panelOffset(islandBottom: 0, bandHeight: band) == 0)
        #expect(DynamicIsland.panelOffset(islandBottom: 29, bandHeight: band) == 0)
        #expect(DynamicIsland.panelOffset(islandBottom: 38, bandHeight: band) == 0)
        #expect(DynamicIsland.panelOffset(islandBottom: band + DynamicIsland.slideTolerance, bandHeight: band) == 0)
        // Open Now Playing (about 190 pt tall): the tabs start 8 pt under its bottom edge.
        let offset = DynamicIsland.panelOffset(islandBottom: 192, bandHeight: band)
        #expect(offset == 192 + DynamicIsland.slideGap)
        // Taller island, bigger slide; shrinking brings it back.
        #expect(DynamicIsland.panelOffset(islandBottom: 250, bandHeight: band) > offset)
        #expect(DynamicIsland.panelOffset(islandBottom: 36, bandHeight: band) == 0)
    }

    @Test func standInGrowsToANowPlayingCard() {
        let closed = DynamicIsland.simulatedMeasurement(cutout: 126, bandHeight: 32, musicPlaying: false, expanded: false)
        #expect(closed == .init(width: 126, bottom: 29))
        let playing = DynamicIsland.simulatedMeasurement(cutout: 126, bandHeight: 32, musicPlaying: true, expanded: false)
        #expect(playing.width == DynamicIsland.estimatedNowPlayingWidth)
        let open = DynamicIsland.simulatedMeasurement(cutout: 126, bandHeight: 32, musicPlaying: false, expanded: true)
        #expect(open.width == 330 && open.bottom == DynamicIsland.simulatedTop + 190)
        // Both are what the measuring path accepts as an island.
        #expect(DynamicIsland.maxIslandHeight >= open.bottom)
    }

    @Test func tabsSitBesideAppleIslandOnlyWhenTheyFit() {
        let max = NotchViewModel.maxExpandedWidth
        // A closed island and the default tabs: beside.
        #expect(IslandLayout.tabsFitBeside(tabCount: 6, slot: 32, gap: 146, maxWidth: max))
        // A wide island with every tab on: they get their own row.
        #expect(!IslandLayout.tabsFitBeside(tabCount: 13, slot: 27, gap: 350, maxWidth: max))
        // More tabs or a wider island never make it fit.
        #expect(IslandLayout.besideWidth(tabCount: 7, slot: 32, gap: 146) > IslandLayout.besideWidth(tabCount: 6, slot: 32, gap: 146))
        #expect(IslandLayout.besideWidth(tabCount: 6, slot: 32, gap: 256) > IslandLayout.besideWidth(tabCount: 6, slot: 32, gap: 146))
    }

    @Test func tabsBesideAlwaysGetASeatLeftOrRight() {
        for count in 1...NotchTab.allCases.count {
            for gap in stride(from: CGFloat(80), through: 500, by: 4) {
                let slot = NotchViewModel.islandButtonSize + 2
                guard IslandLayout.tabsFitBeside(tabCount: count, slot: slot, gap: gap, maxWidth: NotchViewModel.maxExpandedWidth) else { continue }
                let width = IslandLayout.width(contentMin: IslandLayout.minWidth, tabCount: count, slot: slot, gap: gap,
                                               tabsBeside: true, maxWidth: NotchViewModel.maxExpandedWidth)
                let side = (width - gap) / 2 - IslandLayout.bandPadding
                let split = IslandLayout.split(tabCount: count, slot: slot)
                #expect(split.left + split.right == count && split.left >= 1)
                // Both groups fit in the room beside Apple's island (the right one also shares it with the battery).
                #expect(CGFloat(split.left) * slot <= side)
                #expect(CGFloat(split.right) * slot + IslandLayout.controlsWidth + IslandLayout.controlsSpacing <= side)
            }
        }
    }

    @Test func theIslandHugsItsContent() {
        let max = NotchViewModel.maxExpandedWidth
        // Home is one column: noticeably narrower than the 640 it used to need.
        let home = IslandLayout.width(contentMin: IslandLayout.minWidth, tabCount: 6, slot: 32, gap: 146, tabsBeside: true, maxWidth: max)
        #expect(home >= IslandLayout.minWidth && home < IslandLayout.contentMinWidth)
        // Other tabs keep their width.
        let other = IslandLayout.width(contentMin: IslandLayout.contentMinWidth, tabCount: 6, slot: 32, gap: 146, tabsBeside: true, maxWidth: max)
        #expect(other == IslandLayout.contentMinWidth)
        // Apple's island open (gap 350): the battery and the gear still fit beside it, and the island never exceeds its maximum.
        let open = IslandLayout.width(contentMin: IslandLayout.minWidth, tabCount: 6, slot: 32, gap: 350, tabsBeside: false, maxWidth: max)
        #expect(open >= 350 + 2 * (NotchViewModel.headerTrailingReserve + 22))
        for gap in stride(from: CGFloat(100), through: 504, by: 50) {
            #expect(IslandLayout.width(contentMin: IslandLayout.contentMinWidth, tabCount: 13, slot: 27, gap: gap, tabsBeside: true, maxWidth: max) <= max)
        }
    }

    @Test func homeHeightOnlyPublishesRealChanges() {
        #expect(IslandLayout.homeHeight(measured: 0, current: nil) == nil)
        #expect(IslandLayout.homeHeight(measured: 240, current: nil) == 240)
        #expect(IslandLayout.homeHeight(measured: 240.4, current: 240) == nil)
        #expect(IslandLayout.homeHeight(measured: 240.5, current: 240) == nil)
        #expect(IslandLayout.homeHeight(measured: 241, current: 240) == 241)
        // Clamped to a sane range.
        #expect(IslandLayout.homeHeight(measured: 20, current: 240) == IslandLayout.homeHeightRange.lowerBound)
        #expect(IslandLayout.homeHeight(measured: 5000, current: 240) == IslandLayout.homeHeightRange.upperBound)
        #expect(IslandLayout.homeHeight(measured: 5000, current: IslandLayout.homeHeightRange.upperBound) == nil)
    }
}
