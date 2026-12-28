import Combine
import AppKit
import SwiftUI

// MARK: - Settings → Home: the Home builder
//
// A true-size preview of the open island's Home (this Mac's real width, sample data only), a palette of tiles, and an
// inspector for the selected tile. Edits stay in a draft (`HomeBuilderDraft`) until Save. Each piece is its own small
// view: big view builders stall release builds (see CLAUDE.md, Gotchas).
//
// Costs nothing while Settings is closed: the draft is a plain value kept in `HomeBuilderStore` (nothing in it runs on
// its own), there are no timers, and the preview draws fixed sample data (no services, so nothing personal and nothing
// that ticks).

/// Holds Settings → Home's draft above the page, so unsaved edits survive switching Settings pages and closing the
/// Settings window (the window controller keeps one for as long as Notchy runs). Nothing in it runs on its own.
final class HomeBuilderStore: ObservableObject {
    @Published var draft: HomeBuilderDraft?
    /// The saved layout the draft edits (see `editedID(in:)`, HomeLayoutPicker.swift).
    @Published var editingLayoutID: String?
    /// The Home page is on screen (tests wait on it).
    private(set) var isShown = false
    func pageShown(_ shown: Bool) {
        isShown = shown
        if !shown { shelfWatch = nil }
    }

    /// Changes the draft, and publishes only when it really changed. Writing an unchanged draft still tells every
    /// view to redraw, and the page redrawing was what wrote it: Settings → Home froze the whole app in that loop.
    func updateDraft(_ change: (inout HomeBuilderDraft) -> Void) {
        guard var d = draft else { return }
        change(&d)
        if d != draft { draft = d }
    }

    /// Follows the app shelf while the page shows, so apps added on the island or in Settings → Connections reach the
    /// draft. One subscription for the page's whole visit, never one per redraw: a fresh subscription replays the
    /// current apps.
    private var shelfWatch: AnyCancellable?
    func watchShelf(_ apps: AnyPublisher<[String], Never>) {
        shelfWatch = apps.sink { [weak self] ids in
            guard let self, self.isShown else { return }
            self.updateDraft { $0.savedAppsChanged(ids) }
        }
    }

    /// Save: hands the draft to Home through `saveLayout` (`NotchViewModel.setHomeLayout`, which validates and saves it)
    /// and its apps to the app shelf through `saveApps` (`NotchViewModel.setHomeApps`, which returns the apps it kept),
    /// and the draft becomes what Home shows. Only what changed is written: an apps-only Save leaves the layout alone,
    /// and the other way round. `liveApps` is the shelf as it is right now: changes made there since the draft started
    /// (the island's + button, Settings → Connections) are merged in first, so Save never undoes them.
    func save(liveApps: [String], saveLayout: (HomeLayout?) -> Void, saveApps: ([String]) -> [String]) {
        guard var d = draft else { return }
        d.savedAppsChanged(liveApps)
        guard d.canSave else { draft = d; return }
        if d.layoutChanged { saveLayout(d.layoutToSave) }
        let accepted = d.appsToSave.map(saveApps)
        d.markSaved(acceptedApps: accepted)
        draft = d
    }
}

struct HomeBuilderPage: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var store: HomeBuilderStore
    /// `--demo` state `settings-home-editing`: start with a few sample edits and a tile selected (never saved).
    var demoEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Home",
                       subtitle: "Pick the tiles Home shows, their size and their order. Nothing changes on your notch until you click Save.")
            if vm.minimal.size.isMinimal { HomeBuilderSizeNote(size: vm.minimal.size) { [vm] in vm.setSize(.large) } }
            HomeLayoutBar(store: store)
            // Only plain values go in, so the view model's unrelated updates (music, timers…) don't re-pack the preview.
            // `now` changes only when a tile starts or stops having something to show (music starts, a timer ends).
            HomeBuilderEditor(store: store, gridWidth: vm.largeHomeGridWidth, scrollsAt: vm.largeHomeGridMaxHeight,
                              dynamicIsland: vm.hasDynamicIsland, now: vm.homeTilesNow,
                              liveApps: { [vm] in isDemoMode ? nil : vm.shelf.apps.map(\.id) },
                              saveApps: { [vm] ids in vm.setHomeApps(ids) }) { [vm, store] layout in
                // Saved into the layout being edited, which may not be the one in use (apps are shared by every layout).
                vm.setHomeLayout(layout, forLayout: store.editedID(in: vm.homeLayouts))
            }
                .equatable()
        }
        .onAppear(perform: start)
        .onDisappear { store.pageShown(false) }
        .onChange(of: vm.homeLayouts) { _, _ in
            let (tiles, island, weather) = (editedTiles, vm.hasDynamicIsland, vm.homeStandardHasWeather)
            store.updateDraft { $0.savedLayoutChanged(tiles, dynamicIsland: island, weather: weather) }
        }
        .onChange(of: vm.hasDynamicIsland) { _, new in
            let tiles = editedTiles
            store.updateDraft { $0.savedLayoutChanged(tiles, dynamicIsland: new) }
        }
        .onChange(of: vm.homeStandardHasWeather) { _, new in
            let tiles = editedTiles
            store.updateDraft { $0.savedLayoutChanged(tiles, weather: new) }
        }
    }

    /// The saved tiles of the layout being edited (nil: the standard tiles).
    private var editedTiles: HomeLayout? { vm.homeLayouts.layout(id: store.editedID(in: vm.homeLayouts))?.layout }

    /// Opens the kept draft (catching up with a layout saved since), or starts one from what Home shows now.
    private func start() {
        store.pageShown(true)
        if !isDemoMode { store.watchShelf(vm.shelf.$apps.map { $0.map(\.id) }.removeDuplicates().eraseToAnyPublisher()) }
        // The layout in use, unless unsaved changes keep the page on another. Then it stays on that one while it's open,
        // even if a Focus switches the one in use.
        store.pageOpened(in: vm.homeLayouts)
        if store.draft != nil {
            let (tiles, island, weather) = (editedTiles, vm.hasDynamicIsland, vm.homeStandardHasWeather)
            store.updateDraft { $0.savedLayoutChanged(tiles, dynamicIsland: island, weather: weather) }
            if !isDemoMode { // changed while the page was away
                let apps = vm.shelf.apps.map(\.id)
                store.updateDraft { $0.savedAppsChanged(apps) }
            }
            return
        }
        store.draft = demoEditing && isDemoMode
            ? .demoEditing(dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather)
            : HomeBuilderDraft(saved: editedTiles, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather,
                               apps: vm.homeBuilderApps)
    }

    /// The Settings window's width on this page: wide enough for the island at its real size beside the sidebar.
    static func windowWidth(gridWidth: CGFloat) -> CGFloat {
        let content = gridWidth + 2 * MinimalLayout.contentPadding(.large).horizontal
        return max(SettingsView.baseWidth, ceil(SettingsView.sidebarWidth + 1 + 2 * SettingsView.pagePadding + content))
    }

    /// Where the preview draws "Home scrolls below here" (from the grid's top), or nil when the whole layout shows.
    static func scrollLineY(arrangedHeight: CGFloat, maxHeight: CGFloat) -> CGFloat? {
        arrangedHeight > maxHeight + 0.5 ? maxHeight : nil
    }
}

