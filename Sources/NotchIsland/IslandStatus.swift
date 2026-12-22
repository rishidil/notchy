import Foundation

/// Shared by the app and its WidgetKit extension. No strings from a chat, file or agent cross this boundary.
enum IslandStatus: Codable, Hashable, Sendable {
    enum Phase: String, Codable { case timer, focus, shortBreak, longBreak }
    enum AI: String, Codable { case thinking, searching, working, writing }
    enum Destination: String { case timer, claude, agents }

    case timer(Phase, end: Date)
    case paused(Phase, seconds: Int)
    case ai(AI)
    case agents(running: Int, waiting: Int)

    var destination: Destination {
        switch self {
        case .timer, .paused: return .timer
        case .ai: return .claude
        case .agents: return .agents
        }
    }

    var url: URL? { URL(string: "notchy://activity/" + destination.rawValue) }

    /// Only navigate to one of the three supported destinations. A link never starts a timer or answers a request.
    static func destination(for url: URL) -> Destination? {
        guard url.scheme == "notchy", url.host == "activity",
              let value = Destination(rawValue: String(url.path.dropFirst())),
              url.absoluteString == "notchy://activity/" + value.rawValue else { return nil }
        return value
    }
}

#if NOTCHY_ACTIVITYKIT
import ActivityKit

@available(macOS 27.3, *)
struct NotchyActivityAttributes: ActivityAttributes {
    typealias ContentState = IslandStatus
}
#endif
