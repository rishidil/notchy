import AppKit

/// Touchscreen Macs (macOS 27). A finger has no hover: it lands, taps or drags, and lifts. The island must still close
/// by itself after you stop touching it, and swiping up on the open island closes it, like on iPhone.
///
/// macOS can hand a finger to a window in more than one way (whichever arrives first for a finger owns it until it
/// lifts, so a finger reported twice counts once):
/// - `NSEvent.EventType.directTouch` events, or gesture events, carrying `NSTouch`es of type `.direct`: always used;
/// - mouse events (down, dragged, up) with `subtype == .touch`: only with `pointerSubtypeMeansFinger`;
/// - an `NSPanGestureRecognizer` limited to direct touches (`panSamples`). On a touchscreen MacBook (Mac17,13, macOS
///   27.2) a finger dragging on the screen reaches the window as none of the events above (no `.directTouch`, no
///   gesture events, no mouse events, the pointer doesn't move), yet this recognizer sees it. It only starts once the
///   finger has moved a little, and only for a mostly vertical drag, so a finger resting still or dragging a slider
///   is reported only by the other sources.
/// And whatever the event says, a tap that opens the island while the pointer is somewhere else was a finger.
/// Everything is driven by those events and the existing pointer samples; nothing new is polled.
enum TouchInput {
    enum Phase: Equatable { case began, moved, ended, cancelled }

    /// Where a finger reports from (see `TouchStream`).
    enum Source: Equatable { case directTouch, touchMouse, panRecognizer }

    /// One step of a finger, in screen coordinates (y grows upward), `time` in seconds.
    struct Sample: Equatable {
        var phase: Phase
        var location: CGPoint
        var time: TimeInterval
        /// The finger landed on content that scrolls up and down (a list), where dragging up scrolls instead of closing.
        var inScrollingContent = false
    }

    /// Pointer events marked `.touch` also count as a finger. Stays off: on a touchscreen Mac (Mac17,13, macOS 27.2,
    /// `scripts/touch-probe`) trackpad clicks and drags DO arrive as left-button mouse events with `subtype == .touch`
    /// (plus `.pressure` events and indirect `NSTouch`es), while a finger on the screen sends no mouse events at all.
    /// Turning it on would make every trackpad click park the pointer and close the island on a timer.
    static let pointerSubtypeMeansFinger = false

    /// A mouse event made from a finger on the screen. `subtype` is only read for mouse events: AppKit raises for others.
    static func isTouchMouseEvent(type: NSEvent.EventType, subtype: () -> NSEvent.EventSubtype) -> Bool {
        guard mousePhase(type) != nil else { return false }
        return subtype() == .touch
    }

    /// The finger phase a left-button mouse event stands for (only the primary button: a finger is a left click).
    static func mousePhase(_ type: NSEvent.EventType) -> Phase? {
        switch type {
        case .leftMouseDown: return .began
        case .leftMouseDragged: return .moved
        case .leftMouseUp: return .ended
        default: return nil
        }
    }

    static func phase(_ touch: NSTouch.Phase) -> Phase? {
        if touch.contains(.began) { return .began }
        if touch.contains(.cancelled) { return .cancelled }
        if touch.contains(.ended) { return .ended }
        if touch.contains(.moved) { return .moved }
        return nil // stationary: nothing new
    }

    /// The finger steps a direct-touch pan recognizer's state stands for, in screen coordinates (y up).
    /// `location` and `translation` are in window coordinates; `time` is now (the recognizer has no event timestamp).
    /// The recognizer begins only once the finger has moved, so the finger is reported as landing where and when the
    /// recognizer began: distance and flick speed are measured from there, never from a guessed earlier time (that
    /// made a slow creep read as a fast flick). Only the list check looks at where the finger really landed
    /// (`location - translation`): `scrollsVertically` is asked, in window coordinates, whether that point is in a
    /// list that scrolls up and down. (A pan recognizer never sends its action for `.failed`, so it isn't mapped.)
    static func panSamples(state: NSGestureRecognizer.State, location: CGPoint, translation: CGPoint, time: TimeInterval,
                           toScreen: (CGPoint) -> CGPoint, scrollsVertically: (CGPoint) -> Bool) -> [Sample] {
        let here = toScreen(location)
        switch state {
        case .began:
            let landed = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
            return [Sample(phase: .began, location: here, time: time, inScrollingContent: scrollsVertically(landed))]
        case .changed: return [Sample(phase: .moved, location: here, time: time)]
        case .ended: return [Sample(phase: .ended, location: here, time: time)]
        case .cancelled: return [Sample(phase: .cancelled, location: here, time: time)]
        default: return []
        }
    }

