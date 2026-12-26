import AppKit
import SwiftUI

/// Whether the person has scrolled a list themselves (a trackpad, Magic Mouse or wheel scroll, or dragging the scroller), as opposed
/// to Notchy scrolling it. A plain class, so noting it never redraws anything.
final class PersonScrolled {
    var value = false
}

extension View {
    /// For a scroll view that opens somewhere other than its top: `settle` scrolls it there when it appears, and again
    /// whenever its height changes until the person scrolls it. It can appear while the island is still growing or
    /// shrinking, and a scroll made while it was taller than its content does nothing. Height changes happen only while
    /// the island resizes, so nothing runs at idle. Put `.notesPersonScrolling(scrolled)` on the scroll view's content.
    func settlesWhileResizing(unless scrolled: PersonScrolled, _ settle: @escaping () -> Void) -> some View {
        onAppear { settle() }
            .background(GeometryReader { g in
                Color.clear.onChange(of: g.size.height) { _, _ in if !scrolled.value { settle() } }
            })
    }

    /// For lazy content (`LazyVStack`), whose rows below the fold start out with estimated heights: `settle` runs
    /// again when the content's height changes, until `scrolled` is set, so the opening scroll isn't left short once
    /// those rows are measured. Put it on the scroll view's content.
    func settlesAsContentGrows(unless scrolled: PersonScrolled, _ settle: @escaping () -> Void) -> some View {
        background(GeometryReader { g in
            Color.clear.onChange(of: g.size.height) { _, _ in if !scrolled.value { settle() } }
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
