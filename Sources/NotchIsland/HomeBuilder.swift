import Foundation

// MARK: - Home builder: the draft (pure)
//
// Settings → Home edits a copy of the layout (the draft). Nothing reaches the island until Save; Revert throws the
// draft away and Reset to default puts the standard layout in the draft (still to be saved). Every edit goes through
// `HomeLayout`'s own editing and validation, so the draft is always a layout the island can draw.

extension HomeTileSize {
    /// The size's name on the builder's size picker.
    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .wide: "Wide"
        case .tallWide: "Tall"
        }
    }
}

extension HomeTileKind {
    /// One line on what the tile shows, for the builder's palette and VoiceOver.
    var builderHint: String {
        switch self {
        case .nowPlaying: "The song that's playing, with play and pause"
        case .nextEvent: "Your next calendar event, with Join"
        case .weather: "The temperature where you are"
        case .timer: "The timer, while one is set"
        case .todos: "Your to-dos that aren't done yet"
        case .agents: "T3 Code agents at work or waiting for you"
        case .toggles: "Keep Awake, Mute, Dark Mode, Screenshot and Sleep display: pick which ones"
        case .volume: "A volume slider"
        case .brightness: "A brightness slider"
        case .apps: "Your favorite apps"
        case .askAI: "A button that asks AI"
        case .battery: "How much battery is left"
        case .sports: "Scores for the teams you follow"
        }
    }

    /// What "Hide when empty" means for this tile, or nil when the tile is never empty (sliders, switches, apps).
    var emptyHint: String? {
        switch self {
        case .nowPlaying: "Hide when nothing is playing"
        case .nextEvent: "Hide when there's no event coming up"
        case .weather: "Hide until the weather loads"
        case .timer: "Hide when no timer is set"
        case .todos: "Hide when every to-do is done"
        case .agents: "Hide when no agent is at work"
        case .sports: "Hide when your teams don't play today"
        case .toggles, .volume, .brightness, .apps, .askAI, .battery: nil
        }
    }
}

/// What can be dragged in the builder: a tile from the palette, a tile already on the grid, or one switch out of the
/// switches row. Sent as plain text, and read strictly: anything else dropped on the builder (text from another app) is
/// ignored.
enum HomeBuilderDrag: Equatable {
    case palette(HomeTileKind)
    case tile(String)
    case rowSwitch(HomeQuickToggle)

    var text: String {
        switch self {
        case .palette(let kind): "notchy.home.palette:\(kind.rawValue)"
        case .tile(let identity): "notchy.home.tile:\(identity)"
        case .rowSwitch(let toggle): "notchy.home.switch:\(toggle.rawValue)"
        }
    }

    init?(text: String) {
        guard text.count <= 80 else { return nil }
        if let kind = text.dropPrefix("notchy.home.palette:").flatMap(HomeTileKind.init(rawValue:)) {
            self = .palette(kind)
        } else if let toggle = text.dropPrefix("notchy.home.switch:").flatMap(HomeQuickToggle.init(rawValue:)) {
            self = .rowSwitch(toggle)
        } else if let identity = text.dropPrefix("notchy.home.tile:"), !identity.isEmpty {
            self = .tile(identity)
        } else {
            return nil
        }
    }
}

private extension String {
    func dropPrefix(_ prefix: String) -> String? { hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil }
}

/// The apps tile's apps: bundle identifiers, in order. The list itself is `AppShelf`'s (the one the tile and
/// Settings → Connections → App shelf already use); this only keeps what the builder hands it sane.
enum HomeAppList {
    /// Adding stops here: more apps than this never fit, even in the "+N" menu. A longer list saved by an older Notchy
    /// is kept whole (never cut on load or Save); it just can't grow.
    static let maxApps = 40

    /// Keeps bundle identifiers that look like one (see `isBundleID`), each once, in order. Never caps the list, so
    /// nothing already on the shelf is lost when Settings → Home saves it.
    static func validated(_ ids: [String]) -> [String] {
        var seen: Set<String> = []
        return ids.filter { isBundleID($0) && seen.insert($0).inserted }
    }

