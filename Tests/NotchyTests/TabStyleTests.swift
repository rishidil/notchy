import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("Tab buttons setting")
struct TabStyleTests {
    private func defaults() -> UserDefaults {
        let name = "NotchyTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func automaticIsLargeOnlyWithADynamicIsland() {
        #expect(TabStyle.automatic.isLarge(dynamicIsland: true))
        #expect(!TabStyle.automatic.isLarge(dynamicIsland: false))
    }

    @Test func largeAndStandardOverrideTheMac() {
        for island in [true, false] {
            #expect(TabStyle.large.isLarge(dynamicIsland: island))
            #expect(!TabStyle.standard.isLarge(dynamicIsland: island))
        }
    }

    @Test func defaultsToAutomaticAndKeepsTheChoice() {
        let d = defaults()
        #expect(TabStyle.load(d) == .automatic)
        for style in TabStyle.allCases {
            d.set(style.rawValue, forKey: TabStyle.defaultsKey)
            #expect(TabStyle.load(d) == style)
        }
    }

    @Test func anUnknownSavedValueFallsBackToAutomatic() {
        let d = defaults()
        d.set("huge", forKey: TabStyle.defaultsKey)
        #expect(TabStyle.load(d) == .automatic)
        d.set(3, forKey: TabStyle.defaultsKey)
        #expect(TabStyle.load(d) == .automatic)
    }

    @Test func choicesAreNamedInPlainWords() {
        #expect(TabStyle.allCases.map(\.title) == ["Automatic", "Large", "Standard"])
        #expect(TabStyle.allCases.first == .automatic)
    }
}

/// What the origin/main (1.19.0) layout did on a Mac without a Dynamic Island, written out by hand.
private enum Original {
    static func width(tabCount: Int, notchWidth: CGFloat) -> CGFloat {
        let button: CGFloat = tabCount > 9 ? 25 : (tabCount > 7 ? 27 : 30)
        let slot = button + 2
        let side = ceil((CGFloat(tabCount) * slot + 96) / 2) + slot
        return min(740, max(640, notchWidth + 2 * (side + 34)))
    }
    /// The notch's own height, plus the tab's content (the tallest is Home with the brief card: 290).
    static func height(notchHeight: CGFloat, body: CGFloat) -> CGFloat { notchHeight + body }
    static let canvasHeight: CGFloat = 370
}

@Suite("Tab buttons: Macs without a Dynamic Island")
struct TabBarLayoutTests {
    private let maxWidth = NotchViewModel.maxExpandedWidth
    private let large = NotchViewModel.islandButtonSize + 2
    /// 36 is a Mac (or display) without a notch (IslandDisplay); 185 and 200 are notches.
    private let notchWidths: [CGFloat] = [36, 185, 200]
    /// The top band: 24 on a display without a notch, the notch's height on a Mac with one.
    private let bands: [CGFloat] = [24, 32, 38]
    private let counts = Array(1...NotchTab.allCases.count)

    private var largeReserve: CGFloat { NotchSizing.trailingReserve(largeTabs: true) }

