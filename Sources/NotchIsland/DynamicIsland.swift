import AppKit
import CoreGraphics

/// MacBook Pros with a PROLED XDR display have Apple's own Dynamic Island where the notch used to be. macOS draws it
/// above every window and shows its own live activities in it (Now Playing, volume and brightness, calls), so Notchy
/// builds around it instead of competing with it:
/// - the open island keeps the middle of its top band free for Apple's island and puts the tabs beside it (split left
///   and right of the gap, like the notch layout). Only when they don't fit there do they get their own row below;
/// - the open island hugs its content: Home is a single column (Apple's island already has Now Playing), so it's
///   narrower and as tall as it needs to be, and it grows only as wide as the tabs and Apple's island need;
/// - when Apple's island grows tall (an open Now Playing, a call), everything slides below it and moves back up when
///   it shrinks (`contentInset`), so Apple's island never covers the tabs or the content;
/// - Notchy's live activities sit beside Apple's island, sized to its current width;
/// - volume, brightness and music are left to Apple's island, so they don't show twice;
/// - when idle Notchy draws nothing (push the pointer to the top of the screen to open it).
///
/// There's no public API for the island, so it's detected by model, and its current frame is read from the window list
/// (when Notchy opens, every ~0.4 s while it stays open, and when something changes what Apple's island shows; never
/// while idle or while the display sleeps).
///
/// Development: `defaults write dev.notchisland.app simulateDynamicIsland -bool YES` draws a stand-in for Apple's island
/// on any Mac, and `simulateDynamicIslandExpanded -bool YES` makes it as large as an open Now Playing (330×190 pt).
/// Both go through the same measuring path, so `--demo --snapshots` shows the slide-below layout.
enum DynamicIsland {
    /// MacBook Pro (14-inch and 16-inch PROLED XDR, M5 Pro or M5 Max), from Apple's "Identify your MacBook Pro model".
    static let models: Set<String> = ["Mac17,10", "Mac17,11", "Mac17,12", "Mac17,13"]

    /// `defaults write dev.notchisland.app dynamicIsland -string on|off` overrides detection (for new models, or to
    /// try the layout on any Mac). `simulateDynamicIsland` also draws a stand-in for Apple's island, for development.
    static func isPresent(model: String = modelIdentifier, defaults: UserDefaults = .standard) -> Bool {
        if defaults.bool(forKey: "simulateDynamicIsland") { return true }
        switch defaults.string(forKey: "dynamicIsland")?.lowercased() {
        case "on", "yes", "true": return true
        case "off", "no", "false": return false
        default: return models.contains(model)
        }
    }

    static var isSimulated: Bool { UserDefaults.standard.bool(forKey: "simulateDynamicIsland") }
    /// The stand-in grows to the size of an open Now Playing (needs `simulateDynamicIsland` too).
    static var isSimulatedExpanded: Bool { isSimulated && UserDefaults.standard.bool(forKey: "simulateDynamicIslandExpanded") }

    static var modelIdentifier: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    // MARK: Apple's island, as it is right now

    /// Extra room either side of Apple's island, so Notchy's content never touches it.
    static let margin: CGFloat = 10
    /// Used when the island's window can't be found and Apple is likely showing Now Playing (a wider island).
    static let estimatedNowPlayingWidth: CGFloat = 236

    /// Apple's island is pill-sized when it's closed, and up to a card (Now Playing open is about 330×190 pt) when it
    /// shows something. Anything wider or taller at the top center is some other window (a centered overlay, say).
    static let maxIslandWidth: CGFloat = 480
    static let maxIslandHeight: CGFloat = 320

    /// Apple's island and its stand-in, as macOS (or the simulator) reports it: its width and where its bottom edge is,
    /// measured down from the top of the screen.
    struct Measurement: Equatable {
        var width: CGFloat
        var bottom: CGFloat
    }

    /// The stand-in's top offset and size (`simulateDynamicIsland`): a closed pill in the menu bar, or Now Playing open.
    static let simulatedTop: CGFloat = 3
    static let simulatedExpandedSize = CGSize(width: 330, height: 190)

    static func simulatedMeasurement(cutout: CGFloat, bandHeight: CGFloat, musicPlaying: Bool, expanded: Bool) -> Measurement {
        if expanded {
            return Measurement(width: simulatedExpandedSize.width, bottom: simulatedTop + simulatedExpandedSize.height)
        }
        let width = musicPlaying ? max(cutout, estimatedNowPlayingWidth) : cutout
        return Measurement(width: width, bottom: bandHeight - simulatedTop)
    }

    // MARK: Sliding below Apple's island

