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
            .init(pid: pid, owner: "System", layer: layer, bounds: CGRect(x: x, y: y, width: wd, height: h), alpha: alpha)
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

    @Test func worksOnASecondScreenBelowThePrimary() {
        // The built-in screen's top edge is at y = 1080 in CoreGraphics coordinates.
        let island = DynamicIsland.WindowInfo(pid: 7, owner: "System", layer: 1000,
                                              bounds: CGRect(x: 2000 - 100, y: 1082, width: 200, height: 30), alpha: 1)
        let found = DynamicIsland.islandCandidates([island], screenTopCG: 1080, screenMidX: 2000, screenWidth: 1512, ownPID: 1)
        #expect(found.count == 1)
    }
}
