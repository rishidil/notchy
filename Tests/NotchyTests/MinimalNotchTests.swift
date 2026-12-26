import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// A throwaway UserDefaults so nothing touches the real settings.
private func scratchDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
    let d = UserDefaults(suiteName: "notchy.test.\(name)")!
    d.removePersistentDomain(forName: "notchy.test.\(name)")
    return d
}

@Suite("Notch size: Large, Medium, Small")
struct MinimalNotchTests {
    private let notch = CGSize(width: 185, height: 32)

    // MARK: Defaults

    @Test func largeIsTheDefaultAndShowsEverything() {
        let config = MinimalConfig()
        #expect(config.size == .large)
        #expect(!NotchSize.large.isMinimal && NotchSize.medium.isMinimal && NotchSize.small.isMinimal)
        for kind in NotchActivityKind.allCases { #expect(config.allows(kind)) }
        #expect(config.allows(nil))
        // Large's tabs are the tab settings', not this config's: nothing here changes them.
        var changed = config
        changed.set(.timer, on: false, for: .large)
        changed.setTab(.home, on: false, for: .large)
        #expect(changed == config)
    }

    @Test func smallDefaultsAreTimerAgentsAIMeetingMusicAndUpdates() {
        #expect(MinimalConfig.defaultActivities(for: .small) == [.timer, .agentsNeedYou, .ai, .meeting, .music, .updates])
        #expect(MinimalConfig.defaultTabs(for: .small) == [.home, .claude, .calendar, .timer])
    }

    @Test func theAITabIsOnByDefaultAtEverySize() {
        // Hold-to-talk, notchy://ask and "Ask Claude" on a dropped file all need it.
        for size in NotchSize.allCases {
            #expect(MinimalConfig.availableTabs(for: size).contains(.claude))
            if size.isMinimal { #expect(MinimalConfig.defaultTabs(for: size).contains(.claude)) }
        }
        #expect(NotchTab.defaultTabs.contains(.claude))
    }

    @Test func mediumDefaultsAreABitMore() {
        let small = MinimalConfig.defaultActivities(for: .small)
        let medium = MinimalConfig.defaultActivities(for: .medium)
        #expect(small.isSubset(of: medium))
        #expect(medium.count > small.count)
        #expect(medium.contains(.ai) && medium.contains(.agentsWorking) && medium.contains(.notifications) && medium.contains(.battery))
        // Left out until asked for: scores, device pop-ups, volume and brightness (Apple's own pop-up does that).
        #expect(!medium.contains(.sports) && !medium.contains(.devices) && !medium.contains(.volume))
        #expect(MinimalConfig.defaultTabs(for: .medium) == [.home, .claude, .calendar, .timer])
    }

    @Test func tabsAreInTheUsualOrderAndSmallOnlyOffersWhatFits() {
        #expect(MinimalConfig.ordered([.timer, .home, .claude]) == [.home, .claude, .timer])
        #expect(MinimalConfig.availableTabs(for: .medium) == NotchTab.allCases)
        let small = MinimalConfig.availableTabs(for: .small)
        #expect(small.contains(.home) && small.contains(.agents) && small.contains(.claude))
        #expect(!small.contains(.weather) && !small.contains(.system) && !small.contains(.shelf))
    }

    @Test func peopleWhoUseAgentsOrScoresKeepThemInTheirDefaults() {
        let large: Set<NotchTab> = [.home, .agents, .sports, .weather]
        #expect(MinimalConfig.defaultTabs(for: .small, largeTabs: large).contains(.agents))
        #expect(MinimalConfig.defaultTabs(for: .small, largeTabs: large).contains(.sports))
        #expect(MinimalConfig.defaultTabs(for: .medium, largeTabs: large).contains(.sports))
        // Never added for people who don't use them: those services stay off.
        #expect(!MinimalConfig.defaultTabs(for: .small).contains(.agents))
    }

    // MARK: What's visible

    @Test func anActivityLeftOutOfSmallDoesNotAppear() {
        var config = MinimalConfig()
        config.size = .small
        #expect(config.allows(.timer))
        #expect(config.allows(.ai)) // AI is on at every size, so "AI is answering" shows at Small too
        #expect(!config.allows(.notifications))
        #expect(!config.allows(.volume))
        // With the AI switched off at Small, music is what shows.
        config.set(.ai, on: false, for: .small)
        #expect(!config.allows(.ai))
        let state = NotchViewModel.OngoingState(claudeWorking: true, music: true)
        let shown = config.visible(state)
        #expect(!shown.claudeWorking)
        #expect(NotchViewModel.ongoingActivity(shown) == .music)
        // At Large the AI shows first, as always.
        #expect(NotchViewModel.ongoingActivity(MinimalConfig().visible(state)) == .claude)
    }

    @Test func hiddenOnesFallThroughInPriorityOrder() {
        var config = MinimalConfig()
        config.size = .small
        let line = SportsLine(symbol: "sportscourt.fill", text: "BOS 3 – 2 NYR")
        let all = NotchViewModel.OngoingState(agentsWaiting: 1, agentsRunning: 2, claudeWorking: true, sports: line, music: true, eventMinutes: 5)
        // Small keeps agents that need you and the AI, and drops the rest of the agents' states and scores.
        config.set(.ai, on: false, for: .small)
        #expect(NotchViewModel.ongoingActivity(config.visible(all, largeTabs: [.agents])) == .agents(running: 0, waiting: 1))
        var working = all
        working.agentsWaiting = 0
        // "Agents working" is off at Small, so music wins over everything left.
        #expect(NotchViewModel.ongoingActivity(config.visible(working, largeTabs: [.agents])) == .music)
        working.music = false
        #expect(NotchViewModel.ongoingActivity(config.visible(working, largeTabs: [.agents])) == .event(minutes: 5))
        working.eventMinutes = nil
        #expect(NotchViewModel.ongoingActivity(config.visible(working, largeTabs: [.agents])) == .none)
    }

    @Test func activitiesThatNeedATabNeedItOn() {
        var config = MinimalConfig()
        config.size = .small
        // Agents needing you is a default, but the Agents tab isn't on, so the agents service isn't running.
        #expect(!config.allows(.agentsNeedYou))
        #expect(config.allows(.agentsNeedYou, largeTabs: [.agents])) // ...unless they already use it
        // Turning the activity on adds the tab for you.
        config.set(.agentsWorking, on: true, for: .small)
        #expect(config.tabs(for: .small).contains(.agents))
        #expect(config.allows(.agentsWorking) && config.allows(.agentsNeedYou))
        // Scores work at every size: turning them on adds the Sports tab (Small has it as a one-column list).
        config.set(.sports, on: true, for: .small)
        #expect(config.allows(.sports) && config.tabs(for: .small).contains(.sports))
        config.size = .medium
        config.set(.sports, on: true, for: .medium)
        #expect(config.allows(.sports) && config.tabs(for: .medium).contains(.sports))
    }

    @Test func turningOnAgentsOrScoresAtLargeKeepsThemAtMediumAndSmall() {
        // Small and Medium saved their own tabs (the person added To-Do), with no Agents tab.
        // The scores activity is ticked at both sizes (it isn't by default), so Sports is wanted there too.
        let d = scratchDefaults()
        for size in [NotchSize.medium, .small] {
            d.set(["timer", "agentsNeedYou", "sports"], forKey: MinimalConfig.activitiesKey(size))
            d.set(["home", "claude", "todo"], forKey: MinimalConfig.tabsKey(size))
        }
        var config = MinimalConfig.load(from: d)
        config.size = .small
        #expect(!config.tabs(for: .small).contains(.agents) && !config.allows(.agentsNeedYou, largeTabs: []))
        // Agents is turned on at Large: "an agent needs you" must keep working at both sizes, without them touching anything.
        config.largeTabTurnedOn(.agents)
        config.largeTabTurnedOn(.sports)
        for size in [NotchSize.medium, .small] {
            #expect(config.tabs(for: size).contains(.agents), "\(size)")
            #expect(config.tabs(for: size).contains(.sports), "\(size)")
        }
        #expect(config.allows(.agentsNeedYou)) // no largeTabs needed: the tab is saved at Small
        // Tabs that no activity needs aren't pushed to Medium or Small.
        config.largeTabTurnedOn(.weather)
        #expect(!config.tabs(for: .small).contains(.weather) && !config.tabs(for: .medium).contains(.weather))
    }

    @Test func aTabTheyTurnedOffAtASizeStaysOffWhenLargeTurnsItOn() {
        var config = MinimalConfig()
        config.setTab(.agents, on: true, for: .small)
        config.setTab(.agents, on: false, for: .small) // their choice
        config.largeTabTurnedOn(.agents)
        #expect(!config.tabs(for: .small).contains(.agents))
        // Turning it back on at Small clears the choice; the choice survives saving and loading.
        let d = scratchDefaults()
        config.save(to: d)
        var loaded = MinimalConfig.load(from: d)
        loaded.largeTabTurnedOn(.agents)
        #expect(!loaded.tabs(for: .small).contains(.agents))
        loaded.setTab(.agents, on: true, for: .small)
        #expect(loaded.tabs(for: .small).contains(.agents))
        #expect(!loaded.tabs(for: .medium).contains(.agents)) // Small's choice doesn't touch Medium
        // A size still on its starting tabs follows Large by itself (the existing rule), and reset forgets the choice.
        loaded.reset(.small)
        loaded.setTab(.todo, on: true, for: .small)
        loaded.largeTabTurnedOn(.agents)
        #expect(loaded.tabs(for: .small).contains(.agents))
    }

    @Test func settingsShowsAnActivityOnOnceLargeTurnsItsTabOn() {
        // The activity is ticked, but its tab was missing at Small: Settings drew it off. After Large turns Agents on, it's on.
        var config = MinimalConfig()
        config.setTab(.todo, on: true, for: .small)
        func shows(_ kind: NotchActivityKind) -> Bool {
            config.activities(for: .small).contains(kind) && (kind.requiredTab.map { config.tabs(for: .small).contains($0) } ?? true)
        }
        #expect(!shows(.agentsNeedYou))
        config.largeTabTurnedOn(.agents)
        #expect(shows(.agentsNeedYou))
    }

    @Test func volumeAndBrightnessShowWhileNotchyReplacesApplesPopUp() {
        var config = MinimalConfig()
        config.size = .small
        #expect(!config.allows(.volume))
        #expect(config.allows(.volume, hudReplacesSystem: true)) // hiding it would leave no feedback at all
        #expect(config.allows(.timer, hudReplacesSystem: true) == config.allows(.timer)) // only volume is special
    }

    @Test func popUpsAreSortedIntoKinds() {
        let toast = { (tint: Color) in Transient.toast(symbol: "x", text: "y", tint: tint) }
        #expect(NotchActivityKind.of(.battery, tab: nil) == .battery)
        #expect(NotchActivityKind.of(.hud(.volume), tab: nil) == .volume)
        #expect(NotchActivityKind.of(.timerDone, tab: nil) == .timer)
        #expect(NotchActivityKind.of(.notification(DemoData.messageItem), tab: nil) == .notifications)
        #expect(NotchActivityKind.of(toast(.orange), tab: .agents) == .agentsNeedYou)
        #expect(NotchActivityKind.of(toast(.green), tab: .agents) == .agentsWorking)
        #expect(NotchActivityKind.of(toast(.claude), tab: .claude) == .ai)
        #expect(NotchActivityKind.of(toast(.yellow), tab: .sports) == .sports)
        #expect(NotchActivityKind.of(toast(.blue), tab: nil) == .feedback) // answers something you did: always shows
        #expect(NotchActivityKind.of(toast(.blue), tab: nil, explicit: .updates) == .updates) // "an update is available"
        #expect(NotchActivityKind.of(toast(.red), tab: nil, explicit: .battery) == .battery) // a battery reminder
    }

    @Test func everySwitchInSettingsCanTurnOn() {
        // A row that can't turn on is a lie: each activity's tab must be one the size offers.
        for size in [NotchSize.medium, .small] {
            for kind in NotchActivityKind.choices {
                var config = MinimalConfig()
                config.size = size
                config.set(kind, on: true, for: size)
                #expect(config.allows(kind), "\(kind) at \(size)")
                if let tab = kind.requiredTab { #expect(MinimalConfig.availableTabs(for: size).contains(tab)) }
            }
        }
    }

    @Test func popUpsForWhatYouJustDidAlwaysShow() {
        var config = MinimalConfig()
        config.size = .small
        for kind in NotchActivityKind.choices { config.set(kind, on: false, for: .small) }
        #expect(config.allows(.feedback)) // "Path copied", "Compressing…", "Low Power Mode is on"
        #expect(!NotchActivityKind.choices.contains(.feedback)) // no switch for it in Settings
        // Notices from Notchy (an update is ready) are their own kind and on by default at every size.
        #expect(MinimalConfig.defaultActivities(for: .small).contains(.updates))
        #expect(MinimalConfig.defaultActivities(for: .medium).contains(.updates))
        // It's never saved or loaded as a choice.
        let d = scratchDefaults()
        config.save(to: d)
        #expect(!(d.stringArray(forKey: MinimalConfig.activitiesKey(.small)) ?? []).contains("feedback"))
    }

    @Test func mediumAndSmallFollowTheTabOrderYouChose() {
        var config = MinimalConfig()
        config.setTab(.todo, on: true, for: .small)
        let order: [NotchTab] = [.todo, .timer, .home, .claude, .calendar] + NotchTab.allCases.filter { ![.todo, .timer, .home, .claude, .calendar].contains($0) }
        #expect(config.tabs(for: .small, order: order) == [.todo, .timer, .home, .claude, .calendar])
        #expect(config.tabs(for: .small) == [.home, .claude, .calendar, .timer, .todo]) // no order given: the usual one
    }

    // MARK: Changing and saving

    @Test func switchesChangeOnlyTheirSize() {
        var config = MinimalConfig()
        config.set(.ai, on: true, for: .small)
        config.set(.music, on: false, for: .medium)
        #expect(config.activities(for: .small).contains(.ai))
        #expect(!config.activities(for: .medium).contains(.music))
        #expect(config.activities(for: .medium).contains(.timer))
        #expect(!config.activities(for: .small).contains(.sports))
    }

    @Test func atLeastOneTabStaysOn() {
        var config = MinimalConfig()
        for tab in MinimalConfig.defaultTabs(for: .small) { config.setTab(tab, on: false, for: .small) }
        #expect(config.tabs(for: .small).count == 1)
        config.setTab(.todo, on: true, for: .small)
        config.setTab(.weather, on: true, for: .small) // doesn't fit Small
        #expect(config.tabs(for: .small).contains(.todo) && !config.tabs(for: .small).contains(.weather))
    }

    @Test func choicesSurviveRestartingTheApp() {
        let d = scratchDefaults()
        var config = MinimalConfig()
        config.size = .small
        config.set(.notifications, on: true, for: .small)
        config.set(.timer, on: false, for: .small)
        config.setTab(.todo, on: true, for: .small)
        config.set(.updates, on: false, for: .medium)
        config.save(to: d)
        let loaded = MinimalConfig.load(from: d)
        #expect(loaded == config)
        #expect(loaded.size == .small)
        #expect(loaded.allows(.notifications) && !loaded.allows(.timer))
        #expect(loaded.tabs(for: .small).contains(.todo))
        #expect(!loaded.activities(for: .medium).contains(.updates))
    }

    @Test func nothingSavedMeansTheDefaultsAndAnEmptyChoiceIsKept() {
        let d = scratchDefaults()
        #expect(MinimalConfig.load(from: d) == MinimalConfig())
        // Turning every activity off is a real choice, not "use the defaults".
        var config = MinimalConfig()
        for kind in NotchActivityKind.allCases { config.set(kind, on: false, for: .small) }
        config.save(to: d)
        let loaded = MinimalConfig.load(from: d)
        #expect(loaded.activities(for: .small).isEmpty)
        #expect(loaded.activities(for: .medium) == MinimalConfig.defaultActivities(for: .medium))
    }

    @Test func badSavedValuesAreIgnored() {
        let d = scratchDefaults()
        d.set("huge", forKey: MinimalConfig.sizeKey)
        d.set(["timer", "nonsense", "music"], forKey: MinimalConfig.activitiesKey(.small))
        d.set(["weather", "home", "nonsense"], forKey: MinimalConfig.tabsKey(.small)) // weather doesn't fit Small
        d.set([], forKey: MinimalConfig.tabsKey(.medium))
        let loaded = MinimalConfig.load(from: d)
        #expect(loaded.size == .large)
        #expect(loaded.activities(for: .small) == [.timer, .music])
        #expect(loaded.tabs(for: .small) == [.home])
        #expect(loaded.tabs(for: .medium) == MinimalConfig.defaultTabs(for: .medium)) // an empty list falls back
    }

    @Test func resettingBringsBackTheDefaultsForOneSize() {
        var config = MinimalConfig()
        config.set(.ai, on: true, for: .small)
        config.set(.ai, on: false, for: .medium)
        config.reset(.small)
        #expect(config.activities(for: .small) == MinimalConfig.defaultActivities(for: .small))
        #expect(!config.activities(for: .medium).contains(.ai))
    }

    // MARK: Sizes

    @Test func closedActivitiesGetNarrowerAsTheSizeShrinks() {
        let gap = notch.width
        let large = gap + 2 * MinimalLayout.sideWidth(.large, notchHeight: notch.height)
        let medium = gap + 2 * MinimalLayout.sideWidth(.medium, notchHeight: notch.height)
        let small = gap + 2 * MinimalLayout.sideWidth(.small, notchHeight: notch.height)
        #expect(large == CGFloat(185 + 2 * 46)) // today's notch
        #expect(small < medium && medium < large)
        #expect(small < gap + 60) // barely wider than the notch itself
        // A Large side slot is exactly what the notch always used.
        #expect(MinimalLayout.sideWidth(.large, notchHeight: 32) == 46)
    }

    @Test func smallDropsDownOnlyForPopUpsThatAreWordsAndMediumWhenWordsAreThePoint() {
        let popUps: [LiveActivity] = [.notification(DemoData.messageItem), .timerDone, .toast(symbol: "x", text: "Hello", tint: .blue),
                                      .sports(SportsLine(symbol: "x", text: "BOS 3 – 2 NYR")), .listening]
        for activity in popUps {
            #expect(MinimalLayout.rowHeight(.medium, activity: activity) > 0)
            let small = MinimalLayout.collapsedSize(.small, activity: activity, notch: notch, centerGap: notch.width)
            // At Small, a toast and "Timer finished" get one slim line (an icon alone can't say what happened, and some
            // of them are buttons); everything else stays icons and numbers.
            switch activity {
            case .toast, .timerDone:
                #expect(MinimalLayout.rowHeight(.small, activity: activity) > 0)
                #expect(MinimalLayout.rowHeight(.small, activity: activity) < MinimalLayout.rowHeight(.medium, activity: .notification(DemoData.messageItem)))
                #expect(small.height > notch.height)
            default:
                #expect(MinimalLayout.rowHeight(.small, activity: activity) == 0)
                #expect(small.height == notch.height)
            }
        }
        // The AI-off notice, "Path copied" and low battery are all toasts: they get words at Small.
        for text in [NotchViewModel.aiOffNoticeText, "Path copied", "Battery at 20%"] {
            #expect(MinimalLayout.rowHeight(.small, activity: .toast(symbol: "sparkle", text: text, tint: .blue)) > 0)
        }
        // A long line stays inside the small panel's width.
        let long = MinimalLayout.collapsedSize(.small, activity: .toast(symbol: "x", text: String(repeating: "word ", count: 20), tint: .blue),
                                               notch: notch, centerGap: notch.width)
        #expect(long.width <= 300)
        // Medium's slim line is shorter than Large's (Large: toast +34, notification +62).
        #expect(MinimalLayout.rowHeight(.medium, activity: popUps[0]) < 62)
        #expect(MinimalLayout.rowHeight(.medium, activity: popUps[2]) < 34)
        // Everything else fits beside the notch.
        for activity in [LiveActivity.timer, .music, .agents(running: 1, waiting: 0), .claude, .event(minutes: 2), .hud(.volume)] {
            #expect(MinimalLayout.rowHeight(.medium, activity: activity) == 0)
            let size = MinimalLayout.collapsedSize(.medium, activity: activity, notch: notch, centerGap: notch.width)
            #expect(size.height == notch.height)
        }
        // A lyric under the notch is words too.
        #expect(MinimalLayout.rowHeight(.medium, activity: .music, showsLyric: true) > 0)
        #expect(MinimalLayout.rowHeight(.small, activity: .music, showsLyric: true) == 0)
    }

    // MARK: Apple's Dynamic Island

    @Test func theChecklistLeavesOutWhatAppleIslandAlreadyShows() {
        let all = NotchActivityKind.choices
        #expect(MinimalConfig.availableActivities(hasDynamicIsland: false) == all)
        let island = MinimalConfig.availableActivities(hasDynamicIsland: true)
        #expect(!island.contains(.music) && !island.contains(.volume))
        #expect(island.count == all.count - MinimalConfig.coveredByAppleIsland.count)
        #expect(island == all.filter { !MinimalConfig.coveredByAppleIsland.contains($0) })
        // The rest keep their order, and a plain line explains the missing rows.
        #expect(island.contains(.timer) && island.contains(.battery) && island.contains(.updates))
        #expect(MinimalConfig.appleIslandNote(hasDynamicIsland: true) == "On this Mac, Apple's Dynamic Island shows music, volume and brightness, charging, and AirPods or Beats connecting.")
        #expect(MinimalConfig.appleIslandNote(hasDynamicIsland: false) == nil)
    }

    @Test func theChecklistFollowsTheOwnershipTable() {
        // What the checklist hides is derived from IslandOwnership, not a second list.
        #expect(MinimalConfig.coveredByAppleIsland == [.music, .volume])
        // Devices stay a switch: only AirPods and Beats are Apple's, every other device still pops up in Notchy.
        #expect(MinimalConfig.availableActivities(hasDynamicIsland: true).contains(.devices))
        // Every item Apple's island owns is named in the note, so the note can't drift from the table.
        let owned = IslandOwnership.Item.allCases.filter { IslandOwnership.owner(of: $0, hasDynamicIsland: true, native: .init()) == .apple }
        #expect(Set(owned) == [.music, .volumeHUD, .brightnessHUD, .headphonesConnected, .battery])
        let note = MinimalConfig.appleIslandNote(hasDynamicIsland: true) ?? ""
        for word in ["music", "volume", "brightness", "charging", "AirPods", "Beats"] { #expect(note.contains(word)) }
        // Every kind maps to table items, so a new item can't be forgotten.
        for kind in NotchActivityKind.allCases { #expect(!kind.ownershipItems.isEmpty) }
    }

    // MARK: Apple's island first, then the size

    private func ongoing(_ size: NotchSize, island: Bool, native: IslandOwnership.Native = .init(),
                         edit: (inout NotchViewModel.ActivityInputs, inout MinimalConfig) -> Void) -> LiveActivity {
        var config = MinimalConfig()
        config.size = size
        var i = NotchViewModel.ActivityInputs(transient: nil, hasDynamicIsland: island)
        i.native = native
        edit(&i, &config)
        i.minimal = config
        return NotchViewModel.activity(i)
    }

    @Test func theSizeOnlyHidesWhatAppleIslandLeftToNotchy() {
        // Timer in Apple's island: Notchy's copy stays hidden even though Small has the timer switched on.
        #expect(ongoing(.small, island: true, native: .init(live: .timer)) { i, _ in i.timerActive = true } == .none)
        // Not accepted: Notchy shows it, as long as the size has it.
        #expect(ongoing(.small, island: true) { i, _ in i.timerActive = true } == .timer)
        // ... and a size that left the timer out hides it, so the next thing in line shows.
        #expect(ongoing(.small, island: true) { i, c in
            i.timerActive = true; i.agentsRunning = 1; c.set(.timer, on: false, for: .small); c.set(.agentsWorking, on: true, for: .small)
        } == .agents(running: 1, waiting: 0))
        // Medium without the timer, no Apple's island: the timer is simply gone.
        #expect(ongoing(.medium, island: false) { i, c in i.timerActive = true; c.set(.timer, on: false, for: .medium) } == .none)
        // Large is untouched.
        #expect(ongoing(.large, island: false) { i, _ in i.timerActive = true } == .timer)
        // An agent that needs you beside a timer that's in Apple's island still shows at Small.
        #expect(ongoing(.small, island: true, native: .init(live: .timer)) { i, c in
            i.timerActive = true; i.agentsWaiting = 1; i.agentsRunning = 1; c.setTab(.agents, on: true, for: .small)
        } == .agents(running: 0, waiting: 1)) // Small leaves "agents working" out
    }

    @Test func aSizeNeverBringsBackWhatAppleIslandOwns() {
        // Small and Medium with every switch on: music playing under Apple's island shows only as the lyric line.
        for size in [NotchSize.small, .medium] {
            #expect(ongoing(size, island: true) { i, _ in i.musicPlaying = true } == .none) // no lyric: nothing to add
            // The lyric row is Medium's; Small has no row for it, so it adds nothing there.
            #expect(ongoing(size, island: true) { i, _ in i.musicPlaying = true; i.lyricsInNotch = true; i.lyricSynced = true }
                    == (size == .medium ? .music : .none))
            // Volume and brightness never show on a Mac with Apple's island, at any size, even when replacing HUDs.
            for kind in [HUDKind.volume, .brightness] {
                #expect(ongoing(size, island: true) { i, _ in i.transient = .hud(kind); i.hudReplacesSystem = true } == .none)
            }
        }
    }

