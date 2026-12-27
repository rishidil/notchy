import Foundation

// MARK: - Home layouts: several named layouts, one in use (pure)
//
// Settings → Home keeps a short list of named layouts ("Everyday", "Work", "School"). One is in use; you switch from
// Settings, from Home's Edit row, from Shortcuts, or with a Focus filter. Every change goes through this value's own
// editing, which keeps it valid: never empty, at most `maxLayouts`, names cleaned up and unique, ids well formed, and
// the layout in use always one of the list. Anything from outside (Shortcuts, a Focus filter, saved data) can only
// pick one of the person's own layouts by id: an unknown id changes nothing.

/// One named layout. `layout` nil means the standard tiles (so a later Notchy's better default still reaches it).
struct SavedHomeLayout: Equatable, Sendable, Identifiable {
    let id: String
    var name: String
    var layout: HomeLayout?
}

struct HomeLayoutSet: Equatable, Sendable {
    static let currentVersion = 1
    /// A short list keeps the picker (and the Focus filter's menu) easy to scan.
    static let maxLayouts = 8
    static let maxNameLength = 30
    static let maxIDLength = 64
    /// The name of the first layout, and of the one an old single saved layout moves into.
    static let firstName = "Everyday"
    /// The first layout's id: fixed, so a Focus filter or shortcut set up for it keeps working even before anything is
    /// saved (other layouts get random ids).
    static let firstID = "everyday"

    /// Never empty.
    private(set) var layouts: [SavedHomeLayout]
    /// The layout Home shows. Always one of `layouts`.
    private(set) var activeID: String
    /// While a Focus filter has switched the layout: the one in use before, put back when the Focus ends. Nil when no
    /// Focus switched it, or the person picked a layout themselves since (their choice wins).
    private(set) var beforeFocusID: String?

    /// A valid set from anything: bad ids, repeated ids and anything past `maxLayouts` are dropped, names are cleaned
    /// and made unique, and an unknown `activeID` falls back to the first layout. Never fails.
    init(layouts: [SavedHomeLayout], activeID: String?, beforeFocusID: String? = nil) {
        var out: [SavedHomeLayout] = []
        var ids: Set<String> = []
        for item in layouts where out.count < Self.maxLayouts {
            guard Self.isValidID(item.id), ids.insert(item.id).inserted else { continue }
            let base = Self.cleanName(item.name) ?? "Layout \(out.count + 1)"
            let name = Self.uniqueName(base, among: out.map(\.name))
            out.append(SavedHomeLayout(id: item.id, name: name, layout: item.layout.flatMap { $0.isEmpty ? nil : $0 }))
        }
        if out.isEmpty { out = [SavedHomeLayout(id: Self.firstID, name: Self.firstName, layout: nil)] }
        self.layouts = out
        self.activeID = out.contains { $0.id == activeID } ? activeID! : out[0].id
        let before = beforeFocusID.flatMap { id in out.contains { $0.id == id } ? id : nil }
        self.beforeFocusID = before == self.activeID ? nil : before
    }

    /// One layout called "Everyday" holding `layout` (nil: the standard tiles). Where everyone starts, and where an
    /// older Notchy's single saved layout moves to.
    static func single(_ layout: HomeLayout?, id: String = firstID) -> HomeLayoutSet {
        HomeLayoutSet(layouts: [SavedHomeLayout(id: id, name: firstName, layout: layout)], activeID: id)
    }

    var active: SavedHomeLayout { layouts.first { $0.id == activeID } ?? layouts[0] }
    func layout(id: String?) -> SavedHomeLayout? { id.flatMap { id in layouts.first { $0.id == id } } }
    var canAdd: Bool { layouts.count < Self.maxLayouts }
    var canDelete: Bool { layouts.count > 1 }

    // MARK: Names and ids

    /// A random id (lowercase UUID).
    static func newID() -> String { UUID().uuidString.lowercased() }

