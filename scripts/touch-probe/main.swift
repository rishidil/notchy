// Touch probe: shows how macOS delivers a finger, a trackpad click and a mouse click to a window.
// Run with ./scripts/touch-probe/run.sh, then in the window: tap and swipe with a finger, click with the trackpad,
// click with a mouse. Every event is printed and saved to ~/Desktop/notchy-touch-probe.txt. Nothing else is recorded.
//
// Findings (Mac17,13, macOS 27.2):
// - A finger swiping on the screen reaches NSWindow.sendEvent as nothing at all: no .directTouch, no .gesture with
//   direct NSTouches, no mouse events, and the pointer doesn't move. Only an NSPanGestureRecognizer with
//   allowedTouchTypes = [.direct] sees it (began, changed, ended). Notchy listens with one (NotchPanel.installFingerPan).
// - Trackpad clicks and drags arrive as leftMouseDown/Dragged/Up with subtype .touch (3), plus .pressure events and
//   indirect NSTouches. So a mouse event's .touch subtype does NOT mean a finger (TouchInput.pointerSubtypeMeansFinger).
// - A finger tap still reaches SwiftUI's tap gestures, and the pointer stays where it was.
// The click recognizer below (direct touches only) logs finger taps, to check how taps arrive on other Macs.
// - Notchy 1.25.7's first build allowed direct touches on its SwiftUI hosting view and put the pan there: on the
//   touchscreen no tap or button worked any more (only list scrolling). The two SwiftUI panels on the right reproduce
//   that: tap each button and box with a finger and see which log "SwiftUI ... fired". Panel A is set up as Notchy
//   ships now (pan on the view around the hosting view, vertical drags only, touch types untouched); panel B as the
//   first build.
import AppKit
import SwiftUI

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/notchy-touch-probe.txt")
FileManager.default.createFile(atPath: logURL.path, contents: nil)
let logHandle = try! FileHandle(forWritingTo: logURL)

func log(_ line: String) {
    let stamped = String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + line
    print(stamped)
    logHandle.write((stamped + "\n").data(using: .utf8)!)
}

func pointerState() -> String {
    let p = NSEvent.mouseLocation
    return String(format: "pointer=(%.1f, %.1f) buttons=%d", p.x, p.y, NSEvent.pressedMouseButtons)
}

func describe(_ touches: Set<NSTouch>, in view: NSView?) -> String {
    touches.map { t in
        let type = t.type == .direct ? "direct" : "indirect"
        let loc = t.type == .direct ? t.location(in: view) : t.normalizedPosition
        return String(format: "%@ phase=%lu at=(%.1f, %.1f) id=%@", type, t.phase.rawValue, loc.x, loc.y, "\(t.identity.hash)")
    }.joined(separator: "; ")
}

final class ProbeWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        var parts = ["sendEvent type=\(event.type.rawValue) (\(event.type))"]
        switch event.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .mouseMoved,
             .otherMouseDown, .otherMouseUp:
            parts.append("subtype=\(event.subtype.rawValue)\(event.subtype == .touch ? " (touch)" : "")")
            parts.append("clicks=\(event.clickCount) pressure=\(event.pressure)")
            parts.append("associated=\(event.associatedEventsMask.rawValue)")
            parts.append(String(format: "inWindow=(%.1f, %.1f)", event.locationInWindow.x, event.locationInWindow.y))
        case .directTouch, .gesture, .beginGesture, .endGesture:
            parts.append("touches=[\(describe(event.touches(matching: .any, in: contentView), in: contentView))]")
        case .scrollWheel:
            parts.append("phase=\(event.phase.rawValue) momentum=\(event.momentumPhase.rawValue) precise=\(event.hasPreciseScrollingDeltas)")
            parts.append(String(format: "dx=%.1f dy=%.1f", event.scrollingDeltaX, event.scrollingDeltaY))
        case .pressure:
            parts.append("stage=\(event.stage) pressure=\(event.pressure)")
        default: break
        }
        parts.append(pointerState())
        log(parts.joined(separator: " "))
        if event.type == .leftMouseUp || event.type == .directTouch {
            // Where the pointer ends up after a finger lifts (macOS may move it afterwards).
            for delay in [0.1, 0.5, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { log("  +\(delay)s after \(event.type): \(pointerState())") }
            }
        }
        super.sendEvent(event)
    }
}

