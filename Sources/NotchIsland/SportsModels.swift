import Foundation

// Live sports scores: the pure parts (leagues, game model, ESPN JSON parsing, text, scheduling). Everything here is
// free of the network and the UI so it can be tested with fixtures. `SportsService` does the fetching.
//
// ESPN's scoreboard JSON is public but unofficial, and every string in it is untrusted: it's only ever displayed,
// never acted on, and it's cleaned and length-limited on the way in (`SportsText.clean`).

// MARK: - Leagues

/// A league (or series) ESPN publishes scores for. Only leagues from `SportsLeague.all` are ever requested, so no
/// part of a URL comes from saved or downloaded data.
struct SportsLeague: Identifiable, Hashable {
    enum Group: String, CaseIterable {
        case us = "US pro", college = "College", soccer = "Soccer", motorsport = "Motorsport", cricket = "Cricket"
    }

    /// ESPN's path, e.g. "basketball/nba".
    let id: String
    let name: String
    let group: Group
    let symbol: String
    /// Extra scoreboard options (college leagues need a "group" to list every game, not just the featured ones).
    var query: [String: String] = [:]
    /// No team list: following it means following every game (Formula 1, cricket series).
    var wholeLeague = false

    static let all: [SportsLeague] = [
        .init(id: "football/nfl", name: "NFL", group: .us, symbol: "football.fill"),
        .init(id: "basketball/nba", name: "NBA", group: .us, symbol: "basketball.fill"),
        .init(id: "baseball/mlb", name: "MLB", group: .us, symbol: "baseball.fill"),
        .init(id: "hockey/nhl", name: "NHL", group: .us, symbol: "hockey.puck.fill"),
        .init(id: "basketball/wnba", name: "WNBA", group: .us, symbol: "basketball.fill"),
        .init(id: "football/college-football", name: "College football", group: .college, symbol: "football.fill",
              query: ["groups": "80"]),
        .init(id: "basketball/mens-college-basketball", name: "Men's college basketball", group: .college,
              symbol: "basketball.fill", query: ["groups": "50"]),
        .init(id: "soccer/eng.1", name: "Premier League", group: .soccer, symbol: "soccerball"),
        .init(id: "soccer/esp.1", name: "La Liga", group: .soccer, symbol: "soccerball"),
        .init(id: "soccer/ger.1", name: "Bundesliga", group: .soccer, symbol: "soccerball"),
        .init(id: "soccer/ita.1", name: "Serie A", group: .soccer, symbol: "soccerball"),
        .init(id: "soccer/fra.1", name: "Ligue 1", group: .soccer, symbol: "soccerball"),
        .init(id: "soccer/usa.1", name: "MLS", group: .soccer, symbol: "soccerball"),
        .init(id: "soccer/uefa.champions", name: "Champions League", group: .soccer, symbol: "soccerball"),
        .init(id: "racing/f1", name: "Formula 1", group: .motorsport, symbol: "flag.checkered", wholeLeague: true),
        .init(id: "cricket/8048", name: "Indian Premier League", group: .cricket, symbol: "figure.cricket", wholeLeague: true),
        .init(id: "cricket/8044", name: "Big Bash League", group: .cricket, symbol: "figure.cricket", wholeLeague: true),
        .init(id: "cricket/8604", name: "Men's T20 World Cup", group: .cricket, symbol: "figure.cricket", wholeLeague: true),
        .init(id: "cricket/8039", name: "Cricket World Cup", group: .cricket, symbol: "figure.cricket", wholeLeague: true),
    ]

    static func find(_ id: String) -> SportsLeague? { all.first { $0.id == id } }

    static let host = "site.api.espn.com"

    /// `…/scoreboard`, for one day (`yyyyMMdd`) or, with no date, ESPN's current day (which includes games in progress).
    func scoreboardURL(date: String? = nil) -> URL? {
        var items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "limit", value: "300"))
        if let date { items.append(URLQueryItem(name: "dates", value: date)) }
        return url("scoreboard", items)
    }

    func teamsURL() -> URL? { url("teams", [URLQueryItem(name: "limit", value: "500")]) }

    private func url(_ endpoint: String, _ items: [URLQueryItem]) -> URL? {
        var c = URLComponents()
        c.scheme = "https"
        c.host = Self.host
        c.path = "/apis/site/v2/sports/\(id)/\(endpoint)"
        c.queryItems = items
        return c.url
    }
}

/// A team (or, with `teamID == "*"`, a whole league) the user follows.
struct FollowedTeam: Codable, Hashable, Identifiable {
    var leagueID: String
    var teamID: String
    var name: String
    var abbreviation: String

