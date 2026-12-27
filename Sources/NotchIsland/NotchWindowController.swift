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

    /// Liquid Glass is drawn (see `IslandLook.keepsWindowActive`). The panel is usually not key (it takes the keyboard
    /// only for tabs with a text field), and AppKit draws glass in a window that isn't key in its subdued style: flat
    /// gray frost with no rim or lensing. While glass is drawn the panel reports an active *appearance* instead, so the
    /// open island gets real Liquid Glass. That only changes how it's drawn: whether it can take the keyboard is still
    /// `allowsKey`, and it never makes Notchy the active app. The Black look keeps AppKit's own answer, so it draws
    /// exactly as before.
    var keepsActiveAppearance = false {
        didSet { if keepsActiveAppearance != oldValue { refreshActiveAppearance() } }
    }

    static let activeAppearanceSelector = NSSelectorFromString("_hasActiveAppearance")
    /// AppKit asks views to redraw for a new key state only when the key state changes, so a new answer is pushed out
    /// with AppKit's own "key state changed" broadcast (glass, controls and SwiftUI's active state all follow it).
    static let keyStateRefreshSelector = NSSelectorFromString("_sendForcedWindowChangedKeyState")

    /// AppKit's private hook for "draw this window as active". If a future macOS renames it, this simply isn't called
    /// and glass goes back to the subdued style: nothing breaks. (A test fails when the hook disappears.)
    @objc func _hasActiveAppearance() -> Bool {
        keepsActiveAppearance || inheritedActiveAppearance()
    }

    /// AppKit's own answer (a `super` call): the implementation NSPanel inherits, looked up once.
    func inheritedActiveAppearance() -> Bool {
        guard let getter = Self.inheritedGetter else { return isKeyWindow }
        return getter(self, Self.activeAppearanceSelector)
    }

    private typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
    private static let inheritedGetter: Getter? = class_getInstanceMethod(NSPanel.self, activeAppearanceSelector)
        .map { unsafeBitCast(method_getImplementation($0), to: Getter.self) }

    private func refreshActiveAppearance() {
        if responds(to: Self.keyStateRefreshSelector) { perform(Self.keyStateRefreshSelector) }
    }

    /// Two-finger sideways swipes over the open island switch tabs. Scroll events reach the window under the pointer
    /// whether or not it's key, and the panel only gets mouse events while the pointer is over the island.
    var onTabSwipe: ((TabSwipe.Direction) -> Void)?
    var tabSwipeEnabled: () -> Bool = { false }
    private var tabSwipe = TabSwipe()

    /// A finger on the island (touchscreen Macs, see `TouchInput`), in screen coordinates.
    var onTouch: ((TouchInput.Sample) -> Void)?
    private var touches = TouchStream()
    private let fingerPanDelegate = FingerPanDelegate()
    private weak var fingerPan: NSPanGestureRecognizer?

    override func sendEvent(_ event: NSEvent) {
        if TouchLog.isOn, event.type != .mouseMoved { logEvent(event) }
        for sample in touchSamples(from: event) { onTouch?(sample) }
        if event.type == .scrollWheel, !tabSwipeEnabled() || touches.isTouching {
            // Collapsed: forget any half-finished swipe so it can't carry over. A finger dragging (macOS may turn it
            // into scrolling) never switches tabs: it belongs to the sliders and rows in the tab.
            tabSwipe.reset()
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

extension NotchPanel {
    /// The finger steps in `event`: direct touches, or pointer events made from a finger. Every other event gives none.
    func touchSamples(from event: NSEvent) -> [TouchInput.Sample] {
        let type = event.type
        if TouchInput.carriesTouches(type) {
            var out: [TouchInput.Sample] = []
            for touch in event.touches(matching: .any, in: nil) where touch.type == .direct {
                guard let phase = TouchInput.phase(touch.phase),
                      touches.accept(phase, from: .directTouch, finger: touch.identity as? AnyHashable) else { continue }
                out.append(sample(phase, windowPoint: touch.location(in: nil), time: event.timestamp))
            }
            return out
        }
        guard TouchInput.pointerSubtypeMeansFinger, TouchInput.isTouchMouseEvent(type: type, subtype: { event.subtype }),
              let phase = TouchInput.mousePhase(type), touches.accept(phase, from: .touchMouse) else { return [] }
        return [sample(phase, windowPoint: event.locationInWindow, time: event.timestamp)]
    }

    private func sample(_ phase: TouchInput.Phase, windowPoint: CGPoint, time: TimeInterval) -> TouchInput.Sample {
        TouchInput.Sample(phase: phase, location: convertPoint(toScreen: windowPoint), time: time,
                          inScrollingContent: phase == .began && scrollsVertically(at: windowPoint))
    }

    /// `NOTCHY_TOUCH_LOG` only: the kind of event, and for presses whether macOS marked it as a touch.
    private func logEvent(_ event: NSEvent) {
        var line = "event type=\(event.type.rawValue)"
        if TouchInput.mousePhase(event.type) != nil { line += " subtype=\(event.subtype.rawValue)" }
        if TouchInput.carriesTouches(event.type) {
            line += " direct=\(event.touches(matching: .any, in: nil).filter { $0.type == .direct }.count)"
        }
        TouchLog.log(line)
    }

    /// Forget a finger whose lift never arrived (see `NotchViewModel.endStuckTouch`).
    func resetTouches() { touches.reset() }

    /// Watches `view` for a finger dragging up or down on the screen (see `TouchInput.panSamples`): on some
    /// touchscreen Macs that's the only way a finger drag is seen. Direct touches only and no mouse buttons, so
    /// trackpad and mouse drags never trigger it. It goes on the canvas around the SwiftUI view, not the hosting view,
    /// and leaves the views' own `allowedTouchTypes` alone: allowing direct touches on the hosting view (1.25.7's first
    /// build) handed fingers to it as raw touches and SwiftUI's taps and buttons stopped working. It begins only for a
    /// mostly vertical drag (`TouchInput.panMayBegin`), delays no events and runs alongside every other recognizer,
    /// so a tap is never its business. Event-driven: nothing runs while no finger is on the island.
    func installFingerPan(on view: NSView) {
        let pan = NSPanGestureRecognizer(target: self, action: #selector(fingerPanned(_:)))
        Self.configureFingerPan(pan)
        pan.delegate = fingerPanDelegate
        view.addGestureRecognizer(pan)
        fingerPan = pan
    }

    /// The finger pan's settings, shared with `scripts/touch-probe` (keep them in step).
    static func configureFingerPan(_ pan: NSPanGestureRecognizer) {
        pan.allowedTouchTypes = [.direct]
        pan.buttonMask = 0
        pan.delaysPrimaryMouseButtonEvents = false
        pan.delaysSecondaryMouseButtonEvents = false
        pan.delaysOtherMouseButtonEvents = false
        pan.delaysKeyEvents = false
        pan.delaysMagnificationEvents = false
        pan.delaysRotationEvents = false
    }

    /// The finger pan is following a finger right now (it may be resting: the recognizer is silent then).
    var fingerPanHolding: Bool {
        guard let fingerPan else { return false }
        return fingerPan.state == .began || fingerPan.state == .changed
    }

    @objc func fingerPanned(_ pan: NSPanGestureRecognizer) {
        if TouchLog.isOn {
            let t = pan.translation(in: nil)
            TouchLog.log("pan state=\(pan.state.rawValue) translation=\(TouchLog.point(t)) at=\(TouchLog.point(convertPoint(toScreen: pan.location(in: nil))))")
        }
        handleFingerPan(state: pan.state, location: pan.location(in: nil), translation: pan.translation(in: nil),
                        time: ProcessInfo.processInfo.systemUptime)
    }

    /// One finger pan step (window coordinates), through the same one-finger stream as direct touches.
    func handleFingerPan(state: NSGestureRecognizer.State, location: CGPoint, translation: CGPoint, time: TimeInterval) {
        let samples = TouchInput.panSamples(state: state, location: location, translation: translation, time: time,
                                            toScreen: { convertPoint(toScreen: $0) },
                                            scrollsVertically: { scrollsVertically(at: $0) })
        for sample in samples where touches.accept(sample.phase, from: .panRecognizer) { onTouch?(sample) }
    }

    /// Is there a list under this point (window coordinates) that scrolls up and down? Dragging up there scrolls it.
    /// Searches the view tree rather than hit-testing: SwiftUI's hosting view answers hit tests for its scroll views.
    func scrollsVertically(at windowPoint: CGPoint) -> Bool {
        guard let content = contentView else { return false }
        return Self.verticalScroller(in: content, containing: windowPoint)
    }

    static func verticalScroller(in view: NSView, containing windowPoint: CGPoint) -> Bool {
        for sub in view.subviews where !sub.isHidden {
            if let scroll = sub as? NSScrollView, let doc = scroll.documentView,
               scroll.convert(scroll.bounds, to: nil).contains(windowPoint),
               doc.frame.height > scroll.contentView.bounds.height + 1 { return true }
            if verticalScroller(in: sub, containing: windowPoint) { return true }
        }
        return false
    }
}

/// Lets the finger pan recognizer run alongside SwiftUI's own gestures and scroll views, never instead of them.
final class FingerPanDelegate: NSObject, NSGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? NSPanGestureRecognizer else { return false }
        let v = pan.velocity(in: nil), t = pan.translation(in: nil)
        let begins = TouchInput.panMayBegin(velocity: v, translation: t)
        TouchLog.log("pan should begin=\(begins) velocity=\(TouchLog.point(v)) translation=\(TouchLog.point(t))")
        return begins
    }
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: NSGestureRecognizer) -> Bool { true }
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer,
                           shouldRequireFailureOf other: NSGestureRecognizer) -> Bool { false }
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer,
                           shouldBeRequiredToFailBy other: NSGestureRecognizer) -> Bool { false }
}