    /// `list` with `new` apps added at the end, up to `maxApps` in all (ones already there stay put), and how many new
    /// apps didn't fit, so the caller can say so.
    static func adding(_ new: [String], to list: [String]) -> (ids: [String], skipped: Int) {
        let have = validated(list)
        var seen = Set(have)
        let fresh = validated(new).filter { seen.insert($0).inserted }
        let room = max(0, maxApps - have.count)
        return (have + fresh.prefix(room), max(0, fresh.count - room))
    }

    /// An app being dragged in Settings → Home's apps list, as plain text.
    static func dragText(_ id: String) -> String { "notchy.home.app:\(id)" }

    /// The app a drag carries, read strictly: only one of `apps` (anything else, like text from another app, is nil).
    static func dragged(_ text: String, in apps: [String]) -> String? {
        guard text.count <= 300, text.hasPrefix("notchy.home.app:") else { return nil }
        let id = String(text.dropFirst("notchy.home.app:".count))
        return apps.contains(id) ? id : nil
    }

    /// A bundle identifier as an app on the shelf can have one: at most 255 bytes, no spaces, line breaks, control
    /// characters or path separators. Looser than Apple's letters, digits, dots and hyphens on purpose: an installed app
    /// with an unusual identifier (an underscore, a non-English letter) stays on the shelf instead of vanishing on Save.
    static func isBundleID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 255 && id.unicodeScalars.allSatisfy {
            !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0)
                && !"/\\:".unicodeScalars.contains($0)
        }
    }
}

/// The builder's working copy of Home. All edits are pure value changes; `selection` follows the tile being edited.
struct HomeBuilderDraft: Equatable {
    private(set) var dynamicIsland: Bool
    /// The standard layout holds a Weather tile (the Weather tab is on; see `HomeLayout.standard`).
    private(set) var weather: Bool
    /// What Home uses now: the saved layout, or the standard one when nothing is saved.
    private(set) var saved: HomeLayout
    /// The layout being edited.
    private(set) var layout: HomeLayout
    /// The apps tile's apps as Home shows them now (`AppShelf`), and as edited. Saved with the layout.
    private(set) var savedApps: [String]
    private(set) var apps: [String]
    /// The selected tile's identity (`HomeTile.identity`), if any. Always a tile on the grid: anything else clears it.
    var selection: String? {
        didSet { if let s = selection, index(of: s) == nil { selection = nil } }
    }

    init(saved: HomeLayout?, dynamicIsland: Bool, weather: Bool = true, apps: [String] = []) {
        self.dynamicIsland = dynamicIsland
        self.weather = weather
        let current = saved.flatMap { $0.isEmpty ? nil : $0 } ?? .standard(dynamicIsland: dynamicIsland, weather: weather)
        self.saved = current
        self.layout = current
        let list = HomeAppList.validated(apps)
        self.savedApps = list
        self.apps = list
    }

    var standard: HomeLayout { .standard(dynamicIsland: dynamicIsland, weather: weather) }

    /// The draft differs from what Home shows now.
    var hasChanges: Bool { layoutChanged || appsChanged }
    /// The tiles differ from what Home shows now.
    var layoutChanged: Bool { layout != saved }
    /// The apps tile's apps differ from what Home shows now.
    var appsChanged: Bool { apps != savedApps }
    /// Save is possible: something changed, and at least one tile is left (an empty Home would show nothing).
    var canSave: Bool { hasChanges && !layout.isEmpty }
    /// Reset to default would change the draft.
    var canReset: Bool { layout != standard }

    var selectedIndex: Int? { selection.flatMap(index(of:)) }
    var selectedTile: HomeTile? { selectedIndex.map { layout.tiles[$0] } }

    func index(of identity: String) -> Int? { layout.tiles.firstIndex { $0.identity == identity } }

    // MARK: Palette

    /// Every kind of tile, in the palette's order.
    static let paletteKinds: [HomeTileKind] = HomeTileKind.allCases

