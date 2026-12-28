import AppKit
import SwiftUI

// MARK: - Calendar tab: Day, Week and Month

struct CalendarTab: View {
    @ObservedObject var calendar: CalendarService

    var body: some View {
        Group {
            if calendar.authorized { content } else { needsAccess }
        }
        .onAppear { calendar.setTabOpen(true) }
        .onDisappear { calendar.setTabOpen(false) }
    }

    private var needsAccess: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar.badge.exclamationmark").font(.system(size: 26))
            Text(calendar.denied ? "Calendar access was denied" : "Notchy needs calendar access")
                .font(.system(size: 13, weight: .semibold))
            PillButton(title: calendar.denied ? "Open System Settings" : "Allow access") { calendar.requestAccess() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 16) {
            CalendarSidebar(calendar: calendar).frame(width: CalendarSidebar.width, alignment: .leading)
            CalendarPane(calendar: calendar)
        }
    }
}

/// The words above the buttons: which day, week or month this is.
struct CalendarTitle: Equatable {
    var caption: String
    var big: String
    var detail: String
    var captionIsToday: Bool

    /// The big line shrinks to at most this share of its size to fit the sidebar (24 pt → 12 pt, above the 9.5 pt floor).
    static let bigMinimumScale: CGFloat = 0.5

    static func make(_ mode: CalendarViewMode, anchor: Date, now: Date = Date(), calendar: Calendar = .current,
                     locale: Locale = .current) -> CalendarTitle {
        let range = CalendarRange.visibleRange(mode, anchor: anchor, calendar: calendar)
        let isToday = range.contains(now)
        // The Month grid also shows a few days of the neighboring months, so "this month" compares months.
        let isThisMonth = calendar.isDate(anchor, equalTo: now, toGranularity: .month)
        switch mode {
        case .day:
            return CalendarTitle(caption: anchor.formatted(.dateTime.weekday(.wide)).uppercased(),
                                 big: anchor.formatted(.dateTime.day()),
                                 detail: anchor.formatted(.dateTime.month(.wide).year()), captionIsToday: isToday)
        case .week:
            let last = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.end
            let next = CalendarRange.visibleRange(.week, anchor: now, calendar: calendar)
            let relative = isToday ? "THIS WEEK"
                : (range.start == next.end ? "NEXT WEEK" : (range.end == next.start ? "LAST WEEK" : anchor.formatted(.dateTime.year())))
            return CalendarTitle(caption: relative, big: weekSpan(range.start, last, calendar: calendar, locale: locale),
                                 detail: weekYears(range.start, last, calendar: calendar, locale: locale), captionIsToday: isToday)
        case .month:
            return CalendarTitle(caption: isThisMonth ? "THIS MONTH" : anchor.formatted(.dateTime.year()),
                                 big: anchor.formatted(.dateTime.month(.wide)),
                                 detail: anchor.formatted(.dateTime.year()), captionIsToday: isThisMonth)
        }
    }
}

extension CalendarTitle {
    /// A week's days without the year ("Dec 6 – 12", "Dec 27 – Jan 2"): the year is on the line below. A week across
    /// New Year showed "Dec 27, 2026 – Jan 2, 2027", far too wide for the sidebar, cut to "Dec 27, 2026 – Ja…".
    static func weekSpan(_ first: Date, _ last: Date, calendar: Calendar, locale: Locale) -> String {
        var choices: [String] = []
        if calendar.isDate(first, equalTo: last, toGranularity: .year) {
            var style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            style = style.month(.abbreviated).day()
            choices.append(style.format(first..<last))
        }
        // Some languages spell out both months in a range even when asked for short ones (Finnish
        // "26. tammikuuta – 1. helmikuuta"), or have long short month names (Mongolian "10-р сарын 24"): too wide even
        // at the smallest size, so fall back to each end short, then to month numbers.
        let day = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day()
        for month in [day.month(.abbreviated), day.month(.defaultDigits)] {
            choices.append("\(month.format(first)) – \(month.format(last))")
        }
        return choices.first { smallestWidth($0) <= CalendarSidebar.width } ?? choices[choices.count - 1]
    }

    /// How wide `text` is in the Week heading's font (24 pt rounded semibold) at its smallest allowed size.
    static func smallestWidth(_ text: String) -> CGFloat {
        let size = 24 * bigMinimumScale
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The week's year, or both years for a week across New Year ("2026 – 2027").
    static func weekYears(_ first: Date, _ last: Date, calendar: Calendar, locale: Locale) -> String {
        let year = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).year()
        let a = year.format(first), b = year.format(last)
        return a == b ? b : "\(a) – \(b)"
    }
}

// MARK: Sidebar

struct CalendarSidebar: View {
    @ObservedObject var calendar: CalendarService
    static let width: CGFloat = 160

