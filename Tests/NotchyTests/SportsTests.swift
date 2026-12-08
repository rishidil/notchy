import Foundation
import Testing
@testable import NotchIsland

// MARK: - Fixtures (shaped like ESPN's scoreboard JSON)

private enum Fixture {
    static func team(_ id: String, _ abbr: String, _ name: String, _ score: String, home: Bool) -> String {
        """
        {"id": "\(id)", "type": "team", "homeAway": "\(home ? "home" : "away")", "score": "\(score)",
         "team": {"id": "\(id)", "abbreviation": "\(abbr)", "displayName": "\(name) Team", "shortDisplayName": "\(name)"}}
        """
    }

    static func event(id: String, date: String = "2026-12-08T00:00Z", name: String = "type", state: String, short: String,
                      away: (String, String, String, String), home: (String, String, String, String)) -> String {
        """
        {"id": "\(id)", "date": "\(date)", "name": "Game \(id)", "competitions": [{
          "id": "\(id)", "date": "\(date)",
          "competitors": [\(team(home.0, home.1, home.2, home.3, home: true)), \(team(away.0, away.1, away.2, away.3, home: false))],
          "status": {"clock": 0.0, "displayClock": "0:00", "period": 2,
                     "type": {"name": "\(name)", "state": "\(state)", "completed": \(state == "post"), "shortDetail": "\(short)"}}}]}
        """
    }

    static func scoreboard(_ events: String...) -> Data {
        Data("{\"leagues\": [{\"id\": \"1\"}], \"events\": [\(events.joined(separator: ","))]}".utf8)
    }

    static let nba = SportsLeague.find("basketball/nba")!
    static let nhl = SportsLeague.find("hockey/nhl")!
    static let premier = SportsLeague.find("soccer/eng.1")!
    static let f1 = SportsLeague.find("racing/f1")!
    static let cricket = SportsLeague.find("cricket/8048")!

    static func game(_ id: String = "g", league: String = "hockey/nhl", state: SportsGame.State, start: Date,
                     away: (String, String)  = ("bos", "3"), home: (String, String) = ("nyr", "2"), detail: String = "") -> SportsGame {
        SportsGame(id: "\(league):\(id)", leagueID: league, state: state, start: start,
                   away: .init(teamID: away.0, abbreviation: away.0.uppercased(), name: away.0, score: away.1),
                   home: .init(teamID: home.0, abbreviation: home.0.uppercased(), name: home.0, score: home.1), detail: detail)
    }
}

private let now = Date(timeIntervalSince1970: 1_800_000_000)

// MARK: - Parsing

@Suite("Sports: ESPN parsing")
struct SportsParsingTests {
    @Test func parsesALiveGame() throws {
        let data = Fixture.scoreboard(Fixture.event(id: "1", state: "in", short: "7:31 - 2nd Quarter",
                                                    away: ("14", "MIA", "Heat", "54"), home: ("11", "IND", "Pacers", "61")))
        let games = try #require(SportsParser.games(from: data, league: Fixture.nba))
        let g = try #require(games.first)
        #expect(games.count == 1)
        #expect(g.state == .live)
        #expect(g.id == "basketball/nba:1")
        #expect(g.away.abbreviation == "MIA" && g.away.score == "54" && g.away.teamID == "14")
        #expect(g.home.abbreviation == "IND" && g.home.score == "61" && g.home.name == "Pacers")
        #expect(g.detail == "2nd 7:31")
        #expect(g.liveLine == "MIA 54 – 61 IND · 2nd 7:31")
        #expect(g.start == Date(timeIntervalSince1970: 1_796_688_000))
    }

    @Test func parsesStartTimesWithoutSeconds() {
        #expect(SportsParser.date("2026-12-08T00:00Z") == Date(timeIntervalSince1970: 1_796_688_000))
        #expect(SportsParser.date("2026-12-08T00:00:00Z") == Date(timeIntervalSince1970: 1_796_688_000))
        #expect(SportsParser.date("2026-12-08T01:00:00+01:00") == Date(timeIntervalSince1970: 1_796_688_000))
        #expect(SportsParser.date("soon") == nil)
        #expect(SportsParser.date(42) == nil)
    }