    /// 1–64 letters, digits and dashes: what `newID` makes. Anything else (from saved data or Shortcuts) is refused.
    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= maxIDLength && id.unicodeScalars.allSatisfy {
            ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || $0 == "-"
        }
    }

    /// A name fit to show: control characters and line breaks become spaces, runs of spaces become one, ends are
    /// trimmed, and it's cut to `maxNameLength` characters. Nil when nothing is left.
    static func cleanName(_ raw: String) -> String? {
        let flat = String(raw.prefix(1000).unicodeScalars.map {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : Character($0)
        })
        let words = flat.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let cut = String(words.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? nil : cut
    }

    /// Whether `name` is taken by a layout other than `except` (ignoring case).
    func isTaken(_ name: String, except id: String? = nil) -> Bool {
        layouts.contains { $0.id != id && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    /// `base`, or `base 2`, `base 3`… so no two layouts share a name (ignoring case), still within `maxNameLength`.
    static func uniqueName(_ base: String, among names: [String]) -> String {
        func taken(_ n: String) -> Bool {
            names.contains { $0.compare(n, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        }
        guard taken(base) else { return base }
        for i in 2... {
            let suffix = " \(i)"
            let candidate = String(base.prefix(maxNameLength - suffix.count)).trimmingCharacters(in: .whitespaces) + suffix
            if !taken(candidate) { return candidate }
        }
        return base
    }

    // MARK: Editing (invalid requests change nothing)

    /// Adds a layout named `name` (made unique) holding `layout`, and returns its id; nil when the list is full.
    /// The new layout isn't put in use.
    @discardableResult mutating func add(name: String, layout: HomeLayout?, id: String = newID()) -> String? {
        guard canAdd, Self.isValidID(id), self.layout(id: id) == nil else { return nil }
        let clean = Self.uniqueName(Self.cleanName(name) ?? "Layout \(layouts.count + 1)", among: layouts.map(\.name))
        layouts.append(SavedHomeLayout(id: id, name: clean, layout: layout.flatMap { $0.isEmpty ? nil : $0 }))
        return id
    }

    /// Adds a copy of a layout ("Work copy"), right after it, and returns the copy's id.
    @discardableResult mutating func duplicate(_ id: String, newID: String = newID()) -> String? {
        guard let i = layouts.firstIndex(where: { $0.id == id }), canAdd, Self.isValidID(newID), layout(id: newID) == nil
        else { return nil }
        let base = String(layouts[i].name.prefix(Self.maxNameLength - 5)).trimmingCharacters(in: .whitespaces) + " copy"
        let name = Self.uniqueName(base, among: layouts.map(\.name))
        layouts.insert(SavedHomeLayout(id: newID, name: name, layout: layouts[i].layout), at: i + 1)
        return newID
    }

    /// Why a name can't be used, in words for the rename field, or nil when it can.
    func renameProblem(_ id: String, to name: String) -> String? {
        guard let clean = Self.cleanName(name) else { return "Type a name." }
        return isTaken(clean, except: id) ? "You already have a layout called \u{201C}\(clean)\u{201D}." : nil
    }

    /// Renames a layout. Refused (false) for an empty name or one another layout already has.
    @discardableResult mutating func rename(_ id: String, to name: String) -> Bool {
        guard let i = layouts.firstIndex(where: { $0.id == id }), renameProblem(id, to: name) == nil,
              let clean = Self.cleanName(name) else { return false }
        layouts[i].name = clean
        return true
    }

    /// Deletes a layout, never the last one. Deleting the one in use puts the first remaining one in use.
    @discardableResult mutating func delete(_ id: String) -> Bool {
        guard canDelete, let i = layouts.firstIndex(where: { $0.id == id }) else { return false }
        layouts.remove(at: i)
        if activeID == id { activeID = layouts[0].id }
        if beforeFocusID == id || beforeFocusID == activeID { beforeFocusID = nil }
        return true
    }

    /// Changes a layout's tiles (nil or empty: the standard tiles).
    @discardableResult mutating func setTiles(_ layout: HomeLayout?, for id: String) -> Bool {
        guard let i = layouts.firstIndex(where: { $0.id == id }) else { return false }
        layouts[i].layout = layout.flatMap { $0.isEmpty ? nil : $0 }
        return true
    }

    /// The person picks a layout (Settings, Home's Edit row, Shortcuts). Their choice also wins over a Focus filter:
    /// when that Focus ends, this layout stays.
    @discardableResult mutating func activate(_ id: String) -> Bool {
        guard layout(id: id) != nil else { return false }
        activeID = id
        beforeFocusID = nil
        return true
    }

    /// A Focus filter turned on and asks for a layout: use it, remembering the one in use before (once, so switching
    /// from one Focus straight to another still goes back to the original).
    @discardableResult mutating func applyFocus(_ id: String) -> Bool {
        guard layout(id: id) != nil else { return false }
        if beforeFocusID == nil && id != activeID { beforeFocusID = activeID }
        activeID = id
        if beforeFocusID == id { beforeFocusID = nil } // already the layout to go back to
        return true
    }

    /// The Focus ended (or its filter has no layout): put back the layout from before it, if a Focus switched it and
    /// the person hasn't picked one since.
    mutating func endFocus() {
        if let before = beforeFocusID, layout(id: before) != nil { activeID = before }
        beforeFocusID = nil
    }

    // MARK: Saving

    /// What's saved: every field optional and read on its own, so one bad entry never loses the rest.
    private struct Stored: Codable {
        struct Item: Codable {
            var id: String?
            var name: String?
            /// The tiles, saved as `HomeLayout` saves them; missing means the standard tiles.
            var layout: Data?
        }
        struct LossyItem: Decodable {
            var item: Item?
            init(from decoder: Decoder) throws { item = try? Item(from: decoder) }
        }
        var version: Int?
        var active: String?
        var beforeFocus: String?
        var layouts: [Item]?

        init(version: Int, active: String, beforeFocus: String?, layouts: [Item]) {
            self.version = version
            self.active = active
            self.beforeFocus = beforeFocus
            self.layouts = layouts
        }

        enum CodingKeys: String, CodingKey { case version, active, beforeFocus, layouts }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try? c.decodeIfPresent(Int.self, forKey: .version)
            active = try? c.decodeIfPresent(String.self, forKey: .active)
            beforeFocus = try? c.decodeIfPresent(String.self, forKey: .beforeFocus)
            layouts = (try? c.decodeIfPresent([LossyItem].self, forKey: .layouts))?.compactMap(\.item)
        }
    }

    func encoded() -> Data? {
        let items = layouts.map { Stored.Item(id: $0.id, name: $0.name, layout: $0.layout?.encoded()) }
        return try? JSONEncoder().encode(Stored(version: Self.currentVersion, active: activeID, beforeFocus: beforeFocusID,
                                                layouts: items))
    }

    /// Reads saved layouts. Nil when the data is unreadable, has no version, or holds no layout with a valid id. A
    /// layout whose tiles can't be read keeps its name and shows the standard tiles. Never throws or crashes.
    static func decode(_ data: Data) -> HomeLayoutSet? {
        guard data.count <= 256 * 1024, let stored = try? JSONDecoder().decode(Stored.self, from: data),
              let version = stored.version, version >= 1, let raw = stored.layouts else { return nil }
        let items = raw.compactMap { item -> SavedHomeLayout? in
            guard let id = item.id, isValidID(id) else { return nil }
            return SavedHomeLayout(id: id, name: item.name ?? "", layout: item.layout.flatMap(HomeLayout.decode))
        }
        guard !items.isEmpty else { return nil }
        return HomeLayoutSet(layouts: items, activeID: stored.active, beforeFocusID: stored.beforeFocus)
    }

    // MARK: Demo

    /// `--demo`'s layouts: sample names only, never saved.
    static let demoSample = HomeLayoutSet(layouts: [
        SavedHomeLayout(id: "demo-everyday", name: "Everyday", layout: nil),
        SavedHomeLayout(id: "demo-work", name: "Work", layout: .demoSample),
        SavedHomeLayout(id: "demo-school", name: "School", layout: nil),
    ], activeID: "demo-everyday")
}

/// Reads and writes the saved layouts (UserDefaults, like Notchy's other settings).
///
/// Notchy 1.28 and earlier saved one layout under `HomeLayoutStore.key`. The first time this version reads, that
/// layout becomes "Everyday" (the old key is left as it is). Every save also writes the layout in use to the old key,
/// so going back to an older Notchy still shows the layout you were using, and a layout edited there comes back: when
/// the old key no longer matches the layout in use, it's adopted into that layout.
enum HomeLayoutsStore {
    static let key = "homeLayouts"

    static func load(from defaults: UserDefaults = AppDefaults.store) -> HomeLayoutSet {
        let single = HomeLayoutStore.load(from: defaults)
        guard let data = defaults.data(forKey: key), var set = HomeLayoutSet.decode(data) else { return .single(single) }
        if single != set.active.layout { set.setTiles(single, for: set.activeID) } // edited in an older Notchy
        return set
    }

    static func save(_ set: HomeLayoutSet, to defaults: UserDefaults = AppDefaults.store) {
        if let data = set.encoded() { defaults.set(data, forKey: key) }
        HomeLayoutStore.save(set.active.layout, to: defaults)
    }
}
