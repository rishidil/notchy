import Foundation

/// How much of the calendar the Calendar tab shows. Remembered between launches.
enum CalendarViewMode: String, CaseIterable, Identifiable {
    case day, week, month

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    static let defaultsKey = "calendarViewMode"
    static let standard: CalendarViewMode = .day

    /// The last view the person picked (Day if nothing, or something unknown, was saved).
    static func restore(from defaults: UserDefaults = AppDefaults.store) -> CalendarViewMode {
        defaults.string(forKey: defaultsKey).flatMap(CalendarViewMode.init(rawValue:)) ?? standard
    }

    func save(to defaults: UserDefaults = AppDefaults.store) { defaults.set(rawValue, forKey: Self.defaultsKey) }
}

/// Date math for the Calendar tab: which days a view covers, how to step between them, and which events fall on
/// which day. Pure functions of a `Calendar` (so tests can use any locale, week start or time zone). Days are always
/// stepped with `Calendar.date(byAdding:)`, never by adding 86,400 seconds, so daylight-saving changes can't skip or
/// repeat a day.
enum CalendarRange {
    /// The first moment of the week containing `date`, using the calendar's first weekday (Sunday in the US,
    /// Monday in much of Europe).
    static func startOfWeek(containing date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        let back = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        return dayStart(byAdding: -back, to: day, calendar: calendar)
    }

    /// The span of time a view covers. For Month that's whole weeks, so it includes the few days of the neighboring
    /// months that fill the first and last row of the grid.
    static func visibleRange(_ mode: CalendarViewMode, anchor: Date, calendar: Calendar = .current) -> DateInterval {
        let day = calendar.startOfDay(for: anchor)
        switch mode {
        case .day:
            return DateInterval(start: day, end: dayStart(byAdding: 1, to: day, calendar: calendar))
        case .week:
            let start = startOfWeek(containing: day, calendar: calendar)
            return DateInterval(start: start, end: dayStart(byAdding: 7, to: start, calendar: calendar))
        case .month:
            let first = monthStart(of: day, calendar: calendar)
            let nextMonth = calendar.date(byAdding: .month, value: 1, to: first) ?? first.addingTimeInterval(31 * 86400)
            let lastDay = calendar.date(byAdding: .day, value: -1, to: nextMonth) ?? nextMonth
            let start = startOfWeek(containing: first, calendar: calendar)
            let lastWeek = startOfWeek(containing: lastDay, calendar: calendar)
            let end = dayStart(byAdding: 7, to: lastWeek, calendar: calendar)
            return DateInterval(start: start, end: end)
        }
    }

    /// The first moment of the day `days` away. (Plain `date(byAdding:)` from a day that starts at 1 AM, where DST
    /// begins at midnight, would land at 1 AM and run an hour into the next day.)
    private static func dayStart(byAdding days: Int, to day: Date, calendar: Calendar) -> Date {
        let moved = calendar.date(byAdding: .day, value: days, to: day) ?? day.addingTimeInterval(Double(days) * 86400)
        return calendar.startOfDay(for: moved)
    }

    static func monthStart(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? calendar.startOfDay(for: date)
    }

    /// Every day (as its first moment) inside the range.
    static func days(in range: DateInterval, calendar: Calendar = .current) -> [Date] {
        var days: [Date] = []
        var day = calendar.startOfDay(for: range.start)
        while day < range.end, days.count < 400 {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next) // where DST starts at midnight, a day begins at 1 AM
        }
        return days
    }

    /// The Month view's rows: one array of seven days per week (four to six weeks).
    static func monthWeeks(anchor: Date, calendar: Calendar = .current) -> [[Date]] {
        let all = days(in: visibleRange(.month, anchor: anchor, calendar: calendar), calendar: calendar)
        return stride(from: 0, to: all.count, by: 7).map { Array(all[$0..<min($0 + 7, all.count)]) }
    }

    /// The seven days of a week, starting on the calendar's first weekday (the Month view's column headers).
    static func weekdays(calendar: Calendar = .current) -> [Date] {
        days(in: visibleRange(.week, anchor: Date(), calendar: calendar), calendar: calendar)
    }

    /// Where the previous (`-1`) or next (`+1`) button goes: a day, a week or a month away. Month steps keep the
    /// day of the month where they can (31 Jan → 28 Feb) and always land inside the neighboring month.
    static func step(_ mode: CalendarViewMode, from anchor: Date, by amount: Int, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: anchor)
        let component: Calendar.Component
        let value: Int
        switch mode {
        case .day: component = .day; value = amount
        case .week: component = .day; value = 7 * amount
        case .month: component = .month; value = amount
        }
        let moved = calendar.date(byAdding: component, value: value, to: day) ?? day
        return calendar.startOfDay(for: moved)
    }

    /// Whether the Today button is needed: today isn't inside what's showing.
    static func showsToday(_ mode: CalendarViewMode, anchor: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        visibleRange(mode, anchor: anchor, calendar: calendar).contains(now)
    }

    /// Whether an event covers any part of a day. Ends are exclusive (an event that ends at midnight belongs to the
    /// day before), and an event with no length counts on the day it starts.
    static func event(_ event: CalendarService.EventInfo, overlaps day: Date, calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: day)
        let end = dayStart(byAdding: 1, to: start, calendar: calendar)
        if event.end <= event.start { return event.start >= start && event.start < end }
        return event.start < end && event.end > start
    }

    /// Events by day for the given days. A multi-day event appears on each day it covers. Within a day, all-day
    /// events come first, then by start time.
    static func group(_ events: [CalendarService.EventInfo], days: [Date], calendar: Calendar = .current)
        -> [Date: [CalendarService.EventInfo]] {
        var result: [Date: [CalendarService.EventInfo]] = [:]
        for day in days {
            let key = calendar.startOfDay(for: day)
            let matching = events.filter { event($0, overlaps: key, calendar: calendar) }.sorted(by: order)
            if !matching.isEmpty { result[key] = matching }
        }
        return result
    }

    static func order(_ a: CalendarService.EventInfo, _ b: CalendarService.EventInfo) -> Bool {
        if a.isAllDay != b.isAllDay { return a.isAllDay }
        if a.start != b.start { return a.start < b.start }
        return a.title < b.title
    }

    /// What the Week view shows beside an event: "All day", its start time, or "Continues" on later days of a long one.
    static func timeLabel(_ event: CalendarService.EventInfo, on day: Date, calendar: Calendar = .current) -> String {
        if event.isAllDay { return "All day" }
        if calendar.isDate(event.start, inSameDayAs: day) { return event.start.formatted(date: .omitted, time: .shortened) }
        return "Continues"
    }
}