    @Test func parsesUpcomingAndFinalGames() throws {
        let data = Fixture.scoreboard(
            Fixture.event(id: "1", state: "pre", short: "12/8 - 7:30 PM EST", away: ("1", "BOS", "Bruins", "0"), home: ("2", "NYR", "Rangers", "0")),
            Fixture.event(id: "2", state: "post", short: "Final/OT", away: ("3", "TOR", "Maple Leafs", "4"), home: ("4", "MTL", "Canadiens", "5")))
        let games = try #require(SportsParser.games(from: data, league: Fixture.nhl))
        #expect(games.map(\.state) == [.upcoming, .final])
        try #require(games.count == 2)
        #expect(games[0].detail.isEmpty) // an upcoming game shows its start time, not ESPN's text
        #expect(games[1].detail == "Final/OT")
    }

    @Test func calledOffGamesAreNeverWaitedFor() throws {
        let data = Fixture.scoreboard(Fixture.event(id: "1", name: "STATUS_POSTPONED", state: "post", short: "Postponed",
                                                    away: ("1", "BOS", "Bruins", "0"), home: ("2", "NYR", "Rangers", "0")))
        let g = try #require(SportsParser.games(from: data, league: Fixture.nhl)?.first)
        #expect(g.state == .final)
        #expect(g.detail == "Postponed")
    }

    @Test func soccerListsTheHomeSideFirst() throws {
        let data = Fixture.scoreboard(Fixture.event(id: "9", state: "in", short: "67'", away: ("370", "FUL", "Fulham", "2"),
                                                    home: ("368", "EVE", "Everton", "1")))
        let g = try #require(SportsParser.games(from: data, league: Fixture.premier)?.first)
        #expect(g.liveLine == "EVE 1 – 2 FUL · 67'")
        #expect(g.matchup == "EVE v FUL")
    }

    @Test func conflictingHomeMarkersStillGiveTwoDistinctSides() throws {
        let json = """
        {"events": [{"id": "1", "date": "2026-12-08T00:00Z", "competitions": [{"id": "1", "competitors": [
          {"homeAway": "home", "score": "1", "team": {"id": "10", "abbreviation": "AAA"}},
          {"homeAway": "home", "score": "2", "team": {"id": "20", "abbreviation": "BBB"}}],
          "status": {"type": {"state": "in", "shortDetail": "Top 1st"}}}]}]}
        """
        let g = try #require(SportsParser.games(from: Data(json.utf8), league: SportsLeague.find("baseball/mlb")!)?.first)
        #expect(g.home.teamID == "10" && g.away.teamID == "20")
    }

    @Test func raceSessionsAreGames() throws {
        let json = """
        {"events": [{"id": "600", "shortName": "Abu Dhabi GP", "date": "2026-12-04T09:30Z", "competitions": [
          {"id": "1", "date": "2026-12-04T09:30Z", "type": {"abbreviation": "FP1"},
           "competitors": [{"order": 1, "athlete": {"shortName": "M. Verstappen"}}, {"order": 2, "athlete": {"shortName": "C. Leclerc"}}],
           "status": {"type": {"state": "post", "shortDetail": "Final"}}},
          {"id": "2", "date": "2026-12-06T13:00Z", "type": {"abbreviation": "R"},
           "competitors": [{"order": 1, "athlete": {"shortName": "L. Norris"}}],
           "status": {"type": {"state": "in", "shortDetail": "Lap 23/58"}}}]}]}
        """
        let games = try #require(SportsParser.games(from: Data(json.utf8), league: Fixture.f1))
        #expect(games.count == 2)
        try #require(games.count == 2)
        #expect(games[0].kind == .session && games[0].title == "Abu Dhabi GP · Practice 1")
        #expect(games[1].state == .live && games[1].title == "Abu Dhabi GP · Race")
        #expect(games[1].detail == "Lap 23/58 · L. Norris leads")
        #expect(games[1].liveLine == "Abu Dhabi GP · Race · Lap 23/58")
    }