    /// Should the finger pan start? Only for a drag that's mostly up or down: taps never move, and sideways drags
    /// belong to sliders and rows. `velocity` decides; if it's zero, how far the finger has gone does.
    static func panMayBegin(velocity: CGPoint, translation: CGPoint) -> Bool {
        let v = (velocity.x == 0 && velocity.y == 0) ? translation : velocity
        return abs(v.y) > abs(v.x)
    }

    /// Event types that can carry direct (on-screen) `NSTouch`es.
    static func carriesTouches(_ type: NSEvent.EventType) -> Bool {
        type == .directTouch || type == .gesture
    }
}

/// One finger at a time, from one source. A finger may be reported both as direct touches and as pointer events; the
/// first source to report it owns it until it lifts, and the other is ignored. Other fingers are ignored too.
struct TouchStream {
    private(set) var owner: TouchInput.Source?
    private var finger: AnyHashable?

    var isTouching: Bool { owner != nil }

    /// Should this step be used? `finger` identifies the touch for direct touches (nil for pointer events).
    mutating func accept(_ phase: TouchInput.Phase, from source: TouchInput.Source, finger id: AnyHashable? = nil) -> Bool {
        switch phase {
        case .began:
            guard owner == nil else { return false }
            owner = source
            finger = id
            return true
        case .moved:
            return owner == source && finger == id
        case .ended, .cancelled:
            guard owner == source, finger == id else { return false }
            owner = nil
            finger = nil
            return true
        }
    }

    /// Forget a finger that never lifted (the window went away under it).
    mutating func reset() { owner = nil; finger = nil }
}

/// Swiping up on the open island closes it. Fires once per finger: as soon as the finger has gone far enough up, or
/// when it lifts after a quick flick. Sideways drags (sliders, side-scrolling rows) and drags that start in a list
/// that scrolls never close it. Sideways finger drags don't switch tabs either: they belong to the sliders and rows
/// inside a tab, and the tab bar is one tap away.
struct TouchSwipe {
    /// Upward travel (points) that closes the island while the finger is still down.
    static let distance: CGFloat = 40
    /// A shorter flick closes it too, if the finger lifts moving at least `flickSpeed` points a second.
    static let flickDistance: CGFloat = 16
    static let flickSpeed: CGFloat = 300
    /// Mostly vertical: up at least twice as far as sideways (within about 27° of straight up).
    static let verticalRatio: CGFloat = 2
    /// Once a finger has gone this far sideways or down, it's doing something else for the rest of the touch.
    static let giveUp: CGFloat = 24

    private var start: CGPoint?
    private var startTime: TimeInterval = 0

    /// Only on the open island, and not in a list that scrolls up and down.
    static func canStart(expanded: Bool, onIsland: Bool, inScrollingContent: Bool) -> Bool {
        expanded && onIsland && !inScrollingContent
    }

    /// Is a finger that moved (dx, dy) (y up) in `elapsed` seconds a swipe up? `lifted`: the finger has just lifted.
    static func isDismiss(dx: CGFloat, dy: CGFloat, elapsed: TimeInterval, lifted: Bool) -> Bool {
        guard dy > 0, dy >= verticalRatio * abs(dx) else { return false }
        if dy >= distance { return true }
        guard lifted, dy >= flickDistance, elapsed > 0 else { return false }
        return dy / CGFloat(elapsed) >= flickSpeed
    }

