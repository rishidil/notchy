import AppKit
import CoreGraphics

/// ActivityKit lets apps publish Live Activities, but doesn't describe the system island's current frame.
/// IslandDisplay.swift selects the built-in screen. Here we estimate how much space to leave for macOS
/// using window geometry and AppKit hit testing, with a fallback when the window isn't visible.
/// Notchy stays beside a compact island and moves the entire panel below a larger system card.
///
/// Development: `defaults write dev.notchisland.app simulateDynamicIsland -bool YES` draws a stand-in for Apple's island
/// on any Mac, and `simulateDynamicIslandExpanded -bool YES` makes it as large as an open Now Playing (330×190 pt).
/// Both go through the same measuring path, so `--demo --snapshots` shows the slide-below layout.
enum DynamicIsland {
    static var isSimulated: Bool { UserDefaults.standard.bool(forKey: "simulateDynamicIsland") }
    /// The stand-in grows to the size of an open Now Playing (needs `simulateDynamicIsland` too).
    static var isSimulatedExpanded: Bool { isSimulated && UserDefaults.standard.bool(forKey: "simulateDynamicIslandExpanded") }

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
        /// Where the pill's top edge is, measured down from the top of the screen, when macOS lets it be probed (Apple's
        /// resting pill starts a few points below the screen edge). The one-line capsule beside it matches its height.
        var top: CGFloat?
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

    /// Distance from the screen edge to the top of Notchy. Move the whole surface, including short-lived
    /// banners and controls. A clear spacer inside a black panel would still obscure the surrounding desktop.
    static func panelOffset(islandBottom: CGFloat, bandHeight: CGFloat) -> CGFloat {
        guard islandBottom > bandHeight + slideTolerance else { return 0 }
        return ceil(islandBottom + slideGap)
    }

    enum PointerTarget { case outside, topCenter, edge, panel, passThrough }

    static let edgeHeight: CGFloat = 4
    static let edgeWidth: CGFloat = 72

    /// x is relative to the display center. y increases downwards from its top edge.
    /// Crossing the system card on the way to an open panel keeps it open without accepting clicks or drops.
    static func pointerTarget(at point: CGPoint, gap: CGFloat, bottom: CGFloat, bandHeight: CGFloat,
                              hidden: Bool, expanded: Bool, overPanel: Bool) -> PointerTarget {
        let x = abs(point.x), y = point.y
        guard y >= 0 else { return .outside }
        let offset = panelOffset(islandBottom: bottom, bandHeight: bandHeight)
        if y < edgeHeight && x <= gap / 2 + edgeWidth {
            // A deliberate push to the screen edge opens Notchy even when a Live Activity owns the center.
            // This strip is hover-only. The actual card below it keeps receiving its clicks and drops.
            if x < gap / 2 { return expanded ? .passThrough : .topCenter }
            if hidden || offset > 0 || !overPanel { return .edge }
        }
        if hidden { return .outside }
        if y < offset || (x < gap / 2 && y < max(bandHeight, bottom)) {
            return expanded && x <= gap / 2 + edgeWidth ? .passThrough : .outside
        }
        return overPanel ? .panel : .outside
    }

    /// Only a visible Notchy needs ongoing measurements. A collapsed timer can outlive several system activities.
    static func refreshInterval(awake: Bool, island: Bool, expanded: Bool, activity: Bool) -> TimeInterval? {
        guard awake, island else { return nil }
        return expanded ? 0.4 : (activity ? 0.8 : nil)
    }

    /// How wide a gap Notchy leaves for Apple's island.
    static func reservedWidth(cutout: CGFloat, measured: CGFloat?, musicPlaying: Bool) -> CGFloat {
        let island = measured ?? (musicPlaying ? estimatedNowPlayingWidth : closedWidth)
        return ceil(max(cutout, island) + 2 * margin)
    }

    /// A window that looks like Apple's island: not ours, above the menu bar, horizontally centered on the screen,
    /// touching (or just under) its top edge, and pill-sized. Coordinates are CoreGraphics (top-left origin).
    struct WindowInfo: Equatable {
        var pid: pid_t
        var layer: Int
        var bounds: CGRect
        var alpha: Double
        var number: Int = 0
    }