    @Test func cricketScoresStayShort() throws {
        let data = Fixture.scoreboard(Fixture.event(id: "5", state: "in", short: "Live", away: ("6", "IND", "India", "255/5"),
                                                    home: ("5", "NZ", "New Zealand", "159 (19/20 ov, target 256)")))
        let g = try #require(SportsParser.games(from: data, league: Fixture.cricket)?.first)
        #expect(g.scoreLine == "IND 255/5 v NZ 159")
        #expect(g.home.score == "159 (19/20 ov, target 256)")
    }

    @Test func malformedDataFailsQuietly() throws {
        #expect(SportsParser.games(from: Data("not json".utf8), league: Fixture.nba) == nil)
        #expect(SportsParser.games(from: Data("[]".utf8), league: Fixture.nba) == nil)
        #expect(SportsParser.games(from: Data("{\"events\": 5}".utf8), league: Fixture.nba) == nil)
        #expect(SportsParser.games(from: Data(), league: Fixture.nba) == nil)
        // Odd games are dropped, not fatal: no competitors, one competitor, no id, no date, wrong types.
        let json = """
        {"events": [
          {"id": "1", "date": "2026-12-08T00:00Z", "competitions": []},
          {"id": "2", "date": "2026-12-08T00:00Z", "competitions": [{"id": "2", "competitors": [{"team": {"id": "1"}}]}]},
          {"date": "2026-12-08T00:00Z", "competitions": [{"competitors": []}]},
          {"id": 4, "date": 12, "competitions": "x"},
          "nonsense", null, 7]}
        """
        #expect(SportsParser.games(from: Data(json.utf8), league: Fixture.nba) == [])
        // Numbers where strings are expected still work.
        let numeric = """
        {"events": [{"id": 77, "date": "2026-12-08T00:00Z", "competitions": [{"id": 77, "competitors": [
          {"homeAway": "home", "score": 12, "team": {"id": 1, "abbreviation": "AAA"}},
          {"homeAway": "away", "score": 7.0, "team": {"id": 2, "abbreviation": "BBB"}}],
          "status": {"type": {"state": "in", "shortDetail": "Top 7th"}}}]}]}
        """
        let g = try #require(SportsParser.games(from: Data(numeric.utf8), league: SportsLeague.find("baseball/mlb")!)?.first)
        #expect(g.liveLine == "BBB 7 – 12 AAA · Top 7th")
    }

    @Test func parsesTeamLists() throws {
        let json = """
        {"sports": [{"leagues": [{"teams": [
          {"team": {"id": "2", "displayName": "Boston Celtics", "abbreviation": "BOS"}},
          {"team": {"id": "1", "displayName": "Atlanta Hawks", "abbreviation": "ATL"}},
          {"team": {"displayName": "No id"}}, {"nope": 1}]}]}]}
        """
        let teams = try #require(SportsParser.teams(from: Data(json.utf8), league: Fixture.nba))
        #expect(teams.map(\.name) == ["Atlanta Hawks", "Boston Celtics"])
        try #require(teams.count == 2)
        #expect(teams[0].leagueID == "basketball/nba" && teams[0].teamID == "1" && teams[0].abbreviation == "ATL")
        #expect(SportsParser.teams(from: Data("{}".utf8), league: Fixture.nba) == nil)
    }
}

// MARK: - Untrusted text

@Suite("Sports: ESPN text is only ever displayed")
struct SportsTextTests {
    @Test func stripsControlAndDirectionCharacters() {
        #expect(SportsText.clean("Bru\u{202E}ins\nRangers\t\u{0}x", max: 40) == "BruinsRangersx")
        #expect(SportsText.clean("  a   b  ", max: 10) == "a b")
        #expect(SportsText.clean("\u{200B}\u{FEFF}Hi", max: 10) == "Hi")
    }

    @Test func clampsLength() {
        let long = String(repeating: "x", count: 500)
        #expect(SportsText.clean(long, max: 20).count == 20)
        #expect(SportsText.clean(long, max: 20).hasSuffix("…"))
        #expect(SportsText.clean("short", max: 20) == "short")
    }

