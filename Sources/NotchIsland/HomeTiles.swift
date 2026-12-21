import CoreGraphics
import Foundation

// MARK: - Home tiles: the model
//
// Home is built from tiles on a 4-column grid. A layout is an ordered list of tiles, each at one of the sizes it
// supports. Everything here is pure (no views, no services), so packing, validation and editing are testable.
//
// Nothing saved means today's Home: `NotchViewModel.homeLayout` is nil and Home draws the way it always has. A saved
// layout (from the Home builder, coming next) is drawn by `HomeGridView`.

/// A tile's size on the grid, in cells (columns × rows).
enum HomeTileSize: String, CaseIterable, Codable, Sendable {
    /// 1 × 1
    case small
    /// 2 × 1
    case medium
    /// 2 × 2
    case large
    /// A full row, 4 × 1
    case wide
    /// A full row, two rows tall (4 × 2), only for tiles that need it
    case tallWide

    var columns: Int {
        switch self {
        case .small: 1
        case .medium, .large: 2
        case .wide, .tallWide: HomeGrid.columns
        }
    }

    var rows: Int {
        switch self {
        case .small, .medium, .wide: 1
        case .large, .tallWide: 2
        }
    }

    /// The label on the builder's size picker.
    var shortLabel: String {
        switch self {
        case .small: "S"
        case .medium: "M"
        case .large: "L"
        case .wide: "XL"
        case .tallWide: "XL tall"
        }
    }
}

/// One of Home's quick switches, for a Small switches tile (which holds just one).
enum HomeQuickToggle: String, CaseIterable, Identifiable, Codable, Sendable {
    var id: Self { self }
    case darkMode, keepAwake, mute, screenshot, sleepDisplay

    var title: String {
        switch self {
        case .darkMode: "Dark Mode"
        case .keepAwake: "Keep Awake"
        case .mute: "Mute"
        case .screenshot: "Screenshot"
        case .sleepDisplay: "Sleep Display"
        }
    }
}

/// What a tile shows. Raw values are what's saved, so never rename one.
enum HomeTileKind: String, CaseIterable, Codable, Sendable {
    case nowPlaying, nextEvent, weather, timer, todos, agents, toggles, volume, brightness, apps, askAI, battery, sports

    var title: String {
        switch self {
        case .nowPlaying: "Now playing"
        case .nextEvent: "Next event"
        case .weather: "Weather"
        case .timer: "Timer"
        case .todos: "To-dos"
        case .agents: "Agents"
        case .toggles: "Switches"
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .apps: "Apps"
        case .askAI: "Ask AI"
        case .battery: "Battery"
        case .sports: "Sports"
        }
    }

    var symbol: String {
        switch self {
        case .nowPlaying: "music.note"
        case .nextEvent: "calendar"
        case .weather: "cloud.sun.fill"
        case .timer: "timer"
        case .todos: "checklist"
        case .agents: "hammer.fill"
        case .toggles: "switch.2"
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .apps: "square.grid.2x2.fill"
        case .askAI: "sparkle"
        case .battery: "battery.75percent"
        case .sports: "sportscourt.fill"
        }
    }

    /// The sizes this tile can be, smallest first. The first is what a new tile starts at.
    var sizes: [HomeTileSize] {
        switch self {
        case .nowPlaying: [.medium, .large, .wide]
        case .nextEvent: [.medium, .wide]
        case .weather: [.small, .medium]
        case .timer: [.small, .medium]
        case .todos: [.medium, .large]
        case .agents: [.medium, .wide, .tallWide]
        case .toggles: [.small, .medium, .wide]
        case .volume, .brightness: [.small, .medium, .wide]
        case .apps: [.medium, .wide]
        case .askAI: [.small, .medium]
        case .battery: [.small, .medium]
        case .sports: [.medium, .wide]
        }
    }

    /// Hide the tile while it has nothing to show (no music, no events, no timer). People can turn this off per tile.
    var hidesWhenEmptyByDefault: Bool {
        switch self {
        case .nowPlaying, .nextEvent, .weather, .timer, .agents, .sports: true
        case .todos, .toggles, .volume, .brightness, .apps, .askAI, .battery: false
        }
    }

