import AppKit
import Combine
import SwiftUI

/// Borderless, non-activating panel that floats above the menu bar.
extension Notification.Name {
    static let notchySnapshot = Notification.Name("notchy.snapshot")
}

final class NotchPanel: NSPanel {
    /// Only true while a tab with a text field (To-Do) is open, so clicking the island
    /// doesn't steal keyboard focus from the app you're using.
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Two-finger sideways swipes over the open island switch tabs. Scroll events reach the window under the pointer
    /// whether or not it's key, and the panel only gets mouse events while the pointer is over the island.
    var onTabSwipe: ((TabSwipe.Direction) -> Void)?
    var tabSwipeEnabled: () -> Bool = { false }
    private var tabSwipe = TabSwipe()

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, !tabSwipeEnabled() {
            tabSwipe.reset() // collapsed: forget any half-finished swipe so it can't carry over
        } else if event.type == .scrollWheel,
           let direction = tabSwipe.update(phase: event.phase, momentumPhase: event.momentumPhase,
                                           precise: event.hasPreciseScrollingDeltas,
                                           deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
                                           inverted: event.isDirectionInvertedFromDevice) {
            onTabSwipe?(direction)
        }
        super.sendEvent(event) // always passed on, so the tab's own scrolling keeps working
    }
}

/// Lets clicks register even though our app is never the active app.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchWindowController {
    private let panel: NotchPanel
    private let vm = NotchViewModel()
    private var screenFrame: CGRect = .zero
    private var monitors: [Any] = []
    private var pollTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var bag = Set<AnyCancellable>()
    var viewModel: NotchViewModel { vm }

    /// Fixed canvas size; SwiftUI draws the island at its top-center. With a Dynamic Island it's taller, so the open
    /// island has room to slide down below an open Apple island (the panel only takes the mouse over the island itself).
    private var canvas: CGSize { vm.hasDynamicIsland ? CGSize(width: 780, height: NotchViewModel.islandCanvasHeight) : CGSize(width: 780, height: 370) }

    init() {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)

        let host = NotchHostingView(rootView: NotchRootView(vm: vm))
        host.sizingOptions = []
        panel.contentView = host

        layout()
        if rendersHidden { panel.alphaValue = 0 }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.layout() }
        if !rendersHidden { installMouseMonitors() } // hidden renders never capture the pointer
        NotificationCenter.default.addObserver(forName: .notchySnapshot, object: nil, queue: .main) { [weak self] n in
            if let path = n.object as? String { self?.snapshot(to: path) }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            self?.vm.panelIsKey = true
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            self?.vm.panelResignedKey()
        }

        // Let the panel take keyboard focus only for the To-Do tab; hand focus back when the island closes.
        vm.$isExpanded.combineLatest(vm.$tab)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] expanded, tab in
                guard let self else { return }
                let wantsKey = expanded && (tab == .todo || tab == .agents || tab == .claude) && !rendersHidden
                self.panel.allowsKey = wantsKey
                if !wantsKey && self.panel.isKeyWindow {
                    self.panel.resignKey()
                    NSWorkspace.shared.frontmostApplication?.activate()
                }
            }
            .store(in: &bag)

        // Two-finger sideways swipes over the open island switch tabs.
        panel.onTabSwipe = { [weak vm] in vm?.swipeTabs($0) }
        panel.tabSwipeEnabled = { [weak vm] in vm?.isExpanded ?? false }

        // Apple's island changes width when it shows something (Now Playing especially). Re-measure when that's
        // likely, and once more after its animation settles. Nothing runs while idle.
        vm.music.$isPlaying.removeDuplicates().map { _ in () }
            .merge(with: vm.$transient.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let vm = self?.vm, vm.hasDynamicIsland else { return }
                vm.updateIsland()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak vm] in vm?.updateIsland() }
            }
            .store(in: &bag)

        // While open, Apple's island may grow or shrink under the pointer (Now Playing opening, a call): keep measuring it
        // so Notchy's content slides below it and back. Stops on collapse and while the display sleeps.
        vm.$isExpanded.combineLatest(vm.$hasDynamicIsland, Efficiency.shared.$isAwake)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _, _ in self?.syncIslandTimer() }
            .store(in: &bag)

        // Files dropped on "Ask Claude" (or notchy://ask): give the panel keyboard focus so you can type right away.
        vm.assistant.$focusRequest.dropFirst().map { _ in () }
            .merge(with: vm.todos.$focusRequest.dropFirst().map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    guard let self, self.panel.allowsKey else { return }
                    self.panel.makeKey()
                }
            }
            .store(in: &bag)
    }

    func show() {
        panel.orderFrontRegardless()
    }

    private var islandTimer: Timer?

    /// Runs only while the island is open on a Dynamic Island Mac and the display is awake.
    private func syncIslandTimer() {
        // `$isExpanded` publishes before the change lands, so read the flags on the next turn of the run loop.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let wanted = self.vm.hasDynamicIsland && self.vm.isExpanded && Efficiency.shared.isAwake
            if wanted, self.islandTimer == nil {
                self.islandTimer = Timer.every(0.4) { [weak self] _ in self?.vm.updateIsland() }
            } else if !wanted {
                self.islandTimer?.invalidate()
                self.islandTimer = nil
            }
        }
    }

    /// Demo mode only (`notchy://demo?state=snap&path=…`): renders the island over a wallpaper-like backdrop into a PNG,
    /// for the website's screenshots. Draws Notchy's own window, so it needs no screen-recording permission.
    func snapshot(to path: String) {
        guard isDemoMode, let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        // `--transparent`: the whole panel on a clear background at a fixed size, for the website's video clips
        // (website/clips), which draw their own wallpaper and menu bar so every frame lines up.
        // Rendered at 7x the point size: the clips are 2560 px wide and zoom in up to 2x, which needs ~6.4 px per point.
        if CommandLine.arguments.contains("--transparent") {
            let b = view.bounds
            guard let hi = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 7), pixelsHigh: Int(b.height * 7),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            hi.size = b.size
            view.cacheDisplay(in: b, to: hi)
            try? hi.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            return
        }
        let island = vm.shapeSize
        let size = CGSize(width: view.bounds.width, height: max(260, min(view.bounds.height, island.height + 70)))
        let out = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 0.16, green: 0.30, blue: 0.58, alpha: 1), NSColor(red: 0.30, green: 0.22, blue: 0.55, alpha: 1),
                                NSColor(red: 0.50, green: 0.20, blue: 0.45, alpha: 1)])?.draw(in: rect, angle: -20)
            NSColor(white: 1, alpha: 0.10).setFill()
            NSRect(x: 0, y: rect.maxY - self.vm.notchSize.height, width: rect.width, height: self.vm.notchSize.height).fill()
            let img = NSImage(size: view.bounds.size)
            img.addRepresentation(rep)
            img.draw(in: NSRect(x: 0, y: rect.maxY - view.bounds.height, width: view.bounds.width, height: view.bounds.height))
            return true
        }
        guard let cg = out.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let bitmap = NSBitmapImageRep(cgImage: cg)
        bitmap.size = size
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private func layout() {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        screenFrame = screen.frame

        // `defaults write dev.notchisland.app simulateNoNotch -bool true` previews the notch-less layout.
        let simulateNoNotch = UserDefaults.standard.bool(forKey: "simulateNoNotch")
        // Apple's Dynamic Island is on the built-in screen only (an external display, or the lid closed, has none).
        let builtIn = screen.displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false
        let island = !simulateNoNotch && DynamicIsland.isPresent() && (builtIn || DynamicIsland.isSimulated)
        if !simulateNoNotch, screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            vm.hasNotch = true
            vm.notchSize = CGSize(width: screen.frame.width - left.width - right.width,
                                  height: screen.safeAreaInsets.top)
        } else if island {
            // A Dynamic Island Mac that doesn't report the cutout: assume a notch-sized island in the menu bar.
            vm.hasNotch = true
            let menuBar = max(screen.frame.maxY - screen.visibleFrame.maxY, 32)
            vm.notchSize = CGSize(width: 126, height: min(menuBar, 38))
        } else {
            // No notch (M1 Air/13" Pro, iMac, external display): the island is invisible until it has
            // something to show, then appears as a slim pill inside the menu bar.
            vm.hasNotch = false
            let menuBar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
            vm.notchSize = CGSize(width: 36, height: min(menuBar, 32))
        }

        vm.measureIsland = { [weak screen, weak vm] in
            if DynamicIsland.isSimulated, let vm {
                // The stand-in goes through the same path as the real island, so demo snapshots show the layout.
                return DynamicIsland.simulatedMeasurement(cutout: vm.notchSize.width, bandHeight: vm.notchSize.height,
                                                          musicPlaying: vm.music.isPlaying && vm.music.hasTrack,
                                                          expanded: DynamicIsland.isSimulatedExpanded)
            }
            if isDemoMode { return nil } // sample data only: never read the real window list
            return screen.flatMap { DynamicIsland.measuredFrame(on: $0) }
        }
        vm.hasDynamicIsland = island
        vm.updateIsland()

        panel.setFrame(CGRect(x: screenFrame.midX - canvas.width / 2, y: screenFrame.maxY - canvas.height,
                              width: canvas.width, height: canvas.height), display: true)
    }

    // MARK: Mouse

    /// The pointer is sampled on a light timer (10×/s idle, 25×/s near the island) instead of observing every
    /// mouse event: high-rate mice deliver up to 1,000 events a second, which would wake Notchy constantly.
    private func installMouseMonitors() {
        // Clicks are rare: remember the drag pasteboard at mouse-down to tell file drags from window drags.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            self?.dragBaseline = NSPasteboard(name: .drag).changeCount
        }) {
            monitors.append(m)
        }
        Efficiency.shared.$isAwake
            .receive(on: DispatchQueue.main)
            .sink { [weak self] awake in
                guard let self else { return }
                if awake { self.schedulePoll(engaged: false) } else { self.pollTimer?.invalidate(); self.pollTimer = nil; self.pollInterval = 0 }
            }
            .store(in: &bag)
    }

    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    private var pollInterval: TimeInterval = 0

    private func schedulePoll(engaged: Bool) {
        let interval: TimeInterval = engaged ? 0.04 : (Efficiency.shared.isActive ? 0.2 : 0.1)
        guard interval != pollInterval || pollTimer == nil else { return }
        pollTimer?.invalidate()
        pollInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.updateMouse() }
        t.tolerance = interval * 0.25
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    /// Drag pasteboard generation we've already classified, and whether it holds files.
    private var classifiedDrag = -1
    private var dragHasFiles = false
    private var fileDragInside = false
    private var lastIslandPoint = CGPoint.zero

    private func updateMouse() {
        let location = NSEvent.mouseLocation
        var inside = vm.interactiveRect(screenFrame: screenFrame).contains(location)
        let buttonDown = NSEvent.pressedMouseButtons & 1 != 0

        // Is a *file* being dragged? (The drag pasteboard changes when a drag starts; check its types once per drag.)
        var fileDrag = false
        if buttonDown {
            let pb = NSPasteboard(name: .drag)
            if pb.changeCount != dragBaseline {
                if pb.changeCount != classifiedDrag {
                    classifiedDrag = pb.changeCount
                    dragHasFiles = pb.types?.contains(.fileURL) ?? false
                }
                fileDrag = dragHasFiles
            }
            // Window moves / text selections passing over the collapsed island shouldn't open it.
            if inside && !fileDrag && !vm.isExpanded { inside = false }
        }

        // File drags work from any tab: open the drop UI and track which tile is under the pointer.
        if fileDrag && inside {
            let s = vm.shapeSize
            let originX = screenFrame.midX + vm.bodyOffsetX - s.width / 2
            lastIslandPoint = CGPoint(x: location.x - originX, y: screenFrame.maxY - location.y)
            fileDragInside = true
            vm.fileDragMoved(to: lastIslandPoint)
        } else if fileDragInside {
            fileDragInside = false
            if !buttonDown { vm.fileDragReleased(at: lastIslandPoint) } else { vm.fileDragLeft() }
        }

        // Only capture the mouse over the island; everywhere else clicks pass through to the menu bar.
        // While hidden (no notch, idle) never capture it, so menu-bar clicks still work.
        let capture = inside && !vm.isHiddenIdle
        if panel.ignoresMouseEvents == capture { panel.ignoresMouseEvents = !capture }
        // The notch itself is the top strip; a pop-up hangs below it. Pointing at the notch opens the island even
        // while a notification is showing.
        let overNotch = inside && NotchViewModel.isInNotchBand(location, screenFrame: screenFrame, notchHeight: vm.notchSize.height)
        vm.setHovering(inside, overNotch: overNotch)
        schedulePoll(engaged: inside || vm.isExpanded || fileDrag)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }
}