    @Test func hostileGamesStayShort() throws {
        // (JSON-escaped, so ESPN's text arrives as real control and direction characters.)
        let hostile = String(repeating: "A", count: 400) + "\\u202Ehttps://evil.example/\\u0000"
        let data = Fixture.scoreboard(Fixture.event(id: "1", state: "in", short: hostile + " - " + hostile,
                                                    away: ("1", hostile, hostile, hostile), home: ("2", hostile, hostile, hostile)))
        let g = try #require(SportsParser.games(from: data, league: Fixture.nba)?.first)
        #expect(g.away.abbreviation.count <= 6 && g.away.name.count <= SportsText.nameLimit && g.away.score.count <= 26)
        #expect(g.detail.count <= 18)
        #expect(g.liveLine.count <= SportsText.lineLimit)
        #expect(!g.liveLine.contains("\u{202E}") && !g.liveLine.contains("\u{0}"))
    }

    @Test func liveDetailReadsNaturally() {
        #expect(SportsText.liveDetail("12:41 - 2nd Period") == "2nd 12:41")
        #expect(SportsText.liveDetail("5:23 - 3rd Quarter") == "3rd 5:23")
        #expect(SportsText.liveDetail("Top 7th") == "Top 7th")
        #expect(SportsText.liveDetail("67'") == "67'")
        #expect(SportsText.liveDetail("HT") == "HT")
        #expect(SportsText.liveDetail("") == "")
    }

    @Test func requestsOnlyGoToEspnForKnownLeagues() throws {
        for league in SportsLeague.all {
            let url = try #require(league.scoreboardURL(date: "20261208"))
            #expect(url.scheme == "https" && url.host == "site.api.espn.com")
            #expect(url.path == "/apis/site/v2/sports/\(league.id)/scoreboard")
            #expect(url.query?.contains("dates=20261208") == true)
            #expect(try #require(league.teamsURL()).path.hasSuffix("/teams"))
        }
        #expect(SportsLeague.find("../../etc/passwd") == nil)
        #expect(Set(SportsLeague.all.map(\.id)).count == SportsLeague.all.count)
        #expect(SportsLeague.find("basketball/mens-college-basketball")?.query["groups"] == "50")
    }
}

// MARK: - When to ask ESPN

@Suite("Sports: polling only when it matters")
struct SportsPlanTests {
    private func plan(_ games: [SportsGame], followed: Bool = true, refreshed: TimeInterval? = -600, failed: Bool = false,
                      efficient: Bool = false) -> SportsPlan {
        SportsPlan.plan(games: games, hasFollowed: followed, now: now, lastRefresh: refreshed.map { now.addingTimeInterval($0) },
                        lastAttemptFailed: failed, efficient: efficient)
    }

    @Test func nothingFollowedMeansNoWork() {
        #expect(plan([], followed: false) == .idle)
        #expect(plan([Fixture.game(state: .live, start: now)], followed: false) == .idle)
    }

    @Test func firstLookIsImmediate() {
        #expect(plan([], refreshed: nil) == .refreshAll(after: 0))
        #expect(plan([], refreshed: nil, failed: true) == .refreshAll(after: SportsPlan.retryInterval))
    }

    @Test func aFailedRequestIsRetriedLater() {
        #expect(plan([], failed: true) == .refreshAll(after: SportsPlan.retryInterval))
    }

    @Test func pollsOnlyWhileAFollowedGameIsLive() {
        let live = Fixture.game("1", state: .live, start: now.addingTimeInterval(-1800))
        #expect(plan([live]) == .poll(after: 45, leagues: ["hockey/nhl"]))
        #expect(plan([live], efficient: true) == .poll(after: 90, leagues: ["hockey/nhl"]))
        // Final (and nothing else): back to the schedule timer, no polling.
        let over = Fixture.game("1", state: .final, start: now.addingTimeInterval(-9000))
        #expect(plan([over]) == .refreshAll(after: SportsPlan.scheduleInterval - 600))
    }

