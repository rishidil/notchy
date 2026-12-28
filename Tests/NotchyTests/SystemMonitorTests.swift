import Foundation
import Testing
@testable import NotchIsland

/// The System tab's own logic: the speeds it shows and the history it keeps. The readings themselves (CPU ticks, memory,
/// network counters, disk) come from macOS.
struct SystemMonitorTests {
    /// Every speed reads in the unit that fits it: bytes under 1 KB, whole kilobytes under 1 MB, then megabytes with
    /// one decimal. Sweeps both sides of every boundary.
    @Test func everySpeedReadsInTheUnitThatFitsIt() {
        let cases: [(Double, String)] = [
            (0, "0 B/s"), (1, "1 B/s"), (1023, "1023 B/s"), (1024, "1 KB/s"), (1536, "2 KB/s"),
            (1024 * 1024 - 1, "1024 KB/s"), (1024 * 1024, "1.0 MB/s"), (5.25 * 1024 * 1024, "5.2 MB/s"),
            (1_000 * 1024 * 1024, "1000.0 MB/s"),
        ]
        for (value, expected) in cases { #expect(SystemMonitor.rate(value) == expected, "\(value)") }
        for b in stride(from: 0.0, to: 3 * 1024 * 1024, by: 997) {
            let text = SystemMonitor.rate(b)
            let unit = b < 1024 ? "B/s" : b < 1024 * 1024 ? "KB/s" : "MB/s"
            #expect(text.hasSuffix(" " + unit), "\(b) → \(text)")
        }
    }

    /// Open for a long time, the tab keeps only the last 40 samples of each graph, and every share it draws stays
    /// between none and all.
    @Test func theGraphsKeepTheLastFortySamples() {
        let monitor = SystemMonitor()
        for _ in 0..<45 { monitor.sample() }
        #expect(monitor.memoryHistory.count == 40)
        #expect(monitor.cpuHistory.count <= 40 && monitor.netHistory.count <= 40)
        #expect(monitor.memoryHistory.allSatisfy { (0...1).contains($0) })
        #expect(monitor.cpuHistory.allSatisfy { (0...1).contains($0) })
        #expect((0...1).contains(monitor.memoryFraction) && (0...1).contains(monitor.diskFraction))
        #expect(monitor.netIn >= 0 && monitor.netOut >= 0)
    }

    /// The demo's sample readings fill every graph, so the System tab never shows empty graphs in screenshots.
    @Test func theDemoFillsEveryGraph() {
        let monitor = SystemMonitor()
        monitor.applyDemo()
        #expect(monitor.cpuHistory.count == 40 && monitor.memoryHistory.count == 40 && monitor.netHistory.count == 40)
        #expect(monitor.diskTotal > 0 && (0...1).contains(monitor.diskFraction))
    }
}