    /// The tile `add(kind)` would put on the grid, or nil when it can't be added (already there; for switches, the row
    /// and every single switch are already there).
    func newTile(_ kind: HomeTileKind) -> HomeTile? {
        let present = Set(layout.tiles.map(\.identity))
        if kind == .toggles {
            // The switches row first (it's the useful one), then one Small tile per switch not shown yet.
            // The row holds every switch that has no Small tile of its own (each switch is in one place).
            if !present.contains(HomeTile(.toggles, .medium).identity),
               case let free = HomeQuickToggle.homeOrder.filter({ !singleToggles.contains($0) }), !free.isEmpty {
                return HomeTile(.toggles, .medium, switches: free)
            }
            guard let free = freeToggle() else { return nil }
            return HomeTile(.toggles, .small, toggle: free)
        }
        let tile = HomeTile(kind, kind.defaultSize)
        return present.contains(tile.identity) || layout.tiles.count >= HomeLayout.maxTiles ? nil : tile
    }

    func canAdd(_ kind: HomeTileKind) -> Bool { newTile(kind) != nil && layout.tiles.count < HomeLayout.maxTiles }

    /// The switches on Small tiles of their own.
    private var singleToggles: Set<HomeQuickToggle> { Set(layout.tiles.compactMap(\.toggle)) }

    /// The switches shown somewhere other than the tile `except`: on Small tiles or in the switches row (the ones it
    /// shows; any it keeps past its size are free to get a tile of their own, which takes them out of the row).
    private func usedToggles(except identity: String? = nil) -> Set<HomeQuickToggle> {
        Set(layout.tiles.filter { $0.identity != identity }.flatMap(\.shownToggles))
    }

    /// The first switch shown nowhere yet (other than on `except`): not on a Small tile, not in the row.
    private func freeToggle(except identity: String? = nil) -> HomeQuickToggle? {
        let used = usedToggles(except: identity)
        return HomeQuickToggle.homeOrder.first { !used.contains($0) }
    }

    // MARK: Edits

    /// Adds a tile of `kind` at `index` (the end when nil) and selects it. Nothing happens if it can't be added.
    mutating func add(_ kind: HomeTileKind, at index: Int? = nil) {
        guard canAdd(kind), let tile = newTile(kind) else { return }
        var tiles = layout.tiles
        tiles.insert(tile, at: min(max(0, index ?? tiles.count), tiles.count))
        let next = HomeLayout(tiles: tiles)
        guard next.tiles.count == layout.tiles.count + 1 else { return }
        layout = next
        selection = tile.identity
    }

    /// Moves a tile so it ends up at `index` (clamped).
    mutating func move(_ identity: String, to index: Int) {
        guard let from = self.index(of: identity) else { return }
        layout = layout.moving(from: from, to: index)
    }

    /// Moves a tile one place earlier (`by: -1`) or later (`by: 1`) in Home's order.
    mutating func move(_ identity: String, by step: Int) {
        guard let from = index(of: identity) else { return }
        move(identity, to: from + step)
    }

    func canMove(_ identity: String, by step: Int) -> Bool {
        guard let from = index(of: identity) else { return false }
        return layout.tiles.indices.contains(from + step)
    }

    /// Handles a drop on the grid: a palette tile is added at `index`, a grid tile moves there. Returns whether
    /// anything changed.
    @discardableResult mutating func drop(_ drag: HomeBuilderDrag, at index: Int?) -> Bool {
        let before = layout
        switch drag {
        case .palette(let kind):
            // A switch from the palette dropped on the switches row joins the row.
            if kind == .toggles, let index, layout.tiles.indices.contains(index), layout.tiles[index].isSwitchesRow {
                return dropInRow(drag, at: nil)
            }
            add(kind, at: index)
        case .rowSwitch(let toggle):
            if let index, layout.tiles.indices.contains(index), layout.tiles[index].isSwitchesRow {
                return dropInRow(drag, at: nil) // dropped on its own row, not on a switch: to the row's end
            }
            takeOutOfRow(toggle, at: index)
        case .tile(let identity):
            guard let from = self.index(of: identity) else { return false }
            // Dropped on a tile that holds it (a switch on the switches row): it goes in, the row keeps its place.
            if let index, layout.tiles.indices.contains(index), layout.tiles[index].holds(layout.tiles[from]) {
                return dropInRow(drag, at: nil)
            }
            // Dropped on another tile: it takes that tile's place, which pushes the target one step toward where the
            // dragged tile came from (dropped on the next tile, the two swap). `moving` removes before inserting, so
            // inserting at the target's own index puts it right after the target when the target was later.
            let to = index ?? layout.tiles.count - 1
            move(identity, to: to)
            selection = identity
        }
        return layout != before
    }