    @Test func noGamesMeansNoNetworkUntilTheNextScheduleRefresh() {
        #expect(plan([]) == .refreshAll(after: SportsPlan.scheduleInterval - 600))
        #expect(plan([], refreshed: -SportsPlan.scheduleInterval - 5) == .refreshAll(after: 0))
    }

    @Test func sleepsUntilTheNextStartTime() {
        let tonight = Fixture.game("1", state: .upcoming, start: now.addingTimeInterval(1800))
        let tomorrow = Fixture.game("2", league: "basketball/nba", state: .upcoming, start: now.addingTimeInterval(20 * 3600))
        // One timer for the start (plus a few seconds), not a poll every 45 s.
        #expect(plan([tonight, tomorrow]) == .poll(after: 1805, leagues: ["hockey/nhl"]))
        // A start later than the next schedule refresh waits for the refresh.
        #expect(plan([tomorrow]) == .refreshAll(after: SportsPlan.scheduleInterval - 600))
    }

    @Test func aGameThatShouldHaveStartedIsCheckedForAWhile() {
        let late = Fixture.game("1", state: .upcoming, start: now.addingTimeInterval(-300))
        #expect(plan([late]) == .poll(after: 60, leagues: ["hockey/nhl"]))
        let wayLate = Fixture.game("1", state: .upcoming, start: now.addingTimeInterval(-SportsPlan.startGrace - 60))
        #expect(plan([wayLate]) == .refreshAll(after: SportsPlan.scheduleInterval - 600))
    }

    @Test func aGameStuckOnLiveIsEventuallyIgnored() {
        let stuck = Fixture.game("1", state: .live, start: now.addingTimeInterval(-SportsPlan.maxLiveAge - 60))
        #expect(stuck.isStale(now: now))
        #expect(plan([stuck]) == .refreshAll(after: SportsPlan.scheduleInterval - 600))
        #expect(!SportsPlan.isToday(stuck, now: now))
    }

    @Test func aGameStartingDuringAnotherLiveGameIsChecked() {
        let hockey = Fixture.game("1", state: .live, start: now.addingTimeInterval(-1800))
        let soon = Fixture.game("2", league: "basketball/nba", state: .upcoming, start: now.addingTimeInterval(20))
        // The NBA game starts before the next hockey check: wake for it, and ask both leagues.
        #expect(plan([hockey, soon]) == .poll(after: 25, leagues: ["hockey/nhl", "basketball/nba"]))
        // A start further away than the normal check waits its turn.
        let later = Fixture.game("3", league: "basketball/nba", state: .upcoming, start: now.addingTimeInterval(600))
        #expect(plan([hockey, later]) == .poll(after: 45, leagues: ["hockey/nhl"]))
    }

    @Test func theScheduleIsRefreshedEvenWhileGamesAreLive() {
        let live = Fixture.game("1", state: .live, start: now.addingTimeInterval(-1800))
        #expect(plan([live], refreshed: -SportsPlan.scheduleInterval - 1) == .refreshAll(after: 0))
        #expect(plan([live], refreshed: -SportsPlan.scheduleInterval + 10) == .refreshAll(after: 10))
    }

    @Test func pollsEveryLeagueThatHasALiveGame() {
        let a = Fixture.game("1", state: .live, start: now.addingTimeInterval(-600))
        let b = Fixture.game("2", league: "basketball/nba", state: .live, start: now.addingTimeInterval(-600))
        let c = Fixture.game("3", league: "soccer/eng.1", state: .final, start: now.addingTimeInterval(-9000))
        #expect(plan([a, b, c]) == .poll(after: 45, leagues: ["hockey/nhl", "basketball/nba"]))
    }
}

// MARK: - The tab, and the pop-up

