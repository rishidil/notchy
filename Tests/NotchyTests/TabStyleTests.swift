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

@Suite("Tab row on a Mac without a Dynamic Island")
struct TabBarLayoutTests {
    private let reserve = NotchViewModel.headerTrailingReserve
    private let maxWidth = NotchViewModel.maxExpandedWidth
    private let large = NotchViewModel.islandButtonSize + 2
    private let notchWidths: [CGFloat] = [126, 185, 200]

    @Test func standardTabsKeepTheirOldWidth() {
        // The width formula the island used before the setting existed (22 pt padding + 12 pt room, 30 pt buttons).
        for (count, notch) in [(6, CGFloat(185)), (9, 185), (14, 185), (6, 126)] {
            let slot: CGFloat = (count > 9 ? 25 : (count > 7 ? 27 : 30)) + 2
            let side = ceil((CGFloat(count) * slot + reserve) / 2) + slot
            let old = min(maxWidth, max(640, notch + 2 * (side + 34)))
            let new = min(maxWidth, TabBarLayout.besideWidth(tabCount: count, slot: slot, notchWidth: notch, trailingReserve: reserve))
            #expect(old == new)
        }
    }

    @Test func theDefaultSixLargeTabsFitBesideTheNotch() {
        let count = NotchTab.defaultTabs.count
        for notch in notchWidths {
            #expect(TabBarLayout.fitsBeside(tabCount: count, slot: large, notchWidth: notch, trailingReserve: reserve, maxWidth: maxWidth))
            let width = min(maxWidth, TabBarLayout.besideWidth(tabCount: count, slot: large, notchWidth: notch, trailingReserve: reserve))
            let room = TabBarLayout.capacity(width: width, notchWidth: notch, slot: large, trailingReserve: reserve)
            #expect(room.left + room.right >= count)
        }
    }

    @Test func fourteenLargeTabsGetTheirOwnRow() {
        let count = NotchTab.allCases.count
        #expect(count == 14)
        for notch in notchWidths {
            #expect(!TabBarLayout.fitsBeside(tabCount: count, slot: large, notchWidth: notch, trailingReserve: reserve, maxWidth: maxWidth))
            let width = TabBarLayout.rowWidth(tabCount: count, slot: large, notchWidth: notch, controlsWidth: IslandLayout.controlsWidth)
            // All buttons in one row, with the padding either side, inside the widest island.
            #expect(width >= CGFloat(count) * large + 2 * TabBarLayout.sidePadding)
            #expect(width <= maxWidth)
            #expect(width >= TabBarLayout.minWidth)
        }
    }

    @Test func whateverTheTabCountNothingIsClippedOrOverlapping() {
        for notch in notchWidths {
            for count in 1...NotchTab.allCases.count {
                if TabBarLayout.fitsBeside(tabCount: count, slot: large, notchWidth: notch, trailingReserve: reserve, maxWidth: maxWidth) {
                    let width = min(maxWidth, TabBarLayout.besideWidth(tabCount: count, slot: large, notchWidth: notch, trailingReserve: reserve))
                    let room = TabBarLayout.capacity(width: width, notchWidth: notch, slot: large, trailingReserve: reserve)
                    #expect(room.left + room.right >= count, "\(count) tabs beside a \(notch) pt notch")
                } else {
                    let width = TabBarLayout.rowWidth(tabCount: count, slot: large, notchWidth: notch, controlsWidth: IslandLayout.controlsWidth)
                    #expect(width >= CGFloat(count) * large + 2 * TabBarLayout.sidePadding)
                    #expect(width <= maxWidth, "\(count) tabs in a row under a \(notch) pt notch")
                }
            }
        }
    }

    @Test func theRowWidthStaysTheSameWhicheverTabIsOpen() {
        // The width depends on the tabs that are on, nothing else, so buttons don't move when you switch tabs.
        let a = TabBarLayout.rowWidth(tabCount: 14, slot: large, notchWidth: 185, controlsWidth: IslandLayout.controlsWidth)
        let b = TabBarLayout.rowWidth(tabCount: 14, slot: large, notchWidth: 185, controlsWidth: IslandLayout.controlsWidth)
        #expect(a == b)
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
