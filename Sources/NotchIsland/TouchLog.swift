import AppKit

/// Opt-in diagnostics for touchscreen Macs: `NOTCHY_TOUCH_LOG=<path>` writes what Notchy saw from fingers and why the
/// island opened or closed (event kinds, recognizer states, touch phases, hover changes, every close with the code
/// that asked for it), one timestamped line each. Off unless the variable is set; no personal data (no text, titles or
/// names), only island coordinates. Works in demo mode and normal use.
enum TouchLog {
    static let url: URL? = {
        guard let path = ProcessInfo.processInfo.environment["NOTCHY_TOUCH_LOG"], !path.isEmpty else { return nil }
        FileManager.default.createFile(atPath: path, contents: nil)
        return URL(fileURLWithPath: path)
    }()
    static var isOn: Bool { url != nil }
    private static let queue = DispatchQueue(label: "notchy.touch-log", qos: .utility)
    private static let handle: FileHandle? = url.flatMap { try? FileHandle(forWritingTo: $0) }

    /// `message` is only built while the log is on.
    static func log(_ message: @autoclosure () -> String) {
        guard let handle else { return }
        let line = String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + message() + "\n"
        queue.async { handle.write(Data(line.utf8)) }
    }

    static func point(_ p: CGPoint) -> String { String(format: "(%.0f, %.0f)", p.x, p.y) }

    /// How long since the system last saw a real mouse/trackpad move and a left press (tells a moved pointer from a
    /// pointer a touch put somewhere).
    static func pointerHistory() -> String {
        let moved = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)
        let down = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return String(format: "sinceMouseMoved=%.2fs sinceLeftDown=%.2fs", moved, down)
    }
}
