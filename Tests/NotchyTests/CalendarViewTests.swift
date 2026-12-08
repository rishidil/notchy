import Foundation
import Testing
@testable import NotchIsland

/// The Calendar tab's date math: which days each view covers, stepping between them, and grouping events by day.
/// All of it takes a `Calendar`, so these run with fixed time zones and week starts instead of the Mac's own.
@Suite("Calendar days and views")
struct CalendarViewTests {
    private func calendar(_ zone: String = "America/Los_Angeles", firstWeekday: Int = 1) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        c.firstWeekday = firstWeekday // 1 = Sunday (US), 2 = Monday (most of Europe)
        c.locale = Locale(identifier: "en_US")
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, in cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> CalendarService.EventInfo {
        .init(id: title + "\(start.timeIntervalSince1970)", title: title, start: start, end: end, isAllDay: allDay,
              color: nil, location: nil, meetingURL: nil)
    }

    // MARK: Week start

    @Test func weekStartsOnTheLocalesFirstWeekday() {
        let us = calendar(firstWeekday: 1), eu = calendar(firstWeekday: 2)
        let wednesday = date(2026, 12, 9, 15, 30, in: us) // a Wednesday
        #expect(CalendarRange.startOfWeek(containing: wednesday, calendar: us) == date(2026, 12, 6, in: us)) // Sunday
        #expect(CalendarRange.startOfWeek(containing: wednesday, calendar: eu) == date(2026, 12, 7, in: eu)) // Monday
    }

    @Test func aSundayStartsItsOwnWeekWhenWeeksStartOnSunday() {
        let us = calendar(firstWeekday: 1), eu = calendar(firstWeekday: 2)
        let sunday = date(2026, 12, 6, 23, 59, in: us)
        #expect(CalendarRange.startOfWeek(containing: sunday, calendar: us) == date(2026, 12, 6, in: us))
        #expect(CalendarRange.startOfWeek(containing: sunday, calendar: eu) == date(2026, 11, 30, in: eu)) // the Monday before
    }

    @Test func saturdayAndSundayWeeksAlsoWork() {
        var sat = calendar(); sat.firstWeekday = 7 // some regions start the week on Saturday
        #expect(CalendarRange.startOfWeek(containing: date(2026, 12, 9, in: sat), calendar: sat) == date(2026, 12, 5, in: sat))
        #expect(CalendarRange.weekdays(calendar: sat).count == 7)
    }

    // MARK: Ranges

    @Test func dayRangeIsOneCalendarDayEvenWhenTheClocksChange() {
        let cal = calendar()
        let spring = CalendarRange.visibleRange(.day, anchor: date(2026, 3, 8, 14, in: cal), calendar: cal) // 23 hours long
        let fall = CalendarRange.visibleRange(.day, anchor: date(2026, 11, 1, 3, in: cal), calendar: cal) // 25 hours long
        #expect(spring.start == date(2026, 3, 8, in: cal) && spring.end == date(2026, 3, 9, in: cal))
        #expect(spring.duration == 23 * 3600)
        #expect(fall.start == date(2026, 11, 1, in: cal) && fall.end == date(2026, 11, 2, in: cal))
        #expect(fall.duration == 25 * 3600)
    }

    @Test func weekRangeIsSevenDaysAcrossDaylightSaving() {
        let cal = calendar()
        let range = CalendarRange.visibleRange(.week, anchor: date(2026, 3, 10, in: cal), calendar: cal)
        #expect(range.start == date(2026, 3, 8, in: cal) && range.end == date(2026, 3, 15, in: cal))
        let days = CalendarRange.days(in: range, calendar: cal)
        #expect(days.count == 7)
        #expect(days.allSatisfy { cal.startOfDay(for: $0) == $0 }) // never lands at 1 AM or 11 PM
    }

    @Test func monthRangeFillsWholeWeeks() {
        let cal = calendar()
        // December 2026 starts on a Tuesday and ends on a Thursday: Sun Nov 29 … Sat Jan 2.
        let range = CalendarRange.visibleRange(.month, anchor: date(2026, 12, 15, in: cal), calendar: cal)
        #expect(range.start == date(2026, 11, 29, in: cal))
        #expect(range.end == date(2027, 1, 3, in: cal))
        #expect(CalendarRange.days(in: range, calendar: cal).count == 35)
    }