    static func islandCandidates(_ windows: [WindowInfo], screenTopCG: CGFloat, screenMidX: CGFloat,
                                 screenWidth: CGFloat, ownPID: pid_t) -> [WindowInfo] {
        let menuLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
        let limit = min(screenWidth * 0.6, maxIslandWidth)
        let near = windows.filter { w in
            let b = w.bounds
            return w.pid != ownPID && w.alpha > 0.01 && w.layer > menuLayer
                && (-1...14).contains(b.minY - screenTopCG)
                && (14...maxIslandHeight).contains(b.height) && b.width >= 14
                && abs(b.midX - screenMidX) + b.width / 2 <= limit / 2
        }
        // Compact and minimal activities may share the top edge. Accept a small neighbor only if it belongs
        // to the same process as a centered island, so unrelated menu extras can't move Notchy.
        let anchors = near.filter { $0.bounds.width >= 40 && abs($0.bounds.midX - screenMidX) <= 24 }
        guard !anchors.isEmpty else { return [] }
        return near.filter { w in
            anchors.contains(w) || (w.bounds.width <= 64 && w.bounds.height <= 52 && anchors.contains { anchor in
                anchor.pid == w.pid && anchor.bounds.insetBy(dx: -16, dy: 0).intersects(w.bounds)
            })
        }
    }

    /// During transitions the widest pill and deepest card may be separate windows. Protect both edges of
    /// every candidate with one symmetric gap, including any offset from the center of the display.
    static func island(in candidates: [WindowInfo], screenTopCG: CGFloat, screenMidX: CGFloat) -> Measurement? {
        guard !candidates.isEmpty else { return nil }
        var width: CGFloat = 0, bottom: CGFloat = 0
        for w in candidates {
            width = max(width, w.bounds.width + 2 * abs(w.bounds.midX - screenMidX))
            bottom = max(bottom, w.bounds.maxY - screenTopCG)
        }
        return Measurement(width: ceil(width), bottom: ceil(bottom))
    }

    /// Ignore one missing sample while macOS swaps windows. Two misses restore the estimate.
    /// A live card can oscillate between 98 and 100 points. Keep the larger reading for small
    /// changes so the buttons stay still, but always make room for a growing card immediately.
    struct Tracker {
        private var last: Measurement?

        mutating func sample(_ measurement: Measurement?) -> Measurement? {
            guard var current = measurement else {
                defer { last = nil }
                return last
            }
            if let last {
                if (0...2).contains(last.width - current.width) { current.width = last.width }
                if (0...2).contains(last.bottom - current.bottom) { current.bottom = last.bottom }
            }
            last = current
            return current
        }
    }

    /// On macOS 27 the island can be drawn inside a transparent, display-sized menu bar window.
    /// AppKit can tell us where that window accepts a click without sending events or reading screen contents.
    /// Use AppKit coordinates (origin at bottom left) for the probes and Core Graphics coordinates for bounds.
    static func overlayIsland(frame: CGRect, screenTopCG: CGFloat, bandHeight: CGFloat, windows: [WindowInfo],
                              windowAt: (CGPoint) -> Int) -> Measurement? {
        let menuLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
        let display = CGRect(x: frame.minX, y: screenTopCG, width: frame.width, height: frame.height)
        let middle = Int(bandHeight / 2)
        let origin = CGPoint(x: frame.midX, y: frame.maxY)
        let overlays = windows.filter {
            $0.number > 0 && $0.pid != getpid() && $0.layer > menuLayer && $0.alpha > 0.01
                && $0.bounds.insetBy(dx: -1, dy: -1).contains(display)
        }
        guard !overlays.isEmpty else { return nil }
        let number = windowAt(CGPoint(x: origin.x, y: origin.y - CGFloat(middle)))
        guard overlays.contains(where: { $0.number == number }) else { return nil }

        // Find the first point outside the clickable area. Reject full-screen surfaces and unbounded menus.
        func edge(from start: Int, through limit: Int, contains: (Int) -> Bool) -> CGFloat? {
            var low = start, high = limit
            guard !contains(high) else { return nil }
            while high - low > 1 {
                let mid = (low + high) / 2
                if contains(mid) { low = mid } else { high = mid }
            }
            return CGFloat(high)
        }
        func hit(_ x: Int, _ y: Int) -> Bool {
            windowAt(CGPoint(x: origin.x + CGFloat(x), y: origin.y - CGFloat(y))) == number
        }
        guard let bottom = edge(from: middle, through: Int(maxIslandHeight), contains: { hit(0, $0) }) else { return nil }
        // The pill's top edge: the first point down from the screen's edge that's inside it (a few probes).
        var top = 0
        if !hit(0, 0) {
            var outside = 0, inside = middle
            while inside - outside > 1 {
                let mid = (outside + inside) / 2
                if hit(0, mid) { inside = mid } else { outside = mid }
            }
            top = inside
        }
        // Measure across the body of an expanded card, away from its rounded top corners.
        let row = max(middle, Int(bottom / 2))
        let limit = Int(maxIslandWidth / 2)
        func occupied(_ x: Int) -> Bool { hit(x, row) || hit(-x, row) }
        guard var radius = edge(from: 0, through: limit, contains: occupied),
              radius >= 20 else { return nil }
        // A detached minimal activity can share this same window with the pill. A search that
        // lands in the transparent gap would otherwise put the first tab on top of the bubble.
        let neighbor = Int(radius) + 16
        if bottom <= bandHeight + slideTolerance, neighbor < limit, occupied(neighbor),
           let outer = edge(from: neighbor, through: limit, contains: occupied) {
            radius = outer
        }
        return Measurement(width: 2 * radius, bottom: bottom, top: CGFloat(top))
    }

