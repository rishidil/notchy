import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

/// Live activities beside Apple's Dynamic Island: one line, an icon and a number right next to Apple's pill.
@Suite("Live activities that fit the Dynamic Island", .serialized)
struct IslandCompactTests {
    private let score = SportsLine(symbol: "hockey.puck.fill", text: "BOS 3 – 2 NYR · 2nd 12:41", score: "3–2")

    // MARK: A real island: what's going on → what shows → how big

    /// A model laid out like the MacBook Pro this was reported on: a 45 pt band, Apple's pill read as 9 to 40 pt.
    @MainActor private func island(dynamicIsland: Bool = true, keepAgentsSmall: Bool = false, size: NotchSize = .large,
                                   _ setup: (NotchViewModel) -> Void) -> NotchViewModel {
        let vm = NotchViewModel(hasDynamicIsland: dynamicIsland, isolatedForTests: true)
        vm.notchSize = CGSize(width: 59, height: dynamicIsland ? 45 : 32)
        if dynamicIsland { vm.applyIsland(.init(width: 60, bottom: 40, top: 9), animation: .linear(duration: 0)) }
        vm.demoSetAgentsCompact(keepAgentsSmall) // off: the setup it was reported with
        vm.setDemoTabs([.home, .claude, .agents, .sports])
        if size != .large {
            var config = MinimalConfig()
            config.size = size
            for kind in NotchActivityKind.choices { config.set(kind, on: true, for: size, largeTabs: Set(vm.largeNotchTabs)) }
            vm.minimal = config
            vm.demoSetSize(size)
        }
        setup(vm)
        return vm
    }

    @MainActor private static func agents(_ vm: NotchViewModel) { vm.agents.applyDemo() }
    @MainActor private static func waiting(_ vm: NotchViewModel) { vm.agents.applyDemo(); vm.agents.applyDemoWaiting(question: false) }
    @MainActor private static func ai(_ vm: NotchViewModel) { vm.assistant.demoStreaming() }
    @MainActor private static func game(_ vm: NotchViewModel) { DemoData.applySports(to: vm, now: Date()) }