    @Test func monthGridHasFourToSixRows() {
        let sun = calendar(firstWeekday: 1), mon = calendar(firstWeekday: 2)
        // February 2026 starts on a Sunday and has 28 days: exactly four rows when weeks start on Sunday...
        #expect(CalendarRange.monthWeeks(anchor: date(2026, 2, 10, in: sun), calendar: sun).count == 4)
        // ...and five when weeks start on Monday.
        #expect(CalendarRange.monthWeeks(anchor: date(2026, 2, 10, in: mon), calendar: mon).count == 5)
        // August 2026 starts on a Saturday: six rows on a Sunday-first calendar.
        let august = CalendarRange.monthWeeks(anchor: date(2026, 8, 20, in: sun), calendar: sun)
        #expect(august.count == 6)
        #expect(august.allSatisfy { $0.count == 7 })
        #expect(august.first?.first == date(2026, 7, 26, in: sun))
        #expect(august.last?.last == date(2026, 9, 5, in: sun))
    }

    @Test func monthGridAcrossDaylightSavingHasNoSkippedOrRepeatedDays() {
        let cal = calendar()
        for (m, y) in [(3, 2026), (11, 2026), (10, 2026)] {
            let days = CalendarRange.monthWeeks(anchor: date(y, m, 12, in: cal), calendar: cal).flatMap { $0 }
            #expect(Set(days).count == days.count)
            #expect(days.allSatisfy { cal.startOfDay(for: $0) == $0 })
            #expect(zip(days, days.dropFirst()).allSatisfy { cal.date(byAdding: .day, value: 1, to: $0) == $1 })
            #expect(days.contains(date(y, m, 1, in: cal)))
        }
    }

    @Test func monthGridsInOtherTimeZonesAndLeapYears() {
        let tokyo = calendar("Asia/Tokyo", firstWeekday: 2)
        let feb2028 = CalendarRange.monthWeeks(anchor: date(2028, 2, 29, in: tokyo), calendar: tokyo).flatMap { $0 }
        #expect(feb2028.contains(date(2028, 2, 29, in: tokyo)))
        #expect(feb2028.count % 7 == 0)
        #expect(tokyo.component(.weekday, from: feb2028[0]) == 2) // a Monday
    }

    @Test func weekdayHeadersFollowTheFirstWeekday() {
        let eu = calendar(firstWeekday: 2)
        let heads = CalendarRange.weekdays(calendar: eu)
        #expect(heads.count == 7)
        #expect(eu.component(.weekday, from: heads[0]) == 2)
        #expect(eu.component(.weekday, from: heads[6]) == 1)
    }

    // MARK: Moving around

    @Test func steppingByDayWeekAndMonth() {
        let cal = calendar()
        let start = date(2026, 12, 8, 17, in: cal)
        #expect(CalendarRange.step(.day, from: start, by: 1, calendar: cal) == date(2026, 12, 9, in: cal))
        #expect(CalendarRange.step(.day, from: start, by: -1, calendar: cal) == date(2026, 12, 7, in: cal))
        #expect(CalendarRange.step(.week, from: start, by: 1, calendar: cal) == date(2026, 12, 15, in: cal))
        #expect(CalendarRange.step(.week, from: start, by: -2, calendar: cal) == date(2026, 11, 24, in: cal))
        #expect(CalendarRange.step(.month, from: start, by: 1, calendar: cal) == date(2027, 1, 8, in: cal))
        #expect(CalendarRange.step(.month, from: start, by: -1, calendar: cal) == date(2026, 11, 8, in: cal))
    }

