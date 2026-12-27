import AppKit
import SwiftUI

/// Whether the person has scrolled a list themselves (a trackpad, Magic Mouse or wheel scroll, or dragging the scroller), as opposed
/// to Notchy scrolling it. A plain class, so noting it never redraws anything.
final class PersonScrolled {
    var value = false
}

extension View {
    /// For a scroll view that opens somewhere other than its top: `settle` scrolls it there when it appears, once it's
    /// first laid out, and again whenever its height changes until the person scrolls it. (A view can appear before
    /// it's laid out, and then a scroll does nothing; hidden windows, like the demo's snapshots, are laid out only when
    /// something draws them.) It can appear while the island is still growing or shrinking, and a scroll made while it
    /// was taller than its content does nothing. Height changes happen only while the island resizes, so nothing runs
    /// at idle. Put `.notesPersonScrolling(scrolled)` on the scroll view's content.
    func settlesWhileResizing(unless scrolled: PersonScrolled, _ settle: @escaping () -> Void) -> some View {
        onAppear { settle() }
            .background(GeometryReader { g in
                Color.clear.onChange(of: g.size.height, initial: true) { _, _ in if !scrolled.value { settle() } }
            })
    }

    /// For lazy content (`LazyVStack`), whose rows below the fold start out with estimated heights: `settle` runs
    /// again when the content's height changes, until `scrolled` is set, so the opening scroll isn't left short once
    /// those rows are measured. Put it on the scroll view's content.
    func settlesAsContentGrows(unless scrolled: PersonScrolled, _ settle: @escaping () -> Void) -> some View {
        background(GeometryReader { g in
            Color.clear.onChange(of: g.size.height, initial: true) { _, _ in if !scrolled.value { settle() } }
        })
    }

    /// Notes in `scrolled` when the person scrolls the scroll view this content sits in.
    func notesPersonScrolling(_ scrolled: PersonScrolled) -> some View {
        background(PersonScrollWatcher(scrolled: scrolled))
    }
}

/// Watches the enclosing `NSScrollView` for the person's own scrolling: live scrolls (trackpad, Magic Mouse, dragging the
/// scroller), which AppKit never posts for `scrollTo`, and mouse-wheel turns over the list, which don't start a live
/// scroll. Watches only while the list is in a window; the wheel monitor runs only when a scroll event arrives.
private struct PersonScrollWatcher: NSViewRepresentable {
    let scrolled: PersonScrolled

    func makeNSView(context: Context) -> PersonScrollWatcherView { PersonScrollWatcherView(scrolled) }
    func updateNSView(_ view: PersonScrollWatcherView, context: Context) {}
}

final class PersonScrollWatcherView: NSView {
    private let scrolled: PersonScrolled
    private var observer: NSObjectProtocol?
    private var wheelMonitor: Any?

    init(_ scrolled: PersonScrolled) {
        self.scrolled = scrolled
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watch()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        watch()
    }

    /// A scroll-wheel event is the person scrolling this list when it lands on the list: aimed at this window (or at
    /// no window in particular) and over the list on screen.
    func noteWheel(_ event: NSEvent) {
        guard let window, let scroll = enclosingScrollView else { return }
        if let target = event.window, target !== window { return }
        let onScreen = event.window.map { $0.convertPoint(toScreen: event.locationInWindow) } ?? event.locationInWindow
        guard window.convertToScreen(scroll.convert(scroll.bounds, to: nil)).contains(onScreen) else { return }
        scrolled.value = true
    }

    private func watch() {
        stopWatching()
        guard window != nil, let scroll = enclosingScrollView else { return }
        // No queue: noted at once, before the scroll moves anything (AppKit posts it on the main thread). Through the
        // main queue it would land after the layout the scroll causes, which could settle the list once more.
        observer = NotificationCenter.default.addObserver(forName: NSScrollView.willStartLiveScrollNotification,
                                                          object: scroll, queue: nil) { [scrolled] _ in
            scrolled.value = true
        }
        wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.noteWheel(event)
            return event
        }
    }

    private func stopWatching() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
        observer = nil
        wheelMonitor = nil
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
    }
}

/// The row a list opens at, moved to the top by AppKit as well as by SwiftUI. SwiftUI's `scrollTo` lands only once the
/// window is drawn, so in a window nothing draws (the demo's hidden snapshots, a sleeping display) it can stay pending
/// and the list stays at its top; this moves the scroll view itself. Mark the row with `.marksOpeningRow(_:)`.
final class OpeningRow {
    fileprivate weak var marker: NSView?

    /// Scrolls the row's scroll view so the row is at the top, as far as the content allows, unless the person has
    /// scrolled. Runs just after the layout that asked for it, once the row is in place.
    func scrollToTop(unless scrolled: PersonScrolled) {
        DispatchQueue.main.async { [weak self] in
            guard !scrolled.value, let marker = self?.marker, let scroll = marker.enclosingScrollView,
                  let doc = scroll.documentView else { return }
            let row = marker.convert(marker.bounds, to: doc)
            let clip = scroll.contentView
            let fromTop = doc.isFlipped ? row.minY : doc.bounds.height - row.maxY
            let y = min(max(0, fromTop), max(0, doc.bounds.height - clip.bounds.height))
            let originY = doc.isFlipped ? y : doc.bounds.height - clip.bounds.height - y
            guard abs(clip.bounds.origin.y - originY) > 0.5 else { return }
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: originY))
            scroll.reflectScrolledClipView(clip)
        }
    }
}

extension View {
    /// Marks this row as the one its list opens at (see `OpeningRow`).
    func marksOpeningRow(_ row: OpeningRow) -> some View {
        background(OpeningRowMarker(row: row))
    }
}

private struct OpeningRowMarker: NSViewRepresentable {
    let row: OpeningRow

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        row.marker = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { row.marker = view }
}