    @Test @MainActor func agentsAIAndScoresAreOneCapsuleAsTallAsTheBand() {
        for size in [NotchSize.large, .medium] {
            for keepSmall in [false, true] {
                for (name, setup) in [("agents", Self.agents), ("waiting", Self.waiting), ("AI", Self.ai), ("score", Self.game)] {
                    let vm = island(keepAgentsSmall: keepSmall, size: size, setup)
                    #expect(vm.activity != .none, "\(name) \(size)")
                    #expect(!vm.showsLineBelow, "\(name) \(size)")
                    // Exactly the band's height (no second line), as wide as Apple's island plus the two side slots.
                    #expect(vm.collapsedSize == CGSize(width: vm.centerGap + 2 * vm.sideWidth, height: vm.bandHeight),
                            "\(name) \(size) keepSmall: \(keepSmall)")
                }
            }
        }
    }

    @Test @MainActor func theScoreIsBesideTheIslandNotUnderIt() {
        let vm = island(Self.game)
        guard case .sports(let line) = vm.activity else { Issue.record("no live game: \(vm.activity)"); return }
        #expect(line.score == "3–2")
        #expect(SportsLine.scoreFits("3–2", slot: vm.sideWidth, medium: false))
    }

    @Test @MainActor func longThreadAndProjectNamesNeverWidenTheCapsule() {
        // The demo's threads have long titles ("Fix the checkout flow bug", "Add rate limiting to /login"). Beside
        // Apple's island they stay in the Agents tab: the capsule is the same size working or waiting.
        let working = island(Self.agents), needsYou = island(Self.waiting)
        #expect(working.collapsedSize == needsYou.collapsedSize)
        #expect(working.agents.threads.contains { $0.title.count > 20 })
        // The closed activity carries counts only, however many there are.
        var i = NotchViewModel.ActivityInputs(hasDynamicIsland: true)
        i.agentsRunning = 37
        #expect(NotchViewModel.activity(i) == .agents(running: 37, waiting: 0))
        i.agentsWaiting = 2
        #expect(NotchViewModel.activity(i) == .agents(running: 37, waiting: 2))
    }

    @Test @MainActor func wordsThatMatterStillGetTheirSlimLine() {
        let toast = island { vm in _ = vm.show(.toast(symbol: "checkmark.circle.fill", text: "Path copied", tint: .green), for: 60) }
        defer { toast.dismissTransient() }
        #expect(toast.collapsedSize.height > toast.bandHeight)
        let notification = island { vm in _ = vm.show(.notification(DemoData.messageItem), for: 60) }
        defer { notification.dismissTransient() }
        #expect(notification.collapsedSize.height > notification.bandHeight)
    }

    @Test @MainActor func otherMacsKeepTheirLineUnderTheNotch() {
        // "Keep agents small" off: agents, the AI and a score each add a line under a regular notch, as before.
        for (name, setup) in [("agents", Self.agents), ("AI", Self.ai), ("score", Self.game)] {
            let vm = island(dynamicIsland: false, setup)
            #expect(vm.showsLineBelow, "\(name)")
            #expect(vm.collapsedSize.height > vm.bandHeight, "\(name)")
        }
        // With it on (the default), agents stay a dot beside the notch.
        let small = island(dynamicIsland: false, keepAgentsSmall: true, Self.agents)
        #expect(!small.showsLineBelow && small.collapsedSize.height == small.bandHeight)
        // Medium keeps the score line under a regular notch.
        #expect(MinimalLayout.rowHeight(.medium, activity: .sports(score)) == 22)
        #expect(MinimalLayout.rowHeight(.medium, activity: .sports(score), dynamicIsland: true) == 0)
    }

    @Test func theRuleItself() {
        for island in [true, false] {
            #expect(NotchViewModel.largeLineBelow(.claude, dynamicIsland: island, agentsCompact: true) == !island)
            #expect(NotchViewModel.largeLineBelow(.sports(score), dynamicIsland: island, agentsCompact: true) == !island)
            #expect(NotchViewModel.largeLineBelow(.agents(running: 1, waiting: 0), dynamicIsland: island, agentsCompact: false) == !island)
            #expect(!NotchViewModel.largeLineBelow(.agents(running: 1, waiting: 0), dynamicIsland: island, agentsCompact: true))
        }
    }

    // MARK: Black and Liquid Glass

    @Test @MainActor func theOneLineCapsuleIsPlainBlackInBothLooks() {
        // Glass shows only on a raised island (open, or taller than the band). The one-line capsule is exactly the
        // band's height, so it's drawn plain black like the closed notch in both looks, flush with Apple's black pill.
        for setup in [Self.agents, Self.ai, Self.game] {
            let vm = island(setup)
            let raised = vm.isExpanded || vm.collapsedSize.height > vm.bandHeight
            #expect(!raised)
            for look in IslandLook.allCases { #expect(!IslandLook.drawsGlass(look: look, raised: raised)) }
        }
        #expect(IslandLook.drawsGlass(look: .glass, raised: true))
        #expect(!IslandLook.drawsGlass(look: .black, raised: true))
    }

    // MARK: The parts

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

    @Test func theCountAndTheScoreFitTheSideSlot() {
        func width(_ text: String, _ size: CGFloat) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)]).width
        }
        // Beside Apple's island the band is at least 32 pt (`DynamicIsland.placement`); this Mac's is 45.
        for band: CGFloat in [32, 38, 45] {
            let large = MinimalLayout.sideWidth(.large, notchHeight: band, dynamicIsland: true)
            let medium = MinimalLayout.sideWidth(.medium, notchHeight: band)
            // The dot and a count up to 99 (12 pt), with 2 pt clear at each end.
            for count in [2, 9, 12, 99] { #expect(7 + 3 + width("\(count)", 12) <= large - 4, "\(count) band \(band)") }
            // Everyday scores always fit, at Large and Medium.
            for text in ["3–2", "10–9", "21–17"] {
                #expect(SportsLine.scoreFits(text, slot: large, medium: false), "\(text) band \(band)")
                #expect(SportsLine.scoreFits(text, slot: medium, medium: true), "\(text) band \(band)")
            }
        }
        // A three-figure score fits this Mac's 45 pt band, even at full size.
        let wide = MinimalLayout.sideWidth(.large, notchHeight: 45, dynamicIsland: true)
        #expect(width("102–98", SportsLine.compactFont(medium: false)) <= wide - 4)
        #expect(SportsLine.scoreFits("102–98", slot: wide, medium: false))
        // Beside a 32 pt band it can't fit even at 9.5 pt, so it's left out cleanly (just the sport's icon), not cut off.
        #expect(!SportsLine.scoreFits("102–98", slot: MinimalLayout.sideWidth(.large, notchHeight: 32, dynamicIsland: true), medium: false))
        // The shrink never goes below 9.5 pt.
        for medium in [false, true] {
            #expect(SportsLine.compactFont(medium: medium) * SportsLine.compactMinimumScale(medium: medium) >= 9.5)
        }
    }

    @Test func theShapeInsets() {
        let capsule: (top: CGFloat, bottom: CGFloat) = (8.5, 5)
        #expect(NotchViewModel.shapeInsets(dynamicIsland: true, floating: false, compact: true, capsule: capsule) == (8.5, 5))
        // Taller than the band (open, or a line underneath): 3 pt at the top, as before.
        #expect(NotchViewModel.shapeInsets(dynamicIsland: true, floating: false, compact: false, capsule: capsule) == (3, 0))
        // Below a grown Apple island, or on other Macs: none.
        #expect(NotchViewModel.shapeInsets(dynamicIsland: true, floating: true, compact: true, capsule: capsule) == (0, 0))
        #expect(NotchViewModel.shapeInsets(dynamicIsland: false, floating: false, compact: false, capsule: capsule) == (0, 0))
        // The insets animate with the radii, so the capsule glides between sizes.
        var shape = NotchShape(topRadius: 0, bottomRadius: 20, topInset: 3, bottomInset: 0, compact: true)
        shape.animatableData = .init(.init(0, 20), .init(8.5, 5))
        #expect(shape.topInset == 8.5 && shape.bottomInset == 5)
        let path = shape.path(in: CGRect(x: 0, y: 0, width: 300, height: 45))
        #expect(path.boundingRect.minY == 8.5 && path.boundingRect.maxY == 40)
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
        // No reading at all (Apple's island not found): the bottom edge falls back to the band, so the old top edge is
        // dropped too, and the capsule goes back to its 3 pt insets instead of hanging below Apple's pill, off-center.
        vm.applyIsland(nil, animation: .linear(duration: 0))
        #expect(vm.islandTop == nil)
        #expect(vm.islandBottom == vm.bandHeight)
        #expect(vm.capsuleInsets == (3, 3))
        #expect(vm.capsuleContentOffset == 0)
        // Even if a top edge were known, a bottom at the band's edge is a fallback, not Apple's pill.
        #expect(NotchViewModel.capsuleInsets(band: 45, islandTop: 9, islandBottom: 45) == (3, 3))
        // The next good reading fits it again.
        vm.applyIsland(.init(width: 60, bottom: 40, top: 9), animation: .linear(duration: 0))
        #expect(vm.capsuleInsets == (8.5, 5))
        // Other Macs: nothing changes.
        let notch = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        #expect(notch.capsuleInsets == (0, 0) && notch.capsuleContentOffset == 0)
    }
}
