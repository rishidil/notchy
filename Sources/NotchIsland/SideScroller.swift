import AppKit
import SwiftUI

/// Turns scroll events into how far a sideways row should move. Scrolling down (content moving up, as in any list)
/// reveals more on the right; scrolling up goes back left. Sideways movement never moves the row: two-finger sideways
/// swipes over the island switch tabs (`TabSwipe`).
///
/// AppKit already applies the natural-scrolling setting to `scrollingDeltaY`, so the row follows the fingers exactly
/// like a normal list does, whichever way that setting is.
struct SideScrollMapping {
    /// Points per line for mouse wheels, whose deltas count lines rather than points.
    static let lineStep: CGFloat = 24
    /// How far (in points) a trackpad gesture travels before it's treated as up/down or sideways.
    static let lockDistance: CGFloat = 3

    enum Axis: Equatable { case undecided, vertical, sideways }
    private(set) var axis: Axis = .undecided
    private var pendingX: CGFloat = 0, pendingY: CGFloat = 0

    /// How far to move the row for this event: positive reveals more on the right, 0 leaves it alone.
    mutating func delta(phase: NSEvent.Phase, momentumPhase: NSEvent.Phase, precise: Bool,
                        deltaX: CGFloat, deltaY: CGFloat) -> CGFloat {
        // A mouse wheel: no gesture phases, each notch on its own.
        if phase.isEmpty && momentumPhase.isEmpty {
            guard abs(deltaY) > abs(deltaX) else { return 0 }
            return -deltaY * (precise ? 1 : Self.lineStep)
        }
        // The glide after the fingers lift follows the gesture it belongs to.
        if !momentumPhase.isEmpty { return axis == .vertical ? -deltaY : 0 }
        if phase.contains(.began) || phase.contains(.mayBegin) { axis = .undecided; pendingX = 0; pendingY = 0 }
        guard phase.contains(.began) || phase.contains(.changed) else { return 0 }
        switch axis {
        case .vertical: return -deltaY
        case .sideways: return 0
        case .undecided:
            pendingX += deltaX
            pendingY += deltaY
            guard max(abs(pendingX), abs(pendingY)) >= Self.lockDistance else { return 0 }
            if abs(pendingY) > abs(pendingX) {
                axis = .vertical
                return -pendingY
            }
            axis = .sideways
            return 0
        }
    }

    /// Keeps the row between its first and last item: no overscroll, no rubber band.
    static func clamp(_ offset: CGFloat, content: CGFloat, visible: CGFloat) -> CGFloat {
        min(max(offset, 0), max(content - visible, 0))
    }
}

/// A single left-to-right row (cards) that moves with up/down scrolling, never with sideways swipes, so those keep
/// switching tabs. A soft fade marks each edge with more hidden behind it. When everything fits, it's a plain row.
///
/// Don't put it inside a vertical `ScrollView`: both would move.
struct SideScroller<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: Content
    @StateObject private var model = SideScrollModel()
    /// How wide the soft edge is where more cards are hidden.
    private static var fade: CGFloat { 56 }

    var body: some View {
        HStack(spacing: spacing) { content }
            .fixedSize(horizontal: true, vertical: false)
            .background(WidthReader { model.contentWidth = $0 })
            .offset(x: -model.offset)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading) // minWidth 0: as wide as the space, not the row
            .background(WidthReader { model.visibleWidth = $0 })
            .background(ScrollProbe(model: model))
            .clipped()
            .mask(fadeMask)
            .animation(.easeOut(duration: 0.2), value: model.hiddenLeft)
            .animation(.easeOut(duration: 0.2), value: model.hiddenRight)
            .onAppear { model.isOnScreen = true }
            .onDisappear { model.isOnScreen = false }
    }

    private var fadeMask: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: model.hiddenLeft ? Self.fade : 0)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: model.hiddenRight ? Self.fade : 0)
        }
    }
}

/// Owns the row's position and, only while the row is on screen and wider than its space, a local event monitor.
/// A monitor (not an NSScrollView) because the island's panel never becomes key or active: the monitor sees every
/// scroll event the app receives, before the panel's own `sendEvent`, and always passes it on unchanged.
final class SideScrollModel: ObservableObject {
    @Published private(set) var offset: CGFloat = 0
    @Published private(set) var hiddenLeft = false
    @Published private(set) var hiddenRight = false
    var contentWidth: CGFloat = 0 { didSet { if contentWidth != oldValue { layoutChanged() } } }
    var visibleWidth: CGFloat = 0 { didSet { if visibleWidth != oldValue { layoutChanged() } } }
    var isOnScreen = false { didSet { if isOnScreen != oldValue { layoutChanged() } } }
    weak var probe: NSView?

    private var mapping = SideScrollMapping()
    private var tracking = false // the current gesture started over the row
    private var monitor: Any?

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    private var overflows: Bool { contentWidth > visibleWidth + 1 }

    private func layoutChanged() {
        if isOnScreen && overflows {
            if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    self?.handle(event)
                    return event // never swallowed: the panel's tab swipe sees it too
                }
            }
        } else if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        move(to: offset)
    }

    private func handle(_ event: NSEvent) {
        guard let view = probe, let window = view.window, event.window === window else { return }
        let inside = view.bounds.contains(view.convert(event.locationInWindow, from: nil))
        let isWheel = event.phase.isEmpty && event.momentumPhase.isEmpty
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { tracking = inside }
        guard isWheel ? inside : tracking else { return }
        let d = mapping.delta(phase: event.phase, momentumPhase: event.momentumPhase,
                              precise: event.hasPreciseScrollingDeltas,
                              deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY)
        if d != 0 { move(to: offset + d) }
    }

    private func move(to proposed: CGFloat) {
        let new = SideScrollMapping.clamp(proposed, content: contentWidth, visible: visibleWidth)
        if new != offset { offset = new }
        let left = new > 0.5, right = new < contentWidth - visibleWidth - 0.5
        if left != hiddenLeft { hiddenLeft = left }
        if right != hiddenRight { hiddenRight = right }
    }
}

/// An empty view behind the row, so scroll events can be matched to the row's place in the window.
private struct ScrollProbe: NSViewRepresentable {
    let model: SideScrollModel

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        model.probe = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { model.probe = nsView }
}

/// Reports the width of the view it's the background of, now and whenever it changes.
private struct WidthReader: View {
    let onChange: (CGFloat) -> Void

    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { onChange(g.size.width) }
                .onChange(of: g.size.width) { _, width in onChange(width) }
        }
    }
}