    /// Only switches may appear more than once (one Small tile per switch).
    var allowsSeveral: Bool { self == .toggles }
}

/// One tile in a layout.
struct HomeTile: Equatable, Hashable, Sendable {
    var kind: HomeTileKind
    var size: HomeTileSize
    var hidesWhenEmpty: Bool
    /// The switch a Small switches tile shows (nil for every other tile).
    var toggle: HomeQuickToggle?

    init(_ kind: HomeTileKind, _ size: HomeTileSize, hidesWhenEmpty: Bool? = nil, toggle: HomeQuickToggle? = nil) {
        self.kind = kind
        self.size = size
        self.hidesWhenEmpty = hidesWhenEmpty ?? kind.hidesWhenEmptyByDefault
        self.toggle = kind == .toggles && size == .small ? (toggle ?? .keepAwake) : nil
    }
}

/// Whether a tile has something to show right now (see `HomeGrid.visibleTiles`).
enum HomeTileContent: Equatable, Sendable {
    /// Something to show.
    case content
    /// Nothing right now (no music, no upcoming event): hidden if the tile hides when empty.
    case empty
    /// Can't work here at all (no battery, the shortcut is off): always hidden.
    case unavailable
}

/// A Home layout: tiles in order. Saved as versioned JSON and validated whenever it's read.
struct HomeLayout: Equatable, Sendable {
    static let currentVersion = 1
    /// More tiles than this can't fit on any screen; extra ones are dropped.
    static let maxTiles = 24

    private(set) var tiles: [HomeTile]

    /// A layout keeping only tiles that are valid (see `validated`).
    init(tiles: [HomeTile]) { self.tiles = Self.validated(tiles) }

    var isEmpty: Bool { tiles.isEmpty }

    /// Drops what can't be shown: sizes a tile doesn't support, a second copy of a tile that can appear only once,
    /// and anything past `maxTiles`. Never fails.
    static func validated(_ tiles: [HomeTile]) -> [HomeTile] {
        var out: [HomeTile] = []
        var seen: Set<HomeTileKind> = []
        for tile in tiles where out.count < maxTiles {
            guard tile.kind.sizes.contains(tile.size) else { continue }
            if !tile.kind.allowsSeveral {
                guard !seen.contains(tile.kind) else { continue }
                seen.insert(tile.kind)
            }
            // Re-create it, so a switch appears only on a Small switches tile.
            out.append(HomeTile(tile.kind, tile.size, hidesWhenEmpty: tile.hidesWhenEmpty, toggle: tile.toggle))
        }
        return out
    }

    // MARK: Defaults

    /// The tiles today's Home shows, in its reading order, as a grid. Home keeps drawing its classic layout until a
    /// layout is saved; this is where the Home builder starts.
    /// - With a Dynamic Island: one column (next event, switches with the shortcut, volume and brightness, apps). Apple's
    ///   island already shows what's playing, so music is left out, as it is today.
    /// - Otherwise: what's playing beside the next event and the switches, then volume, brightness and apps.
    static func standard(dynamicIsland: Bool) -> HomeLayout {
        if dynamicIsland {
            return HomeLayout(tiles: [
                HomeTile(.nextEvent, .wide, hidesWhenEmpty: false),
                HomeTile(.toggles, .medium), HomeTile(.askAI, .medium),
                HomeTile(.volume, .medium), HomeTile(.brightness, .medium),
                HomeTile(.apps, .wide),
            ])
        }
        return HomeLayout(tiles: [
            HomeTile(.nowPlaying, .large, hidesWhenEmpty: false), HomeTile(.nextEvent, .medium, hidesWhenEmpty: false),
            HomeTile(.toggles, .medium),
            HomeTile(.volume, .small), HomeTile(.brightness, .small), HomeTile(.apps, .medium),
            HomeTile(.askAI, .medium),
        ])
    }

    /// The custom layout `--demo` shows in the `home-custom` state: every size, sample data only.
    static let demoSample = HomeLayout(tiles: [
        HomeTile(.nowPlaying, .large), HomeTile(.weather, .small), HomeTile(.timer, .small),
        HomeTile(.nextEvent, .medium),
        HomeTile(.agents, .wide),
        HomeTile(.toggles, .small, toggle: .keepAwake), HomeTile(.toggles, .small, toggle: .mute),
        HomeTile(.volume, .medium),
        HomeTile(.todos, .medium), HomeTile(.battery, .small), HomeTile(.askAI, .small),
    ])

