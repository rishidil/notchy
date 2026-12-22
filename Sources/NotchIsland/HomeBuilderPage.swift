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
    /// The Home page is on screen (tests wait on it).
    private(set) var isShown = false
    func pageShown(_ shown: Bool) { isShown = shown }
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
            if vm.minimal.size.isMinimal { HomeBuilderSizeNote(size: vm.minimal.size) }
            // Only plain values go in, so the view model's unrelated updates (music, timers…) don't re-pack the preview.
            HomeBuilderEditor(store: store, gridWidth: vm.largeHomeGridWidth, scrollsAt: vm.largeHomeGridMaxHeight,
                              dynamicIsland: vm.hasDynamicIsland) { [vm] layout in vm.setHomeLayout(layout) }
                .equatable()
        }
        .onAppear(perform: start)
        .onDisappear { store.pageShown(false) }
        .onChange(of: vm.homeLayout) { _, new in store.draft?.savedLayoutChanged(new, dynamicIsland: vm.hasDynamicIsland) }
        .onChange(of: vm.hasDynamicIsland) { _, new in store.draft?.savedLayoutChanged(vm.homeLayout, dynamicIsland: new) }
    }

    /// Opens the kept draft (catching up with a layout saved since), or starts one from what Home shows now.
    private func start() {
        store.pageShown(true)
        if store.draft != nil {
            store.draft?.savedLayoutChanged(vm.homeLayout, dynamicIsland: vm.hasDynamicIsland)
            return
        }
        store.draft = demoEditing && isDemoMode
            ? .demoEditing(dynamicIsland: vm.hasDynamicIsland)
            : HomeBuilderDraft(saved: vm.homeLayout, dynamicIsland: vm.hasDynamicIsland)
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
    let saveLayout: (HomeLayout?) -> Void
    @State private var confirmingReset = false

    static func == (a: Self, b: Self) -> Bool {
        a.store === b.store && a.gridWidth == b.gridWidth && a.scrollsAt == b.scrollsAt && a.dynamicIsland == b.dynamicIsland
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let binding = Binding($store.draft) {
                HomeBuilderToolbar(draft: binding, confirmingReset: $confirmingReset, save: save)
                HomeBuilderPreview(draft: binding, gridWidth: gridWidth, scrollsAt: scrollsAt, dynamicIsland: dynamicIsland)
                HomeBuilderInspector(draft: binding)
                HomeBuilderPalette(draft: binding)
            }
        }
        .confirmationDialog("Reset Home to the default tiles?", isPresented: $confirmingReset) {
            Button("Reset to Default", role: .destructive) { withAnimation(NotchViewModel.spring) { store.draft?.resetToDefault() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Home goes back to the tiles it came with. Click Save to use them, or Revert to keep your own.")
        }
    }

    /// Hands the draft to Home (validated again there, and never saved in the demo); the island springs to it.
    private func save() {
        guard var d = store.draft, d.canSave else { return }
        withAnimation(NotchViewModel.spring) { saveLayout(d.layoutToSave) }
        d.markSaved()
        store.draft = d
    }
}

extension HomeBuilderDraft {
    /// The `settings-home-editing` demo state: a few edits on the standard layout (a tile added, one resized) with the
    /// new to-dos tile selected. Sample data only, never saved.
    static func demoEditing(dynamicIsland: Bool) -> HomeBuilderDraft {
        var d = HomeBuilderDraft(saved: nil, dynamicIsland: dynamicIsland)
        d.add(.todos, at: 3)
        d.resize(HomeTile(.nextEvent, .medium).identity, to: .small)
        d.resize(HomeTile(.todos, .small).identity, to: .medium)
        d.selection = HomeTile(.todos, .medium).identity
        return d
    }
}

/// At Medium and Small, Home keeps its compact look: say where tiles show.
private struct HomeBuilderSizeNote: View {
    let size: NotchSize

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
            Text("Home shows tiles at the Large size. You're using the \(size.title) notch: change it in Settings → Notch size.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Go to Notch size") { NotificationCenter.default.post(name: .showSettingsPage, object: SettingsPage.size) }
                .controlSize(.small)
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
            Button("Reset to Default…") { confirmingReset = true }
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
    @State private var targeted = false

    var body: some View {
        let arranged = HomeGrid.arrange(draft.layout.tiles, width: gridWidth)
        let scrollLine = HomeBuilderPage.scrollLineY(arrangedHeight: arranged.height, maxHeight: scrollsAt)
        let pad = MinimalLayout.contentPadding(.large)
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if arranged.items.isEmpty {
                    HomeBuilderEmptyGrid().frame(width: gridWidth, height: HomeGrid.cellHeight * 2)
                } else {
                    ForEach(Array(arranged.items.enumerated()), id: \.element.id) { index, item in
                        HomeBuilderGridTile(draft: $draft, tile: item.tile, index: index)
                            .frame(width: item.frame.width, height: item.frame.height)
                            .offset(x: item.frame.minX, y: item.frame.minY)
                    }
                }
                if let scrollLine {
                    HomeBuilderScrollLine().frame(width: gridWidth).offset(y: scrollLine - HomeBuilderScrollLine.lineY)
                }
            }
            .frame(width: gridWidth, height: arranged.items.isEmpty ? HomeGrid.cellHeight * 2 : arranged.height, alignment: .topLeading)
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
            Text("Sample data, drawn at real size for this Mac's \(dynamicIsland ? "Dynamic Island" : "notch"). Tiles with nothing to show hide on your notch.")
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
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "square.dashed").font(.system(size: 16))
            Text("Drag tiles here, or click Add below").font(.system(size: 11.5))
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
    @State private var targeted = false

    var body: some View {
        let selected = draft.selection == tile.identity
        HomeSampleTile(tile: tile)
            .allowsHitTesting(false)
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

    var body: some View {
        Group {
            if let tile = draft.selectedTile {
                HomeBuilderTileOptions(draft: $draft, tile: tile)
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
                Label("Move Earlier", systemImage: "arrow.up")
            }
            .disabled(!draft.canMove(tile.identity, by: -1))
            .help("Show this tile earlier on Home")
            Button { withAnimation(NotchViewModel.spring) { draft.move(tile.identity, by: 1) } } label: {
                Label("Move Later", systemImage: "arrow.down")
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
            guard case .tile(let identity)? = items.first.flatMap(HomeBuilderDrag.init(text:)),
                  draft.index(of: identity) != nil else { return false }
            withAnimation(NotchViewModel.spring) { draft.remove(identity) }
            return true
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

// MARK: - Sample tiles (fixed sample data: the preview never shows anything personal)

/// A tile drawn with sample data by the same face the island uses, at the same size. Taps do nothing here.
struct HomeSampleTile: View {
    let tile: HomeTile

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
        case .apps: SampleApps(rows: tile.size == .large ? 2 : 1)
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
            .map { WeatherGlance.Hour(label: $0.0, symbol: $0.1, temperature: $0.2, rain: $0.3) },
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
        HomeSwitchGrid(faces: tile.shownToggles.map { $0.face(isOn: $0 == .keepAwake) }, size: tile.size) { face, style in
            HomeSwitchButton(face: face, style: style) {}
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The app row with generic app shapes (never the person's own apps).
private struct SampleApps: View {
    var rows = 1
    private static let symbols = ["safari.fill", "envelope.fill", "message.fill", "music.note", "note.text", "folder.fill", "calendar",
                                  "photo.fill", "map.fill", "book.fill", "gamecontroller.fill", "terminal.fill", "paintbrush.fill"]

    var body: some View {
        GeometryReader { geo in
            let perRow = max(1, Int((geo.size.width + 6) / AppShelfRow.slot))
            let shown = AppShelfRow.shownCount(apps: Self.symbols.count, width: geo.size.width, rows: rows)
            let items = Array(Self.symbols.prefix(shown)) + (shown < Self.symbols.count ? ["+\(Self.symbols.count - shown)"] : []) + ["plus"]
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(stride(from: 0, to: items.count, by: perRow)), id: \.self) { start in
                    HStack(spacing: 6) {
                        ForEach(items[start..<min(start + perRow, items.count)], id: \.self) { s in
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