    /// Content below the top band starts this far under Apple's island.
    static let slideGap: CGFloat = 8
    /// A pill that's a few points taller than the band doesn't count as growing.
    static let slideTolerance: CGFloat = 12

    /// How far the tabs and content move down so they start `slideGap` below Apple's island: 0 while its bottom is in
    /// (or within `slideTolerance` of) the top band, otherwise the part of the island that hangs below the band, plus
    /// the gap. `islandBottom` is measured from the top of the screen.
    static func contentInset(islandBottom: CGFloat, bandHeight: CGFloat) -> CGFloat {
        guard islandBottom > bandHeight + slideTolerance else { return 0 }
        return ceil(islandBottom + slideGap - bandHeight)
    }

    /// How wide a gap Notchy leaves for Apple's island.
    static func reservedWidth(cutout: CGFloat, measured: CGFloat?, musicPlaying: Bool) -> CGFloat {
        let island = measured ?? (musicPlaying ? max(cutout, estimatedNowPlayingWidth) : cutout)
        return ceil(max(cutout, island) + 2 * margin)
    }

    /// A window that looks like Apple's island: not ours, above the menu bar, horizontally centered on the screen,
    /// touching (or just under) its top edge, and pill-sized. Coordinates are CoreGraphics (top-left origin).
    struct WindowInfo: Equatable {
        var pid: pid_t
        var layer: Int
        var bounds: CGRect
        var alpha: Double
    }

    static func islandCandidates(_ windows: [WindowInfo], screenTopCG: CGFloat, screenMidX: CGFloat,
                                 screenWidth: CGFloat, ownPID: pid_t) -> [WindowInfo] {
        windows.filter { w in
            w.pid != ownPID
                && w.alpha > 0.01
                && w.layer > Int(CGWindowLevelForKey(.mainMenuWindow))
                && abs(w.bounds.midX - screenMidX) <= 6
                && w.bounds.minY - screenTopCG >= -1 && w.bounds.minY - screenTopCG <= 14
                && w.bounds.width >= 40 && w.bounds.width <= min(screenWidth * 0.6, maxIslandWidth)
                && w.bounds.height >= 14 && w.bounds.height <= maxIslandHeight
        }
    }

    /// The island among the candidates: the widest one (the tallest if there are several), as its width and bottom edge.
    static func island(in candidates: [WindowInfo], screenTopCG: CGFloat) -> Measurement? {
        guard let best = candidates.max(by: { ($0.bounds.width, $0.bounds.height) < ($1.bounds.width, $1.bounds.height) }) else { return nil }
        return Measurement(width: best.bounds.width, bottom: best.bounds.maxY - screenTopCG)
    }

    /// Apple's island on `screen` right now (its width and bottom edge), or nil if it can't be found. Reading the window
    /// list needs no permission (window titles, which need Screen Recording, aren't used). About a millisecond; called
    /// on demand, never while idle.
    static func measuredFrame(on screen: NSScreen) -> Measurement? {
        let windows = windowList()
        guard let primary = NSScreen.screens.first else { return nil }
        let topCG = primary.frame.maxY - screen.frame.maxY
        let found = islandCandidates(windows, screenTopCG: topCG, screenMidX: screen.frame.midX,
                                     screenWidth: screen.frame.width, ownPID: getpid())
        return island(in: found, screenTopCG: topCG)
    }