    @Test func popUpsGoThroughTheOwnerThenTheSize() {
        var medium = MinimalConfig()
        medium.size = .medium
        let airpods = BluetoothService.Device(id: "aa", name: "AirPods Pro", isConnected: true, kind: .airpodsPro, battery: .init(main: 80),
                                         isAppleVendor: true, audioRole: .headphones)
        let keyboard = BluetoothService.Device(id: "bb", name: "Magic Keyboard", isConnected: true, kind: .keyboard, battery: .init(main: 80),
                                          isAppleVendor: true, audioRole: .other)
        func outcome(_ t: Transient, island: Bool, _ config: MinimalConfig, kind: NotchActivityKind? = nil) -> NotchViewModel.PopUpOutcome {
            NotchViewModel.popUpOutcome(t, kind: kind, hasDynamicIsland: island, native: .init(), minimal: config)
        }
        // Other devices follow the "Devices connecting" switch (off by default at Medium).
        #expect(outcome(.device(keyboard), island: true, medium) == .hiddenBySize)
        #expect(outcome(.device(airpods), island: false, medium) == .hiddenBySize)
        medium.set(.devices, on: true, for: .medium)
        // Apple's island first: it owns AirPods, whatever the size says.
        #expect(outcome(.device(airpods), island: true, medium) == .ownedByAppleIsland)
        #expect(outcome(.device(airpods), island: false, medium) == .shown)
        #expect(outcome(.device(keyboard), island: true, medium) == .shown)
        // A size that turned a kind off hides it; things you just did always show.
        var small = MinimalConfig()
        small.size = .small
        let toast = Transient.toast(symbol: "x", text: "y", tint: .blue)
        #expect(outcome(toast, island: false, small, kind: .battery) == .hiddenBySize)
        #expect(outcome(toast, island: false, small, kind: .feedback) == .shown)
        // Large shows everything Apple's island doesn't own.
        #expect(outcome(.device(keyboard), island: true, MinimalConfig()) == .shown)
    }