    // MARK: Editing (pure, for the Home builder; invalid requests leave the layout as it is)

    /// Adds a tile at the end, at `size` or its smallest size. Nothing happens if it can't be added (already there).
    func adding(_ kind: HomeTileKind, size: HomeTileSize? = nil, toggle: HomeQuickToggle? = nil) -> HomeLayout {
        let size = size.flatMap { kind.sizes.contains($0) ? $0 : nil } ?? kind.sizes[0]
        return HomeLayout(tiles: tiles + [HomeTile(kind, size, toggle: toggle)])
    }

    /// Moves the tile at `from` so it ends up at `to` (clamped to the list).
    func moving(from: Int, to: Int) -> HomeLayout {
        guard tiles.indices.contains(from) else { return self }
        var t = tiles
        let tile = t.remove(at: from)
        t.insert(tile, at: min(max(0, to), t.count))
        return HomeLayout(tiles: t)
    }

    /// Changes a tile's size, if the tile supports it.
    func resizing(at index: Int, to size: HomeTileSize) -> HomeLayout {
        guard tiles.indices.contains(index), tiles[index].kind.sizes.contains(size) else { return self }
        var t = tiles
        t[index] = HomeTile(t[index].kind, size, hidesWhenEmpty: t[index].hidesWhenEmpty, toggle: t[index].toggle)
        return HomeLayout(tiles: t)
    }

    func removing(at index: Int) -> HomeLayout {
        guard tiles.indices.contains(index) else { return self }
        var t = tiles
        t.remove(at: index)
        return HomeLayout(tiles: t)
    }

    func settingHidesWhenEmpty(at index: Int, _ on: Bool) -> HomeLayout {
        guard tiles.indices.contains(index) else { return self }
        var t = tiles
        t[index].hidesWhenEmpty = on
        return HomeLayout(tiles: t)
    }

    // MARK: Saving

    /// What's saved. Every field is optional and kinds and sizes are plain strings, so data from a newer or older
    /// Notchy (or edited by hand) still reads: whatever this version doesn't know is dropped.
    private struct Stored: Codable {
        struct Tile: Codable {
            var kind: String?
            var size: String?
            var hidesWhenEmpty: Bool?
            var toggle: String?
        }
        var version: Int?
        var tiles: [Tile]?
    }

    func encoded() -> Data? {
        let stored = Stored(version: Self.currentVersion, tiles: tiles.map {
            .init(kind: $0.kind.rawValue, size: $0.size.rawValue, hidesWhenEmpty: $0.hidesWhenEmpty, toggle: $0.toggle?.rawValue)
        })
        return try? JSONEncoder().encode(stored)
    }

    /// Reads a saved layout. Nil (Home's classic layout) when the data is unreadable, has no version, or has no tile
    /// this version can show. Never throws or crashes.
    static func decode(_ data: Data) -> HomeLayout? {
        guard data.count <= 64 * 1024, let stored = try? JSONDecoder().decode(Stored.self, from: data),
              let version = stored.version, version >= 1, let raw = stored.tiles else { return nil }
        let tiles = raw.prefix(maxTiles * 4).compactMap { t -> HomeTile? in
            guard let kind = t.kind.flatMap(HomeTileKind.init(rawValue:)),
                  let size = t.size.flatMap(HomeTileSize.init(rawValue:)) else { return nil }
            return HomeTile(kind, size, hidesWhenEmpty: t.hidesWhenEmpty, toggle: t.toggle.flatMap(HomeQuickToggle.init(rawValue:)))
        }
        let layout = HomeLayout(tiles: tiles)
        return layout.isEmpty ? nil : layout
    }
}

/// Reads and writes the saved layout (UserDefaults, like Notchy's other settings).
enum HomeLayoutStore {
    static let key = "homeLayout"

    static func load(from defaults: UserDefaults = .standard) -> HomeLayout? {
        defaults.data(forKey: key).flatMap(HomeLayout.decode)
    }

