import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("Dynamic Island Macs")
struct DynamicIslandTests {
    private func defaults() -> UserDefaults {
        let name = "NotchyTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func detectsThePROLEDMacBookPros() {
        let d = defaults()
        for model in ["Mac17,10", "Mac17,11", "Mac17,12", "Mac17,13"] {
            #expect(DynamicIsland.isPresent(model: model, defaults: d), "\(model)")
        }
        // Notch Macs, including the 2026 M5 Pro/Max (non-PROLED) and the M6 14-inch.
        for model in ["MacBookPro18,3", "Mac17,6", "Mac17,7", "Mac17,9", "Mac18,1", "Mac15,3", ""] {
            #expect(!DynamicIsland.isPresent(model: model, defaults: d), "\(model)")
        }
    }

    @Test func overrideWinsOverTheModel() {
        let d = defaults()
        d.set("on", forKey: "dynamicIsland")
        #expect(DynamicIsland.isPresent(model: "MacBookPro18,3", defaults: d))
        d.set("off", forKey: "dynamicIsland")
        #expect(!DynamicIsland.isPresent(model: "Mac17,11", defaults: d))
        d.set("auto", forKey: "dynamicIsland")
        #expect(DynamicIsland.isPresent(model: "Mac17,11", defaults: d))
    }

    @Test func gapFollowsTheMeasuredIsland() {
        // Measured: exactly that, plus a margin either side.
        #expect(DynamicIsland.reservedWidth(cutout: 120, measured: 260, musicPlaying: false) == 260 + 2 * DynamicIsland.margin)
        // Never narrower than the cutout, even if a measurement comes back small.
        #expect(DynamicIsland.reservedWidth(cutout: 120, measured: 80, musicPlaying: false) == 120 + 2 * DynamicIsland.margin)
        // Not found: the cutout, or Apple's wider Now Playing island while music plays.
        #expect(DynamicIsland.reservedWidth(cutout: 120, measured: nil, musicPlaying: false) == 120 + 2 * DynamicIsland.margin)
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
