import CoreLocation
import Foundation
import Testing
@testable import NotchIsland

/// A Weather, Agents or Sports tile on Home runs its service with its tab off (loads once, then checks only while Home
/// is open). Review findings on that change: each test is named for what went wrong.
@Suite("Home tiles with their tab off", .serialized)
struct HomeTileServiceTests {
    private static func agentsService() -> AgentsService {
        let agents = AgentsService()
        agents.overrideCLI(nil)
        agents.remoteSessionSaved = { false } // never reads the real T3 Code connection
        return agents
    }

    // MARK: Agents

    /// An Agents tile added before T3 Code was installed started the service with no `t3` command, and it never looked
    /// again: after installing T3 Code (and even turning the Agents tab on) the tile and tab stayed empty.
    @Test @MainActor func anAgentsTileFindsT3CodeInstalledAfterItStarted() {
        let agents = Self.agentsService()
        defer { agents.stop() }
        agents.locateCLI = { nil } // T3 Code isn't installed yet
        agents.start(polls: false) // the tile, with the Agents tab off
        #expect(agents.isRunning && agents.cliPath == nil)

        agents.locateCLI = { "/usr/bin/true" } // now it is
        agents.start(polls: true) // the Agents tab turns on (or Home opens: start(polls: false) again)
        #expect(agents.cliPath == "/usr/bin/true", "found when the tab turned on")

        // Also from a plain refresh (opening the Agents tab), with the service already running.
        agents.overrideCLI(nil)
        agents.refresh(force: true)
        #expect(agents.cliPath == "/usr/bin/true", "found again on the next refresh")
    }

    /// Not running: a refresh never goes looking (tests that set no `t3` keep none).
    @Test @MainActor func aStoppedAgentsServiceDoesntLookForT3Code() {
        let agents = Self.agentsService()
        agents.locateCLI = { "/usr/bin/true" }
        agents.refresh(force: true)
        #expect(agents.cliPath == nil)
    }

    /// Closing Home turned the tile's checks off but left a pending stop re-check, which read T3 Code again about 3 s
    /// later with nothing on screen; a read already under way could also schedule a new one.
    @Test @MainActor func closingHomeCancelsThePendingAgentsRecheck() {
        let agents = Self.agentsService()
        defer { agents.stop() }
        agents.locateCLI = { "/usr/bin/true" }
        agents.start(polls: true) // Home open, tile only
        agents.scheduleConfirmCheck() // a run was just seen stopping
        #expect(agents.hasPendingConfirmCheck)
        agents.setPolls(false) // Home closed
        #expect(!agents.hasPendingConfirmCheck, "no read after Home closes")

        // A read that finishes after Home closed doesn't schedule a new re-check; with Home open it does.
        #expect(!AgentsService.schedulesConfirmCheck(newlySeen: true, polls: false))
        #expect(AgentsService.schedulesConfirmCheck(newlySeen: true, polls: true))
        #expect(!AgentsService.schedulesConfirmCheck(newlySeen: false, polls: true))
    }

    /// With the Agents tab off, an Agents tile on Home still played the sound and showed "needs you" and "Agent
    /// finished" pop-ups. Those belong to the tab.
    @Test @MainActor func anAgentsTileAloneShowsNoPopUps() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        defer { vm.dismissTransient() }
        vm.setDemoTabs([.home]) // the Agents tab off (never saved)
        vm.setHomeLayout(HomeLayout.standard(dynamicIsland: false).adding(.agents))
        #expect(vm.featureServices.agents == .whileHomeIsOpen)
        var thread = AgentsService.AgentThread(id: "1", projectID: "p", projectTitle: "api", projectPath: "/p", title: "Fix login",
                                               status: "completed", model: "", updatedAt: Date(), settled: false)
        vm.agents.onFinished?(thread)
        #expect(vm.transient == nil, "no Agent finished pop-up for the tile alone")
        thread.pendingRequests = 1
        vm.agents.onNeedsInput?(thread)
        #expect(vm.transient == nil, "no needs-you pop-up (or sound) for the tile alone")
        #expect(!NotchViewModel.announcesAgents(tabOn: false))

