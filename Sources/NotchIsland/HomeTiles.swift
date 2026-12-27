import CoreGraphics
import Foundation

// MARK: - Home tiles: the model
//
// Home is built from tiles on a 4-column grid. A layout is an ordered list of tiles, each at one of the sizes it
// supports. Everything here is pure (no views, no services), so packing, validation and editing are testable.
//
// Home is always drawn from a layout (`HomeGridView`): the saved one, or with nothing saved the standard layout, which
// draws today's Home (`HomeLayout.standard`). Medium and Small keep their own compact Home.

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

    /// The supported size closest to this one in shape (columns, then rows), for a saved tile at a size its kind
    /// doesn't offer (saved by a later Notchy, or a size that was dropped): it keeps its place, nearly its size.
    func nearest(in sizes: [HomeTileSize]) -> HomeTileSize? {
        if sizes.contains(self) { return self }
        return sizes.min { a, b in
            let da = abs(a.columns - columns) * 2 + abs(a.rows - rows), db = abs(b.columns - columns) * 2 + abs(b.rows - rows)
            return da != db ? da < db : a.columns * a.rows > b.columns * b.rows
        }
    }

    /// How many switches a switches tile of this size holds: Small is one switch, Medium three, Large four (2 × 2),
    /// Wide all five.
    var switchCapacity: Int {
        switch self {
        case .small: 1
        case .medium: 3
        case .large: 4
        case .wide, .tallWide: HomeQuickToggle.allCases.count
        }
    }
}

/// One of Home's quick switches: on the switches row (which holds the ones people pick, in their order, as many as its
/// size fits) or on a Small switches tile (which holds just one).
enum HomeQuickToggle: String, CaseIterable, Identifiable, Codable, Sendable {
    var id: Self { self }
    case darkMode, keepAwake, mute, screenshot, sleepDisplay

    var title: String {
        switch self {
        case .darkMode: "Dark Mode"
        case .keepAwake: "Keep Awake"
        case .mute: "Mute"
        case .screenshot: "Screenshot"
        case .sleepDisplay: "Sleep display"
        }
    }

    /// Screenshot and Sleep Display do something once; they're never "on".
    var isAction: Bool { self == .screenshot || self == .sleepDisplay }

    /// The order a switches tile fills its places in: the three people switch most, then the two actions (which have
    /// keyboard shortcuts already).
    static let homeOrder: [HomeQuickToggle] = [.keepAwake, .mute, .darkMode, .screenshot, .sleepDisplay]

    /// The switch's face on Home: its symbol, and the state line under its label. `isOn` is ignored for actions.
    /// `timeLeft` is Keep Awake's state while a duration is running ("1 hr left"; see `keepAwakeTimeLeft`), and
    /// `countdown` its short form for the label line of a switch drawn with its disc above ("45m"; `keepAwakeCountdown`).
    func face(isOn: Bool, timeLeft: String? = nil, countdown: String? = nil) -> HomeSwitchFace {
        let on = isOn && !isAction
        let symbol: String = switch self {
        case .darkMode: "moon.fill"
        case .keepAwake: "cup.and.saucer.fill"
        case .mute: on ? "speaker.slash.fill" : "speaker.wave.2.fill"
        case .screenshot: "camera.viewfinder"
        case .sleepDisplay: "lock.fill"
        }
        let state: String = switch self {
        case .screenshot: "Capture now"
        case .sleepDisplay: "Sleep now"
        case .keepAwake: on ? (timeLeft ?? "On") : "Off"
        default: on ? "On" : "Off"
        }
        return HomeSwitchFace(toggle: self, symbol: symbol, state: state, isOn: on,
                              countdown: self == .keepAwake && on ? countdown : nil)
    }

    /// The short time left a switch drawn with its disc above adds to its label ("Keep Awake 45m", "90m", "3h"), where
    /// there's no state line: whole minutes up to 99, then whole hours, rounded up, so it always fits a Medium segment.
    /// Nil when no duration is running.
    static func keepAwakeCountdown(until: Date?, now: Date) -> String? {
        guard let until, until > now else { return nil }
        let minutes = Int((until.timeIntervalSince(now) / 60).rounded(.up))
        return minutes < 100 ? "\(minutes)m" : "\(Int((Double(minutes) / 60).rounded(.up)))h"
    }

