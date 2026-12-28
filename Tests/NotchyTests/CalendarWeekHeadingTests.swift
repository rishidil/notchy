import AppKit
import Foundation
import Testing
@testable import NotchIsland

/// The Calendar tab's Week heading fits the sidebar.
@Suite struct CalendarWeekHeadingTests {
    private static let locales = ["en_US", "en_GB", "de_DE", "fr_FR", "es_ES", "it_IT", "pt_BR", "nl_NL", "sv_SE",
                                  "ru_RU", "pl_PL", "ja_JP", "zh_Hans_CN", "ko_KR", "ar_SA", "he_IL", "fi_FI", "mn_MN",
                                  "hu_HU", "cs_CZ", "el_GR", "uk_UA", "tr_TR", "vi_VN"].map(Locale.init(identifier:))

    private static func smallestWidth(_ text: String) -> CGFloat { CalendarTitle.smallestWidth(text) }

    /// A week across New Year showed "Dec 27, 2026 – Ja…": the range carried both years and was cut off. Every week
    /// from 2026 to 2031, in many languages and both week starts, now shows its days without a year, fits the sidebar at
    /// a size never under 9.5 pt, and the line below names the year (both years across New Year).
    @Test func everyWeekHeadingFitsTheSidebar() {
        #expect(24 * CalendarTitle.bigMinimumScale >= 9.5)
        for locale in Self.locales {
            for firstWeekday in [1, 2] {
                var cal = Calendar(identifier: .gregorian)
                cal.locale = locale
                cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
                cal.firstWeekday = firstWeekday
                var day = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
                let end = cal.date(from: DateComponents(year: 2031, month: 12, day: 31))!
                let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 10))!
                while day < end {
                    let title = CalendarTitle.make(.week, anchor: day, now: now, calendar: cal, locale: locale)
                    let range = CalendarRange.visibleRange(.week, anchor: day, calendar: cal)
                    let last = cal.date(byAdding: .day, value: -1, to: range.end)!
                    let year = Date.FormatStyle(locale: locale, calendar: cal, timeZone: cal.timeZone).year()
                    let years = (year.format(range.start), year.format(last)) // in the language's own digits
                    let tag = "[\(locale.identifier), first \(firstWeekday), \(title.big)]"
                    #expect(!title.big.contains(years.0) && !title.big.contains(years.1), "\(tag) shows a year")
                    #expect(Self.smallestWidth(title.big) <= CalendarSidebar.width, "\(tag) is \(Self.smallestWidth(title.big)) pt wide")
                    if years.0 != years.1 {
                        #expect(title.detail.contains(years.0) && title.detail.contains(years.1), "\(tag) detail \(title.detail)")
                    }
                    day = cal.date(byAdding: .day, value: 7, to: day)!
                }
            }
        }
        // The week on screen in the report.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        cal.firstWeekday = 1
        let en = Locale(identifier: "en_US")
        cal.locale = en
        let anchor = cal.date(from: DateComponents(year: 2026, month: 12, day: 28))!
        let title = CalendarTitle.make(.week, anchor: anchor, now: anchor, calendar: cal, locale: en)
        #expect(title.big == "Dec 27 – Jan 2" && title.detail == "2026 – 2027", "\(title.big) / \(title.detail)")
        // Finnish spells out both months in a range ("26. tammikuuta – 1. helmikuuta", 179 pt): each end is shown short.
        let fi = Locale(identifier: "fi_FI")
        cal.locale = fi
        let finnish = CalendarTitle.make(.week, anchor: cal.date(from: DateComponents(year: 2026, month: 1, day: 28))!,
                                         now: anchor, calendar: cal, locale: fi)
        #expect(Self.smallestWidth(finnish.big) <= CalendarSidebar.width, "\(finnish.big)")
    }
}