/// The toolbar, preview, inspector and palette. Redrawn when the draft or one of its plain inputs changes, never for
/// the view model's other updates.
private struct HomeBuilderEditor: View, Equatable {
    @ObservedObject var store: HomeBuilderStore
    let gridWidth: CGFloat
    let scrollsAt: CGFloat
    let dynamicIsland: Bool
    /// Each tile's state on the notch right now, by kind and size (`NotchViewModel.homeTilesNow`).
    let now: HomeTilesNow
    /// The app shelf's apps right now (nil in the demo, whose draft shows sample apps).
    let liveApps: () -> [String]?
    let saveApps: ([String]) -> [String]
    let saveLayout: (HomeLayout?) -> Void
    @State private var confirmingReset = false

    static func == (a: Self, b: Self) -> Bool {
        a.store === b.store && a.gridWidth == b.gridWidth && a.scrollsAt == b.scrollsAt && a.dynamicIsland == b.dynamicIsland
            && a.now == b.now
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let binding = Binding($store.draft) {
                HomeBuilderToolbar(draft: binding, confirmingReset: $confirmingReset, save: save)
                HomeBuilderPreview(draft: binding, gridWidth: gridWidth, scrollsAt: scrollsAt, dynamicIsland: dynamicIsland, now: now)
                HomeBuilderInspector(draft: binding, now: now)
                HomeBuilderPalette(draft: binding)
            }
        }
        .confirmationDialog("Reset Home to the default tiles?", isPresented: $confirmingReset) {
            Button("Reset to default", role: .destructive) { withAnimation(NotchViewModel.spring) { store.draft?.resetToDefault() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Home goes back to the tiles it came with. Click Save to use them, or Revert to keep your own.")
        }
    }

    /// Hands the draft to Home (validated again there, and never saved in the demo); the island springs to it.
    private func save() {
        let live = liveApps() ?? store.draft?.savedApps ?? []
        withAnimation(NotchViewModel.spring) { store.save(liveApps: live, saveLayout: saveLayout, saveApps: saveApps) }
    }
}

extension HomeBuilderDraft {
    /// The `settings-home-editing` demo state: a few edits on the standard layout (a tile added, one resized) with the
    /// new to-dos tile selected. Sample data only, never saved.
    static func demoEditing(dynamicIsland: Bool, weather: Bool = true) -> HomeBuilderDraft {
        var d = HomeBuilderDraft(saved: nil, dynamicIsland: dynamicIsland, weather: weather, apps: demoApps)
        d.add(.todos, at: 3)
        d.resize(HomeTile(.nextEvent, .medium).identity, to: .small)
        d.resize(HomeTile(.todos, .small).identity, to: .medium)
        d.selection = HomeTile(.todos, .medium).identity
        return d
    }

