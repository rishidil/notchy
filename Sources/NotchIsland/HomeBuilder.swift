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
        case .toggles: "Dark Mode, Keep Awake, Mute, Screenshot and Sleep Display"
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

/// What can be dragged in the builder: a tile from the palette, or a tile already on the grid. Sent as plain text, and
/// read strictly: anything else dropped on the builder (text from another app) is ignored.
enum HomeBuilderDrag: Equatable {
    case palette(HomeTileKind)
    case tile(String)

    var text: String {
        switch self {
        case .palette(let kind): "notchy.home.palette:\(kind.rawValue)"
        case .tile(let identity): "notchy.home.tile:\(identity)"
        }
    }

    init?(text: String) {
        guard text.count <= 80 else { return nil }
        if let kind = text.dropPrefix("notchy.home.palette:").flatMap(HomeTileKind.init(rawValue:)) {
            self = .palette(kind)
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

/// The builder's working copy of Home. All edits are pure value changes; `selection` follows the tile being edited.
struct HomeBuilderDraft: Equatable {
    private(set) var dynamicIsland: Bool
    /// What Home uses now: the saved layout, or the standard one when nothing is saved.
    private(set) var saved: HomeLayout
    /// The layout being edited.
    private(set) var layout: HomeLayout
    /// The selected tile's identity (`HomeTile.identity`), if any. Always a tile on the grid: anything else clears it.
    var selection: String? {
        didSet { if let s = selection, index(of: s) == nil { selection = nil } }
    }

    init(saved: HomeLayout?, dynamicIsland: Bool) {
        self.dynamicIsland = dynamicIsland
        let current = saved.flatMap { $0.isEmpty ? nil : $0 } ?? .standard(dynamicIsland: dynamicIsland)
        self.saved = current
        self.layout = current
    }

    var standard: HomeLayout { .standard(dynamicIsland: dynamicIsland) }

    /// The draft differs from what Home shows now.
    var hasChanges: Bool { layout != saved }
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
            if !present.contains(HomeTile(.toggles, .medium).identity) { return HomeTile(.toggles, .medium) }
            guard let free = freeToggle() else { return nil }
            return HomeTile(.toggles, .small, toggle: free)
        }
        let tile = HomeTile(kind, kind.sizes[0])
        return present.contains(tile.identity) || layout.tiles.count >= HomeLayout.maxTiles ? nil : tile
    }

    func canAdd(_ kind: HomeTileKind) -> Bool { newTile(kind) != nil && layout.tiles.count < HomeLayout.maxTiles }

    /// The first switch that has no Small tile of its own yet (other than `except`).
    private func freeToggle(except identity: String? = nil) -> HomeQuickToggle? {
        let used = Set(layout.tiles.filter { $0.identity != identity }.compactMap(\.toggle))
        return HomeQuickToggle.allCases.first { !used.contains($0) }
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
        case .palette(let kind): add(kind, at: index)
        case .tile(let identity):
            guard let from = self.index(of: identity) else { return false }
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
        let toggle = old.kind == .toggles && size == .small ? (old.toggle ?? freeToggle(except: identity)) : nil
        if old.kind == .toggles && size == .small && toggle == nil { return nil }
        tiles[i] = HomeTile(old.kind, size, hidesWhenEmpty: old.hidesWhenEmpty, toggle: toggle)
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
        let used = Set(layout.tiles.filter { $0.identity != identity }.compactMap(\.toggle))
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

    /// After a successful save: the draft becomes what Home shows.
    mutating func markSaved() { saved = layout }

    /// Home's layout changed somewhere else (another Settings window, a later feature). Without unsaved edits the draft
    /// follows it; with edits, only the baseline moves, so the edits stay and "Unsaved changes" stays honest.
    /// `dynamicIsland` is the display Home is on now: when it changed (a Dynamic Island Mac moved to an external
    /// display, or the setting changed), the standard layout, Reset and Save follow the new display's default.
    mutating func savedLayoutChanged(_ new: HomeLayout?, dynamicIsland: Bool? = nil) {
        if let dynamicIsland { self.dynamicIsland = dynamicIsland }
        let current = new.flatMap { $0.isEmpty ? nil : $0 } ?? standard
        guard current != saved else { return }
        let hadChanges = hasChanges
        saved = current
        if !hadChanges { revert() }
    }
}

/// A kind of tile on the notch right now, for the builder's preview: whether it has something to show and, if not, why.
struct HomeTileNow: Equatable {
    var content: HomeTileContent
    /// Why it isn't showing, in plain words (nil when it has something to show).
    var reason: String?

    static let showing = HomeTileNow(content: .content, reason: nil)
}

extension HomeBuilderDraft {
    /// The draft's tiles the notch would show right now, in order. The very filter the island uses
    /// (`HomeGrid.visibleTiles`), so the preview packs them the way Home does: hidden tiles step aside and the rest move up.
    func shownTiles(_ now: [HomeTileKind: HomeTileNow]) -> [HomeTile] {
        HomeGrid.visibleTiles(layout) { (now[$0.kind] ?? .showing).content }
    }

    /// What the preview draws: the tiles the notch shows right now, packed `width` wide exactly as Home packs them.
    func previewArrangement(_ now: [HomeTileKind: HomeTileNow], width: CGFloat) -> (items: [HomeGridItem], height: CGFloat) {
        HomeGrid.arrange(shownTiles(now), width: width)
    }

    /// The preview grid's height for packed rows `arrangedHeight` high: what the island gives them (at least one row,
    /// so a layout whose tiles are all hidden gets the island's one-row "nothing to show" line), and a two-row drop
    /// target while the draft has no tiles at all.
    func previewGridHeight(arrangedHeight: CGFloat) -> CGFloat {
        layout.isEmpty ? HomeGrid.cellHeight * 2 : NotchViewModel.homeGridContentHeight(arrangedHeight)
    }

    /// The draft's tiles the notch leaves out right now, in order, each with why.
    func hiddenTiles(_ now: [HomeTileKind: HomeTileNow]) -> [(tile: HomeTile, reason: String)] {
        let shown = Set(shownTiles(now).map(\.identity))
        return layout.tiles.filter { !shown.contains($0.identity) }
            .map { ($0, now[$0.kind]?.reason ?? "Nothing to show right now") }
    }
}