    @Test func aPopUpHiddenOnPurposeCountsAsHandledButAppleIslandsDoesNot() {
        // Hidden by the size: handled, so a score or device doesn't repeat (and doesn't pop up late at another size).
        #expect(NotchViewModel.countsAsHandled(.hiddenBySize))
        #expect(NotchViewModel.countsAsHandled(.shown))
        // Apple's island showed it: Notchy announced nothing.
        #expect(!NotchViewModel.countsAsHandled(.ownedByAppleIsland))
    }

    @Test func aHiddenSwitchLeftOffCantHideWhatTheIslandLeavesToNotchy() {
        var config = MinimalConfig()
        config.size = .medium
        config.set(.music, on: false, for: .medium)
        #expect(!config.allows(.music))
        #expect(config.allows(.music, hasDynamicIsland: true)) // the lyric line under Apple's island
        #expect(!config.allows(.sports, hasDynamicIsland: true)) // other kinds still follow the checklist
        var state = NotchViewModel.OngoingState()
        state.music = true
        #expect(!config.visible(state).music)
        #expect(config.visible(state, hasDynamicIsland: true).music)
    }

    @Test func tabButtonsOnlyNeedANoteWhereTheyDoNothing() {
        #expect(MinimalConfig.tabButtonsNote(size: .large, hasDynamicIsland: false) == nil)
        #expect(MinimalConfig.tabButtonsNote(size: .medium, hasDynamicIsland: true) == nil)
        #expect(MinimalConfig.tabButtonsNote(size: .small, hasDynamicIsland: true) == nil)
        for size in [NotchSize.medium, .small] {
            #expect(MinimalConfig.tabButtonsNote(size: size, hasDynamicIsland: false)?.hasPrefix("Medium and Small use their own compact tabs") == true)
        }
    }