    /// The demo's apps: the sample apps the demo's shelf shows, never an app looked up on this Mac.
    static let demoApps = SampleApps.shelf
}

/// At Medium and Small, Home keeps its compact look: say where tiles show.
private struct HomeBuilderSizeNote: View {
    let size: NotchSize
    let useLarge: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
            Text("Home shows tiles only on the Large notch. You're using \(size.title).")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Switch to Large", action: useLarge)
                .controlSize(.small)
                .help("Use the Large notch, where Home shows these tiles (you can change it back in Settings → Notch size)")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

// MARK: Toolbar: unsaved changes, Reset to Default, Revert, Save

private struct HomeBuilderToolbar: View {
    @Binding var draft: HomeBuilderDraft
    @Binding var confirmingReset: Bool
    let save: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            status
            Spacer(minLength: 8)
            Button("Reset to default…") { confirmingReset = true }
                .disabled(!draft.canReset)
                .help("Go back to the tiles Home came with")
            Button("Revert") { withAnimation(NotchViewModel.spring) { draft.revert() } }
                .disabled(!draft.hasChanges)
                .help("Throw away the changes you haven't saved")
            Button("Save", action: save)
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!draft.canSave)
                .help("Use this layout on Home")
        }
        .controlSize(.regular)
    }

    @ViewBuilder private var status: some View {
        if draft.layout.isEmpty {
            Label("Add at least one tile to save", systemImage: "exclamationmark.circle.fill")
                .font(.system(size: 12)).foregroundStyle(.orange)
        } else if draft.hasChanges {
            HStack(spacing: 6) {
                Circle().fill(Color.orange).frame(width: 7, height: 7)
                Text("Unsaved changes").font(.system(size: 12, weight: .medium)).foregroundStyle(.orange)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(draft.layout == draft.standard ? "Using the default tiles" : "Saved")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

// MARK: Preview: the island at its real size

private struct HomeBuilderPreview: View {
    @Binding var draft: HomeBuilderDraft
    let gridWidth: CGFloat
    /// The most of the grid Home shows before it scrolls (`largeHomeGridMaxHeight`).
    let scrollsAt: CGFloat
    let dynamicIsland: Bool
    /// Each tile's state on the notch right now, by kind and size: tiles with nothing to show are left out here, as on the notch.
    let now: HomeTilesNow
    @State private var targeted = false

    var body: some View {
        // Laid out like the notch right now: the same tiles, packed the same way (`HomeGrid.arrange`).
        let arranged = draft.previewArrangement(now, width: gridWidth)
        let hidden = draft.hiddenTiles(now)
        let gridHeight = draft.previewGridHeight(arrangedHeight: arranged.height)
        let scrollLine = HomeBuilderPage.scrollLineY(arrangedHeight: gridHeight, maxHeight: scrollsAt)
        let pad = MinimalLayout.contentPadding(.large)
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if arranged.items.isEmpty {
                    HomeBuilderEmptyGrid(allHidden: !draft.layout.isEmpty).frame(width: gridWidth, height: gridHeight)
                } else {
                    ForEach(arranged.items) { item in
                        HomeBuilderGridTile(draft: $draft, tile: item.tile, index: draft.index(of: item.id) ?? draft.layout.tiles.count,
                                            appCount: draft.apps.count)
                            .frame(width: item.frame.width, height: item.frame.height)
                            .offset(x: item.frame.minX, y: item.frame.minY)
                    }
                }
                if let scrollLine {
                    HomeBuilderScrollLine().frame(width: gridWidth).offset(y: scrollLine - HomeBuilderScrollLine.lineY)
                }
            }
            .frame(width: gridWidth, height: gridHeight, alignment: .topLeading)
            .padding(.horizontal, pad.horizontal)
            .padding(.top, pad.top + 6)
            .padding(.bottom, pad.bottom)
            .background(islandShape.fill(Color.black))
            .overlay(islandShape.strokeBorder(Color.white.opacity(targeted ? 0.5 : 0), lineWidth: 2))
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
            .onTapGesture { draft.selection = nil }
            .dropDestination(for: String.self) { items, _ in
                // Dropped on the island but not on a tile: at the end.
                guard let drag = items.first.flatMap(HomeBuilderDrag.init(text:)) else { return false }
                return withAnimation(NotchViewModel.spring) { draft.drop(drag, at: nil) }
            } isTargeted: { targeted = $0 }
            .animation(NotchViewModel.spring, value: draft.layout)
            .animation(NotchViewModel.spring, value: now)
            if !hidden.isEmpty { HomeBuilderHiddenTiles(draft: $draft, hidden: hidden) }
            Text("Sample data, drawn at real size and laid out the way your \(dynamicIsland ? "Dynamic Island" : "notch") shows Home right now.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Home preview")
    }

    private var islandShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 22, bottomTrailingRadius: 22, topTrailingRadius: 10,
                               style: .continuous)
    }
}

/// The tiles Home leaves out right now (nothing to show), each with why. Click one to select it: its options (like
/// "Hide when nothing is playing") are below.
private struct HomeBuilderHiddenTiles: View {
    @Binding var draft: HomeBuilderDraft
    let hidden: [(tile: HomeTile, reason: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(hidden.count == 1
                 ? "Hidden on your notch right now. It comes back by itself when it has something to show."
                 : "Hidden on your notch right now. Each comes back by itself when it has something to show.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HomeBuilderFlow(spacing: 6) {
                ForEach(hidden, id: \.tile.identity) { item in chip(item.tile, item.reason) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hidden on your notch right now")
    }

    private func chip(_ tile: HomeTile, _ reason: String) -> some View {
        let selected = draft.selection == tile.identity
        return Button { draft.selection = selected ? nil : tile.identity } label: {
            HStack(spacing: 6) {
                Image(systemName: tile.kind.symbol).font(.system(size: 10.5))
                Text(tile.toggle.map { "\(tile.kind.title): \($0.title)" } ?? tile.kind.title).font(.system(size: 11.5, weight: .semibold)).fixedSize()
                // A long reason wraps instead of being cut off when the chip is as wide as the page.
                Text(reason).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10).padding(.vertical, 4).frame(minHeight: 24)
            .background(chipShape.fill(Color.primary.opacity(0.06)))
            .overlay(chipShape.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.15),
                                            style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: selected ? [] : [3, 3])))
            .contentShape(chipShape)
        }
        .buttonStyle(.plain)
        .help("Select to change it, move it or remove it")
        .accessibilityLabel("\(tile.kind.title), hidden: \(reason)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    /// A capsule on one line (24 pt tall, 12 pt corners), a rounded box when the reason wraps.
    private var chipShape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }
}

/// Lays chips out in rows, wrapping to the next row when one doesn't fit.
private struct HomeBuilderFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let rows = self.rows(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + CGFloat(max(0, rows.count - 1)) * spacing
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.indices {
                let size = Self.size(subviews[i], maxWidth: bounds.width)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for i in subviews.indices {
            let size = Self.size(subviews[i], maxWidth: width)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (last.indices + [i], last.width + spacing + size.width, max(last.height, size.height))
            } else {
                rows.append(([i], size.width, size.height))
            }
        }
        return rows
    }

