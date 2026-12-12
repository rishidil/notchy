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

    @Test func smallDefaultsAreTimerAgentsMeetingAndMusic() {
        #expect(MinimalConfig.defaultActivities(for: .small) == [.timer, .agentsNeedYou, .meeting, .music])
        #expect(MinimalConfig.defaultTabs(for: .small) == [.home, .calendar, .timer])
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
        // Sports isn't a Small tab (one column), but Medium keeps it.
        #expect(!MinimalConfig.defaultTabs(for: .small, largeTabs: large).contains(.sports))
        #expect(MinimalConfig.defaultTabs(for: .medium, largeTabs: large).contains(.sports))
        // Never added for people who don't use them: those services stay off.
        #expect(!MinimalConfig.defaultTabs(for: .small).contains(.agents))
    }

    // MARK: What's visible

    @Test func anActivityLeftOutOfSmallDoesNotAppear() {
        var config = MinimalConfig()
        config.size = .small
        #expect(config.allows(.timer))
        #expect(!config.allows(.ai))
        #expect(!config.allows(.notifications))
        #expect(!config.allows(.volume))
        // Music is on, but the AI is off: with both going, music is what shows.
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
        // Small keeps agents that need you, and drops the rest of the agents' states, the AI and scores.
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
        // Sports can't be a Small tab, so it never turns on there; at Medium it adds the tab.
        config.set(.sports, on: true, for: .small)
        #expect(!config.allows(.sports))
        config.size = .medium
        config.set(.sports, on: true, for: .medium)
        #expect(config.allows(.sports) && config.tabs(for: .medium).contains(.sports))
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
        #expect(NotchActivityKind.of(toast(.blue), tab: nil) == .reminders) // "an update is available"
        #expect(NotchActivityKind.of(toast(.red), tab: nil, explicit: .battery) == .battery) // a battery reminder
        // Ongoing ones, and the two that always show.
        #expect(NotchActivityKind.of(.timer) == .timer && NotchActivityKind.of(.event(minutes: 3)) == .meeting)
        #expect(NotchActivityKind.of(.agents(running: 1, waiting: 1)) == .agentsNeedYou)
        #expect(NotchActivityKind.of(.agents(running: 1, waiting: 0)) == .agentsWorking)
        #expect(NotchActivityKind.of(.listening) == nil && NotchActivityKind.of(.none) == nil)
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
        config.set(.reminders, on: false, for: .medium)
        config.save(to: d)
        let loaded = MinimalConfig.load(from: d)
        #expect(loaded == config)
        #expect(loaded.size == .small)
        #expect(loaded.allows(.notifications) && !loaded.allows(.timer))
        #expect(loaded.tabs(for: .small).contains(.todo))
        #expect(!loaded.activities(for: .medium).contains(.reminders))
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

    @Test func smallNeverDropsDownAndMediumOnlyWhenWordsAreThePoint() {
        let popUps: [LiveActivity] = [.notification(DemoData.messageItem), .timerDone, .toast(symbol: "x", text: "Hello", tint: .blue),
                                      .sports(SportsLine(symbol: "x", text: "BOS 3 – 2 NYR")), .listening]
        for activity in popUps {
            #expect(MinimalLayout.rowHeight(.small, activity: activity) == 0)
            #expect(MinimalLayout.rowHeight(.medium, activity: activity) > 0)
            let small = MinimalLayout.collapsedSize(.small, activity: activity, notch: notch, centerGap: notch.width)
            #expect(small.height == notch.height)
        }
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
            #expect(MinimalLayout.bodyExtra(.medium, tab: tab, briefVisible: false, dropActions: false) <= l)
            // (Small is a single column, so a few tabs are a little taller there: it's still far narrower.)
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

    @Test func tabsSitBesideTheNotchOnlyWhenTheyFit() {
        #expect(MinimalLayout.tabsBesideNotch(.large, tabCount: 14))
        #expect(MinimalLayout.tabsBesideNotch(.medium, tabCount: 4))
        #expect(!MinimalLayout.tabsBesideNotch(.medium, tabCount: 12)) // their own row
        #expect(!MinimalLayout.tabsBesideNotch(.small, tabCount: 3))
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
}