    /// The sizes the tile supports, each with whether picking it works right now (a Small switches tile can't become
    /// the row while the row is already on Home, and vice versa when every switch has its own tile).
    func sizeChoices(_ identity: String) -> [(size: HomeTileSize, enabled: Bool)] {
        guard let i = index(of: identity) else { return [] }
        let tile = layout.tiles[i]
        return tile.kind.sizes.map { size in (size, size == tile.size || resized(identity, to: size) != nil) }
    }

    /// The layout with the tile at `size`, or nil if that would drop a tile (it would clash with another).
    private func resized(_ identity: String, to size: HomeTileSize) -> HomeLayout? {
        guard let i = index(of: identity), layout.tiles[i].kind.sizes.contains(size) else { return nil }
        var tiles = layout.tiles
        let old = tiles[i]
        let used = usedToggles(except: identity)
        // The row becoming one switch keeps its first; a switch becoming the row takes every switch shown nowhere else.
        let toggle = old.kind == .toggles && size == .small
            ? (old.toggle ?? old.switches.first { !used.contains($0) } ?? freeToggle(except: identity)) : nil
        if old.kind == .toggles && size == .small && toggle == nil { return nil }
        // A row keeps its switches; one growing fills its new places with switches shown nowhere else (in Home's
        // order), and one shrinking keeps the first ones that fit.
        let free = HomeQuickToggle.homeOrder.filter { !used.contains($0) }
        let grows = size.switchCapacity > old.size.switchCapacity
        // A Small switch becoming the row keeps its switch first, then the free ones.
        let fromSmall = old.toggle.map { t in [t] + free.filter { $0 != t } } ?? free
        let switches = old.isSwitchesRow ? old.switches + (grows ? free.filter { !old.switches.contains($0) } : []) : fromSmall
        tiles[i] = old.resized(to: size, toggle: toggle, switches: old.kind == .toggles && size != .small ? switches : nil)
        let next = HomeLayout(tiles: tiles)
        return next.tiles.count == layout.tiles.count ? next : nil
    }

    /// Changes a tile's size, keeping it selected (its identity can change: a switches row becoming one switch).
    mutating func resize(_ identity: String, to size: HomeTileSize) {
        guard let i = index(of: identity), let next = resized(identity, to: size) else { return }
        let wasSelected = selection == identity
        layout = next
        if wasSelected { selection = layout.tiles[i].identity }
    }

    /// The switches a Small switches tile can show: its own and the ones no other tile shows.
    func toggleChoices(_ identity: String) -> [HomeQuickToggle] {
        guard let tile = index(of: identity).map({ layout.tiles[$0] }), tile.toggle != nil else { return [] }
        let used = usedToggles(except: identity)
        return HomeQuickToggle.allCases.filter { !used.contains($0) }
    }

    /// Changes which switch a Small switches tile shows.
    mutating func setToggle(_ identity: String, _ toggle: HomeQuickToggle) {
        guard let i = index(of: identity), toggleChoices(identity).contains(toggle) else { return }
        var tiles = layout.tiles
        let old = tiles[i]
        tiles[i] = HomeTile(old.kind, old.size, hidesWhenEmpty: old.hidesWhenEmpty, toggle: toggle)
        let next = HomeLayout(tiles: tiles)
        guard next.tiles.count == layout.tiles.count else { return }
        let wasSelected = selection == identity
        layout = next
        if wasSelected { selection = layout.tiles[i].identity }
    }

    mutating func setHidesWhenEmpty(_ identity: String, _ on: Bool) {
        guard let i = index(of: identity), layout.tiles[i].kind.emptyHint != nil else { return }
        layout = layout.settingHidesWhenEmpty(at: i, on)
    }