    static func windowList() -> [WindowInfo] {
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        return raw.compactMap { d in
            guard let pid = d[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = d[kCGWindowLayer as String] as? Int,
                  let b = d[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"] else { return nil }
            return WindowInfo(pid: pid, layer: layer,
                              bounds: CGRect(x: x, y: y, width: w, height: h),
                              alpha: d[kCGWindowAlpha as String] as? Double ?? 1)
        }
    }

    /// Windows in the top band of one screen (within its width, starting at or just under its top edge), for
    /// diagnostics. Coordinates are CoreGraphics (top-left origin).
    static func topBandWindows(_ windows: [WindowInfo], screenTopCG: CGFloat, screenMinX: CGFloat,
                               screenWidth: CGFloat, ownPID: pid_t) -> [WindowInfo] {
        windows.filter { w in
            w.pid != ownPID
                && w.bounds.minX >= screenMinX - 1 && w.bounds.maxX <= screenMinX + screenWidth + 1
                && w.bounds.width < screenWidth
                && w.bounds.minY - screenTopCG >= -1 && w.bounds.minY - screenTopCG <= 60
        }
    }

    /// For "Copy Diagnostics": what macOS reports about the top of the built-in screen, so the layout can be tuned for
    /// new models. Layers, positions and sizes only: no app names, window titles or contents.
    static func diagnostics(screen: NSScreen?) -> String {
        guard let screen else { return "Dynamic Island: no screen" }
        let insets = screen.safeAreaInsets
        let left = screen.auxiliaryTopLeftArea.map { "\(Int($0.width))×\(Int($0.height))" } ?? "none"
        let right = screen.auxiliaryTopRightArea.map { "\(Int($0.width))×\(Int($0.height))" } ?? "none"
        let topCG = (NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY) - screen.frame.maxY
        let near = topBandWindows(windowList(), screenTopCG: topCG, screenMinX: screen.frame.minX,
                                  screenWidth: screen.frame.width, ownPID: getpid())
            .prefix(12)
            .map { "    layer \($0.layer): x \(Int($0.bounds.minX)) y \(Int($0.bounds.minY)) \(Int($0.bounds.width))×\(Int($0.bounds.height))" }
        return """
        Dynamic Island: \(isPresent() ? "yes" : "no")\(isSimulated ? " (simulated)" : ""), model \(modelIdentifier)
          safe area top \(Int(insets.top)), aux left \(left), aux right \(right), menu bar \(Int(screen.frame.maxY - screen.visibleFrame.maxY))
          island measured: \(measuredFrame(on: screen).map { "\(Int($0.width))×\(Int($0.bottom)) pt (width × bottom edge)" } ?? "not found")
          windows at the top:
        \(near.isEmpty ? "    none" : near.joined(separator: "\n"))
        """
    }
}

/// How the open island is laid out around Apple's island. Pure functions, so the decisions are testable.
enum IslandLayout {
    /// The narrowest the open island gets with a Dynamic Island (Home, as one column, fits in it).
    static let minWidth: CGFloat = 480
    /// What the other tabs need (they were designed for this width and scroll when they have more than fits).
    static let contentMinWidth: CGFloat = 640
    /// Padding at either end of the top band, and a little slack between the tabs and Apple's island.
    static let bandPadding: CGFloat = 28
    /// Home's natural height is clamped to this range, so a misreading can never make the island tiny or huge.
    static let homeHeightRange: ClosedRange<CGFloat> = 150...460

    /// The width the open island needs for the tabs to sit beside Apple's island, split left and right of the gap, with
    /// the battery and the gear at the right end (the same arithmetic as the notch layout, "room for both groups").
    static func besideWidth(tabCount: Int, slot: CGFloat, gap: CGFloat) -> CGFloat {
        let side = ceil((CGFloat(tabCount) * slot + NotchViewModel.headerTrailingReserve) / 2) + slot
        return gap + 2 * (side + bandPadding)
    }

    /// Do the tabs fit beside Apple's island at its current width (`gap`), without making the open island wider than it
    /// can be? If not, they get their own 30 pt row under it.
    static func tabsFitBeside(tabCount: Int, slot: CGFloat, gap: CGFloat, maxWidth: CGFloat) -> Bool {
        besideWidth(tabCount: tabCount, slot: slot, gap: gap) <= maxWidth
    }

    /// The open island's width: as narrow as the content, the tabs and Apple's island allow.
    /// - `tabsBeside`: the tabs are in the top band, so it must be wide enough for them there;
    /// - otherwise they have their own row, which only has to be wide enough for the tabs themselves.
    /// Either way the battery and the gear must fit on the right of Apple's island.
    static func width(contentMin: CGFloat, tabCount: Int, slot: CGFloat, gap: CGFloat, tabsBeside: Bool, maxWidth: CGFloat) -> CGFloat {
        let tabs = tabsBeside ? besideWidth(tabCount: tabCount, slot: slot, gap: gap) : CGFloat(tabCount) * slot + 2 * 22
        let trailing = gap + 2 * (NotchViewModel.headerTrailingReserve + 30)
        return min(maxWidth, max(minWidth, contentMin, tabs, trailing))
    }

    /// How many tabs go left and right of the gap in the top band (the rest of the band is the battery and the gear).
    static func split(tabCount: Int, slot: CGFloat, width: CGFloat, gap: CGFloat) -> (left: Int, right: Int) {
        let side = (width - gap) / 2 - bandPadding
        let rightCapacity = max(0, Int((side - NotchViewModel.headerTrailingReserve) / slot))
        let left = min(tabCount, max(1, max(Int(side / slot), tabCount - rightCapacity)))
        return (left, tabCount - left)
    }

    /// Home's measured height, if it's real and different enough from the one on screen (half a point or less is noise).
    static func homeHeight(measured: CGFloat, current: CGFloat?) -> CGFloat? {
        guard measured > 0 else { return nil }
        let clamped = min(max(measured, homeHeightRange.lowerBound), homeHeightRange.upperBound)
        if let current, abs(clamped - current) <= 0.5 { return nil }
        return clamped
    }
}