@Suite("Sports: today's games and score pop-ups")
struct SportsListTests {
    @Test func todaysGamesAreLiveThenUpcomingThenFinished() {
        let cal = Calendar(identifier: .gregorian)
        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!
        let live = Fixture.game("live", state: .live, start: noon.addingTimeInterval(-3600))
        let later = Fixture.game("later", state: .upcoming, start: noon.addingTimeInterval(7200))
        let sooner = Fixture.game("sooner", state: .upcoming, start: noon.addingTimeInterval(3600))
        let doneEarly = Fixture.game("done1", state: .final, start: noon.addingTimeInterval(-9 * 3600))
        let doneLate = Fixture.game("done2", state: .final, start: noon.addingTimeInterval(-4 * 3600))
        let tomorrow = Fixture.game("tomorrow", state: .upcoming, start: noon.addingTimeInterval(26 * 3600))
        let lastWeek = Fixture.game("old", state: .final, start: noon.addingTimeInterval(-7 * 86400))
        let all = [later, tomorrow, doneEarly, lastWeek, live, sooner, doneLate]
        let today = SportsPlan.ordered(all.filter { SportsPlan.isToday($0, now: noon, calendar: cal) })
        #expect(today.map { String($0.id.split(separator: ":").last!) } == ["live", "sooner", "later", "done2", "done1"])
    }

    @Test func aFailedDayWithOnlyTomorrowsGameStillOffersTryAgain() {
        let cal = Calendar(identifier: .gregorian)
        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!
        let tomorrow = Fixture.game("tomorrow", state: .upcoming, start: noon.addingTimeInterval(26 * 3600))
        let tonight = Fixture.game("tonight", state: .upcoming, start: noon.addingTimeInterval(6 * 3600))
        func today(_ games: [SportsGame]) -> [SportsGame] { games.filter { SportsPlan.isToday($0, now: noon, calendar: cal) } }
        // Today's request failed but tomorrow's answered: today is still unknown.
        #expect(SportsPlan.scheduleUnknown(todaysGames: today([tomorrow]), anyDayFailed: true))
        // Nothing at all and a failure: unknown. A complete empty schedule is just "No games today".
        #expect(SportsPlan.scheduleUnknown(todaysGames: [], anyDayFailed: true))
        #expect(!SportsPlan.scheduleUnknown(todaysGames: today([tomorrow]), anyDayFailed: false))
        // A game known for today means there's something to show, even if another day failed.
        #expect(!SportsPlan.scheduleUnknown(todaysGames: today([tonight, tomorrow]), anyDayFailed: true))
    }

    @Test func aFollowedTeamScoringMakesAShortPopUp() throws {
        let before = Fixture.game(state: .live, start: now, away: ("bos", "2"), home: ("nyr", "2"), detail: "2nd 14:00")
        let after = Fixture.game(state: .live, start: now, away: ("bos", "3"), home: ("nyr", "2"), detail: "2nd 12:41")
        #expect(SportsPlan.scoreToast(old: before, new: after, followed: ["bos"]) == "BOS scores · BOS 3 – 2 NYR")
        // The other side scoring only counts if you follow it.
        let theyScore = Fixture.game(state: .live, start: now, away: ("bos", "2"), home: ("nyr", "3"))
        #expect(SportsPlan.scoreToast(old: before, new: theyScore, followed: ["bos"]) == nil)
        #expect(SportsPlan.scoreToast(old: before, new: theyScore, followed: ["nyr"]) == "NYR scores · BOS 2 – 3 NYR")
        // No change, a final, or a game that was already over: nothing.
        #expect(SportsPlan.scoreToast(old: before, new: before, followed: ["bos", "nyr"]) == nil)
        let final = Fixture.game(state: .final, start: now, away: ("bos", "4"), home: ("nyr", "2"))
        #expect(SportsPlan.scoreToast(old: before, new: final, followed: ["bos"]) == nil)
        #expect(SportsPlan.scoreToast(old: final, new: after, followed: ["bos"]) == nil)
        // Scores that aren't whole numbers (cricket) never pop up.
        var cricketBefore = before, cricketAfter = after
        cricketBefore.away.score = "100/2"; cricketAfter.away.score = "104/2"
        #expect(SportsPlan.scoreToast(old: cricketBefore, new: cricketAfter, followed: ["bos"]) == nil)
    }