    /// Removes a tile. The selection moves to the tile that took its place (or the one before), so keyboard users can
    /// keep going.
    mutating func remove(_ identity: String) {
        guard let i = index(of: identity) else { return }
        let wasSelected = selection == identity
        layout = layout.removing(at: i)
        if wasSelected {
            selection = layout.tiles.isEmpty ? nil : layout.tiles[min(i, layout.tiles.count - 1)].identity
        }
    }

    /// Throws the draft away: back to what Home shows now.
    mutating func revert() {
        layout = saved
        apps = savedApps
        if let s = selection, index(of: s) == nil { selection = nil }
    }

    /// Puts the standard layout in the draft (Save still has to be clicked).
    mutating func resetToDefault() {
        layout = standard
        if let s = selection, index(of: s) == nil { selection = nil }
    }

    /// What to hand `NotchViewModel.setHomeLayout` on Save: nil (forget the saved layout, use the standard one) when the
    /// draft is the standard layout, so a later Notchy's better default still reaches people who never changed Home.
    var layoutToSave: HomeLayout? { layout == standard ? nil : layout }

    /// After a successful save: the draft becomes what Home shows. `acceptedApps` is the list the app shelf actually
    /// kept (it leaves out apps that are no longer installed), so the draft shows that, not what was asked for.
    mutating func markSaved(acceptedApps: [String]? = nil) {
        saved = layout
        if let acceptedApps { apps = HomeAppList.validated(acceptedApps) }
        savedApps = apps
    }

    /// Home's layout changed somewhere else (another Settings window, a later feature). Without unsaved layout edits the
    /// draft's layout follows it (unsaved app edits stay); with edits, only the baseline moves, so the edits stay and
    /// "Unsaved changes" stays honest.
    /// `dynamicIsland` is the display Home is on now: when it changed (a Dynamic Island Mac moved to an external
    /// display, or the setting changed), the standard layout, Reset and Save follow the new display's default.
    mutating func savedLayoutChanged(_ new: HomeLayout?, dynamicIsland: Bool? = nil, weather: Bool? = nil) {
        if let dynamicIsland { self.dynamicIsland = dynamicIsland }
        if let weather { self.weather = weather }
        let current = new.flatMap { $0.isEmpty ? nil : $0 } ?? standard
        guard current != saved else { return }
        let hadLayoutEdits = layoutChanged
        saved = current
        if !hadLayoutEdits {
            layout = current
            if let s = selection, index(of: s) == nil { selection = nil }
        }
    }
}

// MARK: - The switches row's switches

extension HomeBuilderDraft {
    /// Where the switches row is, if it's on the grid (there's at most one).
    var rowIndex: Int? { layout.tiles.firstIndex(where: \.isSwitchesRow) }
    /// The switches the row shows, in order (the ones it keeps past its size aren't listed; see `HomeTile.switches`).
    var rowSwitches: [HomeQuickToggle] { rowIndex.map { layout.tiles[$0].shownToggles } ?? [] }

    /// The ones the row keeps past its size (not shown), in order: kept when its switches move, dropped when the person
    /// adds or takes one out (then the row holds what the list shows).
    private var rowHiddenSwitches: [HomeQuickToggle] {
        rowIndex.map { layout.tiles[$0].switches.filter { !rowSwitches.contains($0) } } ?? []
    }

    /// How many switches the row holds at its size (Medium 3, Large 4, Wide 5).
    var rowCapacity: Int { rowIndex.map { layout.tiles[$0].size.switchCapacity } ?? 0 }

    /// The row holds as many switches as its size fits.
    var rowIsFull: Bool { rowIndex != nil && rowSwitches.count >= rowCapacity }

    /// What the switches list says about the row's room ("Medium holds 3 switches"), with what to do when it's full.
    var rowCapacityNote: String? {
        guard let i = rowIndex else { return nil }
        let size = layout.tiles[i].size
        let holds = "\(size.title) holds \(rowCapacity) switch\(rowCapacity == 1 ? "" : "es")"
        guard rowIsFull, let bigger = layout.tiles[i].kind.sizes.first(where: { $0.switchCapacity > rowCapacity }) else { return holds + "." }
        return holds + ". Take one out, or make it \(bigger.title), to add another."
    }

