import Foundation
import Testing
@testable import NotchIsland

/// A live stream (internet radio, a live set) in the Music tile.
@Suite struct MusicLiveStreamTests {
    /// A stream with no length showed "0:00 / -0:00" and a scrub bar stuck at the start. Every length a player can
    /// report for a stream (none, negative, not a number, endless) now counts as live: no times, no scrub position,
    /// nothing ticking. A real song still gets its times, and no position, however odd, crashes the clock.
    @Test func aLiveStreamShowsLiveNotZeroTimes() {
        let positions: [Double] = [0, 1, 62, -5, 1e12, .infinity, -.infinity, .nan]
        for duration in [0, -1, -.infinity, .infinity, .nan] as [Double] {
            #expect(PlaybackTime.isLive(duration: duration), "[\(duration)] isn't live")
            for position in positions {
                #expect(PlaybackTime.labels(position: position, duration: duration) == nil, "[\(duration), \(position)] shows times")
            }
        }
        for duration in [0.5, 1, 214, 3600, 1e9] as [Double] {
            #expect(!PlaybackTime.isLive(duration: duration))
            for position in positions {
                let labels = PlaybackTime.labels(position: position, duration: duration)
                #expect(labels != nil, "[\(duration), \(position)] lost its times")
            }
        }
        #expect(PlaybackTime.labels(position: 62, duration: 214)! == ("1:02", "-2:32"))
        #expect(ProgressBar.format(.nan) == "0:00" && ProgressBar.format(-.infinity) == "0:00")
    }
}