/// A transparent 1 × 1 point panel that takes the keyboard from the island for an instant and then leaves the screen,
/// so the keyboard goes back to the app you were using while the island itself stays put (see `KeyboardHandback`).
final class KeySinkPanel: NSPanel {
    /// Only while it's handing the keyboard back, so AppKit never picks it as a key window otherwise.
    var accepting = false
    override var canBecomeKey: Bool { accepting }
    override var canBecomeMain: Bool { false }
}

/// The windows `KeyboardHandback` touches, so the steps can be tested without a window server.
@MainActor protocol HandbackWindow: AnyObject {
    func makeKeyAndOrderFront(_ sender: Any?)
    func orderOut(_ sender: Any?)
}

extension NSWindow: HandbackWindow {}

/// Gives the keyboard back from the island's panel. A key window lets go of the keyboard only when another window
/// becomes key or it leaves the screen (`resignKey()` is only a notification hook). The island used to step off screen
/// and straight back, which sometimes showed as the whole island blinking away while switching tabs. Now an invisible
/// sink window becomes key (the island stops being key) and leaves the screen itself; the island is never ordered out.
enum KeyboardHandback {
    @MainActor static func drop(from panel: HandbackWindow, via sink: HandbackWindow) {
        _ = panel // the island stays on screen: it's never ordered out or back in
        sink.makeKeyAndOrderFront(nil)
        sink.orderOut(nil)
    }
}