    var id: String { leagueID + ":" + teamID }
    static let wholeLeagueID = "*"
    var isWholeLeague: Bool { teamID == Self.wholeLeagueID }
}

// MARK: - Games

struct SportsGame: Identifiable, Equatable {
    enum State: String { case upcoming, live, final }
    /// A match between two sides, or a session of a race weekend (practice, qualifying, race).
    enum Kind { case match, session }
    /// How a match is written on one line.
    enum Style { case standard, soccer, cricket }

    struct Side: Equatable {
        var teamID: String
        var abbreviation: String
        var name: String
        var score: String

        /// The first part of the score ("159 (19/20 ov)" → "159"), for the one-line live activity.
        var shortScore: String { String(score.prefix { $0 != " " }) }
        var label: String { abbreviation.isEmpty ? String(name.prefix(5)) : abbreviation }
    }

    var id: String
    var leagueID: String
    var kind: Kind = .match
    var style: Style = .standard
    var state: State
    var start: Date
    var away = Side(teamID: "", abbreviation: "", name: "", score: "")
    var home = Side(teamID: "", abbreviation: "", name: "", score: "")
    /// Live: "2nd 12:41". Final: "Final". Sessions: the session's progress.
    var detail: String = ""
    /// Sessions: "Abu Dhabi GP · Race".
    var title: String = ""

    /// Soccer lists the home side first; US sports and cricket list the visitors first.
    var first: Side { style == .soccer ? home : away }
    var second: Side { style == .soccer ? away : home }

    func involves(_ teamIDs: Set<String>) -> Bool {
        kind == .match && (teamIDs.contains(away.teamID) || teamIDs.contains(home.teamID))
    }

    /// Before it starts: "BOS at NYR" (soccer and cricket: "ARS v CHE").
    var matchup: String {
        if kind == .session { return title }
        if style == .standard { return "\(away.label) at \(home.label)" }
        return "\(first.label) v \(second.label)"
    }

    /// "BOS 3 – 2 NYR" (no clock).
    var scoreLine: String {
        if kind == .session { return title }
        let (a, b) = (first, second)
        if style == .cricket { return "\(a.label) \(a.shortScore) v \(b.label) \(b.shortScore)" }
        return "\(a.label) \(a.shortScore) – \(b.shortScore) \(b.label)"
    }

    /// "3–2": only the score, for the smallest notch. nil for a session, a score that isn't written yet, and anything too long
    /// to read at that size (cricket's "159/4 v 148/9").
    var compactScore: String? {
        guard kind == .match, style != .cricket else { return nil }
        let (a, b) = (first.shortScore, second.shortScore)
        guard !a.isEmpty, !b.isEmpty, a.count <= 3, b.count <= 3,
              !(a + b).unicodeScalars.contains(where: { !(CharacterSet.alphanumerics).contains($0) }) else { return nil }
        return "\(a)–\(b)"
    }

    /// The live activity: "BOS 3 – 2 NYR · 2nd 12:41". One line, never long.
    var liveLine: String {
        // A session's detail is "Lap 23/58 · L. Norris leads": the line keeps only the progress.
        let shown = kind == .session ? (detail.components(separatedBy: " · ").first ?? "") : detail
        let text = shown.isEmpty ? scoreLine : "\(scoreLine) · \(shown)"
        return SportsText.clean(text, max: SportsText.lineLimit)
    }

    /// A game that says "live" long after it began is a leftover; it's never polled.
    func isStale(now: Date) -> Bool { state == .live && now.timeIntervalSince(start) > SportsPlan.maxLiveAge }
}

// MARK: - Text from ESPN (untrusted)

enum SportsText {
    static let lineLimit = 46
    static let nameLimit = 28

    /// Display-safe text: no control, formatting (e.g. right-to-left override) or line-break characters, spaces
    /// collapsed, cut to `max` characters.
    static func clean(_ s: String, max: Int) -> String {
        var out = ""
        var lastWasSpace = true
        for scalar in s.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned, .surrogate:
                continue
            case .spaceSeparator:
                if !lastWasSpace { out.unicodeScalars.append(" ") }
                lastWasSpace = true
            default:
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            }
        }
        while out.hasSuffix(" ") { out.removeLast() }
        guard out.count > max else { return out }
        return String(out.prefix(Swift.max(0, max - 1))) + "…"
    }

    /// ESPN's "5:23 - 2nd Quarter" → "2nd 5:23"; "Top 7th" and "67'" stay as they are.
    static func liveDetail(_ raw: String) -> String {
        var text = clean(raw, max: 40)
        for word in [" Quarter", " Period", " Half"] { text = text.replacingOccurrences(of: word, with: "") }
        let parts = text.components(separatedBy: " - ")
        if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty { text = "\(parts[1]) \(parts[0])" }
        return clean(text, max: 18)
    }
}

