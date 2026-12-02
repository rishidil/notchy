import AppKit
import CoreGraphics

/// MacBook Pros with a PROLED XDR display have Apple's own Dynamic Island where the notch used to be. macOS draws it
/// above every window and shows its own live activities in it (Now Playing, volume and brightness, calls), so Notchy
/// builds around it instead of competing with it:
/// - the expanded island keeps the top band free for Apple's island and puts Notchy's tabs in a row underneath;
/// - Notchy's live activities sit beside Apple's island, sized to its current width;
/// - volume, brightness and music are left to Apple's island, so they don't show twice;
/// - when idle Notchy draws nothing (push the pointer to the top of the screen to open it).
///
/// There's no public API for the island, so it's detected by model, and its current size is read from the window list
/// (only when Notchy is open or showing something, never while idle).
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

    /// Apple's island is pill-sized, even with Now Playing or a call in it. Anything wider at the top center is some
    /// other window (a centered overlay, say), not the island.
    static let maxIslandWidth: CGFloat = 480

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
                && w.bounds.height >= 14 && w.bounds.height <= 160
        }
    }

    /// The width Apple's island currently takes on `screen`, or nil if it can't be found. Reading the window list needs
    /// no permission (window titles, which need Screen Recording, aren't used). About a millisecond; called on demand.
    static func measuredWidth(on screen: NSScreen) -> CGFloat? {
        let windows = windowList()
        guard let primary = NSScreen.screens.first else { return nil }
        let topCG = primary.frame.maxY - screen.frame.maxY
        let found = islandCandidates(windows, screenTopCG: topCG, screenMidX: screen.frame.midX,
                                     screenWidth: screen.frame.width, ownPID: getpid())
        return found.map(\.bounds.width).max()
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
          island measured: \(measuredWidth(on: screen).map { "\(Int($0)) pt" } ?? "not found")
          windows at the top:
        \(near.isEmpty ? "    none" : near.joined(separator: "\n"))
        """
    }
}
