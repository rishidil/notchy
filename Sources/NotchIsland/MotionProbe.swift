import AppKit
import QuartzCore

/// Development only: measures the island's motion on screen. Off unless Notchy runs in demo mode with
/// `NOTCHY_MOTION_PROBE=1`, so it costs nothing otherwise. It tints the island's window faintly red (so a screen
/// recording shows the window's edges next to the island), logs every window frame change, and logs main-thread
/// stalls longer than 12 ms while it runs. Output goes to standard error.
enum MotionProbe {
    static let enabled = isDemoMode && ProcessInfo.processInfo.environment["NOTCHY_MOTION_PROBE"] == "1"

    static func log(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        FileHandle.standardError.write(Data(String(format: "[motion %.4f] %@\n", CACurrentMediaTime(), message()).utf8))
    }

    /// Runs `work` and logs how long it took (only while probing).
    static func timed<T>(_ name: @autoclosure () -> String, _ work: () -> T) -> T {
        guard enabled else { return work() }
        let start = CACurrentMediaTime()
        let result = work()
        log(String(format: "%@ took %.1f ms", name(), (CACurrentMediaTime() - start) * 1000))
        return result
    }

    private static var lastTick: CFTimeInterval = 0
    private static var watch: Timer?

    /// A 240 Hz timer on the main run loop: any gap over 12 ms means the main thread was busy (a dropped frame at 120 Hz).
    static func startStallWatch() {
        guard enabled, watch == nil else { return }
        lastTick = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 240, repeats: true) { _ in
            let now = CACurrentMediaTime()
            let gap = now - lastTick
            if gap > 0.012 { log(String(format: "stall %.1f ms", gap * 1000)) }
            lastTick = now
        }
        RunLoop.main.add(timer, forMode: .common)
        RepeatingTimers.track(timer)
        watch = timer
    }
}
