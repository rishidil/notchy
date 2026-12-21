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

    /// Settings → Permissions said "Everything stays on your Mac", but the weather sends a rough location to
    /// Open-Meteo (now also for a Weather tile with the tab off). The Location row says where it goes.
    @Test func thePermissionsPageSaysWhereYourLocationGoes() {
        #expect(!Permissions.pageSubtitle.contains("stays on your Mac"))
        #expect(Permissions.locationPurpose.contains("Open-Meteo"))
        #expect(Permissions.locationPurpose.contains("pick a city in Settings → Features → Weather"))
        #expect(!Permissions.locationPurpose.hasSuffix(".") && !Permissions.locationPurpose.contains("!"))
    }

    // MARK: Settings → Home's preview height

    /// With every tile hidden (only a Timer tile and no timer), the preview reserved two rows while the island shows one
    /// "nothing to show" row. An empty draft keeps its bigger drop target.
    @Test @MainActor func thePreviewIsAsTallAsTheIslandWhenEveryTileIsHidden() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        vm.timer.cancel()
        defer { vm.timer.cancel(); vm.collapse() }
        let onlyTimer = HomeLayout(tiles: [HomeTile(.timer, HomeTileKind.timer.sizes[0])])
        vm.setHomeLayout(onlyTimer)
        vm.expand(allowBrief: false)
        vm.tab = .home
        IslandSweep.measure(vm)

        let draft = HomeBuilderDraft(saved: onlyTimer, dynamicIsland: false)
        let arranged = draft.previewArrangement(vm.homeTilesNow, width: vm.largeHomeGridWidth)
        #expect(arranged.items.isEmpty, "the Timer tile is hidden")
        let island = vm.homeGridVisibleHeight(vm.homeGridArrangement(vm.activeHomeLayout!))
        #expect(draft.previewGridHeight(arrangedHeight: arranged.height) == island)
        #expect(island == HomeGrid.cellHeight)

        var empty = draft
        empty.remove(HomeTile(.timer, HomeTileKind.timer.sizes[0]).identity)
        #expect(empty.layout.isEmpty)
        #expect(empty.previewGridHeight(arrangedHeight: 0) == HomeGrid.cellHeight * 2, "an empty draft keeps its drop target")
    }
}
