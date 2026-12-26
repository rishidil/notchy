import AppKit
import SwiftUI

/// Whether the person has scrolled a list themselves (a trackpad or wheel scroll, or dragging the scroller), as opposed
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

    /// Notes in `scrolled` when the person scrolls the scroll view this content sits in.
    func notesPersonScrolling(_ scrolled: PersonScrolled) -> some View {
        background(PersonScrollWatcher(scrolled: scrolled))
    }
}

/// Watches the enclosing `NSScrollView` for live scrolls, which AppKit posts only for the person's own scrolling, never
/// for `scrollTo`. Observes only while the list is in a window.
private struct PersonScrollWatcher: NSViewRepresentable {
    let scrolled: PersonScrolled

    func makeNSView(context: Context) -> WatcherView { WatcherView(scrolled) }
    func updateNSView(_ view: WatcherView, context: Context) {}

    final class WatcherView: NSView {
        private let scrolled: PersonScrolled
        private var observer: NSObjectProtocol?

        init(_ scrolled: PersonScrolled) {
            self.scrolled = scrolled
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard window != nil, let scroll = enclosingScrollView else { return }
            observer = NotificationCenter.default.addObserver(forName: NSScrollView.willStartLiveScrollNotification,
                                                              object: scroll, queue: .main) { [scrolled] _ in
                scrolled.value = true
            }
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