    // MARK: When the AI tab is off

    @Test func holdingTheTalkKeyWithAIOffSaysSoInsteadOfDoingNothing() {
        typealias V = VoiceService
        #expect(V.holdDecision(keyIsDown: true, isListening: false, onlyHotkeyHeld: true, canListen: false) == .blocked)
        #expect(V.holdDecision(keyIsDown: true, isListening: false, onlyHotkeyHeld: true, canListen: true) == .start)
        // Not a voice request: released early, already listening, or part of a shortcut such as ⌘C.
        #expect(V.holdDecision(keyIsDown: false, isListening: false, onlyHotkeyHeld: true, canListen: false) == .ignore)
        #expect(V.holdDecision(keyIsDown: true, isListening: true, onlyHotkeyHeld: true, canListen: false) == .ignore)
        #expect(V.holdDecision(keyIsDown: true, isListening: false, onlyHotkeyHeld: false, canListen: false) == .ignore)
    }

    @Test func theNoticeLeadsToWhereTheAIGetsTurnedOn() {
        #expect(NotchViewModel.aiOffSettingsPage(minimal: true) == .size)
        #expect(NotchViewModel.aiOffSettingsPage(minimal: false) == .tabs)
        #expect(NotchViewModel.aiOffNoticeText.count <= 45) // a pop-up is one short line
    }