    /// Keep Awake's state line while a duration is running: the whole minutes left, rounded up ("45 min left",
    /// "1 hr left", "1h 30m left": short enough to sit beside the disc on a Wide tile). Nil when no duration is running
    /// (indefinitely, or not on).
    static func keepAwakeTimeLeft(until: Date?, now: Date) -> String? {
        guard let until, until > now else { return nil }
        let minutes = Int((until.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return "\(minutes) min left" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) hr left" : "\(hours)h \(rest)m left"
    }
}

/// How one switch looks on Home: a symbol in a disc (filled while on), its label and a state line ("On", "Off", or
/// what an action does).
struct HomeSwitchFace: Equatable, Sendable, Identifiable {
    var id: HomeQuickToggle { toggle }
    let toggle: HomeQuickToggle
    let symbol: String
    let state: String
    let isOn: Bool
    /// Keep Awake's short time left while a duration runs ("45m"), for the label line when the disc is drawn above.
    var countdown: String? = nil
    var label: String { toggle.title }

    /// The label line under a disc drawn above it: the label with the countdown when there is one ("Keep Awake 45m",
    /// the time drawn green: running). Drawn only where it fits; otherwise the label alone (VoiceOver still reads the
    /// time left, `state`).
    var aboveLabelWithCountdown: String? { countdown.map { "\(label) \($0)" } }
}

/// What a tile shows. Raw values are what's saved, so never rename one.
enum HomeTileKind: String, CaseIterable, Codable, Sendable {
    case nowPlaying, nextEvent, weather, timer, todos, agents, toggles, volume, brightness, apps, askAI, battery, sports

