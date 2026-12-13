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

    /// What the buttons on a card are armed for: the request, and (questions in one set share a request ID and are shown
    /// one at a time) the question showing now. A new question re-arms the card, so a double-click can't answer the next one.
    static func key(requestID: String, questionID: String?) -> String {
        questionID.map { "\(requestID)#\($0)" } ?? requestID
    }

    /// Whether `requestID` is still the request an answer should go to: the first one T3 Code has pending for its thread
    /// (read fresh from its database, for any thread, selected in the Agents tab or not).
    static func isFirstPending(requestID: String, pendingIDs: [String]) -> Bool {
        acceptsAction(displayedID: requestID, currentID: pendingIDs.first)
    }

    /// Why an answer isn't sent, told apart so the message is true: T3 Code's list couldn't be read, the request is no
    /// longer pending (answered, here or in T3 Code), or a different request is now first.
    enum Refusal: Equatable { case couldntCheck, gone, changed }

    /// `nil` means the request is still first and may be sent. `pendingIDs` is `nil` when the list couldn't be read.
    static func refusal(requestID: String, pendingIDs: [String]?) -> Refusal? {
        guard let pendingIDs else { return .couldntCheck }
        if isFirstPending(requestID: requestID, pendingIDs: pendingIDs) { return nil }
        return pendingIDs.contains(requestID) ? .changed : .gone
    }

    static func message(for refusal: Refusal) -> String {
        switch refusal {
        case .couldntCheck: couldntCheckMessage
        case .gone: alreadyAnsweredMessage
        case .changed: requestChangedMessage
        }
    }

    static let requestChangedMessage = "That request changed. Check the new one, then try again."
    /// The request isn't waiting any more (it was answered, here or in T3 Code): nothing is sent.
    static let alreadyAnsweredMessage = "That request isn't waiting any more."
    /// T3 Code's list couldn't be read, so nothing was sent.
    static let couldntCheckMessage = "Couldn't check this request. Review it in T3 Code."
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
    /// What is now on screen that the held text could end up answering.
    enum Appeared: Equatable {
        case question(takesText: Bool)
        case approval
        /// The request the text was for is gone.
        case handled
        /// The draft was typed before the panel was closed or the tab left, and a request is on screen now: what the
        /// text was typed for is unknown, so it is held until the person has seen the request.
        case reopened
    }

    case send
    case answer
    /// The request changed while typing: keep the text and ask for another Return.
    case holdRequestChanged(Appeared)
    /// The card just appeared; answering waits a moment.
    case holdJustAppeared

    var notice: String? {
        switch self {
        case .holdRequestChanged(.question(takesText: true)): "A question appeared above. Press Return again to answer it with your text."
        case .holdRequestChanged(.question(takesText: false)): "A question appeared above. Press Return again to send your message."
        case .holdRequestChanged(.approval): "An approval is waiting above. Press Return again to send your message."
        case .holdRequestChanged(.handled): "That request was handled. Press Return again to send your message."
        case .holdRequestChanged(.reopened): "Check the request above, then press Return again."
        case .holdJustAppeared: "Press Return again in a moment."
        case .send, .answer: nil
        }
    }

    static func decide(requestAtTyping: String?, hasTag: Bool, current: String?, currentIsApproval: Bool = false,
                       answersQuestion: Bool, armed: Bool) -> Self {
        if hasTag, requestAtTyping != current {
            if requestAtTyping == DraftRequestTags.unknownRequest {
                // A draft from before the view was here. With nothing on screen it can only go to its own thread, so
                // it is sent; with a request on screen the person looks first.
                if current != nil { return .holdRequestChanged(.reopened) }
            } else {
                let appeared: Appeared = current == nil ? .handled : currentIsApproval ? .approval : .question(takesText: answersQuestion)
                return .holdRequestChanged(appeared)
            }
        }
        guard answersQuestion else { return .send }
        return armed ? .answer : .holdJustAppeared
    }
}

/// The request showing when a draft was begun (empty to non-empty), per draft, so Return can tell a message the person
/// typed from an answer to a question that appeared while they typed.
struct DraftRequestTags: Equatable {
    private struct Tag: Equatable { let requestID: String? }
    private var tags: [AgentDrafts.Key: Tag] = [:]

    /// Stands for "typed before this view was here": it never equals a real request, so the first Return is held once
    /// when a request is on screen.
    static let unknownRequest = "\u{0}unknown"

    /// A draft that is already there when the view appears (its tag was lost with the view) is held once.
    mutating func seedUnknown(for key: AgentDrafts.Key?, draftIsEmpty: Bool) {
        guard let key, !draftIsEmpty, tags[key] == nil else { return }
        tags[key] = Tag(requestID: Self.unknownRequest)
    }

    mutating func draftChanged(for key: AgentDrafts.Key?, wasEmpty: Bool, isEmpty: Bool, current: String?) {
        guard let key else { return }
        if isEmpty { tags[key] = nil } else if wasEmpty { tags[key] = Tag(requestID: current) }
    }

    /// The person has seen the current request: the next Return goes through.
    mutating func acknowledge(for key: AgentDrafts.Key?, current: String?) {
        guard let key else { return }
        tags[key] = Tag(requestID: current)
    }

    /// The person's own answer just went through: a draft they have typed was written with the request that was showing
    /// before, which is now answered. When nothing shows next, it belongs to nothing and the next Return sends it. When
    /// another request is already queued behind it, the person hasn't seen that one, so the tag stays and the usual
    /// "a question appeared above" hold applies. A different request appearing afterwards still holds it once.
    mutating func retagAfterAnswer(for key: AgentDrafts.Key?, draftIsEmpty: Bool, current: String?) {
        guard let key, !draftIsEmpty, current == nil else { return }
        tags[key] = Tag(requestID: nil)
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
