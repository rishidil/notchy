import Foundation

/// Keeps a click meant for one request from landing on another. An approval card shows the thread's first pending
/// request; when that one is answered (or handled in T3 Code) the next takes its place under the pointer. Buttons wait
/// a moment after a different request appears, and every action says which request it was shown for.
enum ApprovalArming {
    /// How long a request's buttons stay off after it appears (a double-click can't reach the next request).
    static let delay: TimeInterval = 0.6

    /// Whether a request shown since `shownAt` may be acted on at `now`. Never when it wasn't marked as shown.
    static func isArmed(shownAt: Date?, now: Date) -> Bool {
        guard let shownAt else { return false }
        return now.timeIntervalSince(shownAt) >= delay
    }

    /// An action is only valid for the request it was shown for, and only while that is still the current one.
    static func acceptsAction(displayedID: String, currentID: String?) -> Bool {
        displayedID == currentID
    }
}

/// Which request's buttons are armed. Compared with the clock at click time, so nothing runs while idle (the view only
/// schedules one re-render for when the wait is over).
struct ApprovalArmingState: Equatable {
    private(set) var shownID: String?
    private(set) var shownAt: Date?

    /// The card now shows `id` (nil: no request). Call when it changes, and when the card appears again (a tab
    /// switch or the panel opening puts it under the pointer).
    mutating func show(_ id: String?, now: Date) {
        shownID = id
        shownAt = id == nil ? nil : now
    }

    func isArmed(for id: String, now: Date) -> Bool {
        shownID == id && ApprovalArming.isArmed(shownAt: shownAt, now: now)
    }
}

/// What Return does in the Agents composer, decided from the request the person was looking at when they began typing.
enum DraftSubmitDecision: Equatable {
    case send
    case answer
    /// The request changed while typing: keep the text and ask for another Return.
    case holdRequestChanged(requestAppeared: Bool)
    /// The card just appeared; answering waits a moment.
    case holdJustAppeared

    var notice: String? {
        switch self {
        case .holdRequestChanged(requestAppeared: true): "A new request is waiting above. Check it, then press Return again."
        case .holdRequestChanged(requestAppeared: false): "That request was handled. Press Return again to send your message."
        case .holdJustAppeared: "A new request just appeared. Press Return again in a moment."
        case .send, .answer: nil
        }
    }

    static func decide(requestAtTyping: String?, hasTag: Bool, current: String?, answersQuestion: Bool, armed: Bool) -> Self {
        if hasTag, requestAtTyping != current { return .holdRequestChanged(requestAppeared: current != nil) }
        guard answersQuestion else { return .send }
        return armed ? .answer : .holdJustAppeared
    }
}

/// The request showing when a draft was begun (empty to non-empty), per draft, so Return can tell a message the person
/// typed from an answer to a question that appeared while they typed.
struct DraftRequestTags: Equatable {
    private struct Tag: Equatable { let requestID: String? }
    private var tags: [AgentDrafts.Key: Tag] = [:]

    mutating func draftChanged(for key: AgentDrafts.Key?, wasEmpty: Bool, isEmpty: Bool, current: String?) {
        guard let key else { return }
        if isEmpty { tags[key] = nil } else if wasEmpty { tags[key] = Tag(requestID: current) }
    }

    /// The person has seen the current request: the next Return goes through.
    mutating func acknowledge(for key: AgentDrafts.Key?, current: String?) {
        guard let key else { return }
        tags[key] = Tag(requestID: current)
    }

    mutating func clear(for key: AgentDrafts.Key?) {
        guard let key else { return }
        tags[key] = nil
    }

    func hasTag(for key: AgentDrafts.Key?) -> Bool { key.flatMap { tags[$0] } != nil }
    func requestAtTyping(for key: AgentDrafts.Key?) -> String? { key.flatMap { tags[$0] }?.requestID }
}

/// One delayed callback at a time (a new schedule or `cancel` drops the one waiting). Nothing runs while idle.
final class OneShotTimer {
    private var work: DispatchWorkItem?

    func schedule(after seconds: TimeInterval, _ fire: @escaping () -> Void) {
        work?.cancel()
        let item = DispatchWorkItem(block: fire)
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    func cancel() { work?.cancel(); work = nil }
}
