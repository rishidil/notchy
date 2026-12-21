import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

/// Live activities beside Apple's Dynamic Island: one line, an icon and a number right next to Apple's pill.
@Suite("Live activities that fit the Dynamic Island")
struct IslandCompactTests {
    private let score = SportsLine(symbol: "hockey.puck.fill", text: "BOS 3 – 2 NYR · 2nd 12:41", score: "3–2")

    private func line(_ activity: LiveActivity, island: Bool, agentsCompact: Bool = false, lyric: Bool = false) -> Bool {
        NotchViewModel.largeLineBelow(activity, dynamicIsland: island, agentsCompact: agentsCompact, showsLyric: lyric)
    }

    @Test func steadyActivitiesStayOneLineBesideTheIsland() {
        // Even with "Keep agents small" off (the reported setup), agents at work don't drop a line under Apple's island.
        for activity: LiveActivity in [.agents(running: 1, waiting: 0), .agents(running: 3, waiting: 1), .claude,
                                       .sports(score), .timer, .battery(level: 80, onAC: true), .event(minutes: 5)] {
            #expect(!line(activity, island: true), "\(activity)")
            #expect(!line(activity, island: true, agentsCompact: true), "\(activity)")
        }
    }

    @Test func wordsThatMatterKeepTheirSlimLine() {
        let wordy: [LiveActivity] = [.notification(DemoData.messageItem), .timerDone, .listening,
                                     .toast(symbol: "checkmark.circle.fill", text: "Path copied", tint: .green),
                                     .device(BluetoothService.Device(id: "bb", name: "Magic Keyboard", isConnected: true, kind: .keyboard))]
        for activity in wordy { #expect(line(activity, island: true), "\(activity)") }
        // The lyric is the only thing Notchy adds to Apple's Now Playing, and only when asked for.
        #expect(line(.music, island: true, lyric: true))
        #expect(!line(.music, island: true, lyric: false))
    }

    @Test func otherMacsKeepTheirLineUnderTheNotch() {
        #expect(line(.agents(running: 1, waiting: 0), island: false))
        #expect(!line(.agents(running: 1, waiting: 0), island: false, agentsCompact: true))
        #expect(line(.claude, island: false))
        #expect(line(.sports(score), island: false))
        #expect(!line(.timer, island: false))
    }

    @Test func sidesHugApplesPill() {
        // Beside Apple's island, Large uses Medium's snug side slots; other Macs keep today's width.
        let h: CGFloat = 38
        #expect(MinimalLayout.sideWidth(.large, notchHeight: h, dynamicIsland: true) == MinimalLayout.sideWidth(.medium, notchHeight: h))
        #expect(MinimalLayout.sideWidth(.large, notchHeight: 32) == 46)
        #expect(MinimalLayout.sideWidth(.large, notchHeight: h, dynamicIsland: true) < MinimalLayout.sideWidth(.large, notchHeight: h))
        // Medium and Small are the same with or without the island.
        #expect(MinimalLayout.sideWidth(.medium, notchHeight: h, dynamicIsland: true) == MinimalLayout.sideWidth(.medium, notchHeight: h))
        #expect(MinimalLayout.sideWidth(.small, notchHeight: h, dynamicIsland: true) == MinimalLayout.sideWidth(.small, notchHeight: h))
    }

    @Test func theScoreFitsBesideThePill() {
        func game(_ a: String, _ b: String, style: SportsGame.Style = .standard, kind: SportsGame.Kind = .match) -> SportsGame {
            SportsGame(id: "x", leagueID: "l", kind: kind, style: style, state: .live, start: .now,
                       away: .init(teamID: "1", abbreviation: "BOS", name: "Bruins", score: a),
                       home: .init(teamID: "2", abbreviation: "NYR", name: "Rangers", score: b))
        }
        #expect(game("3", "2").compactScore == "3–2")
        #expect(game("102", "98").compactScore == "102–98")
        #expect(game("102", "102").compactScore == nil) // 7 characters: too long beside the pill
        // Soccer lists the home side first, like its full line.
        #expect(game("2", "1", style: .soccer).compactScore == "1–2")
        // Cricket keeps the runs only ("159 (19/20 ov)" → "159"); two three-figure totals are too long to fit.
        #expect(game("59 (9/20 ov)", "142", style: .cricket).compactScore == "59–142")
        #expect(game("159 (19/20 ov)", "142", style: .cricket).compactScore == nil)
        // Nothing to show, or too long to fit: no score (the sport's icon still shows; details are one hover away).
        #expect(game("", "2").compactScore == nil)
        #expect(game("1234", "5678").compactScore == nil)
        #expect(game("159/4", "142/6", style: .cricket).compactScore == nil)
        #expect(game("", "", kind: .session).compactScore == nil)
    }

    // MARK: The whole path: what's going on → what shows → how big

    /// Apple's island on the MacBook Pro this was reported on: a 38 pt band, the pill about 200 pt wide.
    private let band = CGSize(width: 200, height: 38)

    private func inputs(agents running: Int = 0, waiting: Int = 0, claude: Bool = false, sports: SportsLine? = nil,
                        size: NotchSize = .large) -> NotchViewModel.ActivityInputs {
        var i = NotchViewModel.ActivityInputs(hasDynamicIsland: true)
        i.agentsRunning = running
        i.agentsWaiting = waiting
        i.claudeWorking = claude
        i.sports = sports
        i.minimal.size = size
        return i
    }

    /// The closed island's size at Large beside Apple's island, as `activitySize` works it out.
    private func largeSize(_ activity: LiveActivity, agentsCompact: Bool) -> CGSize {
        let wide = band.width + 2 * MinimalLayout.sideWidth(.large, notchHeight: band.height, dynamicIsland: true)
        if case .agents = activity {
            return NotchViewModel.agentsCollapsedSize(compact: agentsCompact || true, notch: band, wide: wide)
        }
        let below = NotchViewModel.largeLineBelow(activity, dynamicIsland: true, agentsCompact: agentsCompact, showsLyric: false)
        return CGSize(width: wide, height: below ? band.height + 26 : band.height)
    }

    @Test func agentsAIAndScoresAreOneCapsuleAsTallAsApplesPill() {
        let wide = band.width + 2 * (band.height + 6)
        for i in [inputs(agents: 1), inputs(agents: 12), inputs(agents: 3, waiting: 2), inputs(claude: true), inputs(sports: score)] {
            let activity = NotchViewModel.activity(i)
            #expect(activity != .none)
            for compact in [false, true] {
                let size = largeSize(activity, agentsCompact: compact)
                // Exactly the band's height: no second line, and the same width whatever is going on.
                #expect(size == CGSize(width: wide, height: band.height), "\(activity) compact: \(compact)")
            }
        }
    }

    @Test func manyAgentsAndLongNamesNeverWidenTheCapsule() {
        // The closed activity carries counts only; thread and project names stay in the open Agents tab, so a long
        // name can't stretch or wrap the capsule. One agent shows just the dot, several the dot and a count.
        let one = NotchViewModel.activity(inputs(agents: 1))
        let many = NotchViewModel.activity(inputs(agents: 37))
        #expect(one == .agents(running: 1, waiting: 0))
        #expect(many == .agents(running: 37, waiting: 0))
        #expect(largeSize(one, agentsCompact: false) == largeSize(many, agentsCompact: false))
        // Someone waiting wins over the running count (the orange dot shows how many need you).
        #expect(NotchViewModel.activity(inputs(agents: 4, waiting: 1)) == .agents(running: 4, waiting: 1))
    }

    @Test func theCountAndTheScoreFitInTheSideSlot() {
        // The right side of the capsule: a 7 pt dot, 3 pt apart, then the count (12 pt), or the score. 2 pt stay clear
        // on each side, where the capsule's round end curves in.
        let slot = MinimalLayout.sideWidth(.large, notchHeight: band.height, dynamicIsland: true) - 4
        func width(_ text: String, _ size: CGFloat) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)]).width
        }
        for count in [2, 9, 12, 99] { #expect(7 + 3 + width("\(count)", 12) <= slot, "\(count)") }
        // Everyday scores fit at full size; the longest `compactScore` lets through fits once shrunk, never under 9.5 pt.
        for text in ["3–2", "10–9", "21–17"] { #expect(width(text, SportsLine.compactFont(medium: false)) <= slot, "\(text)") }
        for medium in [false, true] {
            let font = SportsLine.compactFont(medium: medium)
            #expect(font * SportsLine.compactMinimumScale(medium: medium) >= 9.5)
            #expect(width("102–98", font) * SportsLine.compactMinimumScale(medium: medium) <= slot, "medium: \(medium)")
        }
    }

    @Test func severalGamesStillShowTheScore() {
        // With other followed games live, the score of the one shown wins over "+1" beside Apple's island.
        let game = SportsLine(symbol: "soccerball", text: "ARS 1 – 0 CHE · 63'", others: 2, score: "1–0")
        #expect(NotchViewModel.activity(inputs(sports: game)) == .sports(game))
        #expect(!line(.sports(game), island: true))
    }

    // MARK: Medium

    @Test func mediumIsOneLineBesideTheIslandToo() {
        for activity: LiveActivity in [.sports(score), .agents(running: 3, waiting: 0), .agents(running: 1, waiting: 1), .claude] {
            #expect(MinimalLayout.rowHeight(.medium, activity: activity, dynamicIsland: true) == 0, "\(activity)")
            let size = MinimalLayout.collapsedSize(.medium, activity: activity, notch: band, centerGap: band.width, dynamicIsland: true)
            #expect(size.height == band.height, "\(activity)")
            #expect(size.width == band.width + 2 * (band.height + 6), "\(activity)")
        }
        // Words that are the point keep Medium's slim line beside Apple's island too.
        for activity: LiveActivity in [.notification(DemoData.messageItem), .timerDone, .listening,
                                       .toast(symbol: "checkmark.circle.fill", text: "Path copied", tint: .green)] {
            #expect(MinimalLayout.rowHeight(.medium, activity: activity, dynamicIsland: true) > 0, "\(activity)")
        }
        // Other Macs keep the score line under the notch at Medium.
        #expect(MinimalLayout.rowHeight(.medium, activity: .sports(score)) == 22)
        #expect(MinimalLayout.collapsedSize(.medium, activity: .sports(score), notch: band, centerGap: band.width).height == band.height + 22)
        // Small never had a score line; it's unchanged.
        #expect(MinimalLayout.rowHeight(.small, activity: .sports(score), dynamicIsland: true) == 0)
    }

    @Test func mediumBesideTheIslandStillShowsWhatItAllows() {
        // The path through Medium's own choices: agents and scores still reach the capsule.
        let tabs: Set<NotchTab> = [.agents, .sports]
        var config = MinimalConfig()
        config.size = .medium
        config.setTab(.agents, on: true, for: .medium, largeTabs: tabs)
        config.setTab(.sports, on: true, for: .medium, largeTabs: tabs)
        config.set(.sports, on: true, for: .medium, largeTabs: tabs)
        var i = inputs(agents: 2, size: .medium)
        i.minimal = config
        i.largeTabs = tabs
        #expect(NotchViewModel.activity(i) == .agents(running: 2, waiting: 0))
        i.agentsRunning = 0
        i.sports = score
        #expect(NotchViewModel.activity(i) == .sports(score))
    }

    // MARK: Black and Liquid Glass

    @Test func theOneLineCapsuleIsPlainBlackInBothLooks() {
        // Glass shows only on a raised island (open, or taller than the band). The one-line capsule is exactly the
        // band's height, so it's drawn plain black like the closed notch in both looks: idle-cheap, and flush with
        // Apple's black pill.
        for activity: LiveActivity in [.agents(running: 3, waiting: 0), .claude, .sports(score)] {
            let raised = largeSize(activity, agentsCompact: false).height > band.height
            #expect(!raised)
            for look in IslandLook.allCases { #expect(!IslandLook.drawsGlass(look: look, raised: raised), "\(look) \(activity)") }
        }
        // A pop-up still grows a line, so Liquid Glass shows behind its words.
        let toast = LiveActivity.toast(symbol: "checkmark.circle.fill", text: "Path copied", tint: .green)
        #expect(largeSize(toast, agentsCompact: false).height > band.height)
        #expect(IslandLook.drawsGlass(look: .glass, raised: true))
        #expect(!IslandLook.drawsGlass(look: .black, raised: true))
    }

    // MARK: As tall as Apple's pill

    @Test func theCapsuleMatchesApplesPillTopAndBottom() {
        // Measured on the MacBook Pro this was reported on: a 45 pt band, Apple's pill read as 9 pt down to 40 pt (drawn
        // from 8.5 to 39.5). The capsule covers it: from 8.5 to 40, so no sliver of Apple's pill shows above it.
        let fit = NotchViewModel.capsuleInsets(band: 45, islandTop: 9, islandBottom: 40)
        #expect(fit.top == 8.5 && fit.bottom == 5)
        #expect(45 - fit.top - fit.bottom == 31.5) // within half a point of Apple's pill, so the round ends match too
        #expect(NotchViewModel.capsuleInsets(band: 45, islandTop: 0, islandBottom: 40).top == 0)
        // Not measured yet (or a demo render): a 3 pt inset at both edges, as before.
        #expect(NotchViewModel.capsuleInsets(band: 45, islandTop: nil, islandBottom: 40) == (3, 3))
        // Readings that aren't a resting pill keep the fallback: too short, upside down, or past the band.
        #expect(NotchViewModel.capsuleInsets(band: 45, islandTop: 30, islandBottom: 40) == (3, 3))
        #expect(NotchViewModel.capsuleInsets(band: 45, islandTop: -2, islandBottom: 40) == (3, 3))
        #expect(NotchViewModel.capsuleInsets(band: 45, islandTop: 9, islandBottom: 52) == (3, 3))
    }

    @Test @MainActor func theCapsuleFollowsTheMeasuredPillAndIsCenteredInIt() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.notchSize = CGSize(width: 59, height: 45)
        vm.applyIsland(.init(width: 60, bottom: 40, top: 9), animation: .linear(duration: 0))
        #expect(vm.islandTop == 9 && vm.islandBottom == 40)
        #expect(vm.capsuleInsets == (8.5, 5))
        // The icon and number move down, to the middle of Apple's pill rather than the middle of the band.
        #expect(vm.capsuleContentOffset == 1.75)
        // A reading without a top (a volume hand-over burst) keeps the last top edge: the capsule doesn't jump.
        vm.applyIsland(.init(width: 60, bottom: 40), animation: .linear(duration: 0))
        #expect(vm.islandTop == 9)
        // Other Macs: nothing changes.
        let notch = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        #expect(notch.capsuleInsets == (0, 0) && notch.capsuleContentOffset == 0)
    }
}