// MARK: - ESPN JSON

enum SportsParser {
    // Everything here is tolerant: a missing or oddly typed field drops that game (or leaves the field blank),
    // and a payload that isn't a scoreboard at all returns nil.

    /// Every game in a scoreboard response, or nil if the data isn't a scoreboard.
    static func games(from data: Data, league: SportsLeague) -> [SportsGame]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let events = root["events"] as? [Any] else { return nil }
        var games: [SportsGame] = []
        for event in events.prefix(400).compactMap({ $0 as? [String: Any] }) {
            games += self.games(in: event, league: league)
        }
        return games
    }

    private static func games(in event: [String: Any], league: SportsLeague) -> [SportsGame] {
        let competitions = objects(event["competitions"])
        var out: [SportsGame] = []
        for competition in competitions.prefix(12) {
            let competitors = objects(competition["competitors"])
            let status = (competition["status"] as? [String: Any]) ?? (event["status"] as? [String: Any]) ?? [:]
            guard let eventID = string(competition["id"]) ?? string(event["id"]),
                  let start = date(competition["startDate"]) ?? date(competition["date"]) ?? date(event["date"]) else { continue }
            let id = "\(league.id):\(SportsText.clean(eventID, max: 30))"
            let state = state(of: status)
            let teamSides = competitors.compactMap(side)
            if competitors.count >= 2, teamSides.count == competitors.count {
                // Two distinct sides, even if ESPN's home/away markers are missing or conflict.
                let homeIndex = teamSides.firstIndex { $0.home } ?? 1
                let home = teamSides[homeIndex].side
                let away = teamSides[homeIndex == 0 ? 1 : 0].side
                var game = SportsGame(id: id, leagueID: league.id, state: state, start: start, away: away, home: home)
                game.style = league.group == .soccer ? .soccer : (league.group == .cricket ? .cricket : .standard)
                game.detail = detail(of: status, state: state, cricket: league.group == .cricket)
                out.append(game)
            } else if competitors.contains(where: { $0["athlete"] != nil }) {
                // Racing: one entry per session of the weekend.
                var game = SportsGame(id: id, leagueID: league.id, kind: .session, state: state, start: start)
                let weekend = SportsText.clean(string(event["shortName"]) ?? string(event["name"]) ?? league.name, max: 24)
                let session = sessionName(competition)
                game.title = SportsText.clean(session.isEmpty ? weekend : "\(weekend) · \(session)", max: SportsText.nameLimit + 14)
                let leader = competitors.first { number($0["order"]) == 1 }.flatMap { ($0["athlete"] as? [String: Any]) }
                    .flatMap { string($0["shortName"]) ?? string($0["displayName"]) }
                let progress = detail(of: status, state: state, cricket: false)
                game.detail = state == .upcoming ? "" : [progress, state == .live ? leader.map { "\(SportsText.clean($0, max: 18)) leads" } : nil]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                out.append(game)
            }
        }
        return out
    }

    private static func side(_ c: [String: Any]) -> (side: SportsGame.Side, home: Bool)? {
        guard let team = c["team"] as? [String: Any], let id = string(team["id"]) ?? string(c["id"]) else { return nil }
        let name = string(team["shortDisplayName"]) ?? string(team["displayName"]) ?? string(team["name"]) ?? ""
        let side = SportsGame.Side(
            teamID: SportsText.clean(id, max: 30),
            abbreviation: SportsText.clean(string(team["abbreviation"]) ?? "", max: 6),
            name: SportsText.clean(name, max: SportsText.nameLimit),
            score: SportsText.clean(string(c["score"]) ?? "", max: 26))
        return (side, string(c["homeAway"]) == "home")
    }

    private static func state(of status: [String: Any]) -> SportsGame.State {
        let type = (status["type"] as? [String: Any]) ?? [:]
        let name = (string(type["name"]) ?? "").uppercased()
        // Called-off games say "post" but never finished: show them as over, never as something to wait for.
        if name.contains("POSTPONED") || name.contains("CANCEL") || name.contains("FORFEIT") { return .final }
        switch string(type["state"]) {
        case "in": return .live
        case "post": return .final
        case "pre": return .upcoming
        default: return (type["completed"] as? Bool) == true ? .final : .upcoming
        }
    }

    private static func detail(of status: [String: Any], state: SportsGame.State, cricket: Bool) -> String {
        let type = (status["type"] as? [String: Any]) ?? [:]
        switch state {
        case .upcoming: return ""
        case .live:
            if cricket { return SportsText.clean(string(status["summary"]) ?? string(type["shortDetail"]) ?? "", max: 24) }
            return SportsText.liveDetail(string(type["shortDetail"]) ?? string(type["detail"]) ?? string(type["description"]) ?? "")
        case .final:
            if cricket { return SportsText.clean(string(status["summary"]) ?? "Final", max: 30) }
            return SportsText.clean(string(type["shortDetail"]) ?? string(type["description"]) ?? "Final", max: 18)
        }
    }

    private static func sessionName(_ competition: [String: Any]) -> String {
        let type = (competition["type"] as? [String: Any]) ?? [:]
        let abbreviation = (string(type["abbreviation"]) ?? "").uppercased()
        switch abbreviation {
        case "FP1": return "Practice 1"
        case "FP2": return "Practice 2"
        case "FP3": return "Practice 3"
        case "Q", "QUAL": return "Qualifying"
        case "SQ", "SS": return "Sprint qualifying"
        case "SPR", "SR": return "Sprint"
        case "R", "RACE": return "Race"
        default: return SportsText.clean(string(type["text"]) ?? abbreviation, max: 18)
        }
    }

    /// The teams of a league from ESPN's team list.
    static func teams(from data: Data, league: SportsLeague) -> [FollowedTeam]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sports = root["sports"] as? [[String: Any]],
              let leagues = sports.first?["leagues"] as? [[String: Any]],
              let rawTeams = leagues.first?["teams"] as? [Any] else { return nil }
        let teams = rawTeams.compactMap { $0 as? [String: Any] }
        let list: [FollowedTeam] = teams.prefix(1000).compactMap { entry in
            guard let team = entry["team"] as? [String: Any], let id = string(team["id"]),
                  let name = string(team["displayName"]) ?? string(team["name"]) else { return nil }
            return FollowedTeam(leagueID: league.id, teamID: SportsText.clean(id, max: 30),
                                name: SportsText.clean(name, max: SportsText.nameLimit + 8),
                                abbreviation: SportsText.clean(string(team["abbreviation"]) ?? "", max: 6))
        }
        return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Loose JSON helpers

    /// The objects in a JSON array, skipping anything else in it.
    private static func objects(_ any: Any?) -> [[String: Any]] {
        ((any as? [Any]) ?? []).compactMap { $0 as? [String: Any] }
    }

    private static func string(_ any: Any?) -> String? {
        if let s = any as? String { return s.isEmpty ? nil : s }
        if let n = any as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            return n.doubleValue == n.doubleValue.rounded() ? String(n.intValue) : String(n.doubleValue)
        }
        return nil
    }

    private static func number(_ any: Any?) -> Int? {
        if let n = any as? NSNumber { return n.intValue }
        return (any as? String).flatMap { Int($0) }
    }

    /// ESPN writes "2026-12-08T00:00Z" (no seconds); also accept full ISO 8601.
    static func date(_ any: Any?) -> Date? {
        guard let s = any as? String, s.count <= 40 else { return nil }
        for formatter in dateFormatters { if let d = formatter.date(from: s) { return d } }
        return nil
    }

    private static let dateFormatters: [DateFormatter] = ["yyyy-MM-dd'T'HH:mmXXXXX", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"].map {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = $0
        return f
    }
}