    /// The switches the row doesn't hold yet, for its Add menu (none while the row is full). One on a Small tile of its
    /// own moves into the row.
    var switchesToAdd: [HomeQuickToggle] {
        rowIsFull ? [] : HomeQuickToggle.homeOrder.filter { !rowSwitches.contains($0) }
    }

    /// The switch has a Small tile of its own.
    func hasOwnTile(_ toggle: HomeQuickToggle) -> Bool { singleToggles.contains(toggle) }

    /// The row holding `switches` instead (validated like every edit). Nothing happens without a row, or when it would
    /// be left empty.
    private mutating func setRow(_ switches: [HomeQuickToggle]) {
        guard let i = rowIndex, !switches.isEmpty else { return }
        var tiles = layout.tiles
        let old = tiles[i]
        tiles[i] = HomeTile(old.kind, old.size, hidesWhenEmpty: old.hidesWhenEmpty, switches: switches)
        let next = HomeLayout(tiles: tiles)
        guard next.tiles.count == layout.tiles.count else { return }
        layout = next
    }

    /// Puts a switch in the row at `position` (the end when nil); one already there moves to it. As on the grid, a
    /// switch dropped on another takes that one's place. A switch with a Small tile of its own moves into the row: the
    /// tile goes, so the switch is in one place.
    mutating func addSwitch(_ toggle: HomeQuickToggle, at position: Int? = nil) {
        guard let row = rowIndex else { return }
        var list = rowSwitches.filter { $0 != toggle }
        // A new switch needs room: a full row takes no more (moving one already in it always works).
        guard rowSwitches.contains(toggle) || list.count < rowCapacity else { return }
        list.insert(toggle, at: min(max(0, position ?? list.count), list.count))
        list += rowHiddenSwitches.filter { !list.contains($0) } // only ever when the row is full and this was a move
        let single = HomeTile(.toggles, .small, toggle: toggle).identity
        var tiles = layout.tiles
        let old = tiles[row]
        tiles[row] = HomeTile(old.kind, old.size, hidesWhenEmpty: old.hidesWhenEmpty, switches: list)
        tiles.removeAll { $0.identity == single }
        let next = HomeLayout(tiles: tiles)
        guard next.tiles.count == tiles.count, next.tiles.contains(where: { $0.switches == list }) else { return }
        let wasSelected = selection == single
        layout = next
        if wasSelected { selection = old.identity }
    }

    /// Takes a switch out of the row. The row keeps at least one: remove the tile itself to take the last one off.
    mutating func removeSwitch(_ toggle: HomeQuickToggle) {
        setRow(rowSwitches.filter { $0 != toggle })
    }

    func canRemoveSwitch(_ toggle: HomeQuickToggle) -> Bool { rowSwitches.contains(toggle) && rowSwitches.count > 1 }

    /// Moves a switch one place earlier (`by: -1`) or later (`by: 1`) in the row.
    mutating func moveSwitch(_ toggle: HomeQuickToggle, by step: Int) {
        guard canMoveSwitch(toggle, by: step), let from = rowSwitches.firstIndex(of: toggle) else { return }
        var list = rowSwitches
        list.swapAt(from, from + step)
        setRow(list + rowHiddenSwitches)
    }

    func canMoveSwitch(_ toggle: HomeQuickToggle, by step: Int) -> Bool {
        guard let from = rowSwitches.firstIndex(of: toggle) else { return false }
        return rowSwitches.indices.contains(from + step)
    }