/// Lets every recognizer see every touch, so one never hides another.
final class Simultaneous: NSObject, NSGestureRecognizerDelegate {
    func gestureRecognizer(_ g: NSGestureRecognizer, shouldRecognizeSimultaneouslyWith other: NSGestureRecognizer) -> Bool { true }
}

final class ProbeView: NSView {
    let simultaneous = Simultaneous()
    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.direct, .indirect]
        wantsRestingTouches = true
        // Two pans: the default (left button allowed), and exactly what Notchy ships (NotchPanel.configureFingerPan:
        // direct touches, no mouse buttons, delays nothing). The log says which one fires.
        let pan = NSPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.allowedTouchTypes = [.direct]
        pan.delegate = simultaneous
        addGestureRecognizer(pan)
        let shipped = NSPanGestureRecognizer(target: self, action: #selector(pannedShipped(_:)))
        shipped.allowedTouchTypes = [.direct]
        shipped.buttonMask = 0
        shipped.delaysPrimaryMouseButtonEvents = false
        shipped.delaysSecondaryMouseButtonEvents = false
        shipped.delaysOtherMouseButtonEvents = false
        shipped.delaysKeyEvents = false
        shipped.delaysMagnificationEvents = false
        shipped.delaysRotationEvents = false
        shipped.delegate = simultaneous
        addGestureRecognizer(shipped)
        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.allowedTouchTypes = [.direct]
        tap.buttonMask = 0 // fingers only: trackpad and mouse clicks are logged by sendEvent
        tap.delaysPrimaryMouseButtonEvents = false
        tap.delegate = simultaneous
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        let text = "Tap and swipe here with a finger, then click with the trackpad, then with a mouse.\nLog: \(logURL.path)"
        text.draw(in: bounds.insetBy(dx: 20, dy: 20), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 15)])
    }
    @objc func panned(_ g: NSPanGestureRecognizer) { logPan(g, "pan recognizer (default, left button)") }
    @objc func pannedShipped(_ g: NSPanGestureRecognizer) { logPan(g, "pan recognizer (as shipped, buttonMask 0)") }
    func logPan(_ g: NSPanGestureRecognizer, _ name: String) {
        let t = g.translation(in: self), v = g.velocity(in: self)
        log(String(format: "%@ state=%ld translation=(%.1f, %.1f) velocity=(%.0f, %.0f)", name, g.state.rawValue, t.x, t.y, v.x, v.y))
    }
    @objc func tapped(_ g: NSClickGestureRecognizer) {
        let p = g.location(in: self)
        log(String(format: "click recognizer (direct) state=%ld at=(%.1f, %.1f) %@", g.state.rawValue, p.x, p.y, pointerState()))
    }
    override func touchesBegan(with event: NSEvent) { log("touchesBegan [\(describe(event.touches(matching: .began, in: self), in: self))]") }
    override func touchesMoved(with event: NSEvent) { log("touchesMoved [\(describe(event.touches(matching: .moved, in: self), in: self))]") }
    override func touchesEnded(with event: NSEvent) { log("touchesEnded [\(describe(event.touches(matching: .ended, in: self), in: self))]") }
    override func touchesCancelled(with event: NSEvent) { log("touchesCancelled") }
}

