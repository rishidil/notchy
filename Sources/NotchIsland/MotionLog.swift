import AppKit
import Foundation

/// Every repeating timer Notchy starts through `Timer.every` (and the System tab's sampler, the pointer sampler and
/// `MotionProbe`'s stall watch), so a test can check that
/// nothing keeps waking Notchy once it's idle (CLAUDE.md, "Idle means idle"). Weak references only: it never keeps a
/// timer alive, and it costs one array append per timer started (they start rarely).
enum RepeatingTimers {
    private final class Weak { weak var timer: Timer?; init(_ t: Timer) { timer = t } }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var all: [Weak] = []
    /// Timers started on the main thread inside `recording`, which runs there in one go.
    nonisolated(unsafe) private static var recorded: [Weak]?

    static func track(_ timer: Timer) {
        lock.lock(); defer { lock.unlock() }
        all.removeAll { $0.timer?.isValid != true }
        all.append(Weak(timer))
        if Thread.isMainThread { recorded?.append(Weak(timer)) }
    }

    /// The repeating timers `body` starts (on the main thread, so no other code can start one in between) that are
    /// still scheduled when it returns or later: check `isValid` on the result.
    @MainActor static func recording(_ body: () -> Void) -> [Timer] {
        lock.lock(); recorded = []; lock.unlock()
        body()
        lock.lock(); defer { recorded = nil; lock.unlock() }
        return (recorded ?? []).compactMap(\.timer)
    }

    /// The repeating timers still scheduled.
    static var active: [Timer] {
        lock.lock(); defer { lock.unlock() }
        all.removeAll { $0.timer?.isValid != true }
        return all.compactMap(\.timer)
    }
}

/// `scripts/motion-check.sh` only: with `NOTCHY_MOTION_LOG=<file>` set (and `--demo`), Notchy writes one line per window
/// resize, island change and demo state, with wall-clock times, so the recording of the screen can be checked against
/// where the island should be. Off otherwise: nothing is computed or written.
enum MotionLog {
    static let url: URL? = {
        guard isDemoMode, let path = ProcessInfo.processInfo.environment["NOTCHY_MOTION_LOG"], !path.isEmpty else { return nil }
        FileManager.default.createFile(atPath: path, contents: nil)
        return URL(fileURLWithPath: path)
    }()
    static var isOn: Bool { url != nil }
    private static let queue = DispatchQueue(label: "notchy.motion-log", qos: .utility)
    private static let handle: FileHandle? = url.flatMap { try? FileHandle(forWritingTo: $0) }
    nonisolated(unsafe) private static var lastIsland = ""
    /// Set just before a change that eases instead of springing (switching tabs), for the next island line: its
    /// length and when it was set. It expires after `easeMarkerLifetime`, so a marker no island line picked up (the
    /// screen wasn't known yet, or nothing moved) can't attach to a later spring.
    nonisolated(unsafe) private static var pendingEase: (duration: Double, at: Date)?
    static let easeMarkerLifetime: TimeInterval = 0.3
    /// Tests only: record the ease marker even though the log is off, so they can see which changes ease.
    nonisolated(unsafe) static var recordsEaseForTests = false

    private static func write(_ line: String, at time: Date = Date()) {
        guard let handle else { return }
        let stamped = String(format: "%.4f ", time.timeIntervalSince1970) + line + "\n"
        queue.async { handle.write(Data(stamped.utf8)) }
    }

    /// Screen rects in AppKit points, origin bottom-left: x y w h.
    private static func rect(_ r: CGRect) -> String {
        String(format: "%.1f %.1f %.1f %.1f", r.minX, r.minY, r.width, r.height)
    }

    /// The island's screen, and the main screen (global screen coordinates are measured from its top-left corner).
    static func screen(_ frame: CGRect, scale: CGFloat) {
        guard isOn else { return }
        write("screen \(rect(frame)) scale \(scale) main \(rect(NSScreen.screens.first?.frame ?? frame))")
    }

    static func window(_ frame: CGRect) {
        guard isOn else { return }
        write("window \(rect(frame))")
    }

    /// The island's target rect on screen (what the spring is heading for), and whether it's drawn at all.
    static func island(_ vm: NotchViewModel, screen: CGRect) {
        guard isOn else { return }
        let line = islandLine(vm, screen: screen)
        let ease = takePendingEase()
        guard line != lastIsland else { return }
        lastIsland = line
        write(line + easeSuffix(ease))
    }