        vm.setDemoTabs([.home, .agents]) // the tab on: as before
        thread.pendingRequests = 0
        vm.agents.onFinished?(thread)
        #expect(vm.transient != nil, "the Agents tab still announces a finished agent")
    }

    // MARK: Sports

    /// A live poll that finished after Home closed and found a game gone asked ESPN for the whole schedule again, with
    /// the Sports tab off and nothing on screen. The read already made finishes; no new one starts.
    @Test func aSportsTileStartsNoScheduleFetchAfterHomeCloses() {
        #expect(!SportsService.asksForScheduleAfterVanish(vanished: true, queued: false, polls: false))
        #expect(SportsService.asksForScheduleAfterVanish(vanished: true, queued: false, polls: true))
        #expect(!SportsService.asksForScheduleAfterVanish(vanished: true, queued: true, polls: true))
        #expect(!SportsService.asksForScheduleAfterVanish(vanished: false, queued: false, polls: true))
    }

    // MARK: Display sleep

    /// A tile's service kept checking while the display slept with the island left open on Home. Home isn't on screen
    /// then; a tab's service runs as it always has.
    @Test func aTileOnlyServiceDoesntCheckWhileTheDisplaySleeps() {
        for tab in NotchTab.allCases {
            for expanded in [false, true] {
                for awake in [false, true] {
                    let onScreen = NotchViewModel.homeTilesOnScreen(expanded: expanded, tab: tab, awake: awake)
                    #expect(onScreen == (expanded && tab == .home && awake))
                    #expect(ServiceRun.whileHomeIsOpen.polls(homeOnScreen: onScreen) == onScreen)
                    #expect(ServiceRun.always.polls(homeOnScreen: onScreen), "the tab path is unchanged")
                }
            }
        }
    }

    // MARK: Weather and Location

    private static func scratchDefaults(place: WeatherService.Place?) throws -> (UserDefaults, String) {
        let name = "notchy.tests.weather.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        if let place { defaults.set(try JSONEncoder().encode(place), forKey: "weatherPlace") }
        return (defaults, name)
    }

    /// A Location answer from macOS that arrived after the Weather tile was removed (the service stopped) still sent
    /// the Mac's coordinates to Open-Meteo.
    @Test @MainActor func aLocationAfterStoppingIsNeverSent() throws {
        let (defaults, name) = try Self.scratchDefaults(place: nil)
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let weather = WeatherService(defaults: defaults)
        var sent: [URL] = []
        weather.send = { url, _ in sent.append(url) }
        weather.locationManager(CLLocationManager(), didUpdateLocations: [CLLocation(latitude: 42.36, longitude: -71.06)])
        #expect(sent.isEmpty, "nothing leaves the Mac while the weather is stopped")
        #expect(!WeatherService.usesLocation(running: false, manualPlace: nil))
        #expect(WeatherService.usesLocation(running: true, manualPlace: nil))
    }

    /// A forecast asked for before a stop still updated the weather after it (even after starting again).
    @Test @MainActor func aForecastFromBeforeAStopIsDropped() async throws {
        let boston = WeatherService.Place(name: "Boston", detail: "MA", latitude: 42.36, longitude: -71.06)
        let (defaults, name) = try Self.scratchDefaults(place: boston)
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let weather = WeatherService(defaults: defaults)
        defer { weather.stop() }
        var replies: [(Data?, Error?) -> Void] = []
        weather.send = { _, done in replies.append(done) } // held until the test answers; nothing leaves the Mac
        weather.start(polls: false)
        #expect(replies.count == 1 && weather.status == .loading)
        weather.stop() // the tile is removed
        weather.start(polls: false) // and added again
        #expect(replies.count == 2)

        replies[0](nil, URLError(.notConnectedToInternet)) // the old request answers late
        await drainMainQueue(after: 0)
        #expect(weather.status == .loading, "the reply from before the stop changes nothing")

        replies[1](nil, URLError(.notConnectedToInternet)) // the current one
        await drainMainQueue(after: 0)
        #expect(weather.status == .failed("You're offline"), "the current request's reply is used")
    }

    /// The forecast reply comes from the network. A reply whose hourly or daily lists were shorter than its times
    /// crashed Notchy (read past the end of a list), and one gap (null) in any list failed the whole forecast. Sweeps
    /// lists cut short and gaps in each one: the forecast still shows, with only the hours and days it has in full.
    @Test @MainActor func anOddForecastReplyNeverCrashesAndKeepsWhatItHas() async throws {
        let boston = WeatherService.Place(name: "Boston", detail: "MA", latitude: 42.36, longitude: -71.06)
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd'T'HH:00"
        let hourTimes = (0..<4).map { fmt.string(from: Date().addingTimeInterval(Double($0 + 1) * 3600)) }
        let dayTimes = ["2026-12-27", "2026-12-28", "2026-12-29"]
        func reply(hourly: [String: Any], daily: [String: Any]) -> Data {
            var h: [String: Any] = ["time": hourTimes, "temperature_2m": [1.0, 2.0, 3.0, 4.0], "weather_code": [0, 1, 2, 3],
                                    "precipitation_probability": [0, 10, 20, 30], "is_day": [1, 1, 0, 0]]
            var d: [String: Any] = ["time": dayTimes, "weather_code": [0, 1, 2], "temperature_2m_max": [5.0, 6.0, 7.0],
                                    "temperature_2m_min": [0.0, 1.0, 2.0], "precipitation_probability_max": [0, 50, 90]]
            h.merge(hourly) { $1 }; d.merge(daily) { $1 }
            let json: [String: Any] = ["utc_offset_seconds": 0, "hourly": h, "daily": d,
                                       "current": ["temperature_2m": 3.0, "apparent_temperature": 1.0, "weather_code": 0,
                                                   "is_day": 1, "wind_speed_10m": 5.0, "relative_humidity_2m": 60.0]]
            return try! JSONSerialization.data(withJSONObject: json)
        }
        let cases: [(String, [String: Any], [String: Any], hours: Int, days: Int)] = [
            ("as expected", [:], [:], 4, 3),
            ("hourly temperatures cut short", ["temperature_2m": [1.0]], [:], 1, 3),
            ("hourly codes cut short", ["weather_code": [0, 1]], [:], 2, 3),
            ("no is_day", ["is_day": NSNull()], [:], 4, 3),
            ("a gap in is_day", ["is_day": [1, NSNull(), 0, 0]], [:], 4, 3),
            ("a gap in hourly temperatures", ["temperature_2m": [1.0, NSNull(), 3.0, 4.0]], [:], 3, 3),
            ("daily highs cut short", [:], ["temperature_2m_max": [5.0]], 4, 1),
            ("daily lows cut short", [:], ["temperature_2m_min": [Double]()], 4, 0),
            ("a gap in daily codes", [:], ["weather_code": [0, NSNull(), 2]], 4, 2),
        ]
        for (name, hourly, daily, hours, days) in cases {
            let (defaults, suite) = try Self.scratchDefaults(place: boston)
            defer { UserDefaults().removePersistentDomain(forName: suite) }
            let weather = WeatherService(defaults: defaults)
            defer { weather.stop() }
            let data = reply(hourly: hourly, daily: daily)
            weather.send = { _, done in done(data, nil) } // nothing leaves the Mac
            weather.start(polls: false)
            await drainMainQueue(after: 0)
            #expect(weather.status == .ready && weather.current != nil, "[\(name)] no forecast: \(weather.status)")
            #expect(weather.hours.count == hours && weather.days.count == days,
                    "[\(name)] \(weather.hours.count) hours and \(weather.days.count) days")
            if hours == 4 { #expect(weather.hours.map(\.isDay) == [true, true, false, false] || name == "no is_day",
                                    "[\(name)] day and night: \(weather.hours.map(\.isDay))") }
        }
    }

    /// The Mac's location was asked for once and kept for as long as Notchy ran, so a MacBook taken to another city
    /// kept showing the weather where Notchy started. A location older than half an hour is asked for again; with no
    /// answer the last place is still used, and a new place gets its own forecast.
    @Test @MainActor func theWeatherFollowsAMacThatMoved() throws {
        let (defaults, name) = try Self.scratchDefaults(place: nil)
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let weather = WeatherService(defaults: defaults)
        defer { weather.stop() }
        var clock = Date()
        var asks = 0, sent: [URL] = []
        weather.now = { clock }
        weather.locate = { asks += 1 }
        weather.authorization = { .authorizedAlways } // whatever this Mac allows the test runner
        weather.send = { url, _ in sent.append(url) } // nothing leaves the Mac
        func latitude(_ url: URL?) -> String? {
            url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "latitude" }?.value }
        }
        weather.start(polls: false)
        #expect(asks == 1 && sent.isEmpty, "the first forecast waits for the location")
        weather.locationManager(CLLocationManager(), didUpdateLocations: [CLLocation(latitude: 42.36, longitude: -71.06)])
        #expect(sent.count == 1 && latitude(sent.last) == "42.360")

        clock = clock.addingTimeInterval(10 * 60)
        weather.refresh()
        #expect(asks == 1 && sent.count == 2, "a recent location is used as it is")

        clock = clock.addingTimeInterval(40 * 60)
        weather.refresh()
        #expect(asks == 2 && sent.count == 2, "an old location wasn't asked for again")
        weather.locationManager(CLLocationManager(), didFailWithError: CLError(.locationUnknown))
        #expect(sent.count == 3 && latitude(sent.last) == "42.360", "with no answer, the last place is used")
        #expect(weather.status != .failed("Couldn't find your location"))

        weather.locationManager(CLLocationManager(), didUpdateLocations: [CLLocation(latitude: 40.71, longitude: -74.01)])
        #expect(sent.count == 4 && latitude(sent.last) == "40.710", "the new place didn't get its forecast")
        #expect(WeatherService.needsFreshLocation(since: nil, now: clock))

        // Location turned off while asking again: the last place is never sent, and the tile asks for Location.
        clock = clock.addingTimeInterval(40 * 60)
        weather.refresh()
        weather.locationManager(CLLocationManager(), didFailWithError: CLError(.denied))
        #expect(sent.count == 4 && weather.status == .needsLocation, "a refused location was still used")
        weather.authorization = { .denied }
        weather.locationManager(CLLocationManager(), didFailWithError: CLError(.locationUnknown))
        #expect(sent.count == 4, "with Location off, the last place was still sent")
    }

    /// Settings → Permissions said "Everything stays on your Mac", but the weather sends a rough location to
    /// Open-Meteo (now also for a Weather tile with the tab off). The Location row says where it goes.
    @Test func thePermissionsPageSaysWhereYourLocationGoes() {
        #expect(!Permissions.pageSubtitle.contains("stays on your Mac"))
        #expect(Permissions.locationPurpose.contains("Open-Meteo"))
        #expect(Permissions.locationPurpose.contains("pick a city in Settings → Features → Weather"))
        #expect(!Permissions.locationPurpose.hasSuffix(".") && !Permissions.locationPurpose.contains("!"))
    }

    // MARK: Settings → Home's preview height

    /// With every tile hidden (only a Medium calendar on a free day), the preview reserved two rows while the island
    /// shows one "nothing to show" row. An empty draft keeps its bigger drop target.
    @Test @MainActor func thePreviewIsAsTallAsTheIslandWhenEveryTileIsHidden() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        vm.calendar.applyDemo([]) // a free day
        defer { vm.collapse() }
        let onlyTimer = HomeLayout(tiles: [HomeTile(.nextEvent, .medium)])
        vm.setHomeLayout(onlyTimer)
        vm.expand(allowBrief: false)
        vm.tab = .home
        IslandSweep.measure(vm)

        let draft = HomeBuilderDraft(saved: onlyTimer, dynamicIsland: false)
        let arranged = draft.previewArrangement(vm.homeTilesNow, width: vm.largeHomeGridWidth)
        #expect(arranged.items.isEmpty, "the calendar tile is hidden")
        let island = vm.homeGridVisibleHeight(vm.homeGridArrangement(vm.activeHomeLayout!))
        #expect(draft.previewGridHeight(arrangedHeight: arranged.height) == island)
        #expect(island == HomeGrid.cellHeight)

        var empty = draft
        empty.remove(HomeTile(.nextEvent, .medium).identity)
        #expect(empty.layout.isEmpty)
        #expect(empty.previewGridHeight(arrangedHeight: 0) == HomeGrid.cellHeight * 2, "an empty draft keeps its drop target")
    }
}