    /// Handles a drop on the switches row, on the switch at `position` (nil: the row itself, so the end). A switch from
    /// the row moves there; a Small switch tile joins the row there and leaves the grid; Switches from the palette adds
    /// the first switch the row doesn't hold. Anything else is dropped on the row's place, as on any tile. Returns
    /// whether anything changed.
    @discardableResult mutating func dropInRow(_ drag: HomeBuilderDrag, at position: Int?) -> Bool {
        guard let row = rowIndex else { return false }
        let before = layout
        let rowID = layout.tiles[row].identity
        switch drag {
        case .rowSwitch(let toggle):
            if rowSwitches.contains(toggle) { addSwitch(toggle, at: position) } else { return false }
        case .palette(.toggles):
            guard let free = freeToggle() else { return false }
            addSwitch(free, at: position)
        case .tile(let identity):
            guard let i = index(of: identity), layout.tiles[row].holds(layout.tiles[i]), let toggle = layout.tiles[i].toggle
            else { return drop(drag, at: row) }
            // It joins the row and its own tile goes (a switch is in one place).
            addSwitch(toggle, at: position)
        case .palette:
            return drop(drag, at: row)
        }
        if layout != before { selection = rowID }
        return layout != before
    }

    /// A switch dragged out of the row onto the grid: it leaves the row and gets a Small tile of its own, taking the
    /// place of the tile it was dropped on (`index`; nil: the end). When it already has one, that tile moves there. The
    /// row's last switch turns the row into that Small tile.
    private mutating func takeOutOfRow(_ toggle: HomeQuickToggle, at index: Int?) {
        guard let row = rowIndex, rowSwitches.contains(toggle) else { return }
        let single = HomeTile(.toggles, .small, toggle: toggle)
        let target = index.flatMap { layout.tiles.indices.contains($0) ? layout.tiles[$0].identity : nil }
        var tiles = layout.tiles
        if rowSwitches.count == 1 {
            tiles.remove(at: row)
        } else {
            let old = tiles[row]
            tiles[row] = HomeTile(old.kind, old.size, hidesWhenEmpty: old.hidesWhenEmpty, switches: rowSwitches.filter { $0 != toggle })
        }
        let had = tiles.firstIndex { $0.identity == single.identity }
        if had == nil && tiles.count >= HomeLayout.maxTiles { return }
        let moving = had.map { tiles.remove(at: $0) } ?? single
        // Dropped on its own Small tile: that tile stays where it is.
        let at = target == single.identity ? had : target.flatMap { t in tiles.firstIndex { $0.identity == t } }
        tiles.insert(moving, at: min(at ?? tiles.count, tiles.count))
        let next = HomeLayout(tiles: tiles)
        guard next.tiles.contains(where: { $0.identity == single.identity }) else { return }
        layout = next
        selection = single.identity
    }
}

// MARK: - The apps tile's apps

extension HomeBuilderDraft {
    /// Adds apps at the end, up to `HomeAppList.maxApps` (ones already there stay where they are). Returns how many
    /// didn't fit, so the page can say so.
    @discardableResult mutating func addApps(_ ids: [String]) -> Int {
        let (list, skipped) = HomeAppList.adding(ids, to: apps)
        apps = list
        return skipped
    }

    mutating func removeApp(_ id: String) { apps.removeAll { $0 == id } }

    /// Moves an app one place earlier (`by: -1`) or later (`by: 1`).
    mutating func moveApp(_ id: String, by step: Int) {
        guard canMoveApp(id, by: step), let from = apps.firstIndex(of: id) else { return }
        apps.swapAt(from, from + step)
    }

    func canMoveApp(_ id: String, by step: Int) -> Bool {
        guard let from = apps.firstIndex(of: id) else { return false }
        return apps.indices.contains(from + step)
    }

    /// Moves an app onto another's place, for dragging apps in the list: as on the grid, it takes that app's place, so
    /// dropped on a later app it goes after it (onto the last: the end), and on an earlier one before it.
    mutating func moveApp(_ id: String, onto target: String) {
        guard id != target, let from = apps.firstIndex(of: id), let to = apps.firstIndex(of: target) else { return }
        var list = apps
        list.remove(at: from)
        list.insert(id, at: to)
        apps = list
    }

    /// Moves an app so it ends up where `before` is (nil: the end).
    mutating func moveApp(_ id: String, before: String?) {
        guard id != before, apps.contains(id) else { return }
        var list = apps.filter { $0 != id }
        list.insert(id, at: before.flatMap { list.firstIndex(of: $0) } ?? list.count)
        apps = list
    }

    /// What to hand `AppShelf` on Save: the apps, or nil when they didn't change (so nothing is written).
    var appsToSave: [String]? { appsChanged ? apps : nil }