/// Lets clicks register even though our app is never the active app.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Runs work once a change has landed but before the run loop next draws (SwiftUI and Core Animation draw just before it
/// waits for events). A main-queue hop isn't enough: when the change itself came from main-queue work (a service
/// publishing, a timer), AppKit draws before it serves the next main-queue block, so the island's first frames were
/// drawn before its window had grown. A run-loop block runs in the same turn, whatever made the change. Many requests in
/// one turn run the work once.
final class BeforeDraw {
    private let work: () -> Void
    private var pending = false

    init(_ work: @escaping () -> Void) { self.work = work }

    func request() {
        guard !pending else { return }
        pending = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            guard let self else { return }
            self.pending = false
            self.work()
        }
    }
}

/// The island window's content view. The island's SwiftUI view sits inside it at a fixed canvas size, pinned to the top
/// center, and the window only decides how much of that canvas shows. Resizing the window (it follows the island on Macs
/// with a Dynamic Island) then never resizes or re-lays out the SwiftUI view, so nothing moves on screen: before, a
/// taller window resized the SwiftUI view too, and until SwiftUI had drawn again (one or more frames, longer while a tab
/// was being built) the old picture sat at the bottom of the bigger window, so the whole island dropped and sprang back.
final class IslandCanvasView: NSView {
    /// The SwiftUI view's fixed size (see `NotchViewModel.canvasHeight`).
    var canvas: CGSize = .zero {
        didSet { if canvas != oldValue { placeContent() } }
    }

    override var isFlipped: Bool { true }

    /// Where the SwiftUI view sits in a window of `size`: its full canvas, top edge on the window's top edge, centered.
    static func contentFrame(window size: CGSize, canvas: CGSize) -> CGRect {
        CGRect(x: ((size.width - canvas.width) / 2).rounded(), y: 0, width: canvas.width, height: canvas.height)
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) { placeContent() } // in the same turn as the resize

    private func placeContent() {
        let frame = Self.contentFrame(window: bounds.size, canvas: canvas)
        for view in subviews where view.frame != frame { view.frame = frame }
    }
}

/// Finder can keep the drag pasteboard private until the pointer enters a
/// registered destination. Keep the same destination throughout the drag:
/// replacing it under the pointer can lose the drop when the user releases.
final class FileApproachView: NSView {
    var onFile: (() -> Void)?
    var onMove: ((CGPoint) -> Bool)?
    var onDrop: ((NSPasteboard, CGPoint) -> Bool)?
    var onEnd: (() -> Void)?
    /// The drag left this window (it may only be resizing under the pointer; the owner checks).
    var onExit: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onFile?()
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let window, sender.draggingSourceOperationMask.contains(.copy),
              onMove?(window.convertPoint(toScreen: sender.draggingLocation)) == true else { return [] }
        return .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        draggingUpdated(sender) == .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let window else { return false }
        return onDrop?(sender.draggingPasteboard, window.convertPoint(toScreen: sender.draggingLocation)) ?? false
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onExit?()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onEnd?()
    }
}

final class NotchWindowController {
    private let panel: NotchPanel
    /// Takes the keyboard from the panel for an instant when it should let go (see `KeyboardHandback`).
    private let keySink: KeySinkPanel
    /// Holds the island's SwiftUI view at a fixed size while the window around it resizes (see `IslandCanvasView`).
    private let canvasView = IslandCanvasView()
    private let vm: NotchViewModel
    private var screenFrame: CGRect = .zero
    private var monitors: [Any] = []
    private var pollTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var menuButton: NSStatusItem?
    private var bag = Set<AnyCancellable>()
    var viewModel: NotchViewModel { vm }

    /// Canvas size; SwiftUI draws the island at its top-center. Without a Dynamic Island it's 370 pt, and only taller
    /// when large tabs get a row of their own (see `NotchSizing.canvasHeight`); the panel takes the mouse only while the
    /// pointer is over the island. With a Dynamic Island the window instead follows the island (`fitsIsland`).
    private var canvas: CGSize {
        CGSize(width: NotchViewModel.canvasWidth, height: vm.canvasHeight)
    }

    /// With a Dynamic Island the panel takes clicks and touches whenever the island is visible (a touch doesn't move
    /// the pointer first), so the window is sized to the island itself and nothing around it. Hidden renders (website
    /// clips) keep the fixed canvas so every frame lines up.
    private var fitsIsland: Bool { vm.hasDynamicIsland && !rendersHidden }
    /// The frame the island window settles on, and the pending shrink once an animation has finished.
    private var islandTarget: CGRect = .null
    private var islandShrink: DispatchWorkItem?
    /// The smallest window the island has headed for since the window last fit it: the spring's overshoot room is
    /// measured from there (see `NotchViewModel.islandWindowStep`). Nil once the window fits its target.
    private var islandSmallest: CGSize?
    /// Long enough for the island spring (response 0.42, damping 0.8) and the content transitions to finish.
    static let islandSettleDelay: TimeInterval = 0.6

