import Foundation
import Testing
@testable import NotchIsland

@Suite("Music progress ticking")
struct MusicProgressTickTests {
    /// Whether a view, as built now, schedules a redraw: a `TimelineView`, or a running `TimerClock` (its body is one).
    static func ticks(_ description: String) -> Bool {
        description.contains("TimelineView<") || description.contains("running: true")
    }

    /// The Music tab's progress bar redrew once a second while the music was paused (or a stream with no length played),
    /// though nothing on it moves then. Sweeps playing and paused, with and without a known length.
    @Test @MainActor func aPausedSongsProgressBarNeverTicks() {
        let music = MusicController(listensToPlayers: false) // never talks to the real players
        for duration in [0.0, 200] {
            for playing in [true, false] {
                music.applyDemo(title: "Song", artist: "Artist", album: "", duration: duration, position: 30, artwork: nil,
                                playing: playing)
                let tree = String(describing: ProgressBar(music: music).body)
                #expect(Self.ticks(tree) == (playing && duration > 0), "playing \(playing), length \(duration)")
            }
        }
    }
}