    /// The real width of the battery readout and the gear at the largest the readout gets ("100%" and the charging
    /// battery), measured with the same fonts the header uses.
    private func trailingWidth(gear: CGFloat) -> CGFloat {
        let text = ("100%" as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)]).width
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let symbol = NSImage(systemSymbolName: "battery.100percent.bolt", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)?.size.width ?? 30
        return ceil(text) + 4 + ceil(symbol) + 8 + gear
    }

    // MARK: Automatic changes nothing

    @Test func automaticOnAMacWithoutADynamicIslandIsExactlyWhatItWas() {
        for style in [TabStyle.automatic, .standard] {
            let large = style.isLarge(dynamicIsland: false)
            #expect(!large)
            for band in bands {
                for notch in notchWidths {
                    for count in counts {
                        #expect(NotchSizing.headerHeight(hasDynamicIsland: false, largeTabs: large, bandHeight: band) == band)
                        let ownRow = NotchSizing.tabsInOwnRow(largeTabs: large, tabCount: count, notchWidth: notch)
                        #expect(!ownRow)
                        #expect(NotchSizing.width(largeTabs: large, tabCount: count, notchWidth: notch) == Original.width(tabCount: count, notchWidth: notch),
                                "\(count) tabs, \(notch) pt notch")
                        for body in [162, 190, 252, 290] as [CGFloat] {
                            #expect(NotchSizing.height(headerHeight: band, tabsInOwnRow: ownRow, body: body) == Original.height(notchHeight: band, body: body))
                        }
                        #expect(NotchSizing.canvasHeight(headerHeight: band, tabsInOwnRow: ownRow) == NotchSizing.baseCanvasHeight)
                        #expect(NotchSizing.buttonWidth(largeTabs: large, tabCount: count) == (count > 9 ? 25 : (count > 7 ? 27 : 30)))
                    }
                }
            }
        }
        #expect(Original.canvasHeight == 370)
    }

    // MARK: Large tabs

    @Test func theDefaultSixLargeTabsFitBesideTheNotchAndClearIt() {
        let count = NotchTab.defaultTabs.count
        for notch in notchWidths {
            #expect(!NotchSizing.tabsInOwnRow(largeTabs: true, tabCount: count, notchWidth: notch), "\(notch) pt notch")
            expectClear(count: count, notch: notch)
        }
    }

    @Test func fourteenLargeTabsGetTheirOwnRow() {
        let count = NotchTab.allCases.count
        #expect(count == 14)
        for notch in notchWidths {
            #expect(NotchSizing.tabsInOwnRow(largeTabs: true, tabCount: count, notchWidth: notch))
            let width = NotchSizing.width(largeTabs: true, tabCount: count, notchWidth: notch)
            // All buttons in one row, with the padding either side, inside the widest island.
            #expect(width >= CGFloat(count) * large + 2 * TabBarLayout.sidePadding)
            #expect(width <= maxWidth)
            #expect(width >= TabBarLayout.minWidth)
        }
    }

    /// Whatever the tab count, the buttons are either all beside the notch (and the right-hand tabs, battery and gear
    /// clear it) or in a row that holds them all.
    @Test func whateverTheTabCountNothingIsClippedOrOverlapping() {
        for notch in notchWidths {
            for count in counts {
                let width = NotchSizing.width(largeTabs: true, tabCount: count, notchWidth: notch)
                #expect(width <= maxWidth, "\(count) tabs, \(notch) pt notch")
                if NotchSizing.tabsInOwnRow(largeTabs: true, tabCount: count, notchWidth: notch) {
                    #expect(width >= CGFloat(count) * large + 2 * TabBarLayout.sidePadding, "\(count) tabs in a row, \(notch) pt notch")
                    // The battery and the gear sit in the band above, either side of the notch.
                    #expect(trailingWidth(gear: 38) <= IslandLayout.controlsWidth)
                    #expect(trailingWidth(gear: 38) <= (width - notch) / 2 - TabBarLayout.sidePadding)
                } else {
                    expectClear(count: count, notch: notch)
                }
            }
        }
    }

    /// The tabs that sit beside the notch (the split the header makes) fit on their side and clear the notch; on the
    /// right that includes the battery and the gear.
    private func expectClear(count: Int, notch: CGFloat, sourceLocation: SourceLocation = #_sourceLocation) {
        let width = NotchSizing.width(largeTabs: true, tabCount: count, notchWidth: notch)
        let room = TabBarLayout.capacity(width: width, notchWidth: notch, slot: large, trailingReserve: largeReserve)
        let left = min(count, max(1, max(room.left, count - room.right)))
        let right = count - left
        let side = (width - notch) / 2 - TabBarLayout.sideMargin // the edge padding, and 12 pt of air beside the notch
        let buttons: (Int) -> CGFloat = { CGFloat($0) * self.large - 2 } // 2 pt between buttons, none after the last
        #expect(buttons(left) <= side, "\(count) tabs: left group clips a \(notch) pt notch", sourceLocation: sourceLocation)
        let rightGroup = (right > 0 ? buttons(right) + 8 : 0) + trailingWidth(gear: 38)
        #expect(rightGroup <= side, "\(count) tabs: right group (\(rightGroup) pt) clips a \(notch) pt notch (\(side) pt)", sourceLocation: sourceLocation)
    }

    @Test func theIslandIsNeverNarrowerThanItsMinimumOrWiderThanItsMaximum() {
        for large in [true, false] {
            for notch in notchWidths {
                for count in counts {
                    let width = NotchSizing.width(largeTabs: large, tabCount: count, notchWidth: notch)
                    #expect(width >= TabBarLayout.minWidth && width <= maxWidth, "\(count) tabs, \(notch) pt notch")
                }
            }
        }
    }

    // MARK: Header and window height

    @Test func largeTabsAlwaysHaveABandTallEnoughForTheGear() {
        for band in bands {
            let header = NotchSizing.headerHeight(hasDynamicIsland: false, largeTabs: true, bandHeight: band)
            #expect(header >= NotchViewModel.islandButtonSize + 6, "band \(band)")
            #expect(header >= band)
        }
        // With a Dynamic Island the band already is (that height isn't touched).
        #expect(NotchSizing.headerHeight(hasDynamicIsland: true, largeTabs: true, bandHeight: 44) == 44)
        #expect(NotchSizing.headerHeight(hasDynamicIsland: true, largeTabs: false, bandHeight: 44) == 44)
    }

    @Test func theWindowIsOnlyTheBaseHeightUnlessLargeTabsGetARowAndNeverCutsTheIslandOff() {
        let base = NotchSizing.baseCanvasHeight, tallest = NotchSizing.tallestBody
        for band in bands {
            let header = NotchSizing.headerHeight(hasDynamicIsland: false, largeTabs: true, bandHeight: band)
            // Beside the notch: the same base height.
            #expect(NotchSizing.canvasHeight(headerHeight: header, tabsInOwnRow: false) == base)
            // (The island's shadow reaches 22 pt below it: a 16 pt blur and a 6 pt offset.)
            #expect(NotchSizing.height(headerHeight: header, tabsInOwnRow: false, body: tallest) + 22 <= base)
            // In a row of their own: the tallest island plus its shadow room.
            let tall = NotchSizing.canvasHeight(headerHeight: header, tabsInOwnRow: true)
            #expect(tall > base)
            #expect(tall >= NotchSizing.height(headerHeight: header, tabsInOwnRow: true, body: tallest) + NotchSizing.shadowRoom)
        }
    }

    @Test func aDynamicIslandWithStandardTabsUsesTheSmallerSlot() {
        let tabs = NotchTab.defaultTabs
        let standard: CGFloat = 32
        let big = IslandLayout.panelWidth(tabs: tabs, gap: 184, floating: false, dropActions: false)
        let small = IslandLayout.panelWidth(tabs: tabs, gap: 184, floating: false, dropActions: false, slot: standard)
        #expect(small <= big)
        // The default is the large slot, as before.
        #expect(big == IslandLayout.panelWidth(tabs: tabs, gap: 184, floating: false, dropActions: false, slot: large))
    }
}