    /// How a change animates: the island's spring unless its line ends `ease <seconds>` (an easeInOut that long).
    static func easeSuffix(_ ease: Double?) -> String {
        ease.map { String(format: " ease %.3f", $0) } ?? ""
    }

    /// The island line (without the time stamp and ease), as `scripts/motion-analyze.py` parses it:
    /// `island x y w h` then key-value pairs.
    static func islandLine(_ vm: NotchViewModel, screen: CGRect) -> String {
        let r = vm.islandScreenRect(screen: screen)
        // Where the black starts, down from the screen's top (the shape sits a few points inside its frame beside
        // Apple's island; see `NotchViewModel.shapeInsets`).
        let raised = vm.isExpanded || vm.collapsedSize.height > vm.bandHeight
        let insets = NotchViewModel.shapeInsets(dynamicIsland: vm.hasDynamicIsland, floating: vm.isFloating,
                                                compact: vm.hasDynamicIsland && !raised, capsule: vm.capsuleInsets)
        // The shape's corner radii: a notch-shaped island is only full width along its top row (the shoulders curve in)
        // and its bottom corners curve in too, so the analyzer needs them to know how wide each row should be.
        return "island \(rect(r)) visible \(vm.isHiddenIdle ? 0 : 1) expanded \(vm.isExpanded ? 1 : 0) top \(vm.panelOffsetY + insets.top)"
            + " tab \(vm.tab.rawValue) look \(vm.islandLook.rawValue) rtop \(vm.topRadius) rbottom \(vm.bottomRadius)"
            // Beside Apple's island: the room Notchy leaves for it, and whether Notchy floats below it instead.
            + (vm.hasDynamicIsland ? " gap \(vm.centerGap) floating \(vm.isFloating ? 1 : 0) band \(vm.bandHeight)" : "")
    }

    /// The next island change eases in and out over `duration` instead of springing (`NotchViewModel.selectTab`).
    static func easeNextChange(duration: Double) {
        guard isOn || recordsEaseForTests else { return }
        pendingEase = (duration, Date())
    }

    /// The ease marker, if one was set in the last `easeMarkerLifetime` seconds; cleared either way.
    static func takePendingEase(now: Date = Date()) -> Double? {
        defer { pendingEase = nil }
        guard let p = pendingEase, now.timeIntervalSince(p.at) <= easeMarkerLifetime else { return nil }
        return p.duration
    }

    /// Apple's island as the demo scripts it (`demoScriptAppleIsland`), stamped with when it looks like that: its width,
    /// centered on the screen, and its bottom edge, down from the top of the screen. Each script has a number: a newer
    /// script replaces the reading, so the analyzer ignores an older one's later lines. `apple end`: that script is over
    /// (the real reading is back), so the analyzer stops comparing against it.
    static func apple(_ m: DynamicIsland.Measurement, at time: Date, script: Int) {
        guard isOn else { return }
        write(String(format: "apple %.1f %.1f script %d", m.width, m.bottom, script), at: time)
    }

    static func appleEnd(at time: Date, script: Int) {
        guard isOn else { return }
        write("apple end script \(script)", at: time)
    }

    /// Numbers the scripts in `apple` lines.
    nonisolated(unsafe) static var appleScripts = 0

    static func state(_ name: String) {
        guard isOn else { return }
        write("state \(name)")
    }
}

extension NotchViewModel {
    /// Where the island is drawn on screen once it has settled (AppKit points): SwiftUI draws it at the top center of
    /// the window, moved by `bodyOffsetX` and down by `panelOffsetY` (`NotchRootView`).
    func islandScreenRect(screen: CGRect) -> CGRect {
        Self.islandRect(in: CGRect(x: screen.midX - 1, y: screen.minY, width: 2, height: screen.height),
                        shape: shapeSize, offsetX: bodyOffsetX, offsetY: panelOffsetY)
    }

    /// The island's rect inside a window (or screen) frame: centered on its midX plus `offsetX`, its top `offsetY` below
    /// the frame's top edge.
    static func islandRect(in frame: CGRect, shape: CGSize, offsetX: CGFloat, offsetY: CGFloat) -> CGRect {
        CGRect(x: frame.midX + offsetX - shape.width / 2, y: frame.maxY - offsetY - shape.height,
               width: shape.width, height: shape.height)
    }
}

