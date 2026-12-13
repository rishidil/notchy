import Foundation

/// What was typed in the Agents composer, kept per thread. A draft belongs to the thread (or the new thread in a
/// project) it was typed for: switching threads swaps the visible text, nothing typed is lost, and sending takes only
/// the selected thread's own draft. Held in memory only, never saved.
struct AgentDrafts: Equatable {
    enum Key: Hashable {
        case thread(String)
        /// A message for a new thread in this project (`AgentsService.Project.id`).
        case newThread(String)
    }

    private var texts: [Key: String] = [:]

    /// The draft for `key`, or "" when there is none (or no key: nothing is selected).
    func text(for key: Key?) -> String { key.flatMap { texts[$0] } ?? "" }

    /// Stores the draft for `key` (an empty text removes it). Ignored when nothing is selected.
    mutating func set(_ text: String, for key: Key?) {
        guard let key else { return }
        texts[key] = text.isEmpty ? nil : text
    }

    /// The text to send for `key`, clearing only that draft. Nil (and nothing cleared) when it is blank.
    mutating func take(for key: Key?) -> String? {
        guard let key, let text = texts[key], !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        texts[key] = nil
        return text
    }

    /// Gives `text` back after a send or answer failed, unless the person has typed something new there meanwhile.
    /// Says whether it did (the draft's tag is only put back when its text is).
    @discardableResult
    mutating func restore(_ text: String, for key: Key?) -> Bool {
        guard let key, texts[key] == nil else { return false }
        texts[key] = text
        return true
    }
}

/// Drafts whose last send or start may have gone through without Notchy hearing so (`AgentsService.Delivery.unconfirmed`).
/// The text comes back, and the next Return holds once so it can't be sent again by reflex.
struct UnconfirmedSends: Equatable {
    private var held: Set<AgentDrafts.Key> = []

    mutating func mark(_ key: AgentDrafts.Key?) {
        if let key { held.insert(key) }
    }

    /// True (once) when Return should wait: the person checks T3 Code first. The next Return goes through.
    mutating func holdsReturn(for key: AgentDrafts.Key?) -> Bool {
        guard let key else { return false }
        return held.remove(key) != nil
    }

    /// The draft was emptied: nothing left to protect.
    mutating func clear(_ key: AgentDrafts.Key?) {
        if let key { held.remove(key) }
    }

    func isHolding(_ key: AgentDrafts.Key?) -> Bool { key.map { held.contains($0) } ?? false }

    /// What the held Return says.
    static func notice(for key: AgentDrafts.Key?) -> String {
        if case .newThread? = key { return "Check T3 Code first, then press Return again to start it." }
        return "Check the thread in T3 Code first, then press Return again to send it."
    }
}

/// Options ticked on a multi-select question, tied to the request they were ticked for: the ticks of one thread's
/// question can never be read as another's, so "Done" only ever sends choices made on the question in front of you.
struct AgentMultiPick: Equatable {
    private var requestID: String?
    private var labels: Set<String> = []

    func picks(for requestID: String) -> Set<String> { self.requestID == requestID ? labels : [] }

    mutating func toggle(_ label: String, for requestID: String) {
        if self.requestID != requestID { self.requestID = requestID; labels = [] }
        if labels.remove(label) == nil { labels.insert(label) }
    }

    mutating func clear() { requestID = nil; labels = [] }
}

/// Custom answers typed for a request's questions, kept with that request until all its answers have gone through. If
/// the last one fails, each typed answer can come back when its question shows again, so none has to be typed twice.
struct TypedAnswers: Equatable {
    struct Entry: Equatable {
        let questionID: String
        let key: AgentDrafts.Key
        let text: String
        /// The draft's tag when it was submitted (see `DraftRequestTags.restoreAfterFailure`).
        let tag: DraftRequestTags.Saved
    }

    private(set) var requestID: String?
    private(set) var entries: [Entry] = []

    var isEmpty: Bool { entries.isEmpty }

    /// Keeps `entry` for `requestID`. Answers kept for any other request are dropped, and a question has one entry.
    mutating func remember(_ entry: Entry, for requestID: String) {
        if self.requestID != requestID { self.requestID = requestID; entries = [] }
        entries.removeAll { $0.questionID == entry.questionID }
        entries.append(entry)
    }

    /// Takes back the answer typed for this question of this request, once (nil when there is none).
    mutating func take(question questionID: String, request requestID: String) -> Entry? {
        guard self.requestID == requestID, let i = entries.firstIndex(where: { $0.questionID == questionID }) else { return nil }
        return entries.remove(at: i)
    }

    /// The batch went through (or the request is gone): nothing is left to give back.
    mutating func clear() { requestID = nil; entries = [] }
}
