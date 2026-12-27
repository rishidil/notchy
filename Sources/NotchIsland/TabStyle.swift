import Foundation
import CoreGraphics

/// How big the tab buttons in the open island are (Settings → Features → Notch → Tab buttons).
/// Automatic is Large on Macs with Apple's Dynamic Island and Standard on every other Mac.
enum TabStyle: String, CaseIterable, Identifiable {
    case automatic, large, standard

    static let defaultsKey = "tabStyle"
    static let fallback: TabStyle = .automatic

    var id: String { rawValue }

    /// The saved choice; unknown or missing values mean Automatic.
    static func load(_ defaults: UserDefaults = AppDefaults.store) -> TabStyle {
        defaults.string(forKey: defaultsKey).flatMap(TabStyle.init(rawValue:)) ?? fallback
    }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .large: "Large"
        case .standard: "Standard"
        }
    }

    /// Whether the big tab buttons show, given whether this Mac has Apple's Dynamic Island.
    func isLarge(dynamicIsland: Bool) -> Bool {
        switch self {
        case .automatic: dynamicIsland
        case .large: true
        case .standard: false
        }
    }
}

/// Where the tab buttons go on a Mac without Apple's Dynamic Island (a notch, or no notch at all).
/// Standard buttons always sit on either side of the notch. Large buttons do too, as long as they all fit there at the
/// widest the open island gets; otherwise they get their own row under the top band, like the Dynamic Island layout.
enum TabBarLayout {
    /// The narrowest the open island gets on a Mac without a Dynamic Island.
    static let minWidth: CGFloat = 640
    /// Room kept free at either end of the top band, around the buttons.
    static let sidePadding: CGFloat = 22
    /// What the open island adds around the buttons beside the notch (22 outer padding + 12 breathing room).
    static let sideMargin: CGFloat = 34

    /// The island width that puts all the tabs beside the notch, before it's capped at `maxWidth`.
    static func besideWidth(tabCount: Int, slot: CGFloat, notchWidth: CGFloat, trailingReserve: CGFloat) -> CGFloat {
        let side = ceil((CGFloat(tabCount) * slot + trailingReserve) / 2) + slot
        return max(minWidth, notchWidth + 2 * (side + sideMargin))
    }

    /// Do all the tabs fit beside the notch without making the island wider than `maxWidth`?
    static func fitsBeside(tabCount: Int, slot: CGFloat, notchWidth: CGFloat, trailingReserve: CGFloat, maxWidth: CGFloat) -> Bool {
        besideWidth(tabCount: tabCount, slot: slot, notchWidth: notchWidth, trailingReserve: trailingReserve) <= maxWidth
    }

    /// How many buttons fit on the left of the notch and on the right (the right also holds the battery and the gear)
    /// in an island `width` wide.
    static func capacity(width: CGFloat, notchWidth: CGFloat, slot: CGFloat, trailingReserve: CGFloat) -> (left: Int, right: Int) {
        let side = (width - notchWidth) / 2 - sideMargin
        return (max(0, Int(side / slot)), max(0, Int((side - trailingReserve) / slot)))
    }

    /// The island width when the tabs have their own row: wide enough for the buttons, and for the title, the battery
    /// and the gear either side of the notch above them.
    static func rowWidth(tabCount: Int, slot: CGFloat, notchWidth: CGFloat, controlsWidth: CGFloat) -> CGFloat {
        let tabs = CGFloat(tabCount) * slot + 2 * sidePadding
        let band = notchWidth + 2 * (controlsWidth + sidePadding)
        return max(minWidth, tabs, band)
    }
}

/// The open island's size on a Mac without a Dynamic Island, as pure functions of what the layout depends on, so the
/// view model, the window and the tests all use the same numbers. With Standard tabs every value is exactly what it was
/// before the Tab buttons setting existed.
enum NotchSizing {
    /// The panel's height: room for the tallest open island (Home with the brief) and its shadow.
    static let baseCanvasHeight: CGFloat = 420
    /// What the panel keeps free under the tallest open island.
    static let shadowRoom: CGFloat = 48
    /// The tallest content under the header: Home with the brief above the tile grid and the content padding. The brief
    /// card at its tallest (130 + 10 pt) leaves the grid 176 pt; when the grid needs more, the brief shows as one line
    /// (34 + 10 pt), which leaves room for the whole standard layout (checked in `HomeTilesIslandTests`).
    static let tallestBody: CGFloat = 340
    /// The top band is at least this tall with Large tabs: the 38 pt gear and tabs, plus 3 pt either side.
    static let largeBandHeight: CGFloat = NotchViewModel.islandButtonSize + 6

    /// A tab button's width (the slot adds the 2 pt between buttons).
    static func buttonWidth(largeTabs: Bool, tabCount: Int) -> CGFloat {
        if largeTabs { return NotchViewModel.islandButtonSize }
        return tabCount > 9 ? 25 : (tabCount > 7 ? 27 : 30)
    }

    /// Room kept on the right of the header for the battery readout and the gear. The same at both sizes: the big gear's
    /// extra 16 pt fits in the room the layout leaves around the buttons (checked against the real widths in the tests).
    static func trailingReserve(largeTabs: Bool) -> CGFloat {
        NotchViewModel.headerTrailingReserve
    }