/// A SwiftUI button and tap target, each logging when it fires.
struct TapTargets: View {
    let name: String
    var body: some View {
        VStack(spacing: 12) {
            Text("SwiftUI panel \(name)").foregroundStyle(.white)
            Button("Button \(name)") { log("SwiftUI button \(name) fired") }
            RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.15)).frame(width: 200, height: 60)
                .overlay(Text("Tap box \(name)").foregroundStyle(.white))
                .onTapGesture { log("SwiftUI onTapGesture \(name) fired") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.1))
    }
}

/// Mirrors NotchPanel.installFingerPan / FingerPanDelegate (panel A) or the first build (panel B).
final class PanLogger: NSObject, NSGestureRecognizerDelegate {
    let name: String
    let verticalOnly: Bool
    init(name: String, verticalOnly: Bool) { self.name = name; self.verticalOnly = verticalOnly }
    @objc func panned(_ g: NSPanGestureRecognizer) {
        let t = g.translation(in: nil)
        log(String(format: "pan %@ state=%ld translation=(%.1f, %.1f)", name, g.state.rawValue, t.x, t.y))
    }
    func gestureRecognizerShouldBegin(_ g: NSGestureRecognizer) -> Bool {
        guard verticalOnly, let pan = g as? NSPanGestureRecognizer else { return true }
        let v = pan.velocity(in: nil), t = pan.translation(in: nil)
        let use = (v.x == 0 && v.y == 0) ? t : v
        return abs(use.y) > abs(use.x)
    }
    func gestureRecognizer(_ g: NSGestureRecognizer, shouldRecognizeSimultaneouslyWith other: NSGestureRecognizer) -> Bool { true }
    func gestureRecognizer(_ g: NSGestureRecognizer, shouldRequireFailureOf other: NSGestureRecognizer) -> Bool { false }
    func gestureRecognizer(_ g: NSGestureRecognizer, shouldBeRequiredToFailBy other: NSGestureRecognizer) -> Bool { false }
}
var panLoggers: [PanLogger] = []

func swiftUIPanel(_ name: String, frame: NSRect, firstBuild: Bool) -> NSView {
    let container = NSView(frame: frame)
    let host = NSHostingView(rootView: TapTargets(name: name))
    host.frame = container.bounds
    container.addSubview(host)
    let logger = PanLogger(name: name, verticalOnly: !firstBuild)
    panLoggers.append(logger)
    let pan = NSPanGestureRecognizer(target: logger, action: #selector(PanLogger.panned(_:)))
    pan.allowedTouchTypes = [.direct]
    pan.buttonMask = 0
    pan.delaysPrimaryMouseButtonEvents = false
    pan.delaysSecondaryMouseButtonEvents = false
    pan.delaysOtherMouseButtonEvents = false
    pan.delaysKeyEvents = false
    pan.delaysMagnificationEvents = false
    pan.delaysRotationEvents = false
    pan.delegate = logger
    if firstBuild {
        host.allowedTouchTypes.insert(.direct)
        host.addGestureRecognizer(pan)
    } else {
        container.addGestureRecognizer(pan)
    }
    return container
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = ProbeWindow(contentRect: NSRect(x: 200, y: 200, width: 960, height: 420),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.title = "Notchy touch probe"
let root = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 420))
root.addSubview(ProbeView(frame: NSRect(x: 0, y: 0, width: 640, height: 420)))
root.addSubview(swiftUIPanel("A (as shipped)", frame: NSRect(x: 640, y: 210, width: 320, height: 210), firstBuild: false))
root.addSubview(swiftUIPanel("B (first build)", frame: NSRect(x: 640, y: 0, width: 320, height: 210), firstBuild: true))
window.contentView = root
window.acceptsMouseMovedEvents = false
window.makeKeyAndOrderFront(nil)
if let screen = window.screen, screen.responds(to: NSSelectorFromString("touchCapabilities")) {
    log("screen touchCapabilities=\(screen.value(forKey: "touchCapabilities") ?? "?")")
}
log("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in app.terminate(nil) }
app.activate(ignoringOtherApps: true)
app.run()