@Suite("Drag classification")
struct DragClassifierTests {
    @Test func aDragStartedAfterThePressCarriesFilesOrNot() {
        var drag = DragClassifier(baseline: 10)
        #expect(!drag.isFileDrag(count: 10) { Issue.record("nothing changed"); return true })
        #expect(drag.isFileDrag(count: 11) { true })
        var other = DragClassifier(baseline: 10)
        #expect(!other.isFileDrag(count: 11) { false })
    }

    @Test func theTypesAreCheckedOncePerDrag() {
        var drag = DragClassifier(baseline: 1)
        var asked = 0
        for _ in 0..<5 { _ = drag.isFileDrag(count: 2) { asked += 1; return true } }
        #expect(asked == 1)
    }

    /// Drop files, then press a tab and slide across the bar: the files from the drop must not look like a new drag.
    @Test func filesFromTheLastDropAreNotANewDragOncePressedAgain() {
        var drag = DragClassifier(baseline: 5)
        #expect(drag.isFileDrag(count: 6) { true }) // the drop
        #expect(drag.isFileDrag(count: 6) { true }) // (still the same drag until the button goes down again)
        drag.reset(to: 6) // a press in Notchy's panel, or the drop being handled
        #expect(!drag.isFileDrag(count: 6) { Issue.record("not a new drag"); return true })
        // A genuinely new drag still works afterwards, and a text drag doesn't.
        #expect(drag.isFileDrag(count: 7) { true })
        #expect(!drag.isFileDrag(count: 8) { false })
    }
}