    @Test func steppingADayAcrossDaylightSavingNeverSkipsOrRepeats() {
        let cal = calendar()
        var day = date(2026, 3, 6, in: cal)
        var seen: [Date] = []
        for _ in 0..<5 { day = CalendarRange.step(.day, from: day, by: 1, calendar: cal); seen.append(day) }
        #expect(seen == (7...11).map { date(2026, 3, $0, in: cal) })
        day = date(2026, 10, 30, in: cal)
        seen = []
        for _ in 0..<4 { day = CalendarRange.step(.day, from: day, by: 1, calendar: cal); seen.append(day) }
        #expect(seen == [date(2026, 10, 31, in: cal), date(2026, 11, 1, in: cal), date(2026, 11, 2, in: cal), date(2026, 11, 3, in: cal)])
    }

    @Test func monthStepsStayInsideTheNeighboringMonth() {
        let cal = calendar()
        #expect(CalendarRange.step(.month, from: date(2026, 1, 31, in: cal), by: 1, calendar: cal) == date(2026, 2, 28, in: cal))
        #expect(CalendarRange.step(.month, from: date(2028, 1, 31, in: cal), by: 1, calendar: cal) == date(2028, 2, 29, in: cal))
        #expect(CalendarRange.step(.month, from: date(2026, 3, 31, in: cal), by: -1, calendar: cal) == date(2026, 2, 28, in: cal))
        #expect(CalendarRange.step(.month, from: date(2026, 12, 31, in: cal), by: 1, calendar: cal) == date(2027, 1, 31, in: cal))
    }

    @Test func goingForwardThenBackReturnsToTheSameDay() {
        let cal = calendar()
        for mode in CalendarViewMode.allCases {
            let start = date(2026, 12, 8, in: cal)
            let there = CalendarRange.step(mode, from: start, by: 1, calendar: cal)
            #expect(CalendarRange.step(mode, from: there, by: -1, calendar: cal) == start)
        }
    }

    @Test func todayButtonShowsOnlyWhenTodayIsOffScreen() {
        let cal = calendar()
        let now = date(2026, 12, 8, 10, in: cal) // a Tuesday
        #expect(CalendarRange.showsToday(.day, anchor: date(2026, 12, 8, in: cal), now: now, calendar: cal))
        #expect(!CalendarRange.showsToday(.day, anchor: date(2026, 12, 9, in: cal), now: now, calendar: cal))
        #expect(CalendarRange.showsToday(.week, anchor: date(2026, 12, 12, in: cal), now: now, calendar: cal)) // same week
        #expect(!CalendarRange.showsToday(.week, anchor: date(2026, 12, 13, in: cal), now: now, calendar: cal)) // next Sunday
        #expect(CalendarRange.showsToday(.month, anchor: date(2026, 12, 30, in: cal), now: now, calendar: cal))
        #expect(!CalendarRange.showsToday(.month, anchor: date(2026, 11, 30, in: cal), now: now, calendar: cal)) // November's grid ends Dec 5
    }

    // MARK: Which events are on which day

    @Test func eventsLandOnTheDaysTheyCover() {
        let cal = calendar()
        let morning = event("Standup", date(2026, 12, 8, 9, in: cal), date(2026, 12, 8, 9, 15, in: cal))
        let overnight = event("Red-eye", date(2026, 12, 8, 22, in: cal), date(2026, 12, 9, 6, in: cal))
        let days = CalendarRange.days(in: CalendarRange.visibleRange(.week, anchor: date(2026, 12, 8, in: cal), calendar: cal), calendar: cal)
        let byDay = CalendarRange.group([morning, overnight], days: days, calendar: cal)
        #expect(byDay[date(2026, 12, 8, in: cal)]?.map(\.title) == ["Standup", "Red-eye"])
        #expect(byDay[date(2026, 12, 9, in: cal)]?.map(\.title) == ["Red-eye"])
        #expect(byDay[date(2026, 12, 10, in: cal)] == nil)
    }

    @Test func anEventEndingAtMidnightBelongsToTheDayBefore() {
        let cal = calendar()
        let late = event("Party", date(2026, 12, 8, 20, in: cal), date(2026, 12, 9, in: cal))
        #expect(CalendarRange.event(late, overlaps: date(2026, 12, 8, in: cal), calendar: cal))
        #expect(!CalendarRange.event(late, overlaps: date(2026, 12, 9, in: cal), calendar: cal))
    }