    @Test func popUpsAreNarrowerAtMediumThanAtLarge() {
        // Large: a notification is 420 wide, a short toast 360.
        let note = MinimalLayout.collapsedSize(.medium, activity: .notification(DemoData.messageItem), notch: notch, centerGap: notch.width)
        #expect(note.width < 420)
        let toast = MinimalLayout.collapsedSize(.medium, activity: .toast(symbol: "x", text: "Short", tint: .blue), notch: notch, centerGap: notch.width)
        #expect(toast.width < 360)
        let small = MinimalLayout.collapsedSize(.small, activity: .toast(symbol: "x", text: "Short", tint: .blue), notch: notch, centerGap: notch.width)
        #expect(small.width < toast.width)
    }

    @Test func theOpenPanelGetsSmallerToo() {
        let large = MinimalLayout.panelWidth(.large, tabCount: 6, notchWidth: notch.width)
        let medium = MinimalLayout.panelWidth(.medium, tabCount: 4, notchWidth: notch.width)
        let small = MinimalLayout.panelWidth(.small, tabCount: 3, notchWidth: notch.width)
        #expect(large == 640) // Large is unchanged
        #expect(small < medium && medium < large)
        for tab in NotchTab.allCases {
            let l = MinimalLayout.bodyExtra(.large, tab: tab, briefVisible: false, dropActions: false)
            // (Agents are a single column at Medium and Small, so a little taller there: still far narrower.)
            if tab != .agents { #expect(MinimalLayout.bodyExtra(.medium, tab: tab, briefVisible: false, dropActions: false) <= l) }
            if tab != .agents && tab != .claude { #expect(MinimalLayout.bodyExtra(.small, tab: tab, briefVisible: false, dropActions: false) <= l) }
        }
        // Large's heights are exactly the ones the notch always had.
        #expect(MinimalLayout.bodyExtra(.large, tab: .home, briefVisible: true, dropActions: false) == 290)
        #expect(MinimalLayout.bodyExtra(.large, tab: .claude, briefVisible: false, dropActions: false) == 252)
        #expect(MinimalLayout.bodyExtra(.large, tab: .timer, briefVisible: false, dropActions: true) == 162)
        // Smaller padding, and Small is never narrower than the notch plus room for the title and the buttons.
        #expect(MinimalLayout.contentPadding(.small).horizontal < MinimalLayout.contentPadding(.medium).horizontal)
        #expect(MinimalLayout.contentPadding(.medium).horizontal < MinimalLayout.contentPadding(.large).horizontal)
        #expect(small >= notch.width + 2 * 80)
        // Overall, Small and Medium take less room than Large for every tab (width × height, tab row included).
        for tab in NotchTab.allCases where MinimalConfig.availableTabs(for: .small).contains(tab) {
            let area = { (w: CGFloat, extra: CGFloat) in w * (notch.height + extra) }
            let l = area(large, MinimalLayout.bodyExtra(.large, tab: tab, briefVisible: false, dropActions: false))
            #expect(area(small, MinimalLayout.bodyExtra(.small, tab: tab, briefVisible: false, dropActions: false) + MinimalLayout.tabRowHeight) < l)
            #expect(area(medium, MinimalLayout.bodyExtra(.medium, tab: tab, briefVisible: false, dropActions: false)) < l)
        }
    }

    @Test func everyPanelStaysInsideTheWindow() {
        // The window is 370 pt tall (a notch up to 38 pt tall); a taller panel would be cut off.
        for size in [NotchSize.medium, .small] {
            for tab in NotchTab.allCases {
                for brief in [false, true] {
                    let row = MinimalLayout.tabsBesideNotch(size, tabCount: 4, notchWidth: notch.width) ? 0 : MinimalLayout.tabRowHeight
                    let total = 38 + row + MinimalLayout.bodyExtra(size, tab: tab, briefVisible: brief, dropActions: false)
                    #expect(total <= 366, "\(size) \(tab) brief \(brief) = \(total)")
                }
            }
        }
    }

    @Test func tabsSitBesideTheNotchOnlyWhenTheyFit() {
        #expect(MinimalLayout.tabsBesideNotch(.large, tabCount: 14, notchWidth: notch.width))
        #expect(MinimalLayout.tabsBesideNotch(.medium, tabCount: 4, notchWidth: notch.width))
        #expect(!MinimalLayout.tabsBesideNotch(.medium, tabCount: 12, notchWidth: notch.width)) // their own row
        #expect(!MinimalLayout.tabsBesideNotch(.small, tabCount: 3, notchWidth: notch.width))
        // Medium never grows past its limit, however many tabs.
        #expect(MinimalLayout.panelWidth(.medium, tabCount: 14, notchWidth: notch.width) <= 560)
        #expect(MinimalLayout.panelWidth(.medium, tabCount: 8, notchWidth: notch.width) <= 560)
    }

    @Test func smallTimerShowsWholeMinutes() {
        #expect(MinimalTrailing.minutesLeft(11 * 60 + 20) == "12")
        #expect(MinimalTrailing.minutesLeft(60) == "<1")
        #expect(MinimalTrailing.minutesLeft(5) == "<1")
        #expect(MinimalTrailing.minutesLeft(25 * 60) == "25")
    }

    @Test func typeNeverGetsSmallerThanTheMinimum() {
        for size in [NotchSize.medium, .small] {
            let style = MinimalStyle(size)
            #expect(style.text >= 9.5 && style.icon >= 9.5)
        }
    }

    // MARK: With a Dynamic Island

    @Test func mediumAndSmallPanelsApplyWithADynamicIslandToo() {
        let tabs: [NotchTab] = [.home, .claude, .calendar, .timer]
        for gap in [CGFloat(126), 190, 320] {
            let large = IslandLayout.panelWidth(tabs: tabs, gap: gap, floating: false, dropActions: false)
            let medium = IslandLayout.panelWidth(tabs: tabs, gap: gap, floating: false, dropActions: false, size: .medium)
            let small = IslandLayout.panelWidth(tabs: tabs, gap: gap, floating: false, dropActions: false, size: .small)
            #expect(small <= medium && medium <= large, "gap \(gap)")
            // Still clear of Apple's island: room for the battery and the gear on its right.
            let trailing = gap + 2 * (IslandLayout.controlsWidth + 22)
            #expect(small >= trailing && medium >= trailing)
        }
        // At the usual island size both are narrower than Large's 640.
        #expect(IslandLayout.panelWidth(tabs: tabs, gap: 126, floating: false, dropActions: false, size: .small) < 640)
        #expect(IslandLayout.panelWidth(tabs: tabs, gap: 126, floating: false, dropActions: false, size: .medium) < 640)
        // Large is exactly what it was.
        #expect(IslandLayout.panelWidth(tabs: [.home], gap: 80, floating: false, dropActions: false) == IslandLayout.minWidth)
    }

    @Test func smallTabsAlwaysGetTheirOwnRowUnderTheIsland() {
        let slot = NotchViewModel.islandButtonSize + 2
        #expect(!IslandLayout.tabsFitBeside(tabCount: 3, slot: slot, gap: 126, maxWidth: IslandLayout.besideLimit(.small)))
        #expect(IslandLayout.tabsFitBeside(tabCount: 3, slot: slot, gap: 126, maxWidth: IslandLayout.besideLimit(.large)))
        #expect(IslandLayout.besideLimit(.medium) < IslandLayout.besideLimit(.large))
    }

    @Test func aSmallHomeIsAllowedToBeShorterThanLargesBeneathAnIsland() {
        #expect(IslandLayout.homeHeight(measured: 110, current: nil) == IslandLayout.homeHeightRange.lowerBound)
        #expect(IslandLayout.homeHeight(measured: 110, current: nil, minimum: 90) == 110)
        #expect(IslandLayout.homeHeight(measured: 50, current: nil, minimum: 90) == 90)
    }

    @Test func floatingPanelsKeepTheirTabsAndControlsAtEverySize() {
        let tabs = MinimalConfig.defaultTabs(for: .small)
        let width = IslandLayout.panelWidth(tabs: tabs, gap: 320, floating: true, dropActions: false, size: .small)
        #expect(width >= CGFloat(tabs.count) * (NotchViewModel.islandButtonSize + 2) + IslandLayout.controlsWidth)
    }

    // MARK: The AI's answer pop-up

    private func outcome(_ t: Transient, tab: NotchTab?, kind: NotchActivityKind?, size: NotchSize, dynamicIsland: Bool = false) -> NotchViewModel.PopUpOutcome {
        var config = MinimalConfig()
        config.size = size
        return NotchViewModel.popUpOutcome(t, tab: tab, kind: kind, hasDynamicIsland: dynamicIsland, native: .init(), minimal: config)
    }

    @Test func aSpokenQuestionsAnswerShowsAtEverySizeEvenWithAIAnsweringOff() {
        let answer = NotchViewModel.answerToast(onDevice: false, firstLine: "Ship onboarding by Aug 15")
        #expect(NotchViewModel.answerPopUpKind == .feedback)
        for size in NotchSize.allCases {
            #expect(outcome(answer, tab: .claude, kind: NotchViewModel.answerPopUpKind, size: size) == .shown, "\(size)")
            #expect(outcome(answer, tab: .claude, kind: NotchViewModel.answerPopUpKind, size: size, dynamicIsland: true) == .shown, "\(size)")
        }
        // Even with every switch off at Small, the answer to what you asked still shows.
        var config = MinimalConfig()
        config.size = .small
        for kind in NotchActivityKind.choices { config.set(kind, on: false, for: .small) }
        #expect(NotchViewModel.popUpOutcome(answer, tab: .claude, kind: NotchViewModel.answerPopUpKind, hasDynamicIsland: false,
                                            native: .init(), minimal: config) == .shown)
        // The same pop-up counted as "AI is answering" would be hidden there: that's the bug this prevents.
        #expect(NotchViewModel.popUpOutcome(answer, tab: .claude, hasDynamicIsland: false, native: .init(), minimal: config) == .hiddenBySize)
    }