    /// Saves `layout`, or forgets it (back to the classic Home) when nil or empty.
    static func save(_ layout: HomeLayout?, to defaults: UserDefaults = .standard) {
        if let layout, !layout.isEmpty, let data = layout.encoded() { defaults.set(data, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

// MARK: - Packing

/// Where a tile sits on the grid, in cells.
struct HomeGridCell: Equatable, Hashable, Sendable {
    var column: Int
    var row: Int
    var columns: Int
    var rows: Int
}

/// The 4-column grid Home's tiles are packed into.
///
/// **Packing (dense first fit, row-major).** Tiles are placed one at a time, in the layout's order. Each goes into
/// the first free spot that fits its whole block of cells, scanning rows top to bottom and, within a row, columns left
/// to right. "Dense" means a later Small or Medium tile fills a hole an earlier, bigger tile left (like iOS widgets),
/// so the grid has no gaps it could fill. The result depends only on the sizes and their order, so the same layout
/// always packs the same way; nothing is ever placed outside the 4 columns, and no two tiles share a cell.
enum HomeGrid {
    static let columns = 4
    /// A row's height: the 34 pt switches and the two-line next event fit with room to spare.
    static let cellHeight: CGFloat = 48
    /// Between rows and columns.
    static let spacing: CGFloat = 8

    static func pack(_ sizes: [HomeTileSize], columns: Int = columns) -> [HomeGridCell] {
        var taken: [[Bool]] = [] // [row][column]
        func free(_ c: Int, _ r: Int, _ w: Int, _ h: Int) -> Bool {
            for row in r..<(r + h) where row < taken.count {
                for col in c..<(c + w) where taken[row][col] { return false }
            }
            return true
        }
        var cells: [HomeGridCell] = []
        for size in sizes {
            let w = min(size.columns, columns), h = size.rows
            var placed: HomeGridCell?
            var row = 0
            while placed == nil {
                for col in 0...(columns - w) where free(col, row, w, h) {
                    placed = HomeGridCell(column: col, row: row, columns: w, rows: h)
                    break
                }
                row += 1
            }
            let cell = placed!
            while taken.count < cell.row + h { taken.append(Array(repeating: false, count: columns)) }
            for r in cell.row..<(cell.row + h) { for c in cell.column..<(cell.column + w) { taken[r][c] = true } }
            cells.append(cell)
        }
        return cells
    }

    /// Rows the packed tiles take.
    static func rowCount(_ cells: [HomeGridCell]) -> Int { cells.map { $0.row + $0.rows }.max() ?? 0 }

    /// The grid's height for `rows` rows (0 for none).
    static func height(rows: Int) -> CGFloat {
        rows > 0 ? CGFloat(rows) * cellHeight + CGFloat(rows - 1) * spacing : 0
    }

    static func columnWidth(_ width: CGFloat, columns: Int = columns) -> CGFloat {
        max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    }

    /// A cell's frame in a grid `width` wide, its top-left corner at the origin.
    static func frame(_ cell: HomeGridCell, width: CGFloat) -> CGRect {
        let col = columnWidth(width)
        return CGRect(x: CGFloat(cell.column) * (col + spacing), y: CGFloat(cell.row) * (cellHeight + spacing),
                      width: CGFloat(cell.columns) * col + CGFloat(cell.columns - 1) * spacing,
                      height: CGFloat(cell.rows) * cellHeight + CGFloat(cell.rows - 1) * spacing)
    }

    /// The tiles that show: unavailable tiles never do, empty ones only if they don't hide when empty.
    static func visibleTiles(_ layout: HomeLayout, content: (HomeTile) -> HomeTileContent) -> [HomeTile] {
        layout.tiles.filter { tile in
            switch content(tile) {
            case .content: true
            case .empty: !tile.hidesWhenEmpty
            case .unavailable: false
            }
        }
    }

    /// Packs the tiles that show: each with its frame, and the grid's height.
    static func arrange(_ tiles: [HomeTile], width: CGFloat) -> (items: [(tile: HomeTile, frame: CGRect)], height: CGFloat) {
        let cells = pack(tiles.map(\.size))
        return (zip(tiles, cells).map { ($0, frame($1, width: width)) }, height(rows: rowCount(cells)))
    }
}