    /// Puts the island's SwiftUI view in the panel and watches it for finger drags (touchscreen Macs).
    static func installIsland(_ host: NSView, in canvas: NSView, on panel: NotchPanel) {
        canvas.addSubview(host)
        panel.contentView = canvas
        panel.installFingerPan(on: canvas) // a finger drag: swipe up to close (never on the hosting view itself)
    }

    /// Fingers on the panel go to the view model, which knows whether they landed on the island itself.
    static func wireTouch(panel: NotchPanel, vm: NotchViewModel, screenFrame: @escaping () -> CGRect) {
        panel.onTouch = { [weak vm] sample in
            guard let vm else { return }
            vm.handleTouch(sample, onIsland: vm.interactiveRect(screenFrame: screenFrame()).contains(sample.location))
        }
    }

    init() {
        let initial = DynamicIsland.targetScreen()
        vm = NotchViewModel(hasDynamicIsland: initial?.placement.hasDynamicIsland ?? false)
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isExcludedFromWindowsMenu = true
        // Never fade in or out: the island must not blink when it's ordered front.
        panel.animationBehavior = .none

        keySink = KeySinkPanel(contentRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        keySink.isOpaque = false
        keySink.backgroundColor = .clear
        keySink.hasShadow = false
        keySink.ignoresMouseEvents = true
        keySink.animationBehavior = .none
        keySink.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        keySink.isReleasedWhenClosed = false
        keySink.isExcludedFromWindowsMenu = true

        let host = NotchHostingView(rootView: NotchRootView(vm: vm))
        host.sizingOptions = []
        host.autoresizingMask = [] // placed by `IslandCanvasView`, never stretched with the window
        Self.installIsland(host, in: canvasView, on: panel)

        vm.onDisplayModeChange = { [weak self] in self?.layout() }
        layout(initial)
        if rendersHidden { panel.alphaValue = 0 }
        if MotionProbe.enabled {
            panel.backgroundColor = NSColor.red.withAlphaComponent(0.35)
            MotionProbe.startStallWatch()
            NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: nil) { [weak self] _ in
                guard let self else { return }
                MotionProbe.log("window \(Int(self.panel.frame.width))x\(Int(self.panel.frame.height)) target \(Int(self.islandTarget.width))x\(Int(self.islandTarget.height))")
            }
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screenParametersChanged() }
        // Switching desktops or full-screen apps (an event; nothing is polled): hold the island still until Apple's
        // island has settled again (`SpaceSwitchHold`).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.vm.spaceDidChange() }
        if !rendersHidden { installMouseMonitors() } // hidden renders never capture the pointer
        NotificationCenter.default.addObserver(forName: .notchySnapshot, object: nil, queue: .main) { [weak self] n in
            if let path = n.object as? String { self?.snapshot(to: path) }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            TouchLog.log("panel became key")
            self?.vm.panelIsKey = true
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            self?.vm.panelResignedKey()
        }

        // Liquid Glass draws in its active style only while glass is actually drawn (see `keepsActiveAppearance`):
        // follow the setting and Reduce transparency (an event when the accessibility display options change).
        let reduceTransparency = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .map { _ in NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
            .prepend(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        vm.$islandLook.combineLatest(reduceTransparency)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] look, reduce in
                self?.panel.keepsActiveAppearance = IslandLook.keepsWindowActive(
                    look: look, glassAvailable: IslandLook.glassAvailable, reduceTransparency: reduce)
            }
            .store(in: &bag)

        // Let the panel take keyboard focus only for the To-Do tab; hand focus back when the island closes.
        vm.$isExpanded.combineLatest(vm.$tab)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] expanded, tab in
                guard let self else { return }
                let wantsKey = FocusRules.panelWantsKey(expanded: expanded, tab: tab, hiddenRender: rendersHidden)
                self.panel.allowsKey = wantsKey
                if FocusRules.panelDropsKey(wantsKey: wantsKey, panelIsKey: self.panel.isKeyWindow) {
                    self.dropKeyboard()
                }
            }
            .store(in: &bag)

        // The panel is taller only while large tabs have a row of their own: follow the setting, the tabs and the notch.
        vm.$tabStyle.map { _ in () }
            .merge(with: vm.$enabledTabs.map { _ in () }, vm.$notchSize.map { _ in () })
            .receive(on: DispatchQueue.main) // after the change lands
            .sink { [weak self] in
                // Compare with the window itself, not the last value seen here: layout() also runs on screen changes.
                guard let self, !self.fitsIsland, self.panel.frame.height != self.vm.canvasHeight else { return }
                self.layout()
            }
            .store(in: &bag)

        // With a Dynamic Island the window follows the island: it grows before the island draws and shrinks once
        // it has settled. Runs only when the view model changes; nothing is polled.
        vm.objectWillChange
            .sink { [weak self] _ in
                self?.fitIslandWindowSoon()
                // scripts/motion-check.sh only: where the island is heading, once the change has landed.
                if MotionLog.isOn { DispatchQueue.main.async { [weak self] in self?.logIsland() } }
            }
            .store(in: &bag)

        // Two-finger sideways swipes over the open island switch tabs.
        panel.onTabSwipe = { [weak vm] in vm?.swipeTabs($0) }
        panel.tabSwipeEnabled = { [weak vm] in vm?.isExpanded ?? false }
        // Touchscreen Macs: a finger closes the island by swiping up, and it closes by itself after the last touch.
        vm.pointerInput.onIsland = { [weak self] in
            guard let self else { return false }
            return self.vm.interactiveRect(screenFrame: self.screenFrame).contains(NSEvent.mouseLocation)
        }
        Self.wireTouch(panel: panel, vm: vm, screenFrame: { [weak self] in self?.screenFrame ?? .zero })

        // Activity is computed from several services. Read it after the published change lands and only
        // restart measurements when the panel switches between hidden, compact and open.
        vm.objectWillChange
            .merge(with: Efficiency.shared.$isAwake.map { _ in () })
            .receive(on: DispatchQueue.main)
            .map { [weak vm] _ -> TimeInterval? in
                guard let vm, vm.hasDynamicIsland else { return nil }
                return DynamicIsland.refreshInterval(awake: Efficiency.shared.isAwake, island: vm.hasDynamicIsland,
                                                     expanded: vm.isExpanded, activity: vm.activity != .none)
            }
            .removeDuplicates()
            .sink { [weak self] interval in
                guard let self else { return }
                if self.vm.hasDynamicIsland {
                    self.panel.ignoresMouseEvents = rendersHidden || interval == nil || self.screenFrame.isEmpty
                }
                self.islandTimer?.invalidate()
                self.islandTimer = nil
                guard let interval else { return }
                if !self.vm.isExpanded { self.vm.updateIsland() } // expand() measures before showing the panel
                self.islandTimer = Timer.every(interval) { [weak self] _ in self?.vm.updateIsland() }
            }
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

    /// Gives the keyboard back to the app you were using (see `KeyboardHandback`): an invisible sink window at the
    /// island's level takes it and leaves the screen, so the island never steps off screen. `allowsKey` is already
    /// false, so AppKit can't hand the keyboard back to the panel. It then returns to the active app: the one you were
    /// using, or Settings when it's open.
    private func dropKeyboard() {
        keySink.level = panel.level
        keySink.setFrameOrigin(CGPoint(x: panel.frame.minX, y: panel.frame.maxY - 1))
        AppFocus.shared.panelDroppingKey {
            keySink.accepting = true
            MainActor.assumeIsolated { KeyboardHandback.drop(from: panel, via: keySink) } // always on the main queue
            keySink.accepting = false
        }
    }

    private var islandTimer: Timer?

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
        let size = CGSize(width: view.bounds.width, height: max(260, min(view.bounds.height, vm.panelOffsetY + island.height + 70)))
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

    /// A full-screen app hiding or showing the menu bar changes the screen's parameters but not its frame: that's part of
    /// a desktop switch, so the island holds still through it (`SpaceSwitchHold`).
    private func screenParametersChanged() {
        let target = DynamicIsland.targetScreen()
        if vm.hasDynamicIsland, let target, target.screen.frame == screenFrame { vm.spaceDidChange() }
        layout(target)
    }

    private func layout(_ target: (screen: NSScreen, placement: DynamicIsland.Placement)? = DynamicIsland.targetScreen()) {
        endNativeDrag()
        setApproachReceiver(false)
        updateMenuButton(visible: target?.placement.hasDynamicIsland == true && vm.showIslandButton && !isDemoMode)
        canvasView.canvas = canvas
        guard let (screen, placement) = target else {
            panel.ignoresMouseEvents = true
            vm.measureIsland = nil
            screenFrame = .zero
            return
        }
        screenFrame = screen.frame
        MotionLog.screen(screen.frame, scale: screen.backingScaleFactor)
        nearIslandEdge = false
        if vm.hasNotch != placement.hasNotch { vm.hasNotch = placement.hasNotch }
        if vm.notchSize != placement.size { vm.notchSize = placement.size }

        // Keep the selected screen's coordinates until AppKit reports a change. NSScreen objects can be recreated.
        let frame = screen.frame
        let topCG = (NSScreen.screens.first?.frame.maxY ?? frame.maxY) - frame.maxY
        vm.measureIsland = { [weak vm] in
            if placement.detection == .simulated, let vm {
                return DynamicIsland.simulatedMeasurement(cutout: vm.notchSize.width, bandHeight: vm.notchSize.height,
                                                          musicPlaying: vm.music.isPlaying && vm.music.hasTrack,
                                                          expanded: DynamicIsland.isSimulatedExpanded)
            }
            // Hidden renders (website clips) stay the same on every Mac; on screen (`--demo --show`) the demo fits
            // around Apple's real island, so it can be checked against it. Bounds only: no names or contents.
            if rendersHidden { return nil }
            return DynamicIsland.measuredFrame(frame: frame, screenTopCG: topCG, bandHeight: placement.size.height)
        }
        // At .mainMenu the system menu bar takes presses meant for the tabs. The status bar level
        // sits above it and below the native island. WindowServer doesn't reliably pass clicks through transparent
        // pixels, so with a Dynamic Island the window is only as big as the island (see `fitIslandWindow`).
        panel.level = Self.panelLevel(dynamicIsland: placement.hasDynamicIsland)
        if vm.hasDynamicIsland != placement.hasDynamicIsland { vm.hasDynamicIsland = placement.hasDynamicIsland }
        vm.updateIsland()
        panel.ignoresMouseEvents = rendersHidden || !vm.hasDynamicIsland || vm.isHiddenIdle || !Efficiency.shared.isAwake

        islandShrink?.cancel()
        islandShrink = nil
        canvasView.canvas = canvas
        if fitsIsland {
            let target = vm.islandWindowFrame(screenFrame: screenFrame)
            let previous = islandTarget
            islandTarget = target
            if vm.spaceHold.isActive, panel.frame.maxY == target.maxY, panel.frame.midX == target.midX {
                // Mid-switch on the same screen: never shrink the window now; the settle shrink does that afterwards.
                let covering = panel.frame.union(target)
                if covering != panel.frame { setPanelFrame(covering) }
                if covering != target {
                    let from = islandSmallest ?? (previous.isNull ? target.size : previous.size)
                    islandSmallest = CGSize(width: min(from.width, target.width), height: min(from.height, target.height))
                    scheduleIslandShrink()
                } else {
                    islandSmallest = nil
                }
            } else {
                islandSmallest = nil
                setPanelFrame(target)
            }
        } else {
            islandTarget = .null
            islandSmallest = nil
            setPanelFrame(CGRect(x: screenFrame.midX - canvas.width / 2, y: screenFrame.maxY - canvas.height,
                                 width: canvas.width, height: canvas.height))
        }
    }

    /// Fits the window once a change has landed, before SwiftUI draws it (see `BeforeDraw`).
    private lazy var islandFit = BeforeDraw { [weak self] in self?.fitIslandWindow() }

    private func fitIslandWindowSoon() {
        if fitsIsland { islandFit.request() }
    }

    /// Keeps the Dynamic Island window as small as the island. Growing happens at once (covering both the old and the
    /// new size while the island animates); shrinking waits until the island has settled, so nothing is clipped.
    private func fitIslandWindow() {
        guard fitsIsland, !screenFrame.isEmpty else { return }
        let target = vm.islandWindowFrame(screenFrame: screenFrame)
        guard let step = NotchViewModel.islandWindowStep(current: panel.frame, lastTarget: islandTarget, target: target,
                                                         screen: screenFrame, smallest: islandSmallest) else { return }
        islandTarget = target
        islandSmallest = step.shrinkLater ? step.smallest : nil
        if let frame = step.setNow { setPanelFrame(frame, label: "grow") }
        islandShrink?.cancel()
        islandShrink = nil
        guard step.shrinkLater else { return }
        scheduleIslandShrink()
    }

    /// Shrinks the window to `islandTarget` once the island has settled (and never in the middle of a desktop switch,
    /// when a window resize could make it slide with the desktop).
    private func scheduleIslandShrink() {
        islandShrink?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.islandShrink = nil
            if self.vm.spaceHold.isActive {
                self.scheduleIslandShrink()
                return
            }
            if self.fitsIsland, !self.islandTarget.isNull, self.panel.frame != self.islandTarget {
                self.setPanelFrame(self.islandTarget, label: "shrink")
            }
            self.islandSmallest = nil // the window fits the settled island again
        }
        islandShrink = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.islandSettleDelay, execute: work)
    }

    /// Every resize of the island's window goes through here, so `scripts/motion-check.sh` can line its recording up
    /// with what Notchy asked for (`MotionLog`, off unless its environment variable is set).
    private func setPanelFrame(_ frame: CGRect, label: String = "layout") {
        MotionProbe.timed(label) { panel.setFrame(frame, display: true) }
        MotionLog.window(frame)
    }

    private func logIsland() {
        if screenFrame.isEmpty {
            _ = MotionLog.takePendingEase() // no line to mark: drop it, so it can't mark a later spring
        } else {
            MotionLog.island(vm, screen: screenFrame)
        }
    }

    static func panelLevel(dynamicIsland: Bool) -> NSWindow.Level {
        dynamicIsland ? .statusBar : NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    }

    private func updateMenuButton(visible: Bool) {
        if visible && menuButton == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "macbook", accessibilityDescription: "Notchy")
            item.button?.toolTip = "Open or close Notchy"
            item.button?.target = self
            item.button?.action = #selector(toggleFromMenuBar)
            menuButton = item
        } else if !visible, let item = menuButton {
            NSStatusBar.system.removeStatusItem(item)
            menuButton = nil
            if vm.openedFromMenuBar { vm.collapse() }
        }
    }

    @objc private func toggleFromMenuBar() { vm.toggleFromMenuBar() }

    // MARK: Mouse

    /// The pointer is sampled on a light timer (10×/s idle, 25×/s near the island) instead of observing every
    /// mouse event: high-rate mice deliver up to 1,000 events a second, which would wake Notchy constantly.
    private func installMouseMonitors() {
        // Clicks are rare: remember the drag pasteboard at mouse-down to tell file drags from window drags.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            self?.pressOrigin = NSEvent.mouseLocation
            self?.drag.reset(to: NSPasteboard(name: .drag).changeCount)
            if self?.vm.openedFromMenuBar == true { self?.vm.collapse() }
            self?.vm.pressedElsewhere() // using the island by touch: a tap anywhere else closes it
        }) {
            monitors.append(m)
        }
        // Take the drop receiver down the moment a press ends, so it can't catch the next click before the next sample.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in
            guard let self, !self.nativeFileDrag else { return }
            self.setApproachReceiver(false)
        }) {
            monitors.append(m)
        }
        // The global monitor never sees presses in Notchy's own panel. Without this, files from the last drop would look
        // like a new drag when you press a tab and slide across the tab bar.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            self?.pressOrigin = NSEvent.mouseLocation
            self?.drag.reset(to: NSPasteboard(name: .drag).changeCount)
            return event
        }) {
            monitors.append(m)
        }
        if Efficiency.shared.isAwake { schedulePoll(engaged: false) }
        Efficiency.shared.$isAwake
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] awake in
                guard let self else { return }
                if awake {
                    self.layout()
                    self.schedulePoll(engaged: false)
                } else {
                    self.endNativeDrag()
                    self.setApproachReceiver(false)
                    self.pollTimer?.invalidate()
                    self.pollTimer = nil
                    self.pollInterval = 0
                    self.panel.ignoresMouseEvents = true
                }
            }
            .store(in: &bag)
    }

    private var drag = DragClassifier(baseline: NSPasteboard(name: .drag).changeCount)
    private var pollInterval: TimeInterval = 0

    private func schedulePoll(engaged: Bool) {
        let interval: TimeInterval = engaged ? 0.04 : (Efficiency.shared.isActive ? 0.2 : 0.1)
        guard interval != pollInterval || pollTimer == nil else { return }
        pollTimer?.invalidate()
        pollInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.updateMouse() }
        t.tolerance = interval * 0.25
        RunLoop.main.add(t, forMode: .common)
        RepeatingTimers.track(t)
        pollTimer = t
    }

    private var fileDragInside = false
    private var nativeFileDrag = false
    private var approachPanel: NSPanel?
    private var pendingDragEnd: DispatchWorkItem?
    /// Where the left button last went down outside Notchy: a press only arms the drop receiver once it moves.
    private var pressOrigin: CGPoint?

    private func endNativeDrag() {
        pendingDragEnd?.cancel()
        pendingDragEnd = nil
        guard nativeFileDrag else { return }
        nativeFileDrag = false
        fileDragInside = false
        vm.fileDragLeft()
        setApproachReceiver(false)
    }

    private func dropLocation(_ point: CGPoint) -> CGPoint? {
        guard vm.isExpanded, vm.acceptsDrops, pointerTarget(at: point) == .panel else { return nil }
        let size = vm.shapeSize
        let local = CGPoint(x: point.x - screenFrame.midX - vm.bodyOffsetX + size.width / 2,
                            y: screenFrame.maxY - vm.panelOffsetY - point.y)
        return CGRect(origin: .zero, size: size).contains(local) ? local : nil
    }

    /// Only arm the receiver while a button is held. It must never cover the
    /// menu bar or accept clicks while the user is simply pointing at it.
    private func setApproachReceiver(_ armed: Bool) {
        guard armed else {
            if approachPanel?.isVisible == true { approachPanel?.orderOut(nil) }
            return
        }
        var frame = DragClassifier.approachFrame(screen: screenFrame)
        if nativeFileDrag && vm.isExpanded {
            frame = frame.union(vm.interactiveRect(screenFrame: screenFrame)).intersection(screenFrame)
        }
        if approachPanel == nil {
            let receiver = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
            receiver.isOpaque = false
            receiver.backgroundColor = NSColor.black.withAlphaComponent(0.01)
            receiver.hasShadow = false
            receiver.animationBehavior = .none
            receiver.isMovable = false
            receiver.isReleasedWhenClosed = false
            receiver.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let view = FileApproachView(frame: CGRect(origin: .zero, size: frame.size))
            view.onFile = { [weak self] in
                guard let self, self.vm.acceptsDrops else { return }
                self.nativeFileDrag = true
                self.fileDragInside = true
                self.vm.fileDragMoved(to: nil)
                self.schedulePoll(engaged: true)
                // Resize only after the current event, whose location is in
                // the old window coordinates. Keep the receiver above the tiles.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.nativeFileDrag else { return }
                    self.setApproachReceiver(true)
                }
            }
            view.onMove = { [weak self] point in
                guard let self, self.nativeFileDrag else { return false }
                let local = self.dropLocation(point)
                self.vm.fileDragMoved(to: local)
                return local != nil
            }
            // Not gated on `nativeFileDrag`: a slow delivery after the fallback below ended the drag is still the
            // person's release over a tile.
            view.onDrop = { [weak self] board, point in
                guard let self, let local = self.dropLocation(point) else { return false }
                return self.vm.performFinderDrop(board, at: local)
            }
            view.onEnd = { [weak self] in self?.endNativeDrag() }
            // Passing over the island on the way somewhere else must not keep the drop choices (and this receiver,
            // which would take drops meant for the window below) for the rest of the drag. Checked after the event,
            // because resizing the receiver under the pointer also reports an exit.
            view.onExit = { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.nativeFileDrag, let frame = self.approachPanel?.frame,
                          !frame.contains(NSEvent.mouseLocation) else { return }
                    self.endNativeDrag()
                }
            }
            receiver.contentView = view
            approachPanel = receiver
        }
        guard let receiver = approachPanel else { return }
        if receiver.level != panel.level { receiver.level = panel.level }
        if receiver.frame != frame { receiver.setFrame(frame, display: true) }
        if !receiver.isVisible { receiver.orderFrontRegardless() }
    }

    private var nearIslandEdge = false

    private func pointerTarget(at location: CGPoint) -> DynamicIsland.PointerTarget {
        let overPanel = vm.interactiveRect(screenFrame: screenFrame).contains(location)
        guard vm.hasDynamicIsland else { return overPanel ? .panel : .outside }
        let point = CGPoint(x: location.x - screenFrame.midX, y: screenFrame.maxY - location.y)
        // One sample on approach covers system activities that changed while Notchy was invisible.
        let near = point.y >= 0 && point.y < DynamicIsland.edgeHeight && abs(point.x) <= DynamicIsland.maxIslandWidth / 2
            + DynamicIsland.margin + DynamicIsland.edgeWidth
        if near && !nearIslandEdge && vm.isHiddenIdle { vm.updateIsland() }
        nearIslandEdge = near
        return DynamicIsland.pointerTarget(at: point, gap: vm.centerGap, bottom: vm.islandBottom,
                                           bandHeight: vm.notchSize.height, hidden: vm.isHiddenIdle,
                                           expanded: vm.isExpanded, overPanel: overPanel)
    }

    private func updateMouse() {
        guard !screenFrame.isEmpty else { return }
        let location = NSEvent.mouseLocation
        let target = pointerTarget(at: location)
        let buttonDown = NSEvent.pressedMouseButtons & 1 != 0
        var inside = target == .panel || target == .edge || (target == .topCenter && !buttonDown)

        // Is a *file* being dragged? (The drag pasteboard changes when a drag starts; check its types once per drag.)
        var fileDrag = false
        if buttonDown {
            let pb = NSPasteboard(name: .drag)
            fileDrag = nativeFileDrag || drag.isFileDrag(count: pb.changeCount) { pb.types?.contains(.fileURL) ?? false }
            // Window moves / text selections passing over the collapsed island shouldn't open it.
            if inside && !fileDrag && !vm.isExpanded { inside = false }
        }

        if nativeFileDrag {
            if buttonDown {
                setApproachReceiver(true)
            } else if pendingDragEnd == nil {
                // Mouse-up can be sampled before AppKit delivers performDragOperation.
                // Let the destination finish. A cancelled drag may have exited the window.
                let end = DispatchWorkItem { [weak self] in self?.endNativeDrag() }
                pendingDragEnd = end
                DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: end)
            }
        } else {
            // Only while the drag pasteboard hasn't changed since the press: Finder's file drags leave it alone until
            // they reach a destination, while text, links and other apps' drags change it at once and go past.
            let changed = NSPasteboard(name: .drag).changeCount != drag.baseline
            setApproachReceiver(buttonDown && !fileDrag && !vm.isExpanded && vm.acceptsDrops &&
                                DragClassifier.shouldArm(at: location, screen: screenFrame, pressedAt: pressOrigin,
                                                         pasteboardChanged: changed))
        }

        // Finder drags can approach through the camera gap or just below it. Ordinary hover
        // and click routing still belong to macOS there. Keep the tiles visible while crossing
        // the gap to a panel below a larger system card.
        let approaching = DragClassifier.approachesIsland(location, screen: screenFrame, fileDrag: fileDrag)
        let trackingFile = fileDrag && vm.acceptsDrops &&
            (inside || approaching || (fileDragInside && target == .passThrough))
        if nativeFileDrag {
            if buttonDown { vm.fileDragMoved(to: dropLocation(location)) }
        } else if trackingFile || fileDragInside {
            let local = dropLocation(location)
            if trackingFile {
                vm.fileDragMoved(to: local)
            } else if !buttonDown, let local {
                // Use the release position, never the last sampled tile after a fast exit.
                vm.fileDragReleased(at: local)
                drag.reset(to: NSPasteboard(name: .drag).changeCount)
            } else {
                vm.fileDragLeft()
            }
            fileDragInside = trackingFile
        }

        // Touch can arrive anywhere while the pointer is stationary. On island displays visibility
        // controls input above, independently of the pointer; that's safe because the window covers only the island
        // (`fitIslandWindow`). Other screens retain pointer gating.
        if !vm.hasDynamicIsland {
            let capture = inside && !vm.isHiddenIdle
            if panel.ignoresMouseEvents == capture { panel.ignoresMouseEvents = !capture }
        }
        // The notch itself is the top strip; a pop-up hangs below it. Pointing at the notch opens the island even
        // while a notification is showing.
        let overNotch = inside && NotchViewModel.isInNotchBand(location, screenFrame: screenFrame, notchHeight: vm.bandHeight)
        // After a touch the pointer rests where the finger was: that isn't hovering, so it neither keeps the island
        // open nor opens it again. Moving the mouse or trackpad hands hovering back to the pointer.
        if vm.endStuckTouch(now: ProcessInfo.processInfo.systemUptime, heldByRecognizer: panel.fingerPanHolding) {
            panel.resetTouches()
        }
        if !fileDrag, vm.pointerParkedByTouch(at: location) {
            schedulePoll(engaged: vm.isExpanded) // a closed island under a resting pointer drops to the idle rate
            return
        }
        vm.setHovering(trackingFile || inside || target == .passThrough, overNotch: overNotch)
        // A held button elsewhere on screen (a window drag, a selection) keeps the idle rate.
        let pressNearIsland = buttonDown && DragClassifier.shouldArm(at: location, screen: screenFrame)
        schedulePoll(engaged: inside || vm.isExpanded || fileDrag || pressNearIsland || approachPanel?.isVisible == true)
    }
}
