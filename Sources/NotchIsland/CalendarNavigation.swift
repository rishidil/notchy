import EventKit
import Foundation

/// What the Calendar tab is showing: the range that was fetched, and its events.
struct VisibleEvents: Equatable {
    var range: DateInterval?
    var events: [CalendarService.EventInfo] = []
}

/// A range fetch that's running (a stale epoch's result is dropped, so the epoch is part of the key).
struct PendingFetch: Hashable {
    let range: DateInterval
    let epoch: Int
}

/// Moving around the calendar (day, week, month) and loading only the visible range.
///
/// Loading is lazy: nothing is fetched until the Calendar tab is open, ranges are fetched on a background queue and
/// cached, and the cache is dropped when EventKit says something changed (`EKEventStoreChanged`) or the person turns a
/// calendar on or off. Nothing polls.
extension CalendarService {
    private static let cacheLimit = 12

    var visibleRange: DateInterval { CalendarRange.visibleRange(viewMode, anchor: anchor) }
    var isShowingToday: Bool { CalendarRange.showsToday(viewMode, anchor: anchor) }

    /// The Calendar tab opened or closed. Opening starts on today and loads what's visible.
    func setTabOpen(_ open: Bool) {
        tabIsOpen = open
        guard open else { return }
        let today = Calendar.current.startOfDay(for: Date())
        if anchor != today { anchor = today }
        loadVisible()
    }

    func move(by amount: Int) {
        anchor = CalendarRange.step(viewMode, from: anchor, by: amount)
        loadVisible()
    }

    func goToToday() {
        anchor = Calendar.current.startOfDay(for: Date())
        loadVisible()
    }

    func setViewMode(_ mode: CalendarViewMode) {
        guard mode != viewMode else { return }
        viewMode = mode
        if !isDemoMode { mode.save() }
        loadVisible()
    }

    /// Opens one day (a tap on a day in the week or month view).
    func show(day: Date) {
        anchor = Calendar.current.startOfDay(for: day)
        setViewMode(.day)
        loadVisible()
    }

    /// Screenshots: show a particular view without saving anything.
    func demoShow(_ mode: CalendarViewMode, anchor day: Date = Date()) {
        viewMode = mode
        anchor = Calendar.current.startOfDay(for: day)
        loadVisible()
    }

    /// Calendars changed (an event was added, edited or synced, or a calendar was turned on or off).
    func invalidateRanges() {
        rangeEpoch += 1
        rangeCache = [:]
        if tabIsOpen { loadVisible() }
    }

    /// Publishes the visible range's events: straight from the cache when it has them, otherwise fetched in the
    /// background first.
    func loadVisible() {
        let range = visibleRange
        if let cached = rangeCache[range] { publish(range, cached); return }
        if isDemoMode {
            let events = demoEvents.filter { $0.start < range.end && $0.end > range.start }.sorted(by: CalendarRange.order)
            remember(range, events)
            publish(range, events)
            return
        }
        guard authorized else { return }
        let epoch = rangeEpoch
        let key = PendingFetch(range: range, epoch: epoch)
        if pending.contains(key) { return } // already on its way
        pending.insert(key)
        let excludedNow = excluded
        fetchQueue.async { [weak self] in
            guard let self else { return }
            let included = self.store.calendars(for: .event).filter { !excludedNow.contains($0.calendarIdentifier) }
            var events: [EventInfo] = []
            if !included.isEmpty {
                let predicate = self.store.predicateForEvents(withStart: range.start, end: range.end, calendars: included)
                events = self.store.events(matching: predicate).map(Self.info).sorted(by: CalendarRange.order)
            }
            DispatchQueue.main.async {
                self.pending.remove(key)
                guard epoch == self.rangeEpoch else { return } // calendars changed meanwhile; a newer load is on its way
                self.remember(range, events)
                if range == self.visibleRange { self.publish(range, events) }
            }
        }
    }

    private func remember(_ range: DateInterval, _ events: [EventInfo]) {
        if rangeCache.count >= Self.cacheLimit { rangeCache = [:] }
        rangeCache[range] = events
    }

    /// Only a real change redraws the island.
    private func publish(_ range: DateInterval, _ events: [EventInfo]) {
        let new = VisibleEvents(range: range, events: events)
        if visible != new { visible = new }
    }
}
