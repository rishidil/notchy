import Combine
import Foundation

/// Scores come from ESPN and nowhere else: a redirect to any other host is refused.
private final class ESPNOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme == "https" && request.url?.host == SportsLeague.host ? request : nil)
    }
}

/// Live scores for the teams the user follows, from ESPN's free public scoreboard (no account or key). Nothing is
/// requested until a team is followed, and after that only when it matters (see `SportsPlan`): the schedule every few
/// hours and on wake, one timer for the next start time, and a check every ~45 s only while a followed game is live.
/// Everything pauses while the display sleeps. Requests and parsing run off the main thread.
///
/// `@unchecked Sendable`: the background tasks never touch the service's state; they hop to the main thread to publish.
final class SportsService: ObservableObject, @unchecked Sendable {
    enum Status: Equatable { case idle, loading, ready, unavailable }

    /// Games for the teams followed (and nothing else), in no particular order.
    @Published private(set) var games: [SportsGame] = []
    @Published private(set) var followed: [FollowedTeam] = []
    @Published private(set) var status: Status = .idle
    @Published private(set) var toastsEnabled: Bool
    /// The Sports tab asked Settings to open the team picker.
    @Published var pickerRequested = false
    /// A followed team scored: the short pop-up text.
    /// Returns whether the pop-up was shown (a score only counts as announced when it was).
    var onScore: ((String) -> Bool)?

    private(set) var isRunning = false
    private(set) var lastRefresh: Date?
    private var lastPoll = Date.distantPast
    private var lastAttemptFailed = false
    /// The followed teams changed and no full schedule request has covered them yet.
    private var needsFull = false
    /// Live games already checked against the full schedule after the current scoreboard stopped listing them.
    private var reconciled = Set<String>()
    /// The follows the request in flight was made for.
    private var requestedFollows = Set<String>()
    private var wake: Timer?
    private var fetchTask: Task<Void, Never>?
    private var generation = 0
    private var inFlight = false
    private var queued: Scope?
    private var awakeSink: AnyCancellable?
    private var changeWork: DispatchWorkItem?
    private var teamCache: [String: [FollowedTeam]] = [:]

    private enum Scope: Equatable {
        case all
        case leagues(Set<String>)

        func merged(with other: Scope) -> Scope {
            switch (self, other) {
            case (.leagues(let a), .leagues(let b)): return .leagues(a.union(b))
            default: return .all
            }
        }
    }

    static let maxFollowed = 40
    private static let followedKey = "sportsFollowed"
    private static let toastsKey = "sportsToasts"
    /// The same score in the same game pops up once (30 minutes), however many times the feed repeats it.
    private var scoreGate = RepeatGate(cooldown: 30 * 60)

