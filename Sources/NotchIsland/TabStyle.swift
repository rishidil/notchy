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
    static func load(_ defaults: UserDefaults = .standard) -> TabStyle {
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
