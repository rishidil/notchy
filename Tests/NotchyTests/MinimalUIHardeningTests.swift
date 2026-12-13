import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

/// Weather at Medium, idle CPU for notifications, a fresh forecast for the brief, scores at Small, and two small fixes
/// to what the person can click and read.
@Suite("Minimal notch: layout, idle work and freshness")
struct MinimalUIHardeningTests {
    // MARK: Weather fits at every width

    /// What the Weather tab's widest row needs, from the same constants it is laid out with.
    private func needs(_ m: WeatherLayout.Metrics) -> (hours: CGFloat, days: CGFloat) {
        let cell = m.stackedDays ? WeatherLayout.stackedDayCell : WeatherLayout.inlineDayCell
        return (CGFloat(m.hours) * WeatherLayout.hourCell,
                CGFloat(m.days) * cell + CGFloat(m.days - 1) * WeatherLayout.daySpacing)
    }

    @Test func theForecastFitsBesideTheLeftColumnAtEveryPanelWidth() {
        let pad = MinimalLayout.contentPadding(.medium).horizontal
        let large = MinimalLayout.contentPadding(.large).horizontal
        let widths = stride(from: 460.0, through: 560.0, by: 4).map { $0 - 2 * pad }
            + stride(from: 640.0, through: 740.0, by: 4).map { $0 - 2 * large }
        for content in widths.map({ CGFloat($0) }) {
            let m = WeatherLayout.metrics(contentWidth: content)
            let room = m.forecastWidth(contentWidth: content)
            let n = needs(m)
            #expect(n.hours <= room, "hours fit at \(content)")
            #expect(n.days <= room, "days fit at \(content)")
            #expect(m.leftWidth + 2 * m.columnGap + 1 + room == content, "the columns add up at \(content)")
            #expect((4...8).contains(m.hours) && (3...4).contains(m.days))
        }
    }

    @Test func mediumUsesTheCompactLayoutAndLargeKeepsItsRoomyOne() {
        let narrowest = WeatherLayout.metrics(contentWidth: 460 - 2 * MinimalLayout.contentPadding(.medium).horizontal)
        #expect(narrowest.compact && narrowest.stackedDays && narrowest.leftWidth < 176)
        let widestMedium = WeatherLayout.metrics(contentWidth: 560 - 2 * MinimalLayout.contentPadding(.medium).horizontal)
        #expect(widestMedium.compact && widestMedium.hours >= narrowest.hours && widestMedium.days >= narrowest.days)
        let large = WeatherLayout.metrics(contentWidth: 640 - 2 * MinimalLayout.contentPadding(.large).horizontal)
        #expect(!large.compact && !large.stackedDays && large.leftWidth == 176)
        // Never negative or absurd for a width nobody uses.
        #expect(WeatherLayout.metrics(contentWidth: 0).forecastWidth(contentWidth: 0) == 0)
    }

    // MARK: Notifications are read only when something shows them

    @Test func theNotificationDatabaseIsReadOnlyForPreviewsThatCanShowOrForTheTab() {
        typealias W = NotificationWatcher
        #expect(W.shouldPoll(previews: true, allowed: true, history: false))
        #expect(!W.shouldPoll(previews: true, allowed: false, history: false)) // Small with the pop-up off
        #expect(!W.shouldPoll(previews: false, allowed: true, history: false)) // previews switched off
        #expect(W.shouldPoll(previews: false, allowed: false, history: true)) // the Notifications tab's list
        #expect(W.shouldPoll(previews: true, allowed: false, history: true))
        #expect(!W.shouldPoll(previews: false, allowed: false, history: false)) // both off: the timer stops
    }

    @Test func aNewWatcherAndTheTestFixtureStartNothing() {
        let watcher = NotificationWatcher()
        #expect(!watcher.isPolling) // created, not asked to read
        watcher.configure(previewsAllowed: false, historyEnabled: false)
        #expect(!watcher.isPolling)
    }