    /// Measure only on demand. A separate window and a menu bar overlay can coexist during a transition.
    static func measuredFrame(frame: CGRect, screenTopCG: CGFloat, bandHeight: CGFloat,
                              windows: [WindowInfo] = windowList(),
                              windowAt: (CGPoint) -> Int = { NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0) }) -> Measurement? {
        let found = islandCandidates(windows, screenTopCG: screenTopCG, screenMidX: frame.midX,
                                     screenWidth: frame.width, ownPID: getpid())
        let card = island(in: found, screenTopCG: screenTopCG, screenMidX: frame.midX)
        guard let overlay = overlayIsland(frame: frame, screenTopCG: screenTopCG, bandHeight: bandHeight,
                                          windows: windows, windowAt: windowAt) else { return card }
        return Measurement(width: max(overlay.width, card?.width ?? 0), bottom: max(overlay.bottom, card?.bottom ?? 0),
                           top: overlay.top)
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
                              alpha: d[kCGWindowAlpha as String] as? Double ?? 1,
                              number: d[kCGWindowNumber as String] as? Int ?? 0)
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
    static func diagnostics() -> String {
        guard let (screen, placement) = targetScreen() else { return "Dynamic Island: no screen" }
        let insets = screen.safeAreaInsets
        let left = screen.auxiliaryTopLeftArea.map { "\(Int($0.width))×\(Int($0.height))" } ?? "none"
        let right = screen.auxiliaryTopRightArea.map { "\(Int($0.width))×\(Int($0.height))" } ?? "none"
        let topCG = (NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY) - screen.frame.maxY
        let windows = isDemoMode ? [] : windowList()
        let near = topBandWindows(windows, screenTopCG: topCG, screenMinX: screen.frame.minX,
                                  screenWidth: screen.frame.width, ownPID: getpid())
            .prefix(12)
            .map { "    layer \($0.layer): x \(Int($0.bounds.minX)) y \(Int($0.bounds.minY)) \(Int($0.bounds.width))×\(Int($0.bounds.height))" }
        return """
        Dynamic Island: \(placement.detection.rawValue), mode \(Mode.load().rawValue), display \(placement.index + 1), model \(modelIdentifier)
          safe area top \(Int(insets.top)), aux left \(left), aux right \(right), menu bar \(Int(screen.frame.maxY - screen.visibleFrame.maxY))
          island measured: \(measuredFrame(frame: screen.frame, screenTopCG: topCG, bandHeight: placement.size.height, windows: windows).map { "\(Int($0.width))×\(Int($0.bottom)) pt (width × bottom edge)" } ?? "not found")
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

    static let controlsWidth: CGFloat = 108
    static let controlsSpacing: CGFloat = 8

    /// Balance the battery and Settings against the tabs on the left. Keep the same split as the pill
    /// grows so a button never jumps across the camera just because more space became available.
    static func split(tabCount: Int, slot: CGFloat) -> (left: Int, right: Int) {
        let extra = (controlsWidth + controlsSpacing) / slot
        let left = min(tabCount, Int(((CGFloat(tabCount) + extra) / 2).rounded()))
        return (left, tabCount - left)
    }

    static func besideWidth(tabCount: Int, slot: CGFloat, gap: CGFloat) -> CGFloat {
        let groups = split(tabCount: tabCount, slot: slot)
        let left = CGFloat(groups.left) * slot
        let right = CGFloat(groups.right) * slot + controlsWidth + controlsSpacing
        return gap + 2 * (max(left, right) + bandPadding)
    }

    /// Do the tabs fit beside Apple's island at its current width (`gap`), without making the open island wider than it
    /// can be? If not, they get their own row under it.
    static func tabsFitBeside(tabCount: Int, slot: CGFloat, gap: CGFloat, maxWidth: CGFloat) -> Bool {
        besideWidth(tabCount: tabCount, slot: slot, gap: gap) <= maxWidth
    }

    /// The open island's width: as narrow as the content, the tabs and Apple's island allow.
    /// - `tabsBeside`: the tabs are in the top band, so it must be wide enough for them there;
    /// - otherwise they have their own row, which only has to be wide enough for the tabs themselves.
    /// Either way the battery and the gear must fit on the right of Apple's island.
    static func width(contentMin: CGFloat, tabCount: Int, slot: CGFloat, gap: CGFloat, tabsBeside: Bool, maxWidth: CGFloat,
                      floor: CGFloat = minWidth) -> CGFloat {
        let tabs = tabsBeside ? besideWidth(tabCount: tabCount, slot: slot, gap: gap) : CGFloat(tabCount) * slot + 2 * 22
        let trailing = gap + 2 * (controlsWidth + 22)
        return min(maxWidth, max(floor, contentMin, tabs, trailing))
    }

    /// The most the open island may grow to when the tabs are beside Apple's island. Medium stays slim: past this its tabs
    /// get a row of their own. Small always puts them in their own row.
    static func besideLimit(_ size: NotchSize) -> CGFloat {
        switch size {
        case .large: NotchViewModel.maxExpandedWidth
        case .medium: 560
        case .small: 0
        }
    }

    /// The narrowest panel for a size. Large's Home is a single column here, so it can be narrower than its other tabs.
    /// Medium and Small keep their own narrower panels, but never narrower than what the battery, the gear and Apple's
    /// island (the `trailing` space in `width`) need.
    static func contentMin(_ size: NotchSize, tabs: [NotchTab], dropActions: Bool) -> CGFloat {
        switch size {
        case .large: tabs == [.home] && !dropActions ? minWidth : contentMinWidth
        case .medium: 460
        case .small: 360
        }
    }

    /// Base the width on the enabled tabs. Opening Home mustn't pull the next button away during a tap.
    static func panelWidth(tabs: [NotchTab], gap: CGFloat, floating: Bool, dropActions: Bool, size: NotchSize = .large,
                           slot: CGFloat = NotchViewModel.islandButtonSize + 2) -> CGFloat {
        let minimum = contentMin(size, tabs: tabs, dropActions: dropActions)
        if floating {
            return max(minimum, CGFloat(tabs.count) * slot + controlsWidth + 2 * (22 + controlsSpacing))
        }
        let limit = besideLimit(size)
        let beside = tabsFitBeside(tabCount: tabs.count, slot: slot, gap: gap, maxWidth: limit)
        return width(contentMin: minimum, tabCount: tabs.count, slot: slot, gap: gap,
                     tabsBeside: beside, maxWidth: NotchViewModel.maxExpandedWidth, floor: size == .large ? minWidth : 0)
    }

    /// Sliding across a group previews a tab. Leave the row or the group to cancel.
    static func slideTarget(at point: CGPoint, translation: CGSize, tabs: [NotchTab]) -> NotchTab? {
        let size = NotchViewModel.islandButtonSize
        let slot = size + 2
        guard abs(translation.width) > abs(translation.height), (0..<size).contains(point.y),
              point.x >= 0, point.x < CGFloat(tabs.count) * slot - 2 else { return nil }
        return tabs[Int((point.x + 1) / slot)]
    }

    /// Home's measured height, if it's real and different enough from the one on screen (half a point or less is noise).
    /// Medium and Small have a smaller Home, so they may be shorter than Large's (`minimum`).
    static func homeHeight(measured: CGFloat, current: CGFloat?, minimum: CGFloat = homeHeightRange.lowerBound) -> CGFloat? {
        guard measured > 0 else { return nil }
        let clamped = min(max(measured, minimum), homeHeightRange.upperBound)
        if let current, abs(clamped - current) <= 0.5 { return nil }
        return clamped
    }
}