    @Test func popUpsFitOnOneLine() throws {
        var a = Fixture.game(state: .live, start: now, away: ("bos", "10"), home: ("nyr", "10"))
        a.away.abbreviation = "ABCDEF"; a.home.abbreviation = "UVWXYZ"
        var b = a
        b.away.score = "11"
        let text = try #require(SportsPlan.scoreToast(old: a, new: b, followed: ["bos"]))
        #expect(text.count <= 45)
    }

    @Test func followedTeamsAndLeagues() {
        let game = Fixture.game(state: .live, start: now)
        #expect(SportsService.isFollowed(game, in: ["hockey/nhl": ["bos"]]))
        #expect(SportsService.isFollowed(game, in: ["hockey/nhl": ["nyr"]]))
        #expect(!SportsService.isFollowed(game, in: ["hockey/nhl": ["tor"]]))
        #expect(!SportsService.isFollowed(game, in: ["basketball/nba": ["bos"]]))
        #expect(SportsService.isFollowed(game, in: ["hockey/nhl": ["*"]]))
    }

    @Test func savedFollowsAreCheckedWhenLoaded() throws {
        let saved: [FollowedTeam] = [
            .init(leagueID: "hockey/nhl", teamID: "1", name: "Boston Bruins", abbreviation: "BOS"),
            .init(leagueID: "evil/league", teamID: "1", name: "Nope", abbreviation: "X"),
            .init(leagueID: "hockey/nhl", teamID: "", name: "No id", abbreviation: "X"),
            .init(leagueID: "racing/f1", teamID: "*", name: String(repeating: "F", count: 200), abbreviation: "F1\u{202E}"),
        ]
        let loaded = SportsService.decodeFollowed(try JSONEncoder().encode(saved))
        #expect(loaded.map(\.teamID) == ["1", "*"])
        try #require(loaded.count == 2)
        #expect(loaded[1].name.count <= SportsText.nameLimit + 8)
        #expect(!loaded[1].abbreviation.contains("\u{202E}"))
        #expect(SportsService.decodeFollowed(Data("garbage".utf8)).isEmpty)
        #expect(SportsService.decodeFollowed(nil).isEmpty)
    }

    @Test func followsAreMatchedByIdentityNotByName() {
        let sports = SportsService()
        let team = FollowedTeam(leagueID: "hockey/nhl", teamID: "1", name: "Boston Bruins", abbreviation: "BOS")
        sports.applyDemo(followed: [team], games: [])
        var renamed = team
        renamed.name = "Boston"
        renamed.abbreviation = "BSN"
        #expect(sports.isFollowing(renamed))
    }

    @Test func dateWindowIsGregorianWhateverTheMacCalendar() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: buddhist.timeZone, year: 2026, month: 12, day: 8, hour: 12))!
        #expect(SportsService.dateWindow(now: date, calendar: buddhist) == ["20261207", "20261208", "20261209"])
    }

    @Test func dateWindowIsYesterdayTodayTomorrow() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12))!
        #expect(SportsService.dateWindow(now: date, calendar: cal) == ["20261230", "20261231", "20270101"])
    }

    @Test func demoServiceShowsLiveGameAndTodaysList() {
        let sports = SportsService()
        let games = [Fixture.game("1", state: .live, start: Date().addingTimeInterval(-3000), detail: "2nd 12:41"),
              Fixture.game("2", league: "basketball/nba", state: .upcoming, start: Date().addingTimeInterval(3600)),
              Fixture.game("3", league: "basketball/nba", state: .upcoming, start: Date().addingTimeInterval(7200))]
        sports.applyDemo(followed: [], games: games)
        #expect(sports.liveGame?.game.id == "hockey/nhl:1")
        #expect(sports.liveGame?.others == 0)
        #expect(sports.liveGame?.game.liveLine == "BOS 3 – 2 NYR · 2nd 12:41")
        #expect(sports.nextGame()?.id == "basketball/nba:2")
    }
}

// MARK: - Live activity priority

@Suite("Sports: live activity priority")
struct SportsActivityTests {
    private let line = SportsLine(symbol: "hockey.puck.fill", text: "BOS 3 – 2 NYR · 2nd 12:41")