    @MainActor @Test func theLogicOnlyFixtureStartsNoLiveService() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        #expect(!vm.notifications.isPolling)
        #expect(!vm.assistant.checking) // no engine checks, no `claude --version`
        #expect(!vm.weather.isRunning)
    }

    // MARK: The daily brief and the AI only report a fresh forecast

    @Test func aForecastIsFreshForAFewHoursOnly() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        typealias W = WeatherService
        #expect(!W.isFresh(nil, now: now)) // never fetched
        #expect(W.isFresh(now, now: now))
        #expect(W.isFresh(now.addingTimeInterval(-3600), now: now))
        #expect(W.isFresh(now.addingTimeInterval(-W.freshFor), now: now))
        #expect(!W.isFresh(now.addingTimeInterval(-W.freshFor - 1), now: now))
        #expect(!W.isFresh(now.addingTimeInterval(-86400), now: now)) // yesterday's weather
        #expect(!W.isFresh(now.addingTimeInterval(3 * 3600), now: now)) // a clock that moved back
    }

    @Test func stoppingTheWeatherServiceForgetsTheOldForecast() {
        let weather = WeatherService()
        // Nothing fetched: stopping changes nothing and is safe to repeat (applyFeatureState does it on every change).
        weather.stop()
        weather.stop()
        #expect(weather.current == nil && weather.days.isEmpty && weather.lastFetch == nil && !weather.isFresh)
    }

    @MainActor @Test func theBriefLeavesOutWeatherThatWasNeverFetched() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let inputs = vm.briefInputs()
        #expect(inputs.weatherNow == nil && inputs.weatherToday == nil)
    }

    // MARK: A live score at Small

    private func game(_ away: String, _ home: String, style: SportsGame.Style = .standard, kind: SportsGame.Kind = .match) -> SportsGame {
        SportsGame(id: "g", leagueID: "hockey/nhl", kind: kind, style: style, state: .live, start: Date(),
                   away: .init(teamID: "a", abbreviation: "BOS", name: "Bruins", score: away),
                   home: .init(teamID: "h", abbreviation: "NYR", name: "Rangers", score: home), detail: "2nd 12:41")
    }

    @Test func theCompactScoreIsJustTheNumbers() {
        #expect(game("3", "2").compactScore == "3–2")
        #expect(game("112", "108").compactScore == "112–108")
        #expect(game("2", "1", style: .soccer).compactScore == "1–2") // soccer lists the home side first
        #expect(game("", "").compactScore == nil) // not written yet
        #expect(game("3", "").compactScore == nil)
        #expect(game("1234", "2").compactScore == nil) // too long to read at that size
        #expect(game("159/4", "148/9", style: .cricket).compactScore == nil)
        #expect(game("3", "2", kind: .session).compactScore == nil)
    }

    @Test func smallMakesRoomBesideTheNotchForTheScoreAndNothingElseChanges() {
        typealias L = MinimalLayout
        let plain = SportsLine(symbol: "s", text: "BOS 3 – 2 NYR")
        let scored = SportsLine(symbol: "s", text: "BOS 3 – 2 NYR", compact: "3–2")
        let long = SportsLine(symbol: "s", text: "BOS 112 – 108 NYR", compact: "112–108")
        let base = L.sideWidth(.small, notchHeight: 32)
        #expect(L.sideWidth(.small, notchHeight: 32, activity: .sports(plain)) == base)
        #expect(L.sideWidth(.small, notchHeight: 32, activity: .sports(scored)) >= L.scoreWidth("3–2"))
        #expect(L.sideWidth(.small, notchHeight: 32, activity: .sports(long)) > L.sideWidth(.small, notchHeight: 32, activity: .sports(scored)))
        #expect(L.sideWidth(.small, notchHeight: 32, activity: .sports(long)) <= 64) // still a slim notch
        // Medium and Large already have a line for the full score and keep their sides.
        #expect(L.sideWidth(.medium, notchHeight: 32, activity: .sports(scored)) == L.sideWidth(.medium, notchHeight: 32))
        #expect(L.sideWidth(.large, notchHeight: 32, activity: .sports(scored)) == L.sideWidth(.large, notchHeight: 32))
        // Other activities at Small are as before.
        #expect(L.sideWidth(.small, notchHeight: 32, activity: .timer) == base)
        // The closed notch is as wide as both sides need.
        let notch = CGSize(width: 185, height: 32)
        let size = L.collapsedSize(.small, activity: .sports(long), notch: notch, centerGap: 185)
        #expect(size.width == 185 + 2 * L.sideWidth(.small, notchHeight: 32, activity: .sports(long)) && size.height == 32)
    }

    // MARK: Resting on Small's notification icon

    @Test func hoveringSmallsNotificationIconDoesNotCountAsHoveringTheNotch() {
        typealias VM = NotchViewModel
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let island = (mid: CGFloat(756), width: CGFloat(185 + 2 * 24), slot: CGFloat(24))
        let left = island.mid - island.width / 2
        func over(_ x: CGFloat, y: CGFloat = 975, small: Bool = true) -> Bool {
            VM.overNotchBand(CGPoint(x: x, y: y), screenFrame: screen, bandHeight: 32, islandMidX: island.mid, islandWidth: island.width,
                             iconSlotWidth: island.slot, smallNotificationShowing: small)
        }
        #expect(!over(left + 12)) // on the icon: the notification stays and can be clicked
        #expect(!over(left)) // its edges too
        #expect(!over(left + island.slot))
        #expect(over(left + island.slot + 1)) // the rest of the notch still opens the island…
        #expect(over(island.mid))
        #expect(over(island.mid + island.width / 2 - 5)) // …including the far side
        #expect(!over(left + 12, y: 900)) // below the band is never the notch
        #expect(over(left + 12, small: false)) // any other pop-up or size: as before
    }

    // MARK: A rejected drop's notice is seen

    @MainActor @Test func aRejectedDropsNoticeWaitsForAnOpenPanelAndShowsAtOnceOtherwise() throws {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        // Closed: the notice shows now.
        vm.showDropNotice("Shelf is off at this size. Files not added.")
        #expect(vm.pendingDropNotice == nil)
        if case .toast(_, let text, _)? = vm.transient { #expect(text.hasPrefix("Shelf is off")) } else { Issue.record("no pop-up") }
        vm.dismissTransient()
        // Open: the open panel draws no pop-ups, so it waits for the panel to close.
        vm.expand()
        try #require(vm.isExpanded)
        vm.showDropNotice("Ask AI is off at this size. Files not sent.")
        #expect(vm.pendingDropNotice == "Ask AI is off at this size. Files not sent.")
        #expect(vm.transient == nil)
        vm.collapse()
    }
}