    var body: some View {
        let title = CalendarTitle.make(calendar.viewMode, anchor: calendar.anchor)
        VStack(alignment: .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title.caption)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(title.captionIsToday ? NotchTab.calendar.tint : .white.opacity(0.5))
                Text(title.big)
                    .font(.system(size: calendar.viewMode == .day ? 38 : 24, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(CalendarTitle.bigMinimumScale)
                Text(title.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            .animation(nil, value: title)
            Spacer(minLength: 2)
            navigation
            CalendarModePicker(calendar: calendar)
            footer
        }
    }

    private var navigation: some View {
        HStack(spacing: 4) {
            arrow("chevron.left", label: "Previous \(calendar.viewMode.rawValue)", by: -1)
            arrow("chevron.right", label: "Next \(calendar.viewMode.rawValue)", by: 1)
            if !calendar.isShowingToday {
                PillButton(title: "Today", tint: NotchTab.calendar.tint.opacity(0.85)) {
                    withAnimation(NotchViewModel.spring) { calendar.goToToday() }
                }
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(NotchViewModel.spring, value: calendar.isShowingToday)
    }

    private func arrow(_ symbol: String, label: String, by amount: Int) -> some View {
        Button { withAnimation(NotchViewModel.spring) { calendar.move(by: amount) } } label: {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .bold))
                .frame(width: 26, height: 22)
                .background(Capsule().fill(.white.opacity(0.08)))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            calendarsMenu
            if !calendar.hasGoogle && !calendar.hasMicrosoft {
                Button { calendar.openInternetAccounts() } label: {
                    Text("+ Add account").font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
            }
        }
    }

    private var calendarsMenu: some View {
        let groups = Dictionary(grouping: calendar.calendars, by: \.source)
        return Menu {
            ForEach(groups.keys.sorted(), id: \.self) { source in
                Section(source) {
                    ForEach(groups[source] ?? []) { c in
                        Toggle(c.title, isOn: Binding(get: { !calendar.excluded.contains(c.id) },
                                                      set: { calendar.setCalendar(c.id, included: $0) }))
                    }
                }
            }
            Divider()
            Button("Add a Google, Outlook or other account…") { calendar.openInternetAccounts() }
        } label: {
            Label("Calendars", systemImage: "line.3.horizontal.decrease.circle")
                .font(.system(size: 10.5, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(0.75)
    }
}

/// Day / Week / Month, the same capsule control as the Timer tab's mode picker.
struct CalendarModePicker: View {
    @ObservedObject var calendar: CalendarService

    var body: some View {
        HStack(spacing: 1) {
            ForEach(CalendarViewMode.allCases) { mode in
                let selected = calendar.viewMode == mode
                Button { withAnimation(NotchViewModel.spring) { calendar.setViewMode(mode) } } label: {
                    Text(mode.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 20)
                        .background(Capsule().fill(selected ? Color.white.opacity(0.16) : .clear))
                        .foregroundStyle(selected ? Color.white : Color.white.opacity(0.5))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("\(mode.title) view")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.06)))
    }
}

// MARK: The events

struct CalendarPane: View {
    @ObservedObject var calendar: CalendarService

    var body: some View {
        let range = calendar.visibleRange
        let loaded = calendar.visible.range == range
        let days = CalendarRange.days(in: range)
        let byDay = loaded ? CalendarRange.group(calendar.visible.events, days: days) : [:]
        Group {
            switch calendar.viewMode {
            case .day: DayList(day: calendar.anchor, events: byDay[days.first ?? calendar.anchor] ?? [], loaded: loaded)
            case .week: WeekList(days: days, byDay: byDay, loaded: loaded, calendar: calendar)
            case .month: MonthGrid(anchor: calendar.anchor, byDay: byDay, calendar: calendar)
            }
        }
        .id(calendar.viewMode.rawValue + "\(range.start.timeIntervalSince1970)")
        .transition(.opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(NotchViewModel.spring, value: loaded)
    }
}

struct DayList: View {
    let day: Date
    let events: [CalendarService.EventInfo]
    let loaded: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    if events.isEmpty && loaded { empty }
                    ForEach(events) { AgendaRow(event: $0).id($0.id) }
                }
            }
            .onAppear { scrollToNext(proxy) }
            .onChange(of: loaded) { _, nowLoaded in if nowLoaded { scrollToNext(proxy) } } // events arrived after a cache miss
        }
    }

    /// Today opens at the first event that hasn't finished, so the morning's meetings don't push it off screen.
    private func scrollToNext(_ proxy: ScrollViewProxy) {
        guard Calendar.current.isDateInToday(day) else { return }
        let now = Date()
        // All-day events sit at the top and never "finish" today, so they don't count as the next thing.
        if let next = events.first(where: { !$0.isAllDay && $0.end > now }), next.id != events.first?.id {
            proxy.scrollTo(next.id, anchor: .top)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Nothing scheduled").font(.system(size: 13, weight: .semibold))
            Text(Calendar.current.isDateInToday(day) ? "No events today."
                 : "No events on \(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
        }
        .padding(.top, 8)
    }
}

struct WeekList: View {
    let days: [Date]
    let byDay: [Date: [CalendarService.EventInfo]]
    let loaded: Bool
    let calendar: CalendarService
    @State private var scrolled = PersonScrolled()
    @State private var todayRow = OpeningRow()

    var body: some View {
        let today = Self.opening(days)
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(days, id: \.self) { day in
                        if day == today {
                            WeekDayRow(day: day, events: byDay[day] ?? [], loaded: loaded) { calendar.show(day: day) }
                                .id(day)
                                .marksOpeningRow(todayRow)
                        } else {
                            WeekDayRow(day: day, events: byDay[day] ?? [], loaded: loaded) { calendar.show(day: day) }
                                .id(day)
                        }
                    }
                }
                .notesPersonScrolling(scrolled)
                .settlesAsContentGrows(unless: scrolled) { scrollTo(today, proxy) }
            }
            // Opens on today. It can appear while the island is still resizing: taller than the whole week, a scroll
            // does nothing, and once it shrank the list stayed at the top with the last day cut off.
            .settlesWhileResizing(unless: scrolled) { scrollTo(today, proxy) }
        }
    }

    /// Today, when it's in this week and isn't already first.
    static func opening(_ days: [Date]) -> Date? {
        days.first { Calendar.current.isDateInToday($0) }.flatMap { $0 == days.first ? nil : $0 }
    }

    /// `today` is the day whose row carries the marker, so SwiftUI and AppKit always aim at the same row.
    private func scrollTo(_ today: Date?, _ proxy: ScrollViewProxy) {
        guard let today else { return }
        proxy.scrollTo(today, anchor: .top)
        todayRow.scrollToTop(unless: scrolled) // lands even where nothing draws the window (see `OpeningRow`)
    }
}

struct WeekDayRow: View {
    let day: Date
    let events: [CalendarService.EventInfo]
    let loaded: Bool
    let open: () -> Void

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        HStack(alignment: .top, spacing: 8) {
            Button(action: open) {
                VStack(spacing: 0) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(isToday ? NotchTab.calendar.tint : .white.opacity(0.4))
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(isToday ? NotchTab.calendar.tint : .white.opacity(0.9))
                }
                .frame(width: 34)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Open \(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))")
            VStack(alignment: .leading, spacing: 3) {
                if events.isEmpty {
                    Text(loaded ? "No events" : " ")
                        .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.35))
                        .frame(height: 22, alignment: .leading)
                }
                ForEach(events) { WeekEventRow(event: $0, day: day, open: open) }
            }
        }
    }
}