    static func abandons(dx: CGFloat, dy: CGFloat) -> Bool {
        (abs(dx) >= giveUp && abs(dx) > dy) || dy <= -giveUp
    }

    mutating func began(at point: CGPoint, time: TimeInterval, eligible: Bool) {
        start = eligible ? point : nil
        startTime = time
    }

    /// True once: the island should close now.
    mutating func moved(to point: CGPoint, time: TimeInterval) -> Bool { step(point, time, lifted: false) }

    mutating func ended(at point: CGPoint, time: TimeInterval) -> Bool {
        defer { start = nil }
        return step(point, time, lifted: true)
    }

    mutating func cancel() { start = nil }

    private mutating func step(_ point: CGPoint, _ time: TimeInterval, lifted: Bool) -> Bool {
        guard let start else { return false }
        let dx = point.x - start.x, dy = point.y - start.y
        if Self.isDismiss(dx: dx, dy: dy, elapsed: time - startTime, lifted: lifted) {
            self.start = nil // handled: the rest of this touch does nothing
            return true
        }
        if Self.abandons(dx: dx, dy: dy) { self.start = nil }
        return false
    }
}

/// After a touch the pointer is parked where the finger was (or wherever the mouse left it). That isn't hovering:
/// while it hasn't moved, Notchy ignores it, so the island can close by itself and doesn't open again under a resting
/// pointer. Moving the mouse or trackpad ends the touch session and hovering works as usual.
struct TouchPresence {
    private(set) var isActive = false
    private(set) var fingerDown = false
    /// Where the pointer was when the finger lifted, and where the finger lifted (macOS may move the pointer there).
    private(set) var parkedSpots: [CGPoint] = []
    /// The finger's last reported position and time (screen coordinates, event time).
    private(set) var lastLocation: CGPoint = .zero
    private(set) var lastEvent: TimeInterval = 0
    /// How far (points) the pointer may drift and still count as parked.
    static let slop: CGFloat = 2
    /// A finger silent this long (seconds) with no button down has lifted without saying so.
    static let stuckAfter: TimeInterval = 1

    mutating func began(at point: CGPoint, time: TimeInterval) {
        isActive = true
        fingerDown = true
        parkedSpots = []
        lastLocation = point
        lastEvent = time
    }

    mutating func moved(to point: CGPoint, time: TimeInterval) {
        guard fingerDown else { return }
        lastLocation = point
        lastEvent = time
    }

    mutating func ended(pointer: CGPoint, lift: CGPoint) {
        isActive = true
        fingerDown = false
        parkedSpots = pointer == lift ? [pointer] : [pointer, lift]
    }

    /// A finger is down by our count, but nothing has been heard from it for `stuckAfter` and no button is pressed.
    func looksStuck(now: TimeInterval, buttonDown: Bool) -> Bool {
        fingerDown && !buttonDown && now - lastEvent >= Self.stuckAfter
    }

    /// Is the pointer at `point` left over from a touch (not a hover)? False once it moves away, which ends the session.
    mutating func holds(_ point: CGPoint) -> Bool {
        guard isActive else { return false }
        if fingerDown { return true }
        if parkedSpots.contains(where: { abs(point.x - $0.x) <= Self.slop && abs(point.y - $0.y) <= Self.slop }) { return true }
        self = TouchPresence()
        return false
    }

    mutating func reset() { self = TouchPresence() }
}

extension NotchViewModel {
    /// What the island does once you stop touching it: close, wait (something keeps it open for now: check again
    /// shortly), or nothing (it was opened from the menu bar button, or a finger is down again).
    enum TouchIdleStep: Equatable { case close, wait, nothing }

    static func touchIdleStep(touchActive: Bool, fingerDown: Bool, openedFromMenuBar: Bool, keptOpen: Bool) -> TouchIdleStep {
        guard touchActive, !fingerDown, !openedFromMenuBar else { return .nothing }
        return keptOpen ? .wait : .close
    }
}
