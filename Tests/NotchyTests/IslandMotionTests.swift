import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

/// The open island must never jump while its window follows it. With Apple's Dynamic Island the window is only as big
/// as the island, so it grows whenever the island does: switching to the taller AI tab, or sliding down below Apple's
/// volume or brightness indicator. In 1.25.0 growing the window also resized the island's SwiftUI view, and the whole
/// island dropped about 30 pt and sprang back up.
@Suite("Island motion", .serialized)
struct IslandMotionTests {
    /// A 14-inch MacBook Pro's screen.
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let canvas = CGSize(width: NotchViewModel.canvasWidth, height: NotchViewModel.islandCanvasHeight)

    /// The island window as `NotchWindowController` builds it: a borderless panel whose content view holds the island's
    /// view at the canvas size.
    @MainActor private func islandWindow(_ frame: CGRect) -> (NSWindow, NSView) {
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let container = IslandCanvasView()
        let island = NSView()
        container.addSubview(island)
        window.contentView = container
        container.canvas = canvas
        window.setFrame(frame, display: false)
        return (window, island)
    }

    /// Samples a spring from `from` to `to` at 120 Hz, as the screen draws it.
    private func springSamples(response: Double, damping: Double, from: Double, to: Double) -> [Double] {
        let spring = Spring(response: response, dampingRatio: damping)
        return (0...Int(1.2 * 120)).map { from + spring.value(target: to - from, time: Double($0) / 120) }
    }

    /// Resizes the window frame by frame the way `NotchWindowController` does while the island springs from one size to
    /// another, and checks after every frame that the island's view kept its place and its size on screen: its top
    /// edge on the screen's top edge, its center on the screen's center, and never resized (a resized SwiftUI view has
    /// to lay out and draw again, and until it has, it sits in the wrong place).
    @MainActor private func expectPinned(heights: [CGFloat], widths: [CGFloat], offsets: [CGFloat],
                                         sourceLocation: SourceLocation = #_sourceLocation) {
        let start = NotchViewModel.islandWindowFrame(screen: screen, body: CGSize(width: widths[0], height: heights[0]),
                                                     offsetY: offsets[0])
        let (window, island) = islandWindow(start)
        defer { window.close() }
        var moved: [String] = []
        for i in heights.indices {
            let target = NotchViewModel.islandWindowFrame(screen: screen, body: CGSize(width: widths[i], height: heights[i]),
                                                          offsetY: offsets[i])
            window.setFrame(NotchViewModel.islandWindowFrame(during: window.frame, to: target, screen: screen), display: false)
            let onScreen = window.convertToScreen(island.convert(island.bounds, to: nil))
            if onScreen.maxY != screen.maxY || onScreen.midX != screen.midX || onScreen.size != canvas {
                moved.append("frame \(i): \(onScreen)")
            }
        }
        let framesMoved = moved.count, first = moved.prefix(2).joined(separator: "; ")
        #expect(framesMoved == 0, "the island moved or was resized in \(framesMoved) of \(heights.count) frames, first: \(first)",
                sourceLocation: sourceLocation)
    }

    @Test @MainActor func growingTheWindowNeverMovesTheIslandDown() {
        // Home (249 pt) to the AI tab (339 pt), with the island spring.
        let heights = springSamples(response: 0.42, damping: 0.8, from: 249, to: 339).map { CGFloat($0) }
        expectPinned(heights: heights, widths: Array(repeating: 642, count: heights.count),
                     offsets: Array(repeating: 0, count: heights.count))
    }

    @Test @MainActor func slidingBelowApplesVolumeIndicatorNeverMovesTheIslandDown() {
        // Apple's indicator grows: Notchy slides down 56 pt and widens with the hand-over spring, then comes back.
        let down = springSamples(response: 0.18, damping: 0.92, from: 0, to: 56)
        let back = springSamples(response: 0.18, damping: 0.92, from: 56, to: 0)
        let offsets = (down + back).map { CGFloat($0) }
        let widths = offsets.map { 642 + $0 } // wider with Apple's indicator
        expectPinned(heights: Array(repeating: 249, count: offsets.count), widths: widths, offsets: offsets)
    }

    @Test @MainActor func shrinkingTheWindowNeverMovesTheIslandEither() {
        let heights = springSamples(response: 0.42, damping: 0.8, from: 339, to: 249).map { CGFloat($0) }
        expectPinned(heights: heights, widths: Array(repeating: 642, count: heights.count),
                     offsets: Array(repeating: 0, count: heights.count))
    }

    /// The window has to be big enough before the island's first frame is drawn, or that frame is cut off. A change can
    /// come from main-queue work (a service publishing, a timer); AppKit then draws before it serves the next main-queue
    /// block, so a main-queue hop to fit the window comes a frame late.
    @Test func theWindowGrowsBeforeTheIslandDraws() async {
        // Runs off the main thread, so the main thread's own run loop serves the main queue as it does in the app.
        let events = EventLog()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                let fit = BeforeDraw { events.add("fit") }
                // Core Animation and SwiftUI draw when the run loop is about to wait.
                var observer: CFRunLoopObserver?
                observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, _ in
                    guard events.started else { return }
                    events.add("draw")
                    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
                    withExtendedLifetime(fit) { done.resume() }
                }
                CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
                // The island changes in main-queue work (a service publishing, a timer's follow-up) …
                DispatchQueue.main.async {
                    events.started = true
                    fit.request()
                    fit.request() // … several times in one turn
                }
            }
        }
        #expect(events.list == ["fit", "draw"])
    }
}

/// What happened, in order (only touched on the main thread).
private final class EventLog: @unchecked Sendable {
    var started = false
    private(set) var list: [String] = []
    func add(_ event: String) { list.append(event) }
}