    /// A chip's size: its natural width, or the row's width (wrapping its text, so taller) when it's wider than that.
    private static func size(_ subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard maxWidth.isFinite, ideal.width > maxWidth else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }
}

/// "Home scrolls below here": a faint dashed line where Home's grid stops and starts to scroll, with its label.
private struct HomeBuilderScrollLine: View {
    /// The line's middle, from the view's top (the label sits on the line).
    static let lineY: CGFloat = 8

    var body: some View {
        ZStack(alignment: .trailing) {
            Line().stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .frame(height: 1)
            Text("Home scrolls below here")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.horizontal, 6)
                .background(Capsule().fill(Color.black))
                .padding(.trailing, 8)
        }
        .frame(height: 2 * Self.lineY)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Home scrolls below here")
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: rect.minX, y: rect.midY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

private struct HomeBuilderEmptyGrid: View {
    /// The layout has tiles, but none has anything to show right now (as on the notch: "Nothing on Home right now").
    var allHidden = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: allHidden ? "eye.slash" : "square.dashed").font(.system(size: 16))
            Text(allHidden ? "Nothing on Home right now: every tile is hidden" : "Drag tiles here, or click Add below").font(.system(size: 11.5))
        }
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }
}

/// One tile on the preview: click to select it, drag to move it, drop another tile on it to put that one here.
private struct HomeBuilderGridTile: View {
    @Binding var draft: HomeBuilderDraft
    let tile: HomeTile
    let index: Int
    let appCount: Int
    @State private var targeted = false

    var body: some View {
        let selected = draft.selection == tile.identity
        content
            .padding(tile.isBare ? 2 : 0)
            .overlay(outline(selected: selected))
            .contentShape(Rectangle())
            .onTapGesture { draft.selection = selected ? nil : tile.identity }
            .draggable(HomeBuilderDrag.tile(tile.identity).text) { dragPreview }
            .dropDestination(for: String.self) { items, _ in
                guard let drag = items.first.flatMap(HomeBuilderDrag.init(text:)) else { return false }
                return withAnimation(NotchViewModel.spring) { draft.drop(drag, at: index) }
            } isTargeted: { targeted = $0 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(tile.kind.title), \(tile.size.title)")
            .accessibilityHint("Select to change its size, move it or remove it")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { draft.selection = tile.identity }
            .accessibilityAction(named: "Move earlier") { withAnimation(NotchViewModel.spring) { draft.move(tile.identity, by: -1) } }
            .accessibilityAction(named: "Move later") { withAnimation(NotchViewModel.spring) { draft.move(tile.identity, by: 1) } }
            .accessibilityAction(named: "Remove") { withAnimation(NotchViewModel.spring) { draft.remove(tile.identity) } }
    }

    /// The switches row's switches can each be dragged out (and others dropped between them); every other tile is a
    /// picture.
    @ViewBuilder private var content: some View {
        if tile.isSwitchesRow {
            HomeBuilderRowTile(draft: $draft, tile: tile) { draft.selection = tile.identity }
                .overlay(alignment: .topTrailing) { rowHandle }
        } else {
            HomeSampleTile(tile: tile, appCount: appCount).allowsHitTesting(false)
        }
    }

    /// The switches row's chips drag single switches out, so the row as a whole moves by this handle (drawn over the
    /// corner, so the preview keeps the island's layout).
    private var rowHandle: some View {
        HomeBuilderRowHandle()
            .onTapGesture { draft.selection = tile.identity }
            .draggable(HomeBuilderDrag.tile(tile.identity).text) { dragPreview }
            .help("Drag to move the switches row")
    }

    private func outline(selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(selected ? Color.accentColor : Color.white.opacity(targeted ? 0.6 : 0.22),
                          lineWidth: selected || targeted ? 2 : 1)
    }

    private var dragPreview: some View {
        Label(tile.kind.title, systemImage: tile.kind.symbol)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(Color.black.opacity(0.85)))
            .foregroundStyle(.white)
    }
}

// MARK: Inspector: the selected tile's size, switch, "hide when empty", order and remove

private struct HomeBuilderInspector: View {
    @Binding var draft: HomeBuilderDraft
    let now: HomeTilesNow