    @Test func allDayAndMultiDayEventsShowOnEveryDay() {
        let cal = calendar()
        let trip = event("Offsite", date(2026, 12, 8, in: cal), date(2026, 12, 11, in: cal), allDay: true) // 8th, 9th, 10th
        let days = CalendarRange.days(in: DateInterval(start: date(2026, 12, 7, in: cal), end: date(2026, 12, 13, in: cal)), calendar: cal)
        let byDay = CalendarRange.group([trip], days: days, calendar: cal)
        #expect(Set(byDay.keys) == Set([8, 9, 10].map { date(2026, 12, $0, in: cal) }))
    }

    @Test func aDayListsAllDayEventsFirstThenByStartTime() {
        let cal = calendar()
        let lunch = event("Lunch", date(2026, 12, 8, 12, in: cal), date(2026, 12, 8, 13, in: cal))
        let early = event("Early", date(2026, 12, 8, 7, in: cal), date(2026, 12, 8, 8, in: cal))
        let birthday = event("Birthday", date(2026, 12, 8, in: cal), date(2026, 12, 9, in: cal), allDay: true)
        let sameTimeB = event("B", date(2026, 12, 8, 15, in: cal), date(2026, 12, 8, 16, in: cal))
        let sameTimeA = event("A", date(2026, 12, 8, 15, in: cal), date(2026, 12, 8, 16, in: cal))
        let byDay = CalendarRange.group([lunch, sameTimeB, early, birthday, sameTimeA], days: [date(2026, 12, 8, in: cal)], calendar: cal)
        #expect(byDay[date(2026, 12, 8, in: cal)]?.map(\.title) == ["Birthday", "Early", "Lunch", "A", "B"])
    }

    @Test func anEventWithNoLengthCountsOnItsStartDay() {
        let cal = calendar()
        let moment = event("Reminder", date(2026, 12, 8, 9, in: cal), date(2026, 12, 8, 9, in: cal))
        #expect(CalendarRange.event(moment, overlaps: date(2026, 12, 8, in: cal), calendar: cal))
        #expect(!CalendarRange.event(moment, overlaps: date(2026, 12, 9, in: cal), calendar: cal))
    }

    @Test func eventsAcrossADaylightSavingNightStayOnTheRightDays() {
        let cal = calendar()
        let overnight = event("Night shift", date(2026, 3, 7, 22, in: cal), date(2026, 3, 8, 7, in: cal))
        let days = CalendarRange.days(in: DateInterval(start: date(2026, 3, 6, in: cal), end: date(2026, 3, 10, in: cal)), calendar: cal)
        let byDay = CalendarRange.group([overnight], days: days, calendar: cal)
        #expect(Set(byDay.keys) == Set([date(2026, 3, 7, in: cal), date(2026, 3, 8, in: cal)]))
    }

    @Test func daysStartAtTheirFirstMomentWhereDaylightSavingStartsAtMidnight() {
        let havana = calendar("America/Havana") // clocks jump from 00:00 to 01:00 on March 8, 2026
        let range = DateInterval(start: date(2026, 3, 6, in: havana), end: date(2026, 3, 14, in: havana))
        let days = CalendarRange.days(in: range, calendar: havana)
        #expect(days.count == 8)
        #expect(days.allSatisfy { havana.startOfDay(for: $0) == $0 })
        let lunch = event("Lunch", date(2026, 3, 10, 12, in: havana), date(2026, 3, 10, 13, in: havana))
        let byDay = CalendarRange.group([lunch], days: days, calendar: havana)
        #expect(days.filter { byDay[$0] != nil }.count == 1) // the grid's own days find it
    }

    @Test func rangesEndAtMidnightWhereDaylightSavingStartsAtMidnight() {
        let havana = calendar("America/Havana", firstWeekday: 1)
        let sunday = date(2026, 3, 8, in: havana) // starts at 1 AM
        let day = CalendarRange.visibleRange(.day, anchor: sunday, calendar: havana)
        #expect(day.end == date(2026, 3, 9, in: havana))
        let week = CalendarRange.visibleRange(.week, anchor: sunday, calendar: havana)
        #expect(week.end == date(2026, 3, 15, in: havana))
        #expect(CalendarRange.days(in: week, calendar: havana).count == 7)
        let early = event("Early", date(2026, 3, 9, 0, 30, in: havana), date(2026, 3, 9, 1, 30, in: havana))
        #expect(!CalendarRange.event(early, overlaps: sunday, calendar: havana))
        #expect(CalendarRange.event(early, overlaps: date(2026, 3, 9, in: havana), calendar: havana))
    }

