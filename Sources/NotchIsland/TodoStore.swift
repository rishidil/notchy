import Foundation

/// A small local to-do list, saved in UserDefaults.
final class TodoStore: ObservableObject {
    /// Bumped to put the cursor in the "Add a to-do" field (the Home shortcut button).
    @Published var focusRequest = 0
    /// The last `focusRequest` the To-Do tab acted on (kept here: the tab view is rebuilt each time it opens).
    var handledFocusRequest = 0

    /// How important a to-do is. `none` is the default and sorts below everything else.
    enum Priority: String, Codable, CaseIterable, Comparable {
        case none, low, medium, high

        /// Higher number = more important (used for sorting).
        var rank: Int { switch self { case .none: 0; case .low: 1; case .medium: 2; case .high: 3 } }
        static func < (a: Priority, b: Priority) -> Bool { a.rank < b.rank }

        /// What one click on the flag does: none → low → medium → high → none.
        var next: Priority { switch self { case .none: .low; case .low: .medium; case .medium: .high; case .high: .none } }

        var title: String { switch self { case .none: "No priority"; case .low: "Low"; case .medium: "Medium"; case .high: "High" } }

        /// The values the AI may choose (never `none`: leave it out for that).
        static let aiChoices = ["high", "medium", "low"]

        /// Reads what the AI sent. Anything outside the list is nil (the caller decides; validation rejects it first).
        init?(ai value: Any?) {
            guard let s = (value as? String)?.trimmingCharacters(in: .whitespaces).lowercased(), Self.aiChoices.contains(s),
                  let p = Priority(rawValue: s) else { return nil }
            self = p
        }

