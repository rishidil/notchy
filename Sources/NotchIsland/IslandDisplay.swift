import AppKit

extension DynamicIsland {
    /// Apple lists these four PROLED XDR models. The other M5 Pro/Max models have a notch.
    /// https://support.apple.com/en-us/108052
    static let models: Set<String> = ["Mac17,10", "Mac17,11", "Mac17,12", "Mac17,13"]

    static let modelIdentifier: String = {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "" }
        return String(cString: buffer)
    }()

    enum Mode: String {
        case auto, on, off

        static func load(_ defaults: UserDefaults = AppDefaults.store) -> Mode {
            switch defaults.string(forKey: "dynamicIsland")?.lowercased() {
            case "on", "yes", "true", "1": return .on
            case "off", "no", "false", "0": return .off
            default: return .auto
            }
        }
    }

    enum Detection: String {
        case model, touchAndCamera, manual, simulated, none
    }

    /// Only the display facts needed for placement. A camera safe area by itself also describes a regular notch.
    struct Display {
        var builtIn: Bool
        var multiTouch = false
        var safeTop: CGFloat = 0
        var cameraWidth: CGFloat = 0
        var menuBar: CGFloat = 0

        var hasCamera: Bool { safeTop > 0 && cameraWidth > 0 }

        func detection(model: String, mode: Mode) -> Detection {
            guard builtIn else { return .none }
            switch mode {
            case .off: return .none
            case .on: return .manual
            case .auto:
                if models.contains(model) { return .model }
                // A fallback for unlisted hardware. Sidecar can report touch too, so require the built-in camera band.
                return multiTouch && hasCamera ? .touchAndCamera : .none
            }
        }
    }

    struct Placement {
        let index: Int
        let detection: Detection
        let hasNotch: Bool
        let size: CGSize
        var hasDynamicIsland: Bool { detection != .none }
    }

    /// Resolve the display and the layout together. The screen with keyboard focus may be an external monitor,
    /// and a known PROLED display can have no auxiliary areas (e.g. during a display mode change).
    static func placement(displays: [Display], mainIndex: Int?, model: String = modelIdentifier,
                          defaults: UserDefaults = AppDefaults.store) -> Placement? {
        guard !displays.isEmpty else { return nil }
        let mode = Mode.load(defaults)
        let plain = defaults.bool(forKey: "simulateNoNotch")
        let simulated = defaults.bool(forKey: "simulateDynamicIsland")
        let island = displays.firstIndex { $0.detection(model: model, mode: mode) != .none }
        let index = island ?? displays.firstIndex { $0.safeTop > 0 }
            ?? mainIndex.flatMap { displays.indices.contains($0) ? $0 : nil } ?? 0
        let display = displays[index]
        let detection: Detection = plain ? .none : (simulated ? .simulated : display.detection(model: model, mode: mode))
        if detection != .none {
            // Some displays report the closed pill (59 pt on Mac17,12), others only the lens or nothing.
            let width = simulated || display.cameraWidth < 40 ? closedWidth : min(display.cameraWidth, maxIslandWidth)
            let height = max(32, display.safeTop, min(display.menuBar, 48))
            return Placement(index: index, detection: detection, hasNotch: true, size: CGSize(width: width, height: height))
        }
        if !plain, display.hasCamera {
            return Placement(index: index, detection: .none, hasNotch: true,
                             size: CGSize(width: display.cameraWidth, height: display.safeTop))
        }
        return Placement(index: index, detection: .none, hasNotch: false,
                         size: CGSize(width: 36, height: min(max(display.menuBar, 24), 32)))
    }

    static let closedWidth: CGFloat = 126

    static func targetScreen() -> (screen: NSScreen, placement: Placement)? {
        let screens = NSScreen.screens
        let displays = screens.map { screen in
            let builtIn = screen.displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false
            var width: CGFloat = 0
            if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
               left.width > 0, right.width > 0 {
                width = max(0, screen.frame.width - left.width - right.width)
            }
            return Display(builtIn: builtIn, multiTouch: builtIn && screen.supportsMultiTouch,
                           safeTop: screen.safeAreaInsets.top, cameraWidth: width,
                           menuBar: screen.frame.maxY - screen.visibleFrame.maxY)
        }
        let mainIndex = NSScreen.main.flatMap { screens.firstIndex(of: $0) }
        guard let placement = placement(displays: displays, mainIndex: mainIndex) else { return nil }
        return (screens[placement.index], placement)
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        #if compiler(>=6.2)
        if #available(macOS 26, *), let id = cgDirectDisplayID { return id }
        #endif
        return (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var supportsMultiTouch: Bool {
        // Release builds use the macOS 26 SDK. Read the public macOS 27 NSScreen.touchCapabilities
        // property at runtime. NSScreenTouchCapabilitiesMultiTouch is bit 0 in NSScreen.h.
        guard #available(macOS 27, *), responds(to: NSSelectorFromString("touchCapabilities")),
              let flags = value(forKey: "touchCapabilities") as? NSNumber else { return false }
        return flags.uintValue & 1 != 0
    }
}