    @Test func aWeekStartsAtMidnightEvenWhenItsAnchorDayStartsAt1AM() {
        let havana = calendar("America/Havana", firstWeekday: 2) // Monday first
        let week = CalendarRange.visibleRange(.week, anchor: date(2026, 3, 8, in: havana), calendar: havana)
        #expect(week.start == date(2026, 3, 2, in: havana))
        #expect(havana.startOfDay(for: week.start) == week.start)
    }

    @Test func timeLabels() {
        let cal = calendar()
        let meeting = event("Sync", date(2026, 12, 8, 14, 30, in: cal), date(2026, 12, 9, 9, in: cal))
        #expect(CalendarRange.timeLabel(meeting, on: date(2026, 12, 9, in: cal), calendar: cal) == "Continues")
        #expect(CalendarRange.timeLabel(meeting, on: date(2026, 12, 8, in: cal), calendar: cal) != "Continues") // its start time
        let holiday = event("Holiday", date(2026, 12, 25, in: cal), date(2026, 12, 26, in: cal), allDay: true)
        #expect(CalendarRange.timeLabel(holiday, on: date(2026, 12, 25, in: cal), calendar: cal) == "All day")
    }

    // MARK: Remembering the view

    private func freshDefaults() -> UserDefaults {
        let name = "notchy.calendar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func theLastViewIsRemembered() {
        let defaults = freshDefaults()
        #expect(CalendarViewMode.restore(from: defaults) == .day) // nothing saved yet
        for mode in CalendarViewMode.allCases {
            mode.save(to: defaults)
            #expect(CalendarViewMode.restore(from: defaults) == mode)
        }
    }

    @Test func anUnknownSavedViewFallsBackToDay() {
        let defaults = freshDefaults()
        defaults.set("year", forKey: CalendarViewMode.defaultsKey)
        #expect(CalendarViewMode.restore(from: defaults) == .day)
        defaults.set(3, forKey: CalendarViewMode.defaultsKey)
        #expect(CalendarViewMode.restore(from: defaults) == .day)
    }

    // MARK: Titles

    @Test func titlesNameTheThingBeingShown() {
        let cal = calendar()
        let now = date(2026, 12, 8, 10, in: cal)
        #expect(CalendarTitle.make(.day, anchor: date(2026, 12, 8, in: cal), now: now, calendar: cal).captionIsToday)
        #expect(!CalendarTitle.make(.day, anchor: date(2026, 12, 9, in: cal), now: now, calendar: cal).captionIsToday)
        #expect(CalendarTitle.make(.week, anchor: date(2026, 12, 8, in: cal), now: now, calendar: cal).caption == "THIS WEEK")
        #expect(CalendarTitle.make(.week, anchor: date(2026, 12, 15, in: cal), now: now, calendar: cal).caption == "NEXT WEEK")
        #expect(CalendarTitle.make(.week, anchor: date(2026, 12, 1, in: cal), now: now, calendar: cal).caption == "LAST WEEK")
        #expect(CalendarTitle.make(.month, anchor: date(2026, 12, 20, in: cal), now: now, calendar: cal).caption == "THIS MONTH")
        #expect(CalendarTitle.make(.month, anchor: date(2027, 2, 1, in: cal), now: now, calendar: cal).caption == "2027")
        // On Dec 1, November's grid still shows today in its last row, but November isn't this month.
        let firstOfDecember = date(2026, 12, 1, 9, in: cal)
        #expect(CalendarTitle.make(.month, anchor: date(2026, 11, 10, in: cal), now: firstOfDecember, calendar: cal).caption == "2026")
        #expect(CalendarTitle.make(.month, anchor: date(2026, 12, 10, in: cal), now: firstOfDecember, calendar: cal).caption == "THIS MONTH")
    }
}