        // An unknown value from a newer or damaged save becomes "none" instead of losing the whole list.
        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Priority(rawValue: raw) ?? .none
        }
    }

    struct Item: Identifiable, Codable, Equatable {
        var id = UUID()
        var title: String
        var done = false
        var created = Date()
        var priority: Priority = .none
        /// Due day as "yyyy-MM-dd" (a day, not a moment: it must not shift when the time zone changes).
        var due: String?
        var notes: String?
        /// When the title, done state, due day or notes last changed (priority is local and doesn't count). Google
        /// Tasks sync compares it with Google's own "updated" time: the later edit wins.
        var updated = Date()
        /// The matching task in Google Tasks, once synced.
        var googleID: String?
        /// The task it was linked to before Disconnect or a list switch. Connecting to that list again links it back by
        /// ID (with `synced` as the base), so edits made on either side meanwhile merge instead of making a copy.
        var formerGoogleID: String?
        /// The text came from Google Tasks, so it isn't something the user typed here: the AI treats it as untrusted.
        var fromGoogle = false
        /// The title, done state, due day and notes as of the last sync. Whichever side differs from this has changed.
        var synced: TodoFields?

        init(id: UUID = UUID(), title: String, done: Bool = false, created: Date = Date(), priority: Priority = .none,
             due: String? = nil, notes: String? = nil, updated: Date? = nil, googleID: String? = nil, fromGoogle: Bool = false, synced: TodoFields? = nil) {
            self.id = id
            self.title = title
            self.done = done
            self.created = created
            self.priority = priority
            self.due = due
            self.notes = notes
            self.updated = updated ?? created
            self.googleID = googleID
            self.fromGoogle = fromGoogle
            self.synced = synced
        }

        // To-dos saved by older versions lack the newer keys (priority, due, notes, …); they load with the defaults.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
            created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
            priority = (try? c.decodeIfPresent(Priority.self, forKey: .priority)) ?? .none
            due = try? c.decodeIfPresent(String.self, forKey: .due)
            notes = try? c.decodeIfPresent(String.self, forKey: .notes)
            updated = (try? c.decodeIfPresent(Date.self, forKey: .updated)) ?? created
            googleID = try? c.decodeIfPresent(String.self, forKey: .googleID)
            formerGoogleID = try? c.decodeIfPresent(String.self, forKey: .formerGoogleID)
            fromGoogle = (try? c.decodeIfPresent(Bool.self, forKey: .fromGoogle)) ?? false
            synced = try? c.decodeIfPresent(TodoFields.self, forKey: .synced)
        }
    }

    @Published private(set) var items: [Item] = []
    private let key = "todoItems"
    private let deletesKey = "todoGoogleDeletes"
    private let defaults: UserDefaults
    /// Google Tasks entries for to-dos deleted here, still to be deleted there.
    private(set) var pendingGoogleDeletes: [String] = []
    /// Called after the user changes something (not after a sync does). Google Tasks sync listens.
    var onUserChange: (() -> Void)?

    var remaining: Int { items.filter { !$0.done }.count }

    /// `defaults` is replaceable so tests can use a throwaway store instead of the user's to-dos.
    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            items = Self.ordered(saved)
        }
        pendingGoogleDeletes = defaults.stringArray(forKey: deletesKey) ?? []
    }

    /// Open items first, then by priority (high to low); items that tie keep their current order.
    static func ordered(_ list: [Item]) -> [Item] {
        list.enumerated().sorted { a, b in
            if a.element.done != b.element.done { return !a.element.done }
            if a.element.priority != b.element.priority { return a.element.priority > b.element.priority }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Adds a to-do at the top of its priority group and returns it (nil if the title is empty).
    @discardableResult
    func add(_ title: String, priority: Priority = .none) -> Item? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let item = Item(title: t, priority: priority)
        items = Self.ordered([item] + items)
        save(userChange: true)
        return item
    }

    func toggle(_ item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].done.toggle()
        items[i].updated = Date()
        // Finished items sink below open ones.
        items = Self.ordered(items)
        save(userChange: true)
    }

    /// Sets (or clears, with nil) the due day, "yyyy-MM-dd".
    func setDue(_ due: String?, for item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }), items[i].due != due else { return }
        items[i].due = due
        items[i].updated = Date()
        save(userChange: true)
    }

    func setPriority(_ priority: Priority, for item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }), items[i].priority != priority else { return }
        items[i].priority = priority
        items = Self.ordered(items)
        save()
    }

    func delete(_ item: Item) {
        rememberDeletes(of: items.filter { $0.id == item.id })
        items.removeAll { $0.id == item.id }
        save(userChange: true)
    }

    func clearDone() {
        rememberDeletes(of: items.filter(\.done))
        items.removeAll(where: \.done)
        save(userChange: true)
    }

    /// To-dos that exist in Google Tasks must be deleted there too, at the next sync.
    private func rememberDeletes(of gone: [Item]) {
        let ids = gone.compactMap(\.googleID).filter { !pendingGoogleDeletes.contains($0) }
        guard !ids.isEmpty else { return }
        pendingGoogleDeletes += ids
        saveDeletes()
    }

    private func saveDeletes() {
        guard !isDemoMode else { return }
        defaults.set(pendingGoogleDeletes, forKey: deletesKey)
    }

    func applyDemo() {
        items = Self.ordered([
            Item(title: "Send design review notes to Maya", priority: .high, due: TodoRow.dayString(daysFromNow: 0)),
            Item(title: "Book flights for the offsite", priority: .medium, due: TodoRow.dayString(daysFromNow: 1)),
            Item(title: "Water the plants", priority: .low),
            Item(title: "Reply to Alex about the offsite"),
            Item(title: "Finish onboarding slides", done: true),
            Item(title: "Renew passport", done: true, priority: .high),
        ])
    }

    private func save(userChange: Bool = false) {
        if !isDemoMode, let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: key) }
        if userChange { onUserChange?() }
    }

    // MARK: Google Tasks sync

    /// What a sync changed. Applied in one step; anything the user edited since the sync started is left for next time.
    struct SyncChanges {
        /// New link: to-do → its task in Google.
        var linked: [UUID: String] = [:]
        /// What Google has for a to-do right now (after a push, a pull, or when both already agree).
        var synced: [UUID: TodoFields] = [:]
        /// Google's version of a to-do, used only if the to-do still has the `updated` time it had when the sync began.
        var pulled: [UUID: (fields: TodoFields, remoteUpdated: Date, seen: Date)] = [:]
        /// Deleted in Google: delete here (same condition).
        var removed: [UUID: Date] = [:]
        var imported: [Item] = []
        /// Google deletions that are done (or had nothing left to delete).
        var settledDeletes: Set<String> = []
    }

    func applySync(_ c: SyncChanges) {
        var changed = false
        for (id, gid) in c.linked {
            guard let i = items.firstIndex(where: { $0.id == id }) else {
                // Deleted here while it was being created in Google: delete the new copy too, or it would come back.
                if !pendingGoogleDeletes.contains(gid) { pendingGoogleDeletes.append(gid); saveDeletes() }
                continue
            }
            guard items[i].googleID != gid else { continue }
            items[i].googleID = gid
            items[i].formerGoogleID = nil
            changed = true
        }
        for (id, f) in c.synced {
            guard let i = items.firstIndex(where: { $0.id == id }), items[i].synced != f else { continue }
            items[i].synced = f
            changed = true
        }
        for (id, p) in c.pulled {
            guard let i = items.firstIndex(where: { $0.id == id }), items[i].updated == p.seen else { continue }
            items[i].title = p.fields.title
            items[i].done = p.fields.done
            items[i].due = p.fields.due
            items[i].notes = p.fields.notes
            items[i].updated = p.remoteUpdated
            items[i].fromGoogle = true
            items[i].synced = p.fields
            changed = true
        }
        for (id, seen) in c.removed {
            guard let i = items.firstIndex(where: { $0.id == id }), items[i].updated == seen else { continue }
            items.remove(at: i)
            changed = true
        }
        let known = Set(items.compactMap(\.googleID))
        for item in c.imported where item.googleID.map({ !known.contains($0) }) ?? true {
            items.append(item)
            changed = true
        }
        if changed {
            items = Self.ordered(items)
            save()
        }
        if !c.settledDeletes.isEmpty {
            pendingGoogleDeletes.removeAll { c.settledDeletes.contains($0) }
            saveDeletes()
        }
    }

    /// Forget every link to Google Tasks (after Disconnect, or when another list is picked). To-dos stay as they are.
    func clearGoogleLinks() {
        pendingGoogleDeletes = []
        saveDeletes()
        guard items.contains(where: { $0.googleID != nil }) else { return }
        // Each to-do remembers its task and the last synced state, so coming back to the same list links it again.
        for i in items.indices where items[i].googleID != nil {
            items[i].formerGoogleID = items[i].googleID
            items[i].googleID = nil
        }
        save()
    }
}