    @Test func smallsDefaultsShowAIAnsweringAndItsAnswer() {
        var config = MinimalConfig()
        config.size = .small
        #expect(config.allows(.ai))
        // While it's thinking, the closed notch shows it (and the island Activity, which asks the same question).
        let working = config.visible(NotchViewModel.OngoingState(claudeWorking: true))
        #expect(NotchViewModel.ongoingActivity(working) == .claude)
        let answer = NotchViewModel.answerToast(onDevice: true, firstLine: "")
        #expect(NotchViewModel.popUpOutcome(answer, tab: .claude, kind: NotchViewModel.answerPopUpKind, hasDynamicIsland: false,
                                            native: .init(), minimal: config) == .shown)
        #expect(NotchViewModel.answerToast(onDevice: true, firstLine: "") == .toast(symbol: "sparkle", text: "AI · Answer ready", tint: .claude))
    }

    @Test func theNeedsYouSoundPlaysOnlyWhenThePopUpShows() {
        let toast = Transient.toast(symbol: "hand.raised.fill", text: "T3 is waiting for your approval · X", tint: .orange)
        var small = MinimalConfig()
        small.size = .small
        small.setTab(.agents, on: true, for: .small)
        let shown = NotchViewModel.popUpOutcome(toast, tab: .agents, hasDynamicIsland: false, native: .init(), minimal: small, largeTabs: [.agents])
        #expect(shown == .shown && NotchViewModel.needsYouPlaysSound(NotchViewModel.needsYouAlert(shown, isExpanded: false)))
        small.set(.agentsNeedYou, on: false, for: .small)
        let hidden = NotchViewModel.popUpOutcome(toast, tab: .agents, hasDynamicIsland: false, native: .init(), minimal: small, largeTabs: [.agents])
        #expect(hidden == .hiddenBySize && !NotchViewModel.needsYouPlaysSound(NotchViewModel.needsYouAlert(hidden, isExpanded: false)))
        #expect(!NotchViewModel.needsYouPlaysSound(NotchViewModel.needsYouAlert(.ownedByAppleIsland, isExpanded: false)))
    }

    @Test func aWaitingThreadNeverTakesTheSelectionFromAnOpenPanel() {
        // Collapsed and idle: switching is fine.
        #expect(NotchViewModel.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: false))
        // Open: the card under the pointer must not turn into another thread's request.
        #expect(!NotchViewModel.selectsWaitingThread(isExpanded: true, composerFocused: false, selectedNeedsAttention: false))
        // Typing, or the selected thread itself needs you: stay.
        #expect(!NotchViewModel.selectsWaitingThread(isExpanded: false, composerFocused: true, selectedNeedsAttention: false))
        #expect(!NotchViewModel.selectsWaitingThread(isExpanded: false, composerFocused: false, selectedNeedsAttention: true))
    }

    @Test func aHeldNeedsYouPopUpIsDroppedOnceThatThreadIsHandled() {
        var held = HeldNeedsYouThreads()
        held.hold("B")
        held.handled("A"); held.handled(nil)
        #expect(held.ids == ["B"])
        held.handled("B")
        #expect(held.isEmpty)
        held.handled("B")
        #expect(held.isEmpty)
    }

    @Test func aNewThreadComposerIsNotClosedWhileTyping() {
        #expect(AgentsTab.closesNewThread(old: "A", new: "B", composerFocused: false))
        #expect(!AgentsTab.closesNewThread(old: "A", new: "B", composerFocused: true))
        #expect(!AgentsTab.closesNewThread(old: nil, new: "B", composerFocused: false))
    }

    @Test func aStartedThreadIsNotSelectedOverANewerComposer() {
        #expect(AgentsService.selectsStartedThread(picksAtStart: 2, picksNow: 2, selectedAtStart: "A", selectedNow: "A"))
        #expect(!AgentsService.selectsStartedThread(picksAtStart: 2, picksNow: 3, selectedAtStart: "A", selectedNow: "A"))
    }

    @Test func ticksBelongToTheirQuestion() {
        var picks = AgentMultiPick()
        picks.toggle("x", for: "reqA")
        picks.toggle("y", for: "reqA")
        #expect(picks.picks(for: "reqA") == ["x", "y"])
        // Another thread's question never sees them, and ticking there starts fresh.
        #expect(picks.picks(for: "reqB").isEmpty)
        picks.toggle("z", for: "reqB")
        #expect(picks.picks(for: "reqB") == ["z"] && picks.picks(for: "reqA").isEmpty)
        picks.toggle("z", for: "reqB")
        #expect(picks.picks(for: "reqB").isEmpty)
        picks.toggle("x", for: "reqA"); picks.clear()
        #expect(picks.picks(for: "reqA").isEmpty)
    }

    @Test func aFailedSendGivesTheDraftBack() {
        var drafts = AgentDrafts()
        drafts.set("hello", for: .thread("A"))
        let text = drafts.take(for: .thread("A"))
        #expect(text == "hello" && drafts.text(for: .thread("A")) == "")
        drafts.restore("hello", for: .thread("A"))
        #expect(drafts.text(for: .thread("A")) == "hello")
        // Something typed meanwhile is never overwritten.
        drafts.set("newer", for: .thread("A"))
        drafts.restore("older", for: .thread("A"))
        #expect(drafts.text(for: .thread("A")) == "newer")
    }

    @Test func clickingTheNeedsYouPopUpOpensTheWaitingThread() {
        // Thread A is open and typed in (selection left alone); B asks: the pop-up's target is B.
        #expect(NotchViewModel.popUpTargetSelection(target: "B", threadIDs: ["A", "B"]) == "B")
        // A thread that has since disappeared selects nothing.
        #expect(NotchViewModel.popUpTargetSelection(target: "B", threadIDs: ["A"]) == nil)
        #expect(NotchViewModel.popUpTargetSelection(target: nil, threadIDs: ["A", "B"]) == nil)
    }

    @Test func draftsBelongToTheirThread() {
        var drafts = AgentDrafts()
        drafts.set("for A", for: .thread("A"))
        drafts.set("for B", for: .thread("B"))
        drafts.set("brand new", for: .newThread("p1"))
        // Switching threads swaps the visible draft and loses nothing.
        #expect(drafts.text(for: .thread("A")) == "for A")
        #expect(drafts.text(for: .thread("B")) == "for B")
        #expect(drafts.text(for: .newThread("p1")) == "brand new")
        #expect(drafts.text(for: .thread("C")) == "")
        #expect(drafts.text(for: nil) == "")
        // Sending takes only the selected thread's draft and clears only it.
        #expect(drafts.take(for: .thread("B")) == "for B")
        #expect(drafts.text(for: .thread("B")) == "")
        #expect(drafts.text(for: .thread("A")) == "for A")
        #expect(drafts.text(for: .newThread("p1")) == "brand new")
        // A blank draft sends nothing and clears nothing; no key sends nothing.
        drafts.set("   ", for: .thread("C"))
        #expect(drafts.take(for: .thread("C")) == nil)
        #expect(drafts.text(for: .thread("C")) == "   ")
        drafts.set("x", for: nil)
        #expect(drafts.take(for: nil) == nil)
        // Emptying a draft removes it.
        drafts.set("", for: .thread("A"))
        #expect(drafts == { var d = AgentDrafts(); d.set("brand new", for: .newThread("p1")); d.set("   ", for: .thread("C")); return d }())
    }

    @Test func theMediumNotificationRowKeepsSubtitleAndBody() {
        let row = MinimalNotificationRow.self
        #expect(row.detail(subtitle: "Offsite plans", body: "See you at 9") == "Offsite plans · See you at 9")
        #expect(row.detail(subtitle: "", body: "See you at 9") == "See you at 9")
        #expect(row.detail(subtitle: "Offsite plans", body: "") == "Offsite plans")
        #expect(row.detail(subtitle: "", body: "") == "")
    }

    @Test func aNeedsYouAlertIsHeldWhileThePanelIsOpenNeverLost() {
        // Closed: the pop-up shows now, with the sound.
        #expect(NotchViewModel.needsYouAlert(.shown, isExpanded: false) == .showNow)
        // Open: the sound is the immediate cue, the pop-up waits for the panel to close.
        let open = NotchViewModel.needsYouAlert(.shown, isExpanded: true)
        #expect(open == .holdUntilClosed && NotchViewModel.needsYouPlaysSound(open))
        // Hidden by this size, or Apple's island owns it: nothing, open or closed.
        for expanded in [false, true] {
            #expect(NotchViewModel.needsYouAlert(.hiddenBySize, isExpanded: expanded) == .none)
            #expect(NotchViewModel.needsYouAlert(.ownedByAppleIsland, isExpanded: expanded) == .none)
        }
        #expect(!NotchViewModel.needsYouPlaysSound(.none))
    }

    @Test func largeTurningOnAgentsOnlyAddsItWhereSomethingTickedNeedsIt() {
        var config = MinimalConfig()
        config.setTab(.todo, on: true, for: .small) // Small now keeps its own list
        config.set(.agentsNeedYou, on: false, for: .small)
        config.largeTabTurnedOn(.agents)
        #expect(!config.tabs(for: .small).contains(.agents)) // nothing at Small needs it
        config.setTab(.todo, on: true, for: .medium)
        config.largeTabTurnedOn(.agents)
        #expect(config.tabs(for: .medium).contains(.agents)) // Medium's starting choices include agents
    }

    @Test func smallLeavesOutLyricOnlyMusicUnderAppleIslandSoAMeetingShows() {
        func shown(_ size: NotchSize, island: Bool) -> LiveActivity {
            ongoing(size, island: island) { i, _ in
                i.musicPlaying = true; i.lyricsInNotch = true; i.lyricSynced = true; i.eventMinutes = 5
            }
        }
        #expect(shown(.small, island: true) == .event(minutes: 5)) // no row to draw the lyric in
        #expect(shown(.medium, island: true) == .music)            // Medium keeps the lyric row
        #expect(shown(.small, island: false) == .music)            // Small keeps the music icon without Apple's island
    }

    @Test func aPopUpThatTheNewSizeDoesntShowIsNotKept() {
        let note = Transient.toast(symbol: "bell.fill", text: "Mail", tint: .red)
        func activity(_ size: NotchSize, kind: NotchActivityKind?) -> LiveActivity {
            var i = NotchViewModel.ActivityInputs(transient: note)
            i.transientKind = kind
            i.minimal.size = size
            return NotchViewModel.activity(i)
        }
        // An update offer shown at Large: Small keeps updates on, Medium too; with updates ticked off it goes.
        #expect(activity(.large, kind: .updates) == .toast(symbol: "bell.fill", text: "Mail", tint: .red))
        var off = NotchViewModel.ActivityInputs(transient: note)
        off.transientKind = .battery
        off.minimal.size = .small
        #expect(NotchViewModel.activity(off) == .none) // Small leaves battery out
        // What you just did always stays.
        #expect(activity(.small, kind: .feedback) == .toast(symbol: "bell.fill", text: "Mail", tint: .red))
    }

    @Test func allDayEventsSayTheDayNotAClockTime() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000) // mid-day
        let midnightTomorrow = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now)!)
        let event = CalendarService.EventInfo(id: "a", title: "Holiday", start: midnightTomorrow, end: midnightTomorrow.addingTimeInterval(86400),
                                              isAllDay: true, color: nil, location: nil, meetingURL: nil)
        #expect(EventFormat.relative(event, now: now, calendar: cal) == "Tomorrow · All day")
        let today = cal.startOfDay(for: now)
        let todays = CalendarService.EventInfo(id: "b", title: "Birthday", start: today, end: today.addingTimeInterval(86400),
                                               isAllDay: true, color: nil, location: nil, meetingURL: nil)
        #expect(EventFormat.relative(todays, now: now, calendar: cal) == "All day")
    }

    @Test func theShortcutHelpPointsToTheListThatOwnsTheTab() {
        #expect(MinimalConfig.turnOnTabHelp(tab: .claude, size: .large).contains("Settings → Tabs"))
        for size in [NotchSize.medium, .small] {
            let help = MinimalConfig.turnOnTabHelp(tab: .claude, size: size)
            #expect(help.contains("Settings → Notch size") && help.contains("Show in \(size.title) · open panel"))
        }
    }

    // MARK: Hold-to-talk

    @Test func holdToTalkDoesNotListenWhenThereIsNowhereForTheQuestionToGo() {
        let voice = VoiceService()
        voice.canListen = { false }
        let attempt = voice.attempt
        voice.start()
        #expect(!voice.isListening && voice.state == .idle)
        #expect(voice.attempt == attempt) // nothing started, not even a permission request
    }
}