    var body: some View {
        Group {
            if let tile = draft.selectedTile {
                HomeBuilderTileOptions(draft: $draft, tile: tile,
                                       hiddenBecause: draft.hiddenTiles(now).first { $0.tile.identity == tile.identity }?.reason)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "hand.tap").foregroundStyle(.secondary)
                    Text("Click a tile to change its size, move it or remove it. You can also drag tiles to reorder them.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

private struct HomeBuilderTileOptions: View {
    @Binding var draft: HomeBuilderDraft
    let tile: HomeTile
    /// Why the notch leaves this tile out right now, or nil when it shows.
    let hiddenBecause: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: tile.kind.symbol).frame(width: 18).foregroundStyle(.secondary)
                Text(tile.toggle.map { "\(tile.kind.title): \($0.title)" } ?? tile.kind.title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                orderButtons
            }
            HStack(spacing: 10) {
                Text("Size").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                HomeBuilderSizePicker(draft: $draft, tile: tile)
                Spacer(minLength: 0)
            }
            if tile.toggle != nil {
                HStack(spacing: 10) {
                    Text("Switch").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                    Picker("Switch", selection: Binding(get: { tile.toggle ?? .keepAwake },
                                                        set: { draft.setToggle(tile.identity, $0) })) {
                        ForEach(draft.toggleChoices(tile.identity)) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Spacer(minLength: 0)
                }
            }
            if tile.isSwitchesRow { HomeBuilderRowSwitches(draft: $draft) }
            if tile.kind == .apps { HomeBuilderAppsList(draft: $draft) }
            if let hiddenBecause {
                Label("Hidden on your notch right now. \(hiddenBecause).",
                      systemImage: "eye.slash")
                    .font(.system(size: 12)).foregroundStyle(.orange)
            }
            if let hint = tile.kind.emptyHint {
                Toggle(hint, isOn: Binding(get: { tile.hidesWhenEmpty },
                                           set: { on in withAnimation(NotchViewModel.spring) { draft.setHidesWhenEmpty(tile.identity, on) } }))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }
        }
    }

    private var orderButtons: some View {
        HStack(spacing: 6) {
            Button { withAnimation(NotchViewModel.spring) { draft.move(tile.identity, by: -1) } } label: {
                Label("Move earlier", systemImage: "arrow.up")
            }
            .disabled(!draft.canMove(tile.identity, by: -1))
            .help("Show this tile earlier on Home")
            Button { withAnimation(NotchViewModel.spring) { draft.move(tile.identity, by: 1) } } label: {
                Label("Move later", systemImage: "arrow.down")
            }
            .disabled(!draft.canMove(tile.identity, by: 1))
            .help("Show this tile later on Home")
            Button(role: .destructive) { withAnimation(NotchViewModel.spring) { draft.remove(tile.identity) } } label: {
                Label("Remove", systemImage: "trash")
            }
            .help("Take this tile off Home")
        }
        .labelStyle(.titleAndIcon)
        .controlSize(.small)
    }
}

/// The sizes a tile supports, and only those: each with its name and a small drawing of its cells, then one line on what
/// the picked size adds. A size that would clash with another tile (a second switches row) is shown but can't be picked.
private struct HomeBuilderSizePicker: View {
    @Binding var draft: HomeBuilderDraft
    let tile: HomeTile

    var body: some View {
        let choices = draft.sizeChoices(tile.identity)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                ForEach(choices, id: \.size) { choice in
                    let on = choice.size == tile.size
                    Button {
                        withAnimation(NotchViewModel.spring) { draft.resize(tile.identity, to: choice.size) }
                    } label: {
                        HStack(spacing: 6) {
                            HomeSizeGlyph(size: choice.size)
                            Text(choice.size.title).font(.system(size: 12, weight: on ? .semibold : .regular))
                        }
                        .padding(.horizontal, 10).frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? Color.accentColor : .clear))
                        .foregroundStyle(on ? Color.white : (choice.enabled ? Color.primary : Color.secondary.opacity(0.6)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!choice.enabled)
                    .help(tile.kind.sizeHint(choice.size))
                    .accessibilityLabel(choice.size.title)
                    .accessibilityHint(tile.kind.sizeHint(choice.size))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Size")
            Text(tile.kind.sizeHint(tile.size)).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

/// A size's cells, drawn small: Small one square, Medium two, Large four, Wide four in a row, Tall eight.
struct HomeSizeGlyph: View {
    let size: HomeTileSize

    var body: some View {
        VStack(spacing: 1) {
            ForEach(0..<size.rows, id: \.self) { _ in
                HStack(spacing: 1) {
                    ForEach(0..<size.columns, id: \.self) { _ in RoundedRectangle(cornerRadius: 1).frame(width: 4, height: 4) }
                }
            }
        }
        .frame(width: 19, height: 9)
        .accessibilityHidden(true)
    }
}

// MARK: Palette: every tile, with its sizes and an Add button

private struct HomeBuilderPalette: View {
    @Binding var draft: HomeBuilderDraft
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tiles").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("Click Add, or drag a tile onto Home. Drag a tile from Home back here to remove it.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 8)], spacing: 8) {
                ForEach(HomeBuilderDraft.paletteKinds, id: \.self) { kind in
                    HomeBuilderPaletteItem(draft: $draft, kind: kind)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.accentColor.opacity(targeted ? 0.8 : 0), lineWidth: 2))
        .dropDestination(for: String.self) { items, _ in
            switch items.first.flatMap(HomeBuilderDrag.init(text:)) {
            case .tile(let identity)? where draft.index(of: identity) != nil:
                withAnimation(NotchViewModel.spring) { draft.remove(identity) }
                return true
            case .rowSwitch(let toggle)? where draft.canRemoveSwitch(toggle):
                withAnimation(NotchViewModel.spring) { draft.removeSwitch(toggle) }
                return true
            default:
                return false
            }
        } isTargeted: { targeted = $0 }
    }
}

private struct HomeBuilderPaletteItem: View {
    @Binding var draft: HomeBuilderDraft
    let kind: HomeTileKind