    /// The apps changed somewhere else (the island's + button, Settings → Connections). An untouched list follows
    /// them. An edited one takes them in too, so Save never undoes a change made elsewhere: apps removed there go
    /// (unless added here since), apps added there join the end, and this page's own adds, removals and order stay.
    mutating func savedAppsChanged(_ ids: [String]) {
        let new = HomeAppList.validated(ids)
        guard new != savedApps else { return }
        apps = Self.mergedApps(base: savedApps, mine: apps, theirs: new)
        savedApps = new
    }

    /// A three-way merge of app lists: `mine` (this draft's edits on `base`) with `theirs` (the shelf's change of
    /// `base`). Nothing is ever lost from `theirs` that `mine` didn't remove itself, and nothing `mine` removed comes back.
    static func mergedApps(base: [String], mine: [String], theirs: [String]) -> [String] {
        if mine == base { return theirs }
        let baseSet = Set(base), theirSet = Set(theirs)
        var list = mine.filter { !baseSet.contains($0) || theirSet.contains($0) } // their removals
        var have = Set(list)
        for id in theirs where !baseSet.contains(id) && !have.contains(id) {
            list.append(id) // their adds, at the end (where the island's + button puts them)
            have.insert(id)
        }
        return list
    }
}

/// A kind of tile on the notch right now, for the builder's preview: whether it has something to show and, if not, why.
struct HomeTileNow: Equatable {
    var content: HomeTileContent
    /// Why it isn't showing, in plain words (nil when it has something to show).
    var reason: String?

    static let showing = HomeTileNow(content: .content, reason: nil)
}

/// Every tile's state on the notch right now, by kind and size (`NotchViewModel.homeTilesNow`): a plain value, so the
/// preview re-packs only when one changes.
struct HomeTilesNow: Equatable {
    struct Key: Hashable {
        let kind: HomeTileKind
        let size: HomeTileSize
    }

    private(set) var states: [Key: HomeTileNow]

    init(_ states: [Key: HomeTileNow] = [:]) { self.states = states }

    /// The same state at every size of each kind given (the others show).
    init(kinds: [HomeTileKind: HomeTileNow]) {
        var states: [Key: HomeTileNow] = [:]
        for (kind, now) in kinds { for size in kind.sizes { states[Key(kind: kind, size: size)] = now } }
        self.states = states
    }

    /// The tile's state (a size nobody worked out shows, as the island would draw it).
    subscript(_ tile: HomeTile) -> HomeTileNow { states[Key(kind: tile.kind, size: tile.size)] ?? .showing }
}

extension HomeBuilderDraft {
    /// The draft's tiles the notch would show right now, in order. The very filter the island uses
    /// (`HomeGrid.visibleTiles`), so the preview packs them the way Home does: hidden tiles step aside and the rest move up.
    func shownTiles(_ now: HomeTilesNow) -> [HomeTile] {
        HomeGrid.visibleTiles(layout) { now[$0].content }
    }

    /// What the preview draws: the tiles the notch shows right now, packed `width` wide exactly as Home packs them.
    func previewArrangement(_ now: HomeTilesNow, width: CGFloat) -> (items: [HomeGridItem], height: CGFloat) {
        HomeGrid.arrange(shownTiles(now), width: width)
    }

    /// The preview grid's height for packed rows `arrangedHeight` high: what the island gives them (at least one row,
    /// so a layout whose tiles are all hidden gets the island's one-row "nothing to show" line), and a two-row drop
    /// target while the draft has no tiles at all.
    func previewGridHeight(arrangedHeight: CGFloat) -> CGFloat {
        layout.isEmpty ? HomeGrid.cellHeight * 2 : NotchViewModel.homeGridContentHeight(arrangedHeight)
    }

    /// The draft's tiles the notch leaves out right now, in order, each with why.
    func hiddenTiles(_ now: HomeTilesNow) -> [(tile: HomeTile, reason: String)] {
        let shown = Set(shownTiles(now).map(\.identity))
        return layout.tiles.filter { !shown.contains($0.identity) }
            .map { ($0, now[$0].reason ?? "Nothing to show right now") }
    }
}