    /// The height of the header when the tabs sit in the top band. Large tabs need more than the notch's own height.
    static func headerHeight(hasDynamicIsland: Bool, largeTabs: Bool, bandHeight: CGFloat) -> CGFloat {
        hasDynamicIsland || !largeTabs ? bandHeight : max(bandHeight, largeBandHeight)
    }

    /// Large tabs that don't all fit beside the notch get a row of their own. Standard tabs never do.
    static func tabsInOwnRow(largeTabs: Bool, tabCount: Int, notchWidth: CGFloat) -> Bool {
        guard largeTabs else { return false }
        let slot = buttonWidth(largeTabs: true, tabCount: tabCount) + 2
        return !TabBarLayout.fitsBeside(tabCount: tabCount, slot: slot, notchWidth: notchWidth,
                                        trailingReserve: trailingReserve(largeTabs: true), maxWidth: NotchViewModel.maxExpandedWidth)
    }

    /// The open island's width.
    static func width(largeTabs: Bool, tabCount: Int, notchWidth: CGFloat) -> CGFloat {
        let slot = buttonWidth(largeTabs: largeTabs, tabCount: tabCount) + 2
        if tabsInOwnRow(largeTabs: largeTabs, tabCount: tabCount, notchWidth: notchWidth) {
            return TabBarLayout.rowWidth(tabCount: tabCount, slot: slot, notchWidth: notchWidth, controlsWidth: IslandLayout.controlsWidth)
        }
        return min(NotchViewModel.maxExpandedWidth,
                   TabBarLayout.besideWidth(tabCount: tabCount, slot: slot, notchWidth: notchWidth,
                                            trailingReserve: trailingReserve(largeTabs: largeTabs)))
    }

    /// The open island's height: the header, the tab row if there is one, and the tab's content.
    static func height(headerHeight: CGFloat, tabsInOwnRow: Bool, body: CGFloat) -> CGFloat {
        headerHeight + (tabsInOwnRow ? NotchViewModel.islandTabRowHeight : 0) + body
    }

    /// The panel's height. 370 pt unless large tabs have a row of their own, which makes the open island taller.
    static func canvasHeight(headerHeight: CGFloat, tabsInOwnRow: Bool) -> CGFloat {
        guard tabsInOwnRow else { return baseCanvasHeight }
        return max(baseCanvasHeight, height(headerHeight: headerHeight, tabsInOwnRow: true, body: tallestBody) + shadowRoom)
    }
}

/// Tells a drag of files (which opens the drop tiles) from a click or a window drag, using the drag pasteboard's
/// change count. A drag only carries files when the pasteboard changed after the button went down, so every press has
/// to refresh the baseline, including presses in Notchy's own panel (the global mouse monitor never sees those) and
/// the end of a drop, or the files from the last drop would look like a new drag.
struct DragClassifier {
    static func approachFrame(screen: CGRect) -> CGRect {
        CGRect(x: screen.midX - 190, y: screen.maxY - 140, width: 380, height: 140)
    }

    static func shouldArm(at point: CGPoint, screen: CGRect) -> Bool {
        !screen.isEmpty && point.y <= screen.maxY && point.y >= screen.minY &&
            approachFrame(screen: screen).insetBy(dx: -240, dy: -240).contains(point)
    }

    /// How far the pointer must travel with the button held before it counts as a drag. A plain click never arms the
    /// drop receiver, so it can't be left under the pointer to swallow the second click of a double-click.
    static let dragSlop: CGFloat = 4

    /// Arm the drop receiver for a press that has become a drag near the island, never for a click held in place.
    /// `pressedAt` is where the button went down (nil when Notchy didn't see the press). A drag whose pasteboard
    /// changed since the press (text, a link, another app's drag) isn't Finder's: it's left to the window below.
    static func shouldArm(at point: CGPoint, screen: CGRect, pressedAt: CGPoint?, pasteboardChanged: Bool = false) -> Bool {
        guard !pasteboardChanged, let pressedAt,
              hypot(point.x - pressedAt.x, point.y - pressedAt.y) >= dragSlop else { return false }
        return shouldArm(at: point, screen: screen)
    }

    /// Open early for files only. This area never accepts a drop by itself.
    static func approachesIsland(_ point: CGPoint, screen: CGRect, fileDrag: Bool) -> Bool {
        guard fileDrag, !screen.isEmpty else { return false }
        let area = approachFrame(screen: screen)
        return point.y >= area.minY && point.y <= area.maxY && abs(point.x - area.midX) <= area.width / 2
    }

    private(set) var baseline: Int
    private var classified = -1
    private var hasFiles = false

    init(baseline: Int) { self.baseline = baseline }

    /// The button went down (anywhere), or a drop was handled: whatever is on the drag pasteboard now isn't a new drag.
    mutating func reset(to count: Int) { baseline = count }

    /// Is the button-down pointer dragging files? `carriesFiles` is only asked once per pasteboard generation.
    mutating func isFileDrag(count: Int, carriesFiles: () -> Bool) -> Bool {
        guard count != baseline else { return false }
        if count != classified {
            classified = count
            hasFiles = carriesFiles()
        }
        return hasFiles
    }
}