    /// No cookies, no cache, short timeouts: scores are public and fetched fresh.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 30
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: ESPNOnly(), delegateQueue: nil)
    }()
    private static let maxResponseBytes = 8_000_000

    init() {
        let d = UserDefaults.standard
        toastsEnabled = d.object(forKey: Self.toastsKey) as? Bool ?? true
        followed = Self.decodeFollowed(d.data(forKey: Self.followedKey))
    }

    // MARK: Lifecycle

    /// Starts when the Sports tab is on. With nobody followed this does nothing at all.
    /// Whether it follows games by itself (the schedule and live checks). Off (a Sports tile on Home with the Sports tab
    /// off): it loads once, then only while Home is open, so nothing runs while the island is closed.
    private(set) var polls = true

    func start(polls: Bool = true) {
        guard !isDemoMode else { return }
        guard !isRunning else { setPolls(polls); return }
        isRunning = true
        self.polls = polls
        // Sleep: stop everything. Wake: catch up once.
        awakeSink = Efficiency.shared.$isAwake.dropFirst().removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] awake in
            guard let self, self.isRunning else { return }
            if awake { self.didWake() } else { self.pause() }
        }
        guard Efficiency.shared.isAwake else { return }
        if !followed.isEmpty, games.isEmpty { status = .loading }
        if polls { reschedule() } else { refreshIfStale() }
    }

    /// Turns following games on (catching up first if the scores are old) or off. Only while started.
    func setPolls(_ on: Bool) {
        guard isRunning, on != polls else { return }
        polls = on
        if on {
            refreshIfStale()
            reschedule()
        } else {
            wake?.invalidate()
            wake = nil
        }
    }

    func stop() {
        isRunning = false
        polls = true
        awakeSink = nil
        pause()
        status = .idle
    }

    private func pause() {
        wake?.invalidate()
        wake = nil
        generation &+= 1
        fetchTask?.cancel()
        fetchTask = nil
        inFlight = false
        queued = nil
    }

    private func didWake() {
        guard !followed.isEmpty, polls else { return }
        // Something may have changed while the Mac slept: a quick look at live games, or the schedule if it's old.
        let now = Date()
        let stale = needsFull || (lastRefresh.map { now.timeIntervalSince($0) > SportsPlan.staleAfter } ?? true)
        let live = Set(games.filter { $0.state == .live && !$0.isStale(now: now) }.map(\.leagueID))
        if stale { run(.all) } else if !live.isEmpty { run(.leagues(live)) } else { reschedule() }
    }

    /// Opening the Sports tab: refresh if what's shown is old (and only then).
    func refreshIfStale() {
        guard isRunning, !followed.isEmpty, !inFlight else { return }
        let now = Date()
        if needsFull || (lastRefresh.map({ now.timeIntervalSince($0) > SportsPlan.staleAfter }) ?? true) {
            run(.all)
        } else if now.timeIntervalSince(lastPoll) > 30 {
            let live = Set(games.filter { $0.state == .live && !$0.isStale(now: now) }.map(\.leagueID))
            if !live.isEmpty { run(.leagues(live)) }
        }
    }

    func retry() {
        guard isRunning else { return }
        run(.all)
    }

    // MARK: Following

    var followedTeamIDs: [String: Set<String>] {
        var map: [String: Set<String>] = [:]
        for f in followed { map[f.leagueID, default: []].insert(f.teamID) }
        return map
    }

    func isFollowing(_ team: FollowedTeam) -> Bool { followed.contains { $0.id == team.id } }

    func follow(_ team: FollowedTeam) {
        guard !isFollowing(team), followed.count < Self.maxFollowed, SportsLeague.find(team.leagueID) != nil else { return }
        followed.append(team)
        followedDidChange()
    }

    func unfollow(_ team: FollowedTeam) {
        followed.removeAll { $0.id == team.id }
        followedDidChange()
    }

    func setToastsEnabled(_ on: Bool) {
        toastsEnabled = on
        if !isDemoMode { UserDefaults.standard.set(on, forKey: Self.toastsKey) }
    }

    private func followedDidChange() {
        if !isDemoMode { UserDefaults.standard.set(try? JSONEncoder().encode(followed), forKey: Self.followedKey) }
        let keep = followedTeamIDs
        let kept = games.filter { Self.isFollowed($0, in: keep) }
        if kept != games { games = kept }
        needsFull = !followed.isEmpty
        guard isRunning else { return }
        if followed.isEmpty {
            pause()
            lastRefresh = nil
            status = .idle
            return
        }
        if games.isEmpty { status = .loading }
        // Several taps in a row make one request.
        wake?.invalidate()
        changeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.run(.all) }
        changeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    static func decodeFollowed(_ data: Data?) -> [FollowedTeam] {
        guard let data, let list = try? JSONDecoder().decode([FollowedTeam].self, from: data) else { return [] }
        return Array(list.compactMap { t -> FollowedTeam? in
            guard let league = SportsLeague.find(t.leagueID), t.teamID == FollowedTeam.wholeLeagueID || !t.teamID.isEmpty else { return nil }
            return FollowedTeam(leagueID: league.id, teamID: SportsText.clean(t.teamID, max: 30),
                                name: SportsText.clean(t.name, max: SportsText.nameLimit + 8),
                                abbreviation: SportsText.clean(t.abbreviation, max: 6))
        }.prefix(maxFollowed))
    }

    static func isFollowed(_ game: SportsGame, in map: [String: Set<String>]) -> Bool {
        guard let ids = map[game.leagueID] else { return false }
        return ids.contains(FollowedTeam.wholeLeagueID) || game.involves(ids)
    }

    // MARK: What the notch shows

    /// The followed game on the live activity (the one that's been going longest) and how many others are live.
    var liveGame: (game: SportsGame, others: Int)? {
        let now = Date()
        let live = games.filter { $0.state == .live && !$0.isStale(now: now) }.sorted { $0.start < $1.start }
        return live.first.map { ($0, live.count - 1) }
    }

    /// Today's games for the Sports tab.
    func todaysGames(now: Date = Date()) -> [SportsGame] {
        SportsPlan.ordered(games.filter { SportsPlan.isToday($0, now: now) })
    }

    /// The next game that hasn't started (for "No games today").
    func nextGame(now: Date = Date()) -> SportsGame? {
        games.filter { $0.state == .upcoming && $0.start > now }.min { $0.start < $1.start }
    }

    func league(of game: SportsGame) -> SportsLeague? { SportsLeague.find(game.leagueID) }

    // MARK: Scheduling

    /// Whether a live poll that lost a game asks for the whole schedule next. Not while it isn't following games (a
    /// Sports tile with the tab off and Home closed): the read already made finishes, but it starts no new one.
    static func asksForScheduleAfterVanish(vanished: Bool, queued: Bool, polls: Bool) -> Bool { vanished && !queued && polls }

    private func reschedule() {
        wake?.invalidate()
        wake = nil
        guard isRunning, polls, !inFlight, Efficiency.shared.isAwake else { return }
        let now = Date()
        let plan = SportsPlan.plan(games: games, hasFollowed: !followed.isEmpty, now: now, lastRefresh: needsFull ? nil : lastRefresh,
                                   lastAttemptFailed: lastAttemptFailed, efficient: Efficiency.shared.isActive)
        switch plan {
        case .idle:
            break
        case .poll(let delay, let leagues):
            arm(after: delay) { [weak self] in self?.run(.leagues(leagues)) }
        case .refreshAll(let delay):
            if delay <= 0 { run(.all) } else { arm(after: delay) { [weak self] in self?.run(.all) } }
        }
    }

    /// One timer, one shot, re-armed after every result. Slack lets macOS merge the wake-up with others.
    private func arm(after delay: TimeInterval, _ action: @escaping () -> Void) {
        let t = Timer(timeInterval: max(1, delay), repeats: false) { _ in action() }
        t.tolerance = min(30, max(1, delay * 0.1))
        RunLoop.main.add(t, forMode: .common)
        wake = t
    }

    // MARK: Fetching

    private func run(_ scope: Scope) {
        guard isRunning, !followed.isEmpty, Efficiency.shared.isAwake else { return }
        if inFlight { queued = queued.map { $0.merged(with: scope) } ?? scope; return }
        wake?.invalidate()
        wake = nil
        inFlight = true
        let followedMap = followedTeamIDs
        requestedFollows = Set(followed.map(\.id))
        let leagues: [SportsLeague]
        switch scope {
        case .all: leagues = followedMap.keys.compactMap(SportsLeague.find).sorted { $0.id < $1.id }
        case .leagues(let ids): leagues = ids.intersection(followedMap.keys).compactMap(SportsLeague.find).sorted { $0.id < $1.id }
        }
        let dates = scope == .all ? Self.dateWindow() : [nil]
        generation &+= 1
        let mine = generation
        fetchTask = Task.detached(priority: .utility) { [weak self] in
            var fetched: [String: [SportsGame]] = [:]
            var incomplete = Set<String>() // some day of this league failed to load
            for league in leagues {
                var all: [SportsGame] = []
                var ok = false
                for date in dates {
                    if Task.isCancelled { return }
                    guard let url = league.scoreboardURL(date: date),
                          let data = await Self.download(url),
                          let parsed = SportsParser.games(from: data, league: league) else { incomplete.insert(league.id); continue }
                    ok = true
                    all += parsed
                }
                if ok { fetched[league.id] = all }
            }
            if Task.isCancelled { return }
            let result = fetched, missing = incomplete
            DispatchQueue.main.async {
                self?.finish(scope: scope, requested: leagues.map(\.id), fetched: result, incomplete: missing, generation: mine)
            }
        }
    }

    private static func download(_ url: URL) async -> Data? {
        guard url.scheme == "https", url.host == SportsLeague.host,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= maxResponseBytes else { return nil }
        return data
    }

    /// Local yesterday, today and tomorrow as ESPN's `yyyyMMdd`. (ESPN groups games by US time, so the day before
    /// catches this morning's games for people ahead of the US, and tomorrow catches tonight's for those behind.)
    static func dateWindow(now: Date = Date(), calendar: Calendar = .current) -> [String?] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian) // ESPN's dates are Gregorian, whatever the Mac's calendar is
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyyMMdd"
        return [-1, 0, 1].compactMap { calendar.date(byAdding: .day, value: $0, to: now) }.map { f.string(from: $0) }
    }

    private func finish(scope: Scope, requested: [String], fetched: [String: [SportsGame]], incomplete: Set<String>, generation mine: Int) {
        guard isRunning, mine == generation else { return }
        inFlight = false
        let now = Date()
        let map = followedTeamIDs
        lastPoll = now
        let nothingCame = fetched.isEmpty && !requested.isEmpty
        // A day that failed to load is asked for again soon (and its league keeps the games we already had).
        lastAttemptFailed = nothingCame || !incomplete.isEmpty
        if nothingCame {
            // Games from other days don't answer "what's on today": with none today, the tab offers Try Again.
            if SportsPlan.scheduleUnknown(todaysGames: todaysGames(now: now), anyDayFailed: true) { status = .unavailable }
        } else {
            if scope == .all {
                lastRefresh = now
                // Only a request made for today's follows covers them (a team followed meanwhile still needs its own).
                if incomplete.isEmpty, requestedFollows == Set(followed.map(\.id)) { needsFull = false }
            }
            // A game we had as live that the current scoreboard no longer lists (ESPN's day rolled over): ask for the
            // whole schedule once, so its real state is found and we don't keep polling a game that's over.
            // Each game gets this once: if the dated schedule still says it's live, it's left to the stale-age limit.
            let missing = scope == .all ? [] : games.filter { g in
                g.state == .live && !reconciled.contains(g.id) && fetched[g.leagueID].map { list in !list.contains { $0.id == g.id } } == true
            }
            // Not following (Home closed): left for the next poll after Home opens, which finds it missing again.
            if polls { reconciled.formUnion(missing.map(\.id)) }
            let vanished = !missing.isEmpty
            merge(fetched: fetched, replaceLeagues: scope == .all, keepOld: incomplete, followed: map)
            reconciled.formIntersection(games.filter { $0.state == .live }.map(\.id))
            // A schedule with no games because a day failed to load isn't "no games today".
            let newStatus: Status = SportsPlan.scheduleUnknown(todaysGames: todaysGames(now: now), anyDayFailed: !incomplete.isEmpty) ? .unavailable : .ready
            if status != newStatus { status = newStatus } // (no republish on an unchanged poll)
            if Self.asksForScheduleAfterVanish(vanished: vanished, queued: queued != nil, polls: polls) { queued = .all }
        }
        if let next = queued {
            queued = nil
            run(next)
        } else {
            reschedule()
        }
    }

    /// Folds new results into the games we know: a league that answered replaces its old games (a poll only updates
    /// the ones it returns), and a league that failed keeps what we had. Publishes only if something changed.
    private func merge(fetched: [String: [SportsGame]], replaceLeagues: Bool, keepOld: Set<String>, followed map: [String: Set<String>]) {
        var byID = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        let old = byID
        if replaceLeagues {
            for id in byID.keys {
                guard let league = byID[id]?.leagueID, fetched[league] != nil, !keepOld.contains(league) else { continue }
                byID[id] = nil
            }
        }
        for (_, list) in fetched {
            for game in list where Self.isFollowed(game, in: map) { byID[game.id] = game }
        }
        // Followed teams may have changed while we were asking.
        for (id, game) in byID where !Self.isFollowed(game, in: map) { byID[id] = nil }
        let ids = followedTeamIDs
        if toastsEnabled, let onScore { // one pop-up per refresh
            _ = SportsPlan.nextScoreToast(old: old, new: byID, followed: ids, gate: &scoreGate, deliver: onScore)
        }
        let merged = byID.values.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        let current = games.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        if merged != current { games = merged }
    }

    // MARK: Team lists (Settings)

    /// The teams of a league, for the picker in Settings. Loaded when asked for, once per league per launch.
    func loadTeams(for league: SportsLeague, completion: @escaping ([FollowedTeam]?) -> Void) {
        if league.wholeLeague {
            completion([FollowedTeam(leagueID: league.id, teamID: FollowedTeam.wholeLeagueID, name: league.name, abbreviation: "")])
            return
        }
        if let cached = teamCache[league.id] { completion(cached); return }
        guard let url = league.teamsURL() else { completion(nil); return }
        Task.detached(priority: .userInitiated) { [weak self] in
            let teams = await Self.download(url).flatMap { SportsParser.teams(from: $0, league: league) }
            DispatchQueue.main.async {
                if let teams, !teams.isEmpty { self?.teamCache[league.id] = teams }
                completion(teams?.isEmpty == false ? teams : nil)
            }
        }
    }

    // MARK: Demo

    func applyDemo(followed demoFollowed: [FollowedTeam], games demoGames: [SportsGame]) {
        followed = demoFollowed
        games = demoGames
        status = .ready
    }
}