    @Test func aLiveGameBeatsMusicAndMeetings() {
        let state = NotchViewModel.OngoingState(sports: line, music: true, eventMinutes: 5)
        #expect(NotchViewModel.ongoingActivity(state) == .sports(line))
        #expect(NotchViewModel.ongoingActivity(.init(music: true, eventMinutes: 5)) == .music)
        #expect(NotchViewModel.ongoingActivity(.init(eventMinutes: 5)) == .event(minutes: 5))
        #expect(NotchViewModel.ongoingActivity(.init(eventMinutes: 30)) == LiveActivity.none)
        #expect(NotchViewModel.ongoingActivity(.init()) == LiveActivity.none)
    }

    @Test func agentsAndAIComeFirst() {
        #expect(NotchViewModel.ongoingActivity(.init(agentsRunning: 2, sports: line)) == .agents(running: 2, waiting: 0))
        #expect(NotchViewModel.ongoingActivity(.init(agentsWaiting: 1, agentsRunning: 2, sports: line)) == .agents(running: 2, waiting: 1))
        #expect(NotchViewModel.ongoingActivity(.init(claudeWorking: true, sports: line)) == .claude)
        // The AI beats agents that are only running, as before; agents that need you beat the AI.
        #expect(NotchViewModel.ongoingActivity(.init(agentsRunning: 1, claudeWorking: true)) == .claude)
        #expect(NotchViewModel.ongoingActivity(.init(agentsWaiting: 1, agentsRunning: 1, claudeWorking: true)) == .agents(running: 1, waiting: 1))
    }

    @Test func sportsIsATabWithItsOwnLook() {
        #expect(NotchTab.allCases.contains(.sports))
        #expect(NotchTab.sports.title == "Sports")
        #expect(NotchTab.sports.symbol == "sportscourt.fill")
        #expect(!NotchTab.defaultTabs.contains(.sports)) // off until you choose teams
    }
}

// MARK: - Live (opt-in): NOTCHY_LIVE_SPORTS=1 ./scripts/test.sh

@Suite("Sports: ESPN, for real (opt-in)", .serialized, .enabled(if: ProcessInfo.processInfo.environment["NOTCHY_LIVE_SPORTS"] == "1"))
struct SportsLiveTests {
    private func fetch(_ url: URL) async throws -> Data {
        for attempt in 1...3 {
            if let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 { return data }
            try await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
        }
        throw URLError(.cannotConnectToHost)
    }

    /// The service end to end: follow a whole league, start, and games arrive from ESPN (nothing is saved).
    @Test @MainActor func theServiceFetchesTheRealSchedule() async throws {
        let sports = SportsService()
        sports.applyDemo(followed: [FollowedTeam(leagueID: "basketball/nba", teamID: "*", name: "NBA", abbreviation: "")], games: [])
        sports.start()
        defer { sports.stop() }
        // The schedule request finished (a slow day may legitimately have no games, so that's not required).
        for _ in 0..<60 where sports.lastRefresh == nil { try await Task.sleep(nanoseconds: 500_000_000) }
        #expect(sports.lastRefresh != nil, "the schedule never loaded")
        #expect(sports.games.allSatisfy { $0.leagueID == "basketball/nba" })
        #expect(sports.todaysGames().count <= sports.games.count)
    }

    @Test func everyRealScoreboardAndTeamListParses() async throws {
        for league in SportsLeague.all {
            let board = try #require(league.scoreboardURL())
            let games = try #require(SportsParser.games(from: try await fetch(board), league: league), "\(league.id) scoreboard didn't parse")
            for g in games { #expect(g.liveLine.count <= SportsText.lineLimit) }
            guard !league.wholeLeague else { continue }
            let list = try #require(league.teamsURL())
            let teams = try #require(SportsParser.teams(from: try await fetch(list), league: league), "\(league.id) teams didn't parse")
            #expect(teams.count >= 8, "\(league.id) has \(teams.count) teams")
        }
    }
}