// MARK: - Which games, and when to ask again

enum SportsPlan: Equatable {
    /// Nothing followed: no timers, no network.
    case idle
    /// Ask for the current scoreboard of these leagues only (a followed game is live or about to start).
    case poll(after: TimeInterval, leagues: Set<String>)
    /// Ask for the schedule (yesterday, today and tomorrow) of every followed league.
    case refreshAll(after: TimeInterval)

    static let pollInterval: TimeInterval = 45
    static let scheduleInterval: TimeInterval = 4 * 3600
    static let retryInterval: TimeInterval = 300
    /// How long after its start time we keep checking a game that hasn't started yet (a delay).
    static let startGrace: TimeInterval = 3 * 3600
    static let maxLiveAge: TimeInterval = 14 * 3600
    static let staleAfter: TimeInterval = 30 * 60

    /// What to do next, given the followed games we know about. With no live game it sleeps until the next start
    /// time (or the next schedule refresh, whichever is first); it polls only while a followed game is live.
    static func plan(games: [SportsGame], hasFollowed: Bool, now: Date, lastRefresh: Date?, lastAttemptFailed: Bool = false,
                     efficient: Bool = false) -> SportsPlan {
        guard hasFollowed else { return .idle }
        guard let lastRefresh else { return .refreshAll(after: lastAttemptFailed ? retryInterval : 0) }
        if lastAttemptFailed { return .refreshAll(after: retryInterval) }
        let poll = efficient ? pollInterval * 2 : pollInterval

        var leagues = Set<String>()
        var delay: TimeInterval?

        let live = games.filter { $0.state == .live && !$0.isStale(now: now) }
        if !live.isEmpty { leagues.formUnion(live.map(\.leagueID)); delay = poll }

        // Should have started by now but hasn't: look again soon, for a while.
        let late = games.filter { $0.state == .upcoming && $0.start <= now && now.timeIntervalSince($0.start) < startGrace }
        if !late.isEmpty { leagues.formUnion(late.map(\.leagueID)); delay = min(delay ?? 60, 60) }

        // The next start time: wake for it (even while another game is live) and include its league.
        if let next = games.filter({ $0.state == .upcoming && $0.start > now }).map(\.start).min() {
            let startIn = next.timeIntervalSince(now) + 5
            if delay == nil || startIn < delay! {
                delay = startIn
                leagues.formUnion(games.filter { $0.state == .upcoming && abs($0.start.timeIntervalSince(next)) < 120 }.map(\.leagueID))
            }
        }

        // The schedule is refreshed on time even during a long run of live games.
        let refreshIn = max(0, lastRefresh.addingTimeInterval(scheduleInterval).timeIntervalSince(now))
        guard let delay, delay < refreshIn else { return .refreshAll(after: refreshIn) }
        return .poll(after: delay, leagues: leagues)
    }

