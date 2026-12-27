import SwiftUI

// MARK: - Sports tab

/// Today's games for the teams you follow: live, coming up (in your time zone) and finished.
struct SportsTab: View {
    @ObservedObject var sports: SportsService
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        if sports.followed.isEmpty {
            EmptyTabMessage(symbol: NotchTab.sports.symbol, title: "Follow your teams",
                            subtitle: "Pick teams in Settings → Features → Sports and their live scores show up here and in the notch.",
                            button: "Choose teams") { vm.openSportsPicker() }
        } else {
            let today = sports.todaysGames()
            if !today.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Today").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        PillButton(title: "Teams") { vm.openSportsPicker() }
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: Self.columns(vm.minimal.size == .small, spacing: 8), spacing: 8) {
                            ForEach(today) { SportsCard(game: $0, symbol: sports.league(of: $0)?.symbol ?? NotchTab.sports.symbol) }
                        }
                    }
                }
            } else if sports.status == .unavailable {
                EmptyTabMessage(symbol: "wifi.slash", title: "Scores aren't available right now",
                                subtitle: "Notchy will try again in a few minutes.", button: "Try again") { sports.retry() }
            } else if sports.status == .loading {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking the schedule…").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyTabMessage(symbol: NotchTab.sports.symbol, title: "No games today", subtitle: nextText,
                                button: "Teams") { vm.openSportsPicker() }
            }
        }
    }

    private var nextText: String? {
        guard let next = sports.nextGame() else { return "Your teams don't play in the next few days." }
        let when = next.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return "Next: \(next.matchup) · \(when)"
    }
}

/// One game: the two sides and their scores, and where it stands.
struct SportsCard: View {
    let game: SportsGame
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 18)
            if game.kind == .session {
                Text(game.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 4)
            } else {
                VStack(spacing: 3) {
                    sideRow(game.first)
                    sideRow(game.second)
                }
            }
            status.frame(width: 62, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(game.state == .live ? 0.09 : 0.05)))
    }

    private func sideRow(_ side: SportsGame.Side) -> some View {
        let dim = game.state == .final && isLoser(side)
        return HStack(spacing: 6) {
            Text(side.name.isEmpty ? side.abbreviation : side.name).lineLimit(1)
            Spacer(minLength: 4)
            if game.state != .upcoming { Text(side.shortScore).monospacedDigit() }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white.opacity(dim ? 0.5 : 0.92))
    }

    private func isLoser(_ side: SportsGame.Side) -> Bool {
        guard let mine = Int(side.shortScore), let a = Int(game.away.shortScore), let h = Int(game.home.shortScore) else { return false }
        return mine < max(a, h)
    }

    @ViewBuilder private var status: some View {
        switch game.state {
        case .live:
            VStack(alignment: .trailing, spacing: 2) {
                Circle().fill(NotchTab.sports.tint).frame(width: 6, height: 6)
                Text(game.detail.isEmpty ? "Live" : game.detail)
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(NotchTab.sports.tint)
                    .lineLimit(2).multilineTextAlignment(.trailing)
            }
        case .upcoming:
            Text(game.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
        case .final:
            Text(game.detail.isEmpty ? "Final" : game.detail)
                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.5)).lineLimit(2).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Settings

/// Settings → Features → Sports: which teams, and whether a goal pops up.
struct SportsSettingsSection: View {
    @ObservedObject var sports: SportsService
    @EnvironmentObject var vm: NotchViewModel
    @State private var showPicker = false

    var body: some View {
        Section("Sports") {
            LabeledContent("Following") {
                Text(summary).foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.trailing)
            }
            Button("Choose teams…") { showPicker = true }
            Toggle("Pop up when a team I follow scores", isOn: Binding(get: { sports.toastsEnabled }, set: { sports.setToastsEnabled($0) }))
            Text("Scores come from ESPN, with no account. Notchy only asks for them when a team you follow is about to play or is playing.")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showPicker) { SportsPicker(sports: sports, done: { showPicker = false }) }
        .onAppear { openIfRequested() }
        .onChange(of: sports.pickerRequested) { _, _ in openIfRequested() }
    }

    private func openIfRequested() {
        guard sports.pickerRequested else { return }
        sports.pickerRequested = false
        showPicker = true
    }

    private var summary: String {
        sports.followed.isEmpty ? "No teams yet" : sports.followed.map(\.name).joined(separator: ", ")
    }
}

/// Pick a league, then follow its teams.
struct SportsPicker: View {
    @ObservedObject var sports: SportsService
    @EnvironmentObject var vm: NotchViewModel
    let done: () -> Void
    @State private var leagueID = SportsLeague.all[1].id
    @State private var teams: [FollowedTeam] = []
    @State private var loading = false
    @State private var failed = false
    @State private var query = ""
    @State private var loadToken = 0

    private var league: SportsLeague { SportsLeague.find(leagueID) ?? SportsLeague.all[0] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Choose teams").font(.title3.weight(.semibold))
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
            Picker("League", selection: $leagueID) {
                ForEach(SportsLeague.Group.allCases, id: \.self) { group in
                    Section(group.rawValue) {
                        ForEach(SportsLeague.all.filter { $0.group == group }) { Text($0.name).tag($0.id) }
                    }
                }
            }
            if !league.wholeLeague { TextField("Search teams", text: $query).textFieldStyle(.roundedBorder) }
            list
            Text(footer).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 440, height: 500)
        .onAppear(perform: load)
        .onChange(of: leagueID) { _, _ in query = ""; load() }
    }

    @ViewBuilder private var list: some View {
        if loading {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if failed {
            VStack(spacing: 8) {
                Text("Teams aren't available right now").foregroundStyle(.secondary)
                Button("Try again", action: load)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let shown = query.isEmpty ? teams : teams.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.abbreviation.localizedCaseInsensitiveContains(query) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { team in
                        row(team)
                        Divider()
                    }
                    if shown.isEmpty { Text("No teams match").foregroundStyle(.secondary).padding(.top, 20) }
                }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        }
    }

    private func row(_ team: FollowedTeam) -> some View {
        let following = sports.isFollowing(team)
        return Button {
            if following { sports.unfollow(team) } else {
                sports.follow(team)
                if !vm.isTabEnabled(.sports) { vm.setTab(.sports, enabled: true) } // so scores show up right away
            }
        } label: {
            HStack {
                Text(team.isWholeLeague ? "Follow every \(league.wholeLeague && league.group == .motorsport ? "race" : "match") in \(team.name)" : team.name)
                if !team.abbreviation.isEmpty && !team.isWholeLeague { Text(team.abbreviation).foregroundStyle(.secondary) }
                Spacer()
                Image(systemName: following ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(following ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footer: String {
        let n = sports.followed.count
        let base = n == 0 ? "Tap a team to follow it." : "Following \(n) \(n == 1 ? "team" : "teams"). Tap one again to stop."
        return sports.followed.count >= SportsService.maxFollowed ? "You can follow up to \(SportsService.maxFollowed)." : base
    }

    private func load() {
        let current = league
        loading = true
        failed = false
        loadToken += 1
        let token = loadToken // only the latest request may answer (switching leagues back and forth starts several)
        sports.loadTeams(for: current) { result in
            guard token == loadToken, current.id == leagueID else { return }
            loading = false
            if let result { teams = result } else { teams = []; failed = true }
        }
    }
}