    var body: some View {
        let canAdd = draft.canAdd(kind)
        HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 13))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: 12.5, weight: .semibold))
                Text(kind.sizes.map(\.title).joined(separator: " · "))
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if canAdd {
                Button("Add") { withAnimation(NotchViewModel.spring) { draft.add(kind) } }
                    .controlSize(.small)
                    .accessibilityLabel("Add \(kind.title)")
            } else {
                Text("On Home").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        .opacity(canAdd ? 1 : 0.6)
        .help(kind.builderHint)
        .draggable(HomeBuilderDrag.palette(kind).text) {
            Label(kind.title, systemImage: kind.symbol).font(.system(size: 12, weight: .semibold)).padding(8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(kind.builderHint)
    }
}

// MARK: The switches row on the preview: drag a switch out, drop one in

/// The switches row on the preview, each switch its own drag (out onto the grid: a Small tile of its own) and drop
/// target (a switch dropped on another takes its place in the row).
private struct HomeBuilderRowTile: View {
    @Binding var draft: HomeBuilderDraft
    let tile: HomeTile
    let select: () -> Void

    var body: some View {
        // Drawn exactly like the island's switches tile (the same grid and switches), each switch its own drag.
        let switches = tile.shownToggles
        HomeSwitchGrid(faces: SampleToggles.faces(tile), size: tile.size) { face, style in
            HomeBuilderRowChip(draft: $draft, face: face, style: style,
                               position: switches.firstIndex(of: face.toggle) ?? switches.count, select: select)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HomeBuilderRowChip: View {
    @Binding var draft: HomeBuilderDraft
    let face: HomeSwitchFace
    let style: HomeSwitchStyle
    let position: Int
    let select: () -> Void
    @State private var targeted = false

    private var toggle: HomeQuickToggle { face.toggle }

    var body: some View {
        HomeSwitchButton(face: face, style: style) {}
            .allowsHitTesting(false)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(targeted ? 0.6 : 0), lineWidth: 2))
            .contentShape(Rectangle())
            .onTapGesture(perform: select)
            .draggable(HomeBuilderDrag.rowSwitch(toggle).text) {
                Label(toggle.title, systemImage: SampleToggles.symbol(toggle))
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .foregroundStyle(.white)
            }
            .dropDestination(for: String.self) { items, _ in
                guard let drag = items.first.flatMap(HomeBuilderDrag.init(text:)) else { return false }
                return withAnimation(NotchViewModel.spring) { draft.dropInRow(drag, at: position) }
            } isTargeted: { targeted = $0 }
            .help(toggle.title)
    }
}

// MARK: Inspector: the switches row's switches

/// The switches the row holds, in order: move, remove, add. The same as dragging on the preview, without dragging.
private struct HomeBuilderRowSwitches: View {
    @Binding var draft: HomeBuilderDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Switches").font(.system(size: 12, weight: .semibold))
                Spacer()
                Menu {
                    ForEach(draft.switchesToAdd) { t in
                        // A switch with its own Small tile moves into the row (a switch is in one place).
                        Button(draft.hasOwnTile(t) ? "\(t.title) (from its own tile)" : t.title) {
                            withAnimation(NotchViewModel.spring) { draft.addSwitch(t) }
                        }
                    }
                } label: {
                    Label("Add switch", systemImage: "plus")
                }
                .fixedSize()
                .controlSize(.small)
                .disabled(draft.switchesToAdd.isEmpty)
                .help(draft.rowIsFull ? (draft.rowCapacityNote ?? "") : "Put another switch in the row")
            }
            ForEach(draft.rowSwitches) { t in
                HomeBuilderListRow(symbol: SampleToggles.symbol(t), title: t.title,
                                   canMoveUp: draft.canMoveSwitch(t, by: -1), canMoveDown: draft.canMoveSwitch(t, by: 1),
                                   canRemove: draft.canRemoveSwitch(t),
                                   removeHelp: draft.canRemoveSwitch(t) ? "Take \(t.title) out of the row"
                                       : "The row needs at least one switch. Remove the tile to take it off Home.") { action in
                    withAnimation(NotchViewModel.spring) {
                        switch action {
                        case .up: draft.moveSwitch(t, by: -1)
                        case .down: draft.moveSwitch(t, by: 1)
                        case .remove: draft.removeSwitch(t)
                        }
                    }
                }
            }
            if let note = draft.rowCapacityNote {
                Text(note).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("Drag a switch out of the row on Home to give it a tile of its own. Drop a switch tile on the row to put it back in.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Inspector: the apps tile's apps

/// The apps on the apps tile, in order: move, remove, add, or drag to reorder. Saved with the layout.
private struct HomeBuilderAppsList: View {
    @Binding var draft: HomeBuilderDraft
    @State private var info = AppInfoCache()
    /// How many picked apps didn't fit last time (the list holds `HomeAppList.maxApps`).
    @State private var skipped = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Apps").font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    AppShelf.pickApps(title: "Add apps to Home") { [binding = $draft, $skipped] ids in
                        withAnimation(NotchViewModel.spring) { $skipped.wrappedValue = binding.wrappedValue.addApps(ids) }
                    }
                } label: {
                    Label("Add apps…", systemImage: "plus")
                }
                .controlSize(.small)
                .disabled(draft.apps.count >= HomeAppList.maxApps)
                .help("Pick apps to show on the tile")
            }
            if draft.apps.isEmpty {
                Text("No apps yet. Click Add apps to pick some.").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            if skipped > 0 || draft.apps.count >= HomeAppList.maxApps {
                let what = skipped == 1 ? "1 app wasn't added. " : skipped > 1 ? "\(skipped) apps weren't added. " : ""
                Text("The tile holds up to \(HomeAppList.maxApps) apps. \(what)Remove some to make room.")
                    .font(.system(size: 11.5)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(draft.apps, id: \.self) { id in
                HomeBuilderAppRow(draft: $draft, id: id, app: info.app(id))
            }
            Text("Apps that don't fit on the tile go in its +N menu. The same apps show in Settings → Connections → App shelf.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct HomeBuilderAppRow: View {
    @Binding var draft: HomeBuilderDraft
    let id: String
    let app: AppShelf.ShelfApp?
    @State private var targeted = false

    var body: some View {
        let name = app?.name ?? id
        HomeBuilderListRow(icon: app?.icon, symbol: "app.dashed", title: name, subtitle: app == nil ? "Not installed" : nil,
                           canMoveUp: draft.canMoveApp(id, by: -1), canMoveDown: draft.canMoveApp(id, by: 1),
                           canRemove: true, removeHelp: "Take \(name) off the tile") { action in
            withAnimation(NotchViewModel.spring) {
                switch action {
                case .up: draft.moveApp(id, by: -1)
                case .down: draft.moveApp(id, by: 1)
                case .remove: draft.removeApp(id)
                }
            }
        }
        // Dropped here, the dragged app takes this row's place (outlined, as on the grid: a line above it said "before",
        // which isn't where a later row's app goes).
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2)
            .opacity(targeted ? 1 : 0))
        .draggable(HomeAppList.dragText(id)) { Label(name, systemImage: "app").padding(6) }
        .dropDestination(for: String.self) { items, _ in
            guard let moved = items.first.flatMap({ HomeAppList.dragged($0, in: draft.apps) }) else { return false }
            withAnimation(NotchViewModel.spring) { draft.moveApp(moved, onto: id) }
            return true
        } isTargeted: { targeted = $0 }
    }
}

/// Installed apps' names and icons by bundle identifier, looked up once each while the list is on screen.
private final class AppInfoCache {
    private var known: [String: AppShelf.ShelfApp?] = [:]
    func app(_ id: String) -> AppShelf.ShelfApp? {
        if let hit = known[id] { return hit }
        let found = AppShelf.makeApp(id)
        known[id] = found
        return found
    }
}

/// One row of the inspector's lists (switches, apps): icon, name, and Move Up, Move Down and Remove buttons.
private struct HomeBuilderListRow: View {
    enum Action { case up, down, remove }
    var icon: NSImage?
    let symbol: String
    let title: String
    var subtitle: String?
    let canMoveUp: Bool
    let canMoveDown: Bool
    let canRemove: Bool
    let removeHelp: String
    let act: (Action) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: symbol).foregroundStyle(.secondary) }
            }
            .frame(width: 18, height: 18)
            Text(title).font(.system(size: 12)).lineLimit(1)
            if let subtitle { Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            Button { act(.up) } label: { Image(systemName: "arrow.up") }
                .disabled(!canMoveUp).help("Move \(title) earlier").accessibilityLabel("Move \(title) earlier")
            Button { act(.down) } label: { Image(systemName: "arrow.down") }
                .disabled(!canMoveDown).help("Move \(title) later").accessibilityLabel("Move \(title) later")
            Button(role: .destructive) { act(.remove) } label: { Image(systemName: "minus.circle") }
                .disabled(!canRemove).help(removeHelp).accessibilityLabel("Remove \(title)")
        }
        .controlSize(.small)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Sample tiles (fixed sample data: the preview never shows anything personal)

/// A tile drawn with sample data by the same face the island uses, at the same size. Taps do nothing here.
struct HomeSampleTile: View {
    let tile: HomeTile
    /// How many apps the apps tile shows (as generic shapes).
    var appCount = 7

    var body: some View {
        content.environment(\.homeTileAction) { _ in }
    }

    @ViewBuilder private var content: some View {
        switch tile.kind {
        case .nowPlaying: NowPlayingFace(model: HomeSamples.music, size: tile.size)
        case .nextEvent: CalendarFace(model: HomeSamples.calendar(), size: tile.size)
        case .weather: WeatherFace(model: HomeSamples.weather, size: tile.size)
        case .timer: TimerFace(model: HomeSamples.timer, size: tile.size)
        case .todos: TodosFace(model: HomeSamples.todos, size: tile.size)
        case .agents: AgentsFace(model: HomeSamples.agents, size: tile.size)
        case .toggles: SampleToggles(tile: tile)
        case .volume: FillSlider(symbol: "speaker.wave.2.fill", value: 0.6, showsPercent: tile.size != .small, label: "Volume") { _ in }
            .frame(maxHeight: .infinity)
        case .brightness: FillSlider(symbol: "sun.max.fill", value: 0.75, showsPercent: tile.size != .small, label: "Brightness") { _ in }
            .frame(maxHeight: .infinity)
        case .apps: SampleAppShapes(rows: tile.size == .large ? 2 : 1, count: appCount)
        case .askAI: AskAIFace(model: AskAIModel(shortcut: .askAI, isListening: false), size: tile.size)
        case .battery: BatteryFace(model: HomeSamples.battery, size: tile.size)
        case .sports: SportsFace(games: HomeSamples.games, size: tile.size)
        }
    }
}

/// Fixed sample data for the preview: never anything personal, and nothing that ticks (the sample timer is paused).
enum HomeSamples {
    static let music = NowPlayingModel(hasTrack: true, title: "Midnight Drive", artist: "Neon Coast", artwork: DemoData.artwork(),
                                       isPlaying: false, duration: 221, position: { _ in 84 }, playerName: "Music")

    static func calendar(now: Date = Date()) -> CalendarModel {
        let start = now.addingTimeInterval(8 * 60)
        let review = CalendarService.EventInfo(id: "sample-1", title: "Design Review", start: start, end: start.addingTimeInterval(1800),
                                               isAllDay: false, color: .systemBlue, location: nil, meetingURL: URL(string: "https://zoom.us/j/1"))
        let sam = CalendarService.EventInfo(id: "sample-2", title: "1:1 with Sam", start: start.addingTimeInterval(5400),
                                            end: start.addingTimeInterval(7200), isAllDay: false, color: .systemOrange, location: nil, meetingURL: nil)
        return CalendarModel(authorized: true, denied: false, today: [review, sam], tomorrowFirst: nil, now: now)
    }

    static let weather = WeatherModel(
        now: .init(symbol: "cloud.sun.fill", temperature: "68°", condition: "Partly cloudy", highLow: "H 72° L 58°", place: "Cupertino", rainSoon: nil),
        hours: [("3 PM", "cloud.sun.fill", "69°", nil), ("4 PM", "cloud.fill", "68°", nil), ("5 PM", "cloud.rain.fill", "64°", 60),
                ("6 PM", "cloud.rain.fill", "62°", 70), ("7 PM", "cloud.fill", "61°", nil), ("8 PM", "moon.fill", "59°", nil)]
            .enumerated().map { i, h in
                WeatherGlance.Hour(time: Date(timeIntervalSinceReferenceDate: Double(i) * 3600), label: h.0, symbol: h.1,
                                   temperature: h.2, rain: h.3)
            },
        days: [("Tue", "70° / 57°"), ("Wed", "66° / 55°"), ("Thu", "71° / 58°")])

    static let timer = TimerModel(isActive: true, isRunning: false, phase: "Focus", round: "Round 2 of 4",
                                  remaining: { _ in 24 * 60 + 13 }, progress: { _ in 0.3 }, lastDuration: 25 * 60)

    static let todos = TodosModel(open: ["Send the invoice", "Book a haircut", "Water the plants"].map { TodoStore.Item(title: $0) })

    static let agents = AgentsModel(threads: [
        .init(id: "s1", title: "Fix the checkout bug", project: "web-app", needsYou: true, updated: Date(timeIntervalSinceNow: -60)),
        .init(id: "s2", title: "Write release notes", project: "docs", needsYou: false, updated: Date(timeIntervalSinceNow: -240)),
        .init(id: "s3", title: "Update the docs", project: "docs", needsYou: false, updated: Date(timeIntervalSinceNow: -540)),
    ])

    static let battery = BatteryModel(devices: [
        .init(name: "This Mac", symbol: "laptopcomputer", level: 82, charging: true, isThisMac: true, pluggedIn: true),
        .init(name: "AirPods", symbol: "headphones", level: 64, charging: false),
        .init(name: "Mouse", symbol: "computermouse", level: 40, charging: false),
        .init(name: "Keyboard", symbol: "keyboard", level: 15, charging: false),
    ])

    static let games: [SportsGame] = DemoData.sampleGames
}

/// The switches with sample states: Keep Awake on, the rest off.
private struct SampleToggles: View {
    let tile: HomeTile

    var body: some View {
        HomeSwitchGrid(faces: Self.faces(tile), size: tile.size) { face, style in
            HomeSwitchButton(face: face, style: style) {}
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The tile's switches with sample states.
    static func faces(_ tile: HomeTile) -> [HomeSwitchFace] { tile.shownToggles.map(face) }

    static func face(_ t: HomeQuickToggle) -> HomeSwitchFace { t.face(isOn: t == .keepAwake) }

    static func symbol(_ t: HomeQuickToggle) -> String { t.face(isOn: false).symbol }
}

/// The app row with generic app shapes (never the person's own apps).
private struct SampleAppShapes: View {
    var rows = 1
    /// How many apps the tile holds (shown as these shapes, in turn): the draft's own app list's count.
    var count = 7
    private static let symbols = ["safari.fill", "envelope.fill", "message.fill", "music.note", "note.text", "folder.fill", "calendar",
                                  "photo.fill", "map.fill", "book.fill", "gamecontroller.fill", "terminal.fill", "paintbrush.fill"]

    var body: some View {
        GeometryReader { geo in
            let perRow = max(1, Int((geo.size.width + 6) / AppShelfRow.slot))
            let shown = AppShelfRow.shownCount(apps: count, width: geo.size.width, rows: rows)
            // Each shape once per slot (an id per place, so repeats don't clash), then "+N" and the add button.
            let items = (0..<shown).map { "\($0):" + Self.symbols[$0 % Self.symbols.count] } + (shown < count ? ["+\(count - shown)"] : []) + ["plus"]
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(stride(from: 0, to: items.count, by: perRow)), id: \.self) { start in
                    HStack(spacing: 6) {
                        ForEach(items[start..<min(start + perRow, items.count)], id: \.self) { item in
                            let s = item.split(separator: ":").last.map(String.init) ?? item
                            Group {
                                if s.hasPrefix("+") && s.count > 1 { Text(s).font(.system(size: 11, weight: .semibold)) } else {
                                    Image(systemName: s).font(.system(size: s == "plus" ? 12 : 13, weight: s == "plus" ? .bold : .regular))
                                }
                            }
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(s == "plus" ? 0.1 : 0.12)))
                            .padding(.bottom, 5)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Demo snapshots of Settings (`--demo --snapshots`)

/// Renders a Settings page offscreen for `--demo --snapshots`: a window that's never shown, so it never covers the
/// screen, with the demo's sample data. Demo mode only.
enum SettingsSnapshot {
    private static var window: NSWindow?

    /// Builds the page offscreen (it settles before `write` is called).
    @MainActor static func prepare(vm: NotchViewModel, page: SettingsPage, homeDemoEditing: Bool) {
        guard isDemoMode else { return }
        let size = NSSize(width: SettingsView.width(for: page, vm: vm), height: SettingsView.height)
        let root = SettingsView(welcome: false, initialPage: page, homeDemoEditing: homeDemoEditing) {}.environmentObject(vm)
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = NSHostingView(rootView: root)
        w.contentView?.frame = NSRect(origin: .zero, size: size)
        w.contentView?.layoutSubtreeIfNeeded()
        window = w
    }

    /// Writes the prepared page to a PNG and lets the window go.
    @MainActor static func write(to path: String) {
        defer { window = nil }
        guard isDemoMode, let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

/// The switches row's drag handle: a small capsule on the row's top-right corner, inside a target big enough to grab
/// (it was only as big as the 18 × 14 pt capsule). The target reaches only `reach` past the row's edges, at most half
/// the gap between tiles, so it never covers the tile above or beside the row.
struct HomeBuilderRowHandle: View {
    static let iconSize = CGSize(width: 18, height: 14)
    static let hitSize = CGSize(width: HomeGrid.controlHeight, height: HomeGrid.controlHeight)
    /// How far the target (and the capsule, in its top-right corner) sticks out past the row's top and right edges.
    static let reach: CGFloat = 4

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white.opacity(0.6))
            .frame(width: Self.iconSize.width, height: Self.iconSize.height)
            .background(Capsule().fill(Color.black.opacity(0.8)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            .frame(width: Self.hitSize.width, height: Self.hitSize.height, alignment: .topTrailing)
            .contentShape(Rectangle())
            .offset(x: Self.reach, y: -Self.reach)
    }
}