    /// Games for the Sports tab: live ones, today's, and recently finished ones.
    static func isToday(_ game: SportsGame, now: Date, calendar: Calendar = .current) -> Bool {
        if game.state == .live { return !game.isStale(now: now) }
        if calendar.isDate(game.start, inSameDayAs: now) { return true }
        return game.state == .final && game.start <= now && now.timeIntervalSince(game.start) < 12 * 3600
    }

    /// Whether the Sports tab should offer "Try Again" instead of "No games today": today's schedule is unknown when a
    /// day failed to load (or nothing loaded at all) and no game from today is known. Games from other days don't count.
    static func scheduleUnknown(todaysGames: [SportsGame], anyDayFailed: Bool) -> Bool {
        anyDayFailed && todaysGames.isEmpty
    }

    /// Live first, then what's coming up (soonest first), then what's over (latest first).
    static func ordered(_ games: [SportsGame]) -> [SportsGame] {
        func rank(_ s: SportsGame.State) -> Int { s == .live ? 0 : (s == .upcoming ? 1 : 2) }
        return games.sorted { a, b in
            if rank(a.state) != rank(b.state) { return rank(a.state) < rank(b.state) }
            if a.state == .final { return a.start > b.start }
            return a.start == b.start ? a.id < b.id : a.start < b.start
        }
    }

    /// The pop-up for this refresh: the first followed team that scored since `old`, unless that same score in that
    /// game was already announced (a feed that corrects a score and puts it back, or a game that drops out of the
    /// results and returns, would otherwise announce the same goal again). At most one per call. `deliver` shows the
    /// pop-up and says whether it did; the score only counts as announced if it did (the pop-up can be refused, say
    /// while the Sports tab is open), so it can still announce later.
    static func nextScoreToast(old: [String: SportsGame], new: [String: SportsGame], followed: [String: Set<String>],
                               gate: inout RepeatGate, now: Date = Date(), deliver: (String) -> Bool = { _ in true }) -> String? {
        for (id, game) in new {
            guard let before = old[id], let text = scoreToast(old: before, new: game, followed: followed[game.leagueID] ?? []) else { continue }
            let key = "\(id)|\(text)"
            if gate.isQuiet(key, now: now) { continue }
            guard deliver(text) else { return nil }
            gate.record(key, now: now)
            return text
        }
        return nil
    }

    /// The short pop-up when a followed team scores ("BOS scores · BOS 3 – 2 NYR"), if `new` has a goal or point `old`
    /// didn't. Only for sports with whole-number scores.
    static func scoreToast(old: SportsGame, new: SportsGame, followed: Set<String>) -> String? {
        guard new.kind == .match, new.state == .live, old.state != .final else { return nil }
        for (before, after) in [(old.away, new.away), (old.home, new.home)] where followed.contains(after.teamID) {
            let was = Int(before.score) ?? 0
            if let now = Int(after.score), now > was {
                return SportsText.clean("\(after.label) scores · \(new.scoreLine)", max: 45)
            }
        }
        return nil
    }
}
