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

        init(id: UUID = UUID(), title: String, done: Bool = false, created: Date = Date(), priority: Priority = .none) {
            self.id = id
            self.title = title
            self.done = done
            self.created = created
            self.priority = priority
        }

        // To-dos saved before priorities existed have no "priority" key; they load as "none".
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
            created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
            priority = (try? c.decodeIfPresent(Priority.self, forKey: .priority)) ?? .none
        }
    }

    @Published private(set) var items: [Item] = []
    private let key = "todoItems"
    private let defaults: UserDefaults

    var remaining: Int { items.filter { !$0.done }.count }

    /// `defaults` is replaceable so tests can use a throwaway store instead of the user's to-dos.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            items = Self.ordered(saved)
        }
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
        save()
        return item
    }

    func toggle(_ item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].done.toggle()
        // Finished items sink below open ones.
        items = Self.ordered(items)
        save()
    }

    func setPriority(_ priority: Priority, for item: Item) {
        guard let i = items.firstIndex(where: { $0.id == item.id }), items[i].priority != priority else { return }
        items[i].priority = priority
        items = Self.ordered(items)
        save()
    }

    func delete(_ item: Item) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clearDone() {
        items.removeAll(where: \.done)
        save()
    }

    func applyDemo() {
        items = Self.ordered([
            Item(title: "Send design review notes to Maya", priority: .high),
            Item(title: "Book flights for the offsite", priority: .medium),
            Item(title: "Water the plants", priority: .low),
            Item(title: "Reply to Alex about the offsite"),
            Item(title: "Finish onboarding slides", done: true),
            Item(title: "Renew passport", done: true, priority: .high),
        ])
    }

    private func save() {
        guard !isDemoMode, let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: key)
    }
}
