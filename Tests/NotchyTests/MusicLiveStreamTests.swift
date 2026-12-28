import Foundation
import Testing
@testable import NotchIsland

/// A live stream (internet radio, a live set) in the Music tile.
@Suite struct MusicLiveStreamTests {
    /// A stream with no length showed "0:00 / -0:00" and a scrub bar stuck at the start. Every length a player can
    /// report for a stream (none, negative, not a number, endless) now shows "Live" once the player confirms it, with no
    /// times or scrub position. A real song still gets its times, and no position, however odd, crashes the clock.
    @Test func aLiveStreamShowsLiveNotZeroTimes() {
        let positions: [Double] = [0, 1, 62, -5, 1e12, .infinity, -.infinity, .nan]
        for duration in [0, -1, -.infinity, .infinity, .nan] as [Double] {
            #expect(!PlaybackTime.hasLength(duration), "[\(duration)] counts as a length")
            for position in positions {
                #expect(PlaybackTime.display(position: position, duration: duration, isLive: true) == .live)
                // Not confirmed yet (a new song's length is on its way): never "Live", never times.
                #expect(PlaybackTime.display(position: position, duration: duration, isLive: false) == .waiting)
            }
        }
        for duration in [0.5, 1, 214, 3600, 1e9] as [Double] {
            for position in positions {
                guard case .times(_, _, let fraction) = PlaybackTime.display(position: position, duration: duration, isLive: true) else {
                    Issue.record("[\(duration), \(position)] lost its times"); continue
                }
                #expect((0...1).contains(fraction), "[\(duration), \(position)] bar at \(fraction)")
            }
        }
        #expect(PlaybackTime.display(position: 62, duration: 214, isLive: false)
                == .times(elapsed: "1:02", remaining: "-2:32", fraction: 62 / 214))
        #expect(ProgressBar.format(.nan) == "0:00" && ProgressBar.format(-.infinity) == "0:00")
    }

    /// A new song's notification can come before its length (Music streaming a track it hasn't buffered), and the
    /// full read 0.25 s later brings it. "Live" must not flash on that song: only a full read with no length makes a
    /// stream live, and the next song starts out not live.
    @Test @MainActor func aNewSongNeverFlashesLive() {
        let music = MusicController(listensToPlayers: false) // never talks to the real players
        func report(_ title: String, length: Double, fullRead: Bool) {
            var s = MusicController.Snapshot(state: "playing")
            s.title = title; s.artist = "Artist"; s.duration = length; s.fullRead = fullRead
            music.apply(s, from: .music)
        }
        report("Song", length: 0, fullRead: false)
        #expect(!music.isLiveStream, "a song's notification without its length showed Live")
        report("Song", length: 214, fullRead: true)
        #expect(!music.isLiveStream && music.duration == 214)
        report("Radio", length: 0, fullRead: false)
        #expect(!music.isLiveStream, "the next track inherited a state it hasn't earned")
        report("Radio", length: 0, fullRead: true)
        #expect(music.isLiveStream, "a confirmed stream isn't live")
        report("Radio", length: 0, fullRead: false) // its later notifications keep it live
        #expect(music.isLiveStream)
        report("Next song", length: 0, fullRead: false)
        #expect(!music.isLiveStream, "Live carried over to a new song")
        for (duration, fullRead, changed, was) in [(200.0, true, false, true), (.nan, true, true, false), (-1, false, false, true)] {
            #expect(MusicController.isLiveStream(duration: duration, fullRead: fullRead, trackChanged: changed, wasLive: was)
                    == (!PlaybackTime.hasLength(duration) && (fullRead || (!changed && was))))
        }
    }
}
