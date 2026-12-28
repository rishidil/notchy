import AppKit
import SwiftUI

/// Sample content for screenshots (launch with `--demo`). Nothing here is saved, and no personal data is shown.
enum DemoData {
    static func apply(to vm: NotchViewModel) {
        vm.demoEnableAllTabs()
        vm.music.applyDemo(title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow", duration: 214, position: 62,
                           artwork: artwork())
        let now = Date()
        vm.calendar.applyDemo(demoEvents(now: now))
        vm.weather.applyDemo()
        vm.todos.applyDemo()
        vm.lyrics.applyDemo()
        vm.bluetooth.applyDemo()
        vm.system.applyDemo()
        vm.screenTime.applyDemo()
        vm.shelf.applyDemo()
        vm.agents.applyDemo()
        applySports(to: vm, now: now)
        vm.notifications.applyDemo([
            NotificationItem(id: 1, bundleID: "sample.notchy.messages", title: "Sam", subtitle: "",
                             body: "Running 5 min late, grab us a table? 🙏", date: now.addingTimeInterval(-120)),
            NotificationItem(id: 2, bundleID: "sample.notchy.chat", title: "#design", subtitle: "",
                             body: "Maya: New mocks are up — take a look before review", date: now.addingTimeInterval(-900)),
            NotificationItem(id: 3, bundleID: "sample.notchy.calendar", title: "Design Review", subtitle: "",
                             body: "Starts in 25 minutes · Google Meet", date: now.addingTimeInterval(-1500)),
            NotificationItem(id: 4, bundleID: "sample.notchy.mail", title: "Alex Chen", subtitle: "Offsite plans",
                             body: "Here's the agenda for next week", date: now.addingTimeInterval(-3600)),
            NotificationItem(id: 5, bundleID: "sample.notchy.reminders", title: "Reminders", subtitle: "",
                             body: "Water the plants", date: now.addingTimeInterval(-7200)),
            NotificationItem(id: 6, bundleID: "sample.notchy.music", title: "New release", subtitle: "",
                             body: "Neon Coast just dropped Afterglow", date: now.addingTimeInterval(-10800)),
        ])
        vm.files.applyDemo(demoFiles())
        vm.assistant.applyDemo(files: demoFiles().filter { $0.pathExtension == "png" })
    }