struct WeekEventRow: View {
    let event: CalendarService.EventInfo
    let day: Date
    let open: () -> Void
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let now = Date()
        let past = event.end <= now && !event.isAllDay
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(nsColor: event.color ?? .systemBlue)).frame(width: 3, height: 14)
            Text(CalendarRange.timeLabel(event, on: day))
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                .frame(width: 58, alignment: .leading).lineLimit(1)
            Text(event.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 0)
            if let url = event.meetingURL {
                Button {
                    CalendarService.join(url)
                    vm.collapse()
                } label: {
                    Image(systemName: "video.fill").font(.system(size: 9.5, weight: .semibold))
                        .frame(width: 24, height: 16).background(Capsule().fill(.white.opacity(0.14)))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Join \(event.title)")
            }
        }
        .opacity(past ? 0.55 : 1)
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.04)))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }
}

struct MonthGrid: View {
    let anchor: Date
    let byDay: [Date: [CalendarService.EventInfo]]
    let calendar: CalendarService

    var body: some View {
        let weeks = CalendarRange.monthWeeks(anchor: anchor)
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                ForEach(CalendarRange.weekdays(), id: \.self) { d in
                    Text(d.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.4))
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 3) {
                    ForEach(week, id: \.self) { day in
                        MonthCell(day: day, inMonth: Calendar.current.isDate(day, equalTo: anchor, toGranularity: .month),
                                  events: byDay[day] ?? []) { withAnimation(NotchViewModel.spring) { calendar.show(day: day) } }
                    }
                }
            }
        }
    }
}

struct MonthCell: View {
    let day: Date
    let inMonth: Bool
    let events: [CalendarService.EventInfo]
    let action: () -> Void

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        Button(action: action) {
            VStack(spacing: 2) {
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 11, weight: isToday ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isToday || inMonth ? Color.white.opacity(isToday ? 1 : 0.9) : Color.white.opacity(0.3))
                    .frame(width: 19, height: 16)
                    .background(Circle().fill(isToday ? NotchTab.calendar.tint : .clear))
                HStack(spacing: 2.5) {
                    ForEach(events.prefix(3)) { Circle().fill(Color(nsColor: $0.color ?? .systemBlue)).frame(width: 4, height: 4) }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(inMonth ? 0.04 : 0.015)))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide).month(.wide).day())), "
                            + (events.isEmpty ? "no events" : "\(events.count) event\(events.count == 1 ? "" : "s")"))
    }
}