    var title: String {
        switch self {
        case .nowPlaying: "Now playing"
        case .nextEvent: "Calendar"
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

    /// The sizes this tile can be, smallest first. The first is what a new tile starts at. Each size does a different
    /// job (Small one fact or one control, Medium the fact and one button, Large a short list, Wide Medium plus a strip,
    /// Tall a longer list); a size is left out only where it can't do its job (one app isn't a launcher). Sizes are only
    /// ever added: a saved tile at a size this version doesn't offer snaps to the nearest one (`HomeTileSize.nearest`).
    var sizes: [HomeTileSize] {
        switch self {
        case .nowPlaying, .nextEvent, .weather, .todos, .toggles: [.small, .medium, .large, .wide]
        case .timer, .volume, .brightness, .askAI, .battery, .sports: [.small, .medium, .wide]
        case .agents: [.small, .medium, .wide, .tallWide]
        case .apps: [.medium, .large, .wide]
        }
    }

    /// The size a tile starts at when it's added from the palette: the size the tile's job needs (a song, an event, a
    /// to-do with its box, an agent with Review, a slider with its level, a row of apps), or Small for a one-glance fact.
    var defaultSize: HomeTileSize {
        switch self {
        case .nowPlaying, .nextEvent, .todos, .agents, .toggles, .volume, .brightness, .askAI: .medium
        case .apps: .wide
        case .weather, .timer, .battery, .sports: .small
        }
    }

    /// Hide the tile while it has nothing to show (no music, no events left today, no weather yet). People can turn
    /// this off per tile. A Small calendar always has something (today's date), and an idle timer offers one-tap starts
    /// and to-dos say "All done", so those show.
    func hidesWhenEmptyByDefault(size: HomeTileSize) -> Bool {
        switch self {
        case .nextEvent: size != .small
        case .nowPlaying, .weather, .agents, .sports: true
        case .timer, .todos, .toggles, .volume, .brightness, .apps, .askAI, .battery: false
        }
    }

}

/// One tile in a layout.
struct HomeTile: Equatable, Hashable, Sendable {
    var kind: HomeTileKind
    var size: HomeTileSize
    var hidesWhenEmpty: Bool
    /// The switch a Small switches tile shows (nil for every other tile).
    var toggle: HomeQuickToggle?
    /// The switches the switches row holds, in order, each once (empty for every other tile). It may hold more than its
    /// size shows: what's saved is kept whole, and the row shows the first ones that fit (`shownToggles`), so making it
    /// bigger again brings back the person's own picks in their order. Nil when making a row means every switch in
    /// `HomeQuickToggle.homeOrder` (what a row showed before people could pick: Keep Awake, Mute and Dark Mode at Medium).
    var switches: [HomeQuickToggle]

    init(_ kind: HomeTileKind, _ size: HomeTileSize, hidesWhenEmpty: Bool? = nil, toggle: HomeQuickToggle? = nil,
         switches: [HomeQuickToggle]? = nil) {
        self.kind = kind
        self.size = size
        self.hidesWhenEmpty = hidesWhenEmpty ?? kind.hidesWhenEmptyByDefault(size: size)
        self.toggle = kind == .toggles && size == .small ? (toggle ?? .keepAwake) : nil
        if kind == .toggles && size != .small {
            var seen: Set<HomeQuickToggle> = []
            self.switches = (switches ?? HomeQuickToggle.homeOrder).filter { seen.insert($0).inserted }
        } else {
            self.switches = []
        }
    }

    /// The switches row: a tile that holds other tiles' contents (see `holds`).
    var isSwitchesRow: Bool { kind == .toggles && toggle == nil }

    /// Whether dropping `other` on this tile puts what `other` shows inside this tile, instead of moving `other` to
    /// this tile's place: a single switch dropped on the switches row joins the row. Only containers hold anything.
    func holds(_ other: HomeTile) -> Bool { isSwitchesRow && other.kind == .toggles && other.toggle != nil }

    /// What makes a tile unique in a layout: its kind, and for a Small switches tile its switch. Also its identity on
    /// the grid, so a tile hiding or showing slides its neighbours instead of turning one into another.
    var identity: String { toggle.map { "\(kind.rawValue).\($0.rawValue)" } ?? kind.rawValue }

    /// Drawn without a card: controls that bring their own shape (switches, sliders, the app row, Ask AI's field).
    var isBare: Bool {
        switch kind {
        case .toggles, .volume, .brightness, .apps: true
        case .askAI: size != .small
        default: false
        }
    }

    /// The tile at another size. "Hide when empty" follows the new size's default unless the person changed it (a Small
    /// calendar shows on a free day; made Medium, it hides like a new Medium would).
    /// A switches row keeps its switches (`switches`, when given, replaces them); it shows what the new size holds.
    func resized(to size: HomeTileSize, toggle: HomeQuickToggle? = nil, switches: [HomeQuickToggle]? = nil) -> HomeTile {
        let followsDefault = hidesWhenEmpty == kind.hidesWhenEmptyByDefault(size: self.size)
        return HomeTile(kind, size, hidesWhenEmpty: followsDefault ? nil : hidesWhenEmpty, toggle: toggle ?? self.toggle,
                        switches: switches ?? (isSwitchesRow ? self.switches : nil))
    }

    /// Volume and brightness: they share rows only with each other (see `HomeGrid.pack`).
    var isSlider: Bool { kind == .volume || kind == .brightness }

    /// The switches a switches tile shows, in order: a Small tile its one switch, the row the first ones it holds that
    /// its size fits (`HomeTileSize.switchCapacity`). Cut here, when drawn, never when saved. Empty for every other tile.
    var shownToggles: [HomeQuickToggle] {
        guard kind == .toggles else { return [] }
        return toggle.map { [$0] } ?? Array(switches.prefix(size.switchCapacity))
    }

    /// The least height the tile needs. Bare controls are as tall as they measure (see `HomeTilesIslandTests`), so rows
    /// of them stay compact: 28 pt for sliders and Ask AI's field, 36 for a row of apps. Cards fill standard cells.
    /// Tall Agents keeps the standard Tall height (two card rows): its caption and up to 3 threads, each row a button
    /// the tile's full width, as tall as fits there (28 pt when it does; just under, 27⅓ pt, with the card's padding at
    /// its least).
    static let tallAgentsRows = 3
    static let tallAgentsCaption: CGFloat = 14
    static var tallAgentsRowHeight: CGFloat {
        let room = HomeGrid.spanHeight(rows: 2, rowHeight: HomeGrid.cellHeight) - 2 * HomeCardInset.minVertical - tallAgentsCaption
        return min(HomeGrid.controlHeight, (room / CGFloat(tallAgentsRows) * 3).rounded(.down) / 3)
    }

    var minHeight: CGFloat {
        switch kind {
        case .apps where size != .large: return HomeGrid.appRowHeight
        case .askAI where size != .small: return HomeGrid.controlHeight
        case .volume, .brightness: return HomeGrid.controlHeight
        default: return HomeGrid.spanHeight(rows: size.rows, rowHeight: HomeGrid.cellHeight)
        }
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
    /// 2 added the switches row's `switches` (version 1 rows hold every switch; see `decode`).
    static let currentVersion = 2
    /// More tiles than this can't fit on any screen; extra ones are dropped.
    static let maxTiles = 24

    private(set) var tiles: [HomeTile]

    /// A layout keeping only tiles that are valid (see `validated`).
    init(tiles: [HomeTile]) { self.tiles = Self.validated(tiles) }

    var isEmpty: Bool { tiles.isEmpty }

    /// Drops what can't be shown: sizes a tile doesn't support, a second copy of a tile (each kind once; switches once
    /// as a row and once per switch as Small tiles), a switches row with no switch in it, and anything past `maxTiles`.
    /// Each switch is in one place: one with a Small tile of its own leaves the switches row (the Small tile is the more
    /// deliberate choice, and edits that put a switch in the row take its Small tile away first). Never fails.
    static func validated(_ tiles: [HomeTile]) -> [HomeTile] {
        var out: [HomeTile] = []
        var seen: Set<String> = []
        for tile in tiles where out.count < maxTiles {
            guard tile.kind.sizes.contains(tile.size) else { continue }
            // Re-create it, so a switch appears only on a Small switches tile.
            let clean = HomeTile(tile.kind, tile.size, hidesWhenEmpty: tile.hidesWhenEmpty, toggle: tile.toggle,
                                 switches: tile.switches)
            if clean.isSwitchesRow && clean.switches.isEmpty { continue }
            guard seen.insert(clean.identity).inserted else { continue }
            out.append(clean)
        }
        let singles = Set(out.compactMap(\.toggle))
        guard !singles.isEmpty else { return out }
        return out.compactMap { tile in
            guard tile.isSwitchesRow else { return tile }
            let left = tile.switches.filter { !singles.contains($0) }
            return left.isEmpty ? nil : HomeTile(tile.kind, tile.size, hidesWhenEmpty: tile.hidesWhenEmpty, switches: left)
        }
    }

    // MARK: Defaults

    /// What Home shows with nothing saved, and where the Home builder starts. Tiles with nothing to show hide, so on a
    /// free day the calendar packs out and the island gets a row shorter instead of showing an empty card.
    /// - With a Dynamic Island (Apple's island already shows what's playing, so no music):
    ///   `Calendar M | Weather S | Timer S` / `Switches M | Ask AI M` / `Volume M | Brightness M` / `Apps W`.
    /// - With a notch: now playing (Large) beside the calendar, weather and timer, then the same rows.
    /// Weather is in it only while the Weather tab is on (`weather`): a Weather tile runs the weather service and asks
    /// for Location, which nobody who never edited Home or turned weather on should get.
    static func standard(dynamicIsland: Bool, weather: Bool = true) -> HomeLayout {
        let common = [
            HomeTile(.nextEvent, .medium), HomeTile(.weather, .small), HomeTile(.timer, .small),
            HomeTile(.toggles, .medium), HomeTile(.askAI, .medium),
            HomeTile(.volume, .medium), HomeTile(.brightness, .medium),
            HomeTile(.apps, .wide),
        ].filter { weather || $0.kind != .weather }
        return HomeLayout(tiles: dynamicIsland ? common : [HomeTile(.nowPlaying, .large)] + common)
    }

    /// The custom layout `--demo` shows in the `home-custom` state: every size, sample data only.
    static let demoSample = HomeLayout(tiles: [
        HomeTile(.nowPlaying, .large), HomeTile(.weather, .small), HomeTile(.timer, .small),
        HomeTile(.nextEvent, .medium),
        HomeTile(.agents, .wide),
        HomeTile(.toggles, .small, toggle: .keepAwake), HomeTile(.toggles, .small, toggle: .mute),
        HomeTile(.todos, .medium),
        HomeTile(.volume, .medium), HomeTile(.brightness, .medium),
    ])

    /// Every tile at every size it supports, in pages that each fit Home without scrolling (`--demo` states
    /// `home-gallery-0`, `home-gallery-1`, …; `--demo --snapshots <folder> --home-tiles` renders them). Sample data only.
    static func demoGallery(width: CGFloat = 640, maxHeight: CGFloat = 270) -> [HomeLayout] {
        var pages: [[HomeTile]] = []
        var page: [HomeTile] = []
        // Round by round: every kind at its smallest size, then at its next size, and so on (each kind once per page).
        let rounds = HomeTileKind.allCases.map(\.sizes.count).max() ?? 0
        let all = (0..<rounds).flatMap { round in
            HomeTileKind.allCases.filter { round < $0.sizes.count }.map { kind in
                HomeTile(kind, kind.sizes[round], hidesWhenEmpty: false, toggle: kind == .toggles && kind.sizes[round] == .small ? .darkMode : nil)
            }
        }
        for tile in all {
            let next = page + [tile]
            let clashes = HomeLayout(tiles: next).tiles.count != next.count // a second switches row
            if !page.isEmpty && (clashes || HomeGrid.arrange(next, width: width).height > maxHeight) {
                pages.append(page)
                page = [tile]
            } else {
                page = next
            }
        }
        if !page.isEmpty { pages.append(page) }
        return pages.map { HomeLayout(tiles: $0) }
    }

    // MARK: Editing (pure, for the Home builder; invalid requests leave the layout as it is)

    /// Adds a tile at the end, at `size` or its default size. Nothing happens if it can't be added (already there).
    func adding(_ kind: HomeTileKind, size: HomeTileSize? = nil, toggle: HomeQuickToggle? = nil) -> HomeLayout {
        // A single switch is a Small tile; everything else starts at its default size.
        let size = size.flatMap { kind.sizes.contains($0) ? $0 : nil } ?? (toggle != nil && kind == .toggles ? .small : kind.defaultSize)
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
        t[index] = t[index].resized(to: size)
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

    /// What's saved. Every field is optional and kinds and sizes are plain strings, and each tile is read on its own
    /// (`LossyTile`), so one bad tile never loses the rest: whatever this version doesn't know is dropped.
    private struct Stored: Codable {
        struct Tile: Codable {
            var kind: String?
            var size: String?
            var hidesWhenEmpty: Bool?
            var toggle: String?
            /// The switches row's switches, in order (version 2 on). Missing: every switch.
            var switches: [String]?
        }
        /// A tile, or nil if it isn't one (a number, a string, a field of the wrong type).
        struct LossyTile: Decodable {
            var tile: Tile?
            init(from decoder: Decoder) throws { tile = try? Tile(from: decoder) }
        }
        var version: Int?
        var tiles: [Tile]?

        init(version: Int, tiles: [Tile]) {
            self.version = version
            self.tiles = tiles
        }

        enum CodingKeys: String, CodingKey { case version, tiles }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try? c.decodeIfPresent(Int.self, forKey: .version)
            tiles = (try? c.decodeIfPresent([LossyTile].self, forKey: .tiles))?.compactMap(\.tile)
        }
    }

    func encoded() -> Data? {
        let stored = Stored(version: Self.currentVersion, tiles: tiles.map {
            .init(kind: $0.kind.rawValue, size: $0.size.rawValue, hidesWhenEmpty: $0.hidesWhenEmpty, toggle: $0.toggle?.rawValue,
                  switches: $0.isSwitchesRow ? $0.switches.map(\.rawValue) : nil)
        })
        return try? JSONEncoder().encode(stored)
    }

    /// Reads a saved layout. Nil (the standard Home) when the data is unreadable, has no version, or has no tile this
    /// version can show. Never throws or crashes.
    ///
    /// A newer version (saved by a later Notchy, then downgraded) is read the same way, keeping the tiles this version
    /// knows. So later versions may only *add* tiles, sizes and fields; a change that alters what existing fields mean
    /// must be saved under a new key instead.
    ///
    /// Version 1 had no `switches`: its switches row holds every switch, as it always showed. From version 2 the row
    /// holds the switches listed (ones this version doesn't know are left out; a row left with none is dropped).
    static func decode(_ data: Data) -> HomeLayout? {
        guard data.count <= 64 * 1024, let stored = try? JSONDecoder().decode(Stored.self, from: data),
              let version = stored.version, version >= 1, let raw = stored.tiles else { return nil }
        // Every entry is read (the data is at most 64 KB); `maxTiles` applies after validation, to tiles that count.
        let tiles = raw.compactMap { t -> HomeTile? in
            guard let kind = t.kind.flatMap(HomeTileKind.init(rawValue:)),
                  let saved = t.size.flatMap(HomeTileSize.init(rawValue:)),
                  let size = saved.nearest(in: kind.sizes) else { return nil }
            let toggle = t.toggle.flatMap(HomeQuickToggle.init(rawValue:))
            // A Small switches tile whose switch is missing or unknown (from a later Notchy) is dropped, not guessed.
            if kind == .toggles && size == .small && toggle == nil { return nil }
            let switches = t.switches.map { $0.prefix(64).compactMap(HomeQuickToggle.init(rawValue:)) }
            return HomeTile(kind, size, hidesWhenEmpty: t.hidesWhenEmpty, toggle: toggle, switches: switches)
        }
        let layout = HomeLayout(tiles: tiles)
        return layout.isEmpty ? nil : layout
    }
}

/// Reads and writes the saved layout (UserDefaults, like Notchy's other settings).
enum HomeLayoutStore {
    static let key = "homeLayout"

    static func load(from defaults: UserDefaults = AppDefaults.store) -> HomeLayout? {
        defaults.data(forKey: key).flatMap(HomeLayout.decode)
    }

    /// Saves `layout`, or forgets it (back to the standard layout) when nil or empty.
    static func save(_ layout: HomeLayout?, to defaults: UserDefaults = AppDefaults.store) {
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

/// One tile on the packed grid.
struct HomeGridItem: Identifiable, Equatable {
    /// The tile's identity (`HomeTile.identity`): stable while other tiles hide and show.
    var id: String { tile.identity }
    let tile: HomeTile
    let frame: CGRect
}

/// The 4-column grid Home's tiles are packed into.
///
/// **Packing (dense first fit, row-major).** Tiles are placed one at a time, in the layout's order. Each goes into
/// the first free spot that fits its whole block of cells, scanning rows top to bottom and, within a row, columns left
/// to right. "Dense" means a later Small or Medium tile fills a hole an earlier, bigger tile left (like iOS widgets),
/// so the grid has no gaps it could fill. One exception keeps rows tidy: the volume and brightness sliders only share
/// a row with each other (a 28 pt slider beside a taller tile would float in its row, and with the Ask AI tile hidden
/// volume would otherwise jump up beside the switches, leaving brightness alone below). The result depends only on
/// the sizes, which tiles are sliders, and their order, so the same layout always packs the same way; nothing is ever
/// placed outside the 4 columns, and no two tiles share a cell.
///
/// **Row heights.** A row is as tall as its tallest one-row tile (`HomeTile.minHeight`): 48 pt for cards and the
/// switches, less for a row of bare controls (28 for sliders, 35 for the apps), so rows of bare controls stay compact. Then each
/// two-row tile, top to bottom, grows its lower row if the two rows are shorter than it needs.
enum HomeGrid {
    static let columns = 4
    /// A card row's height: two lines of text and a button fit with room to spare.
    static let cellHeight: CGFloat = 48
    /// Between columns and between rows: the same, so the gutters are even (as on iOS widget grids).
    static let columnSpacing: CGFloat = 8
    static let rowSpacing: CGFloat = 8
    /// A card's padding: 10 + a 28 pt control + 10 is exactly one card row.
    static let cardPadding: CGFloat = 10
    /// Every control on a tile (pills, icon buttons, switch discs, sliders) is at least this tall and wide to click.
    static let controlHeight: CGFloat = 28
    /// A row of apps: 32 pt icons and the running dot under them.
    static let appRowHeight: CGFloat = 36

    static func spanHeight(rows: Int, rowHeight: CGFloat) -> CGFloat {
        CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) * rowSpacing
    }

    /// Packs tiles of `sizes`; `sliders` marks the ones that only share rows with each other (missing: none).
    static func pack(_ sizes: [HomeTileSize], sliders: [Bool] = [], columns: Int = columns) -> [HomeGridCell] {
        var taken: [[Bool]] = [] // [row][column]
        var sliderRow: [Bool?] = [] // per row: nil while empty, else whether it holds sliders
        var slider = false
        func free(_ c: Int, _ r: Int, _ w: Int, _ h: Int) -> Bool {
            for row in r..<(r + h) where row < taken.count {
                if let kind = sliderRow[row], kind != slider { return false }
                for col in c..<(c + w) where taken[row][col] { return false }
            }
            return true
        }
        var cells: [HomeGridCell] = []
        for (n, size) in sizes.enumerated() {
            slider = n < sliders.count && sliders[n]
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
            while taken.count < cell.row + h { taken.append(Array(repeating: false, count: columns)); sliderRow.append(nil) }
            for r in cell.row..<(cell.row + h) {
                sliderRow[r] = slider
                for c in cell.column..<(cell.column + w) { taken[r][c] = true }
            }
            cells.append(cell)
        }
        return cells
    }

    /// Rows the packed tiles take.
    static func rowCount(_ cells: [HomeGridCell]) -> Int { cells.map { $0.row + $0.rows }.max() ?? 0 }

    /// Each row's height for packed `cells` whose tiles need `minHeights` (see "Row heights" above).
    static func rowHeights(_ cells: [HomeGridCell], minHeights: [CGFloat]) -> [CGFloat] {
        var heights = Array(repeating: CGFloat(0), count: rowCount(cells))
        for (cell, need) in zip(cells, minHeights) where cell.rows == 1 { heights[cell.row] = max(heights[cell.row], need) }
        let spans = zip(cells, minHeights).filter { $0.0.rows > 1 }.sorted { ($0.0.row, $0.0.column) < ($1.0.row, $1.0.column) }
        for (cell, need) in spans {
            let rows = cell.row..<(cell.row + cell.rows)
            let have = rows.reduce(CGFloat(0)) { $0 + heights[$1] } + CGFloat(cell.rows - 1) * rowSpacing
            if have < need { heights[rows.upperBound - 1] += need - have }
        }
        return heights
    }

    /// The grid's height for rows of `heights` (0 for none).
    static func height(rows heights: [CGFloat]) -> CGFloat {
        heights.isEmpty ? 0 : heights.reduce(0, +) + CGFloat(heights.count - 1) * rowSpacing
    }

    static func columnWidth(_ width: CGFloat, columns: Int = columns) -> CGFloat {
        max(0, (width - CGFloat(columns - 1) * columnSpacing) / CGFloat(columns))
    }

    /// A cell's frame in a grid `width` wide with rows of `heights`, its top-left corner at the origin.
    static func frame(_ cell: HomeGridCell, width: CGFloat, rowHeights heights: [CGFloat]) -> CGRect {
        let col = columnWidth(width)
        let y = heights.prefix(cell.row).reduce(0, +) + CGFloat(cell.row) * rowSpacing
        let h = heights[cell.row..<(cell.row + cell.rows)].reduce(0, +) + CGFloat(cell.rows - 1) * rowSpacing
        return CGRect(x: CGFloat(cell.column) * (col + columnSpacing), y: y,
                      width: CGFloat(cell.columns) * col + CGFloat(cell.columns - 1) * columnSpacing, height: h)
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
    static func arrange(_ tiles: [HomeTile], width: CGFloat) -> (items: [HomeGridItem], height: CGFloat) {
        let cells = pack(tiles.map(\.size), sliders: tiles.map(\.isSlider))
        let heights = rowHeights(cells, minHeights: tiles.map(\.minHeight))
        return (zip(tiles, cells).map { HomeGridItem(tile: $0, frame: frame($1, width: width, rowHeights: heights)) }, height(rows: heights))
    }
}