    /// Sample events across about five weeks (so Day, Week and Month all have something to show). Today's first two
    /// are always still to come, and the ones after them fall on the same days of the week in other weeks.
    static func demoEvents(now: Date, calendar cal: Calendar = .current) -> [CalendarService.EventInfo] {
        let soon = cal.date(byAdding: .minute, value: 25, to: now)!
        let at: (Int, Int, Int) -> Date = { days, h, m in
            let day = cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: now))!
            return cal.date(bySettingHour: h, minute: m, second: 0, of: day)!
        }
        func event(_ id: String, _ title: String, _ start: Date, minutes: Int = 60, color: NSColor, location: String? = nil,
                   meeting: String? = nil, allDay: Bool = false) -> CalendarService.EventInfo {
            .init(id: id, title: title, start: start, end: allDay ? cal.date(byAdding: .day, value: 1, to: start)! : start.addingTimeInterval(Double(minutes) * 60),
                  isAllDay: allDay, color: color, location: location, meetingURL: meeting.flatMap(URL.init(string:)))
        }
        // (days from today, hour, minute, title, minutes, color, location, meeting link)
        let rows: [(Int, Int, Int, String, Int, NSColor, String?, String?)] = [
            (-2, 11, 0, "Dentist", 45, .systemTeal, "Mission St", nil),
            (-1, 9, 30, "Standup", 15, .systemBlue, nil, "https://meet.google.com/abc-defg-hij"),
            (-1, 15, 0, "Coffee with Priya", 45, .systemGreen, "Blue Bottle", nil),
            (1, 10, 0, "Sprint Planning", 60, .systemPurple, nil, "https://zoom.us/j/123456789"),
            (1, 18, 0, "Gym", 60, .systemOrange, nil, nil),
            (2, 9, 30, "Standup", 15, .systemBlue, nil, "https://meet.google.com/abc-defg-hij"),
            (2, 14, 0, "Roadmap review", 60, .systemPurple, "Room 4", nil),
            (3, 12, 0, "Lunch with Maya", 60, .systemGreen, "Souvla", nil),
            (3, 16, 30, "Design crit", 60, .systemBlue, nil, "https://meet.google.com/xyz-abcd-efg"),
            (4, 10, 0, "1:1 with Alex", 30, .systemBlue, nil, "https://zoom.us/j/987654321"),
            (4, 19, 0, "Dinner at Nopa", 90, .systemGreen, "Divisadero St", nil),
            (6, 11, 0, "Farmers market", 120, .systemOrange, nil, nil),
            (8, 10, 0, "Team offsite", 360, .systemPurple, "Fort Mason", nil),
            (9, 15, 0, "Quarterly review", 90, .systemBlue, nil, "https://zoom.us/j/555000111"),
            (11, 12, 30, "Lunch with Dad", 60, .systemGreen, nil, nil),
            (13, 9, 0, "Flight to NYC", 300, .systemTeal, "SFO", nil),
            (15, 10, 0, "Investor update", 60, .systemPurple, nil, "https://meet.google.com/inv-estr-upd"),
            (17, 18, 30, "Concert", 180, .systemPink, "The Fillmore", nil),
            (20, 14, 0, "Launch review", 60, .systemBlue, nil, "https://zoom.us/j/222333444"),
            (24, 11, 0, "Brunch with Sam", 90, .systemGreen, "Tartine", nil),
            (-6, 13, 0, "Planning", 60, .systemBlue, nil, nil),
            (-9, 10, 0, "Hiring sync", 45, .systemPurple, nil, nil),
            (-13, 18, 0, "Yoga", 60, .systemOrange, nil, nil),
        ]
        var events: [CalendarService.EventInfo] = [
            event("d-1", "Design Review", soon, minutes: 30, color: .systemBlue, location: "Google Meet", meeting: "https://meet.google.com/abc-defg-hij"),
            event("d-2", "Lunch with Sam", max(at(0, 12, 30), soon.addingTimeInterval(3600)), color: .systemGreen, location: "Tartine"),
            event("d-3", "Team dinner", max(at(0, 19, 0), soon.addingTimeInterval(7200)), minutes: 90, color: .systemOrange, location: "Nopa"),
            event("d-4", "Mom's birthday", at(5, 0, 0), color: .systemPink, allDay: true),
            event("d-5", "Company holiday", at(10, 0, 0), color: .systemTeal, allDay: true),
        ]
        for (i, r) in rows.enumerated() {
            events.append(event("d\(i + 10)", r.3, at(r.0, r.1, r.2), minutes: r.4, color: r.5, location: r.6, meeting: r.7))
        }
        return events.sorted { $0.start < $1.start }
    }

    static let messageItem = NotificationItem(id: 99, bundleID: "sample.notchy.messages", title: "Sam", subtitle: "",
                                              body: "Running 5 min late, grab us a table? 🙏")

    /// notchy://demo?state=… : puts the island into a specific state for a screenshot.
    static func showState(_ state: String, on vm: NotchViewModel, path: String? = nil) {
        guard isDemoMode else { return }
        MotionLog.state(state)
        apply(state: state, on: vm, path: path)
    }

    /// The demo states themselves. Only `showState` (demo mode) and the tests' sweep over every state call this.
    /// Returns whether the demo knows `state` (an unknown name does nothing), so a script's journey can be checked.
    @discardableResult
    static func apply(state: String, on vm: NotchViewModel, path: String? = nil) -> Bool {
        vm.dropPreview = false
        // After `weather-no-location`, every other state shows the sample forecast again.
        if !state.hasSuffix("weather-no-location"), vm.weather.status == .needsLocation { vm.weather.applyDemo() }
        // size-<large|medium|small>-<any other state>: the same demo state at that size (not saved). With `all-` in front,
        // every kind of live activity is on at that size, so pop-ups that are off by default can be shown too.
        if state.hasPrefix("size-") {
            let parts = state.dropFirst(5).split(separator: "-", maxSplits: 1).map(String.init)
            guard let size = parts.first.flatMap(NotchSize.init(rawValue:)) else { return false }
            var rest = parts.count > 1 ? parts[1] : ""
            let wantsAll = rest.hasPrefix("all-")
            if wantsAll { rest.removeFirst(4) }
            func configure() {
                var config = MinimalConfig()
                config.size = size
                if wantsAll {
                    // (Agents only for the agent states: turning them on adds the Agents tab, and agents outrank music and scores.)
                    // Scores only for the score state, for the same reason (a live game outranks music).
                    let agentState = rest.hasPrefix("agent") || rest.hasPrefix("approval")
                    let scoreState = rest.hasPrefix("sports")
                    for kind in NotchActivityKind.choices where (agentState || kind.requiredTab != .agents) && (scoreState || kind != .sports) {
                        config.set(kind, on: true, for: size, largeTabs: Set(vm.largeNotchTabs))
                    }
                }
                // A tab that's being shown is on at this size (To-Do, Notifications and Sports aren't there by default).
                if rest.hasPrefix("tab-"), let t = NotchTab(rawValue: String(rest.dropFirst(4))) {
                    config.setTab(t, on: true, for: size, largeTabs: Set(vm.largeNotchTabs))
                }
                if rest == "weather-no-location" { config.setTab(.weather, on: true, for: size, largeTabs: Set(vm.largeNotchTabs)) }
                if rest.hasPrefix("question") || rest == "approval" { config.setTab(.agents, on: true, for: size, largeTabs: Set(vm.largeNotchTabs)) }
                if rest.hasPrefix("calendar-") { config.setTab(.calendar, on: true, for: size, largeTabs: Set(vm.largeNotchTabs)) }
                vm.minimal = config
                vm.demoSetSize(size)
            }
            vm.timer.cancel(); vm.voice.cancel(); vm.assistant.demoStopStreaming(); vm.agents.demoClearWaiting()
            vm.dismissTransient(); vm.collapse()
            if rest != "idle" {
                vm.music.applyDemo(title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow", duration: 214, position: 62, artwork: artwork())
            }
            configure()
            // The state may change which tabs the sample data has on, so choose again with those.
            if !rest.isEmpty, !apply(state: rest, on: vm, path: path) { return false }
            if !rest.isEmpty { configure() }
            return true
        }
        switch state {
        // Switch the look in place (nothing saved), to check that an open island follows it.
        case "look-black": vm.setIslandLook(.black)
        case "look-glass": vm.setIslandLook(.glass)
        case "space-switch":
            // scripts/motion-check.sh: a desktop switch. Apple's island reads as sliding (a different size every time) for
            // a second, then steady again; Notchy must hold still throughout (`SpaceSwitchHold`).
            guard vm.hasDynamicIsland, let real = vm.demoRealReader else { break }
            var reading: CGFloat = 0
            let bottom = vm.notchSize.height - 3
            vm.demoReadIsland(from: {
                reading += 1
                return DynamicIsland.Measurement(width: 40 + 60 * reading.truncatingRemainder(dividingBy: 4), bottom: bottom)
            }, real: real, for: 1.0)
            vm.spaceDidChange()
        case "hud": vm.collapse(); vm.show(.hud(.volume), for: 60)
        case "brightness": vm.collapse(); vm.show(.hud(.brightness), for: 60)
        case "battery-low", "battery-critical":
            let low = state == "battery-low"
            vm.collapse()
            vm.showBatteryReminder(.init(severity: low ? .low : .critical, level: low ? 20 : 10, lowPowerModeOn: false))
        case "notification": vm.collapse(); vm.show(.notification(messageItem), for: 60)
        case "ai-off": vm.collapse(); vm.showAIOffNotice() // what holding the talk key says when the AI tab is off
        case "device":
            vm.collapse()
            if let d = vm.bluetooth.devices.first { vm.show(.device(d), for: 60) }
        case "music":
            // Hide agents so the music live activity shows (agents at work take priority). Playing, even after `idle`
            // paused it.
            vm.timer.cancel(); vm.dismissTransient(); vm.collapse()
            if !vm.music.isPlaying {
                vm.music.applyDemo(title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow", duration: 214, position: 62,
                                   artwork: artwork())
            }
            vm.setDemoTabs([.home, .claude, .calendar, .timer, .weather, .todo, .lyrics, .shelf, .bluetooth, .system, .screenTime, .notifications])
        case "agents-live", "agents-compact":
            // The full line under the notch (setting off), or the small dot beside it (Keep agents small, the default).
            vm.demoEnableAllTabs(); vm.timer.cancel(); vm.dismissTransient(); vm.collapse()
            vm.demoSetAgentsCompact(state == "agents-compact")
        case "agent-done":
            vm.collapse()
            vm.show(.toast(symbol: "checkmark.circle.fill", text: "Agent finished · Add rate limiting to /login", tint: .green), for: 60, tab: .agents)
        case "sports-live":
            // A followed game is live (agents and the AI hidden: they'd take priority).
            vm.timer.cancel(); vm.dismissTransient(); vm.collapse(); vm.assistant.demoStopStreaming()
            vm.setDemoTabs(sportsTabs.filter { $0 != .agents })
        case "tab-sports":
            vm.setDemoTabs(sportsTabs)
            vm.brief.dismiss()
            vm.dropPreview = false
            vm.dismissTransient()
            vm.selectTab(.sports)
            vm.expand()
        case "idle":
            vm.timer.cancel()
            vm.dismissTransient()
            vm.collapse()
            vm.setDemoTabs([.home, .calendar, .timer, .weather, .shelf])
            vm.music.applyDemo(title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow", duration: 214, position: 62,
                               artwork: nil, playing: false)
        case "filedrag":
            // Simulates the pointer sampler seeing a file dragged over the island.
            vm.fileDragMoved(to: CGPoint(x: 60, y: 60))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if let f = vm.dropTileFrames[.shelf] { vm.fileDragMoved(to: CGPoint(x: f.midX, y: f.midY)) }
            }
        case "filedrop":
            let p = vm.dropTileFrames[.shelf].map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 60, y: 60)
            vm.fileDragReleased(at: p)
        // Apple's volume indicator, simulated: Apple's island grows, holds and shrinks back while Notchy hands over
        // (see `NotchViewModel.demoAppleHUD`). Use after an open tab or a live activity.
        case "apple-hud": vm.demoAppleHUD()
        // `scripts/motion-check.sh --events`: what macOS and Apple's island do on their own. The volume key (with
        // Accessibility, the key arrives before the volume changes); the charger plugged in or out, through the same
        // path an IOKit reading takes, while Apple's island shows its charging pill (wider, not taller) on Macs that
        // have one.
        case "apple-hud-key": vm.demoAppleHUD(key: true)
        case "power-plug", "power-unplug":
            vm.demoScriptAppleIsland(widen: 110, lower: 0, hold: 1.5)
            vm.battery.demoPowerSource(onAC: state == "power-plug")
        case "hud-open":
            vm.selectTab(.lyrics)
            vm.expand()
            vm.show(.hud(.volume), for: 60)
        case "drop": vm.demoDrop(hover: .airDrop)
        case "drop-claude": vm.demoDrop(hover: .askClaude)
        case "snap":
            NotificationCenter.default.post(name: .notchySnapshot, object: path)
        case "claude":
            vm.assistant.applyDemo(files: demoFiles().filter { $0.pathExtension == "png" })
            vm.dropPreview = false
            vm.selectTab(.claude)
            vm.expand()
        case "home":
            vm.demoSetHomeLayouts(.single(nil)) // one layout, the standard tiles (`home-custom` shows a custom one)
            vm.dropPreview = false
            vm.selectTab(.home)
            vm.expand()
        case "home-custom":
            // Home from a saved layout (`HomeLayout.demoSample`): tiles of every size on the grid, no brief. Not saved.
            // Three sample layouts with "Work" in use, so the Edit row shows the layout menu.
            var layouts = HomeLayoutSet.demoSample
            layouts.activate("demo-work")
            vm.demoSetHomeLayouts(layouts)
            vm.brief.dismiss()
            vm.dropPreview = false
            vm.dismissTransient()
            vm.tab = .home
            vm.expand()
        case let s where s.hasPrefix("home-gallery-"):
            // Every tile at every size, a page at a time (`HomeLayout.demoGallery`), sample data only. Not saved.
            let pages = HomeLayout.demoGallery(width: vm.largeHomeGridWidth)
            guard let n = Int(s.dropFirst("home-gallery-".count)), pages.indices.contains(n) else { return false }
            vm.demoSetHomeLayout(pages[n])
            vm.brief.dismiss()
            vm.dropPreview = false
            vm.dismissTransient()
            vm.tab = .home
            vm.expand()
        case "settings-home", "settings-home-editing":
            // Settings → Home, the Home builder (with sample edits and a tile selected in `-editing`). Sample data only;
            // the builder never saves in the demo. Snapshots render it offscreen; `--show` opens the real window.
            let editing = state == "settings-home-editing"
            vm.collapse()
            if rendersHidden {
                MainActor.assumeIsolated { SettingsSnapshot.prepare(vm: vm, page: .home, homeDemoEditing: editing) }
            } else if !vm.isolatedForTests {
                SettingsWindowController.shared.show(vm: vm, welcome: false, page: .home, homeDemoEditing: editing)
            }
        case "home-default-tabs":
            // Home with only the default tabs on (so they fit beside a Dynamic Island), and no brief.
            vm.demoSetHomeLayouts(.single(nil))
            vm.setDemoTabs(NotchTab.defaultTabs)
            vm.brief.dismiss()
            vm.dropPreview = false
            vm.selectTab(.home)
            vm.expand()
        case "tabs-standard", "tabs-large", "tabs-large-all":
            // The Tab buttons setting on a regular notch Mac: Standard, Large with the default tabs, Large with every tab on.
            vm.setTabStyle(state == "tabs-standard" ? .standard : .large)
            if state == "tabs-large-all" { vm.setDemoTabs(NotchTab.allCases) } else { vm.setDemoTabs(NotchTab.defaultTabs) } // all: the widest case
            vm.brief.dismiss()
            vm.dropPreview = false
            vm.dismissTransient()
            vm.selectTab(.home)
            vm.expand()
        case let s where s.hasPrefix("tab-") || s.hasPrefix("calendar-"):
            // tab-<name>: open that tab, with the full set of tabs and no brief card. calendar-week and calendar-month
            // open the Calendar tab on that view.
            let isCalendarView = s.hasPrefix("calendar-")
            guard let t = isCalendarView ? .calendar : NotchTab(rawValue: String(s.dropFirst(4))) else { return false }
            if t == .calendar {
                vm.calendar.demoShow(isCalendarView ? (CalendarViewMode(rawValue: String(s.dropFirst(9))) ?? .day) : .day)
            }
            vm.demoEnableAllTabs()
            vm.brief.dismiss()
            vm.dropPreview = false
            vm.dismissTransient()
            if t == .claude { vm.assistant.demoQuick() } // one question with its answer, not what an earlier shot left
            vm.selectTab(t)
            vm.expand()
        case "weather-no-location":
            // The Weather tab on a Mac whose location can't be had: "Where are you?" with Choose a city.
            vm.weather.applyDemoNoLocation()
            apply(state: "tab-weather", on: vm, path: path)
            vm.weather.applyDemoNoLocation() // after the tab's sample forecast
        case "voice":
            vm.collapse()
            vm.voice.applyDemo("What's on my calendar this afternoon?")
        case "action":
            vm.voice.cancel()
            vm.assistant.demoAction()
            vm.dropPreview = false
            vm.selectTab(.claude)
            vm.expand()
        case "brief":
            vm.mail.clearDemo()
            vm.brief.applyDemo()
            vm.dropPreview = false
            vm.selectTab(.home)
        case "brief-mail":
            // The brief with sample mail (fictional senders), summarized on the Mac. Not in the website's clips yet:
            // mail turns on only once a real source ships.
            vm.mail.applyDemo()
            vm.brief.applyDemo()
            vm.dropPreview = false
            vm.selectTab(.home)
            vm.expand()
        case "ai-quick":
            vm.assistant.demoQuick()
            vm.dropPreview = false
            vm.selectTab(.claude)
            vm.expand()
        case "claude-live":
            vm.collapse()
            vm.assistant.demoStreaming()
        case "claude-done":
            vm.collapse()
            vm.show(.toast(symbol: "sparkle", text: "Claude · Q3 plan in one line: ship onboarding by Aug 15", tint: .claude), for: 60, tab: .claude, kind: NotchViewModel.answerPopUpKind)
        case "approval", "question", "question-long":
            if !vm.isTabEnabled(.agents) { vm.demoEnableAllTabs() } // (`--sizes` at Large starts without the Agents tab)
            vm.agents.applyDemoWaiting(question: state != "approval", longOptions: state == "question-long")
            vm.selectTab(.agents)
            vm.expand()
        case "approval-live", "approval-compact":
            vm.timer.cancel()
            vm.agents.applyDemoWaiting(question: false)
            vm.dismissTransient()
            vm.collapse()
            vm.demoSetAgentsCompact(state == "approval-compact")
        case "agents-needs-you":
            // Keep agents small: the brief pop-up when an agent starts waiting on you.
            vm.timer.cancel()
            vm.agents.applyDemoWaiting(question: true)
            vm.collapse()
            vm.demoSetAgentsCompact(true)
            let toast = NotchViewModel.needsInputToast(question: true, title: "Migrate the users table")
            vm.show(.toast(symbol: toast.symbol, text: toast.text, tint: .orange), for: 60, tab: .agents)
        case "pomodoro":
            vm.timer.startPomodoro()
            vm.selectTab(.timer)
            vm.expand()
        case "timer-live":
            vm.dismissTransient()
            vm.timer.startPomodoro()
            vm.collapse()
        case "lyrics":
            vm.music.applyDemo(title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow", duration: 214,
                               position: 69, artwork: nil)
            vm.selectTab(.lyrics)
            vm.expand()
        default: return false
        }
        return true
    }

    /// All the tabs, with Sports (kept out of `demoEnableAllTabs`, so the other screens and clips keep their layout).
    private static let sportsTabs: [NotchTab] = [.home, .claude, .calendar, .timer, .weather, .sports, .todo, .lyrics, .agents, .shelf,
                                                 .bluetooth, .system, .screenTime, .notifications]

    /// Followed teams and a day of games: one live, one coming up, two finished (sample data only).
    static func applySports(to vm: NotchViewModel, now: Date) {
        func side(_ id: String, _ abbr: String, _ name: String, _ score: String) -> SportsGame.Side {
            .init(teamID: id, abbreviation: abbr, name: name, score: score)
        }
        let cal = Calendar.current
        let tonight = max(cal.date(bySettingHour: 19, minute: 30, second: 0, of: now)!, now.addingTimeInterval(2 * 3600))
        let followed = [
            FollowedTeam(leagueID: "hockey/nhl", teamID: "bos", name: "Boston Bruins", abbreviation: "BOS"),
            FollowedTeam(leagueID: "basketball/nba", teamID: "lal", name: "Los Angeles Lakers", abbreviation: "LAL"),
            FollowedTeam(leagueID: "soccer/eng.1", teamID: "ars", name: "Arsenal", abbreviation: "ARS"),
            FollowedTeam(leagueID: "baseball/mlb", teamID: "nyy", name: "New York Yankees", abbreviation: "NYY"),
        ]
        let games = [
            SportsGame(id: "hockey/nhl:1", leagueID: "hockey/nhl", state: .live, start: now.addingTimeInterval(-75 * 60),
                       away: side("bos", "BOS", "Bruins", "3"), home: side("nyr", "NYR", "Rangers", "2"), detail: "2nd 12:41"),
            SportsGame(id: "basketball/nba:1", leagueID: "basketball/nba", state: .upcoming, start: tonight,
                       away: side("lal", "LAL", "Lakers", ""), home: side("gsw", "GSW", "Warriors", "")),
            SportsGame(id: "soccer/eng.1:1", leagueID: "soccer/eng.1", style: .soccer, state: .final, start: now.addingTimeInterval(-4 * 3600),
                       away: side("che", "CHE", "Chelsea", "1"), home: side("ars", "ARS", "Arsenal", "2"), detail: "FT"),
            SportsGame(id: "baseball/mlb:1", leagueID: "baseball/mlb", state: .final, start: now.addingTimeInterval(-5 * 3600),
                       away: side("nyy", "NYY", "Yankees", "5"), home: side("bos", "BOS", "Red Sox", "3"), detail: "Final"),
        ]
        vm.sports.applyDemo(followed: followed, games: games)
    }

    /// Two sample games for Settings → Home's preview: one live, one later today (made-up scores).
    static var sampleGames: [SportsGame] {
        let side = { (id: String, abbr: String, name: String, score: String) in SportsGame.Side(teamID: id, abbreviation: abbr, name: name, score: score) }
        let now = Date()
        return [
            SportsGame(id: "sample:1", leagueID: "hockey/nhl", state: .live, start: now.addingTimeInterval(-75 * 60),
                       away: side("bos", "BOS", "Bruins", "3"), home: side("nyr", "NYR", "Rangers", "2"), detail: "2nd 12:41"),
            SportsGame(id: "sample:2", leagueID: "basketball/nba", state: .upcoming, start: now.addingTimeInterval(3 * 3600),
                       away: side("lal", "LAL", "Lakers", ""), home: side("gsw", "GSW", "Warriors", "")),
        ]
    }

    private static func demoFiles() -> [URL] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIslandDemo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return ["Q4 Roadmap.pdf", "Launch Video.mov", "Hero Shot.png", "Brand Assets.zip", "Meeting Notes.txt"].map {
            let url = dir.appendingPathComponent($0)
            if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: Data()) }
            return url
        }
    }

    /// Generated album art: a sunset gradient with a sun and horizon lines.
    static func artwork() -> NSImage {
        NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 0.98, green: 0.36, blue: 0.55, alpha: 1),
                                NSColor(red: 0.55, green: 0.25, blue: 0.95, alpha: 1),
                                NSColor(red: 0.12, green: 0.08, blue: 0.35, alpha: 1)])?
                .draw(in: rect, angle: -90)
            NSColor(red: 1, green: 0.8, blue: 0.35, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 90, y: 110, width: 120, height: 120)).fill()
            NSColor(red: 0.12, green: 0.08, blue: 0.35, alpha: 1).setFill()
            for i in 0..<6 {
                NSRect(x: 0, y: 110 + CGFloat(i) * 14, width: 300, height: CGFloat(6 - i)).fill()
            }
            NSRect(x: 0, y: 0, width: 300, height: 110).fill()
            return true
        }
    }
}

extension NotchViewModel {
    func demoEnableAllTabs() {
        // Same as the user-facing order, but don't persist anything.
        setDemoTabs([.home, .claude, .calendar, .timer, .weather, .todo, .lyrics, .agents, .shelf, .bluetooth, .system, .screenTime, .notifications])
    }
}
