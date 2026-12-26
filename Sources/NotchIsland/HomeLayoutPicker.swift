import AppKit
import SwiftUI

// MARK: - Settings → Home: the layout picker, and Home's layout menu
//
// The picker sits above the Home builder: pick the layout to edit, put it in use, and add, duplicate, rename or delete
// layouts. The builder below edits the picked layout; Save saves into it. Nothing here runs on its own.

extension HomeBuilderStore {
    /// The layout the builder edits: the one picked, or the one in use when none is (or the picked one is gone).
    func editedID(in set: HomeLayoutSet) -> String { set.layout(id: editingLayoutID)?.id ?? set.activeID }

    /// Starts editing a layout: a fresh draft of its saved tiles, with the app shelf's apps as they are now (`apps`).
    func edit(_ id: String, in set: HomeLayoutSet, dynamicIsland: Bool, weather: Bool = true, apps: [String]) {
        editingLayoutID = id
        draft = HomeBuilderDraft(saved: set.layout(id: id)?.layout, dynamicIsland: dynamicIsland, weather: weather, apps: apps)
    }

    /// The page opens. A draft with unsaved changes stays on the layout it edits (so they're never lost); otherwise
    /// the page edits the layout Home uses now, so Home's Edit button never opens a different layout than the one on
    /// screen (one picked in the editor earlier, then switched away from on Home or by a Focus).
    func pageOpened(in set: HomeLayoutSet) {
        editingLayoutID = draft?.hasChanges == true ? editedID(in: set) : set.activeID
    }

    /// New Layout and Duplicate: the draft moves to the new layout `id`, whose saved tiles are the draft's own, so the
    /// editor keeps showing what it showed (unsaved app changes stay unsaved) and the layout it came from keeps its saved
    /// tiles.
    func carryDraft(to id: String, in set: HomeLayoutSet, dynamicIsland: Bool, weather: Bool = true, apps: [String]) {
        guard draft != nil else { return edit(id, in: set, dynamicIsland: dynamicIsland, weather: weather, apps: apps) }
        editingLayoutID = id
        let tiles = set.layout(id: id)?.layout
        updateDraft { $0.savedLayoutChanged(tiles, dynamicIsland: dynamicIsland, weather: weather) }
    }

    /// The tiles New Layout and Duplicate copy: the editor's, unsaved changes included (nil: the standard tiles, also
    /// when every tile was taken off).
    var tilesToCopy: HomeLayout? { draft?.layout.isEmpty == false ? draft?.layoutToSave : nil }

    /// New Layout: a layout named `name` holding the editor's tiles (unsaved changes included), then edits it. The
    /// layout it came from keeps its saved tiles. Nil when the list is full.
    @discardableResult func addLayout(named name: String, on vm: NotchViewModel) -> String? {
        let tiles = tilesToCopy
        guard let id = vm.updateHomeLayouts({ $0.add(name: name, layout: tiles) }) else { return nil }
        carryDraft(to: id, in: vm.homeLayouts, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather, apps: vm.homeBuilderApps)
        return id
    }

    /// Duplicate: a copy of the layout being edited ("Work copy", right after it) as the editor shows it, unsaved
    /// changes included like New Layout, then edits the copy. The original keeps its saved tiles. Nil when full.
    @discardableResult func duplicateEdited(on vm: NotchViewModel) -> String? {
        let source = editedID(in: vm.homeLayouts)
        let tiles = tilesToCopy
        guard let id = vm.updateHomeLayouts({ set -> String? in
            guard let id = set.duplicate(source) else { return nil }
            set.setTiles(tiles, for: id)
            return id
        }) else { return nil }
        carryDraft(to: id, in: vm.homeLayouts, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather, apps: vm.homeBuilderApps)
        return id
    }
}

/// What the picker's name sheet is for.
private enum HomeLayoutNaming: Identifiable {
    case new, rename(String)
    var id: String { if case .rename(let id) = self { "rename:\(id)" } else { "new" } }
}

struct HomeLayoutBar: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var store: HomeBuilderStore
    @State private var naming: HomeLayoutNaming?
    @State private var pendingSwitch: String?
    @State private var confirmingDelete = false

    private var all: HomeLayoutSet { vm.homeLayouts }
    private var editedID: String { store.editedID(in: all) }
    private var edited: SavedHomeLayout { all.layout(id: editedID) ?? all.active }
    private var hasUnsavedChanges: Bool { store.draft?.hasChanges ?? false }
    /// The app shelf's apps now (apps are shared by every layout).
    private var liveApps: [String] { vm.homeBuilderApps }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Layout", selection: Binding(get: { editedID }, set: requestEdit)) {
                    ForEach(all.layouts) { layout in
                        Text(layout.id == all.activeID ? "\(layout.name) (in use)" : layout.name).tag(layout.id)
                    }
                }
                .fixedSize()
                .help("The layout you're editing below")
                if edited.id == all.activeID {
                    Label("On Home now", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                } else {
                    Button("Use on Home") { withAnimation(NotchViewModel.spring) { _ = vm.selectHomeLayout(edited.id) } }
                        .help("Show this layout's saved tiles on Home now")
                }
                Spacer(minLength: 8)
                actions
            }
            Text("Switch layouts from the layout name next to Edit on Home, or let a Focus switch them: System Settings → Focus → pick a Focus → Add Filter → Notchy. The apps tile's apps are the same in every layout.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .sheet(item: $naming) { naming in
            HomeLayoutNameSheet(naming: naming, set: all, onDone: { name in finishNaming(naming, name) })
        }
        .confirmationDialog("Discard your changes to \u{201C}\(edited.name)\u{201D}?",
                            isPresented: Binding(get: { pendingSwitch != nil }, set: { if !$0 { pendingSwitch = nil } })) {
            Button("Discard Changes", role: .destructive) {
                if let id = pendingSwitch { store.edit(id, in: all, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather, apps: liveApps) }
                pendingSwitch = nil
            }
            Button("Cancel", role: .cancel) { pendingSwitch = nil }
        } message: {
            Text("You haven't saved them. Click Cancel, then Save, to keep them.")
        }
        .confirmationDialog("Delete \u{201C}\(edited.name)\u{201D}?", isPresented: $confirmingDelete) {
            Button("Delete Layout", role: .destructive, action: deleteEdited)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(edited.id == all.activeID
                 ? "Its tiles are deleted, and Home switches to \u{201C}\(firstOther?.name ?? HomeLayoutSet.firstName)\u{201D}. A Focus set to it stops switching Home."
                 : "Its tiles are deleted. A Focus set to it stops switching Home.")
        }
    }

    private var firstOther: SavedHomeLayout? { all.layouts.first { $0.id != edited.id } }

    private var actions: some View {
        Menu {
            Button("New Layout\u{2026}") { naming = .new }
                .disabled(!all.canAdd)
            Button("Duplicate") { store.duplicateEdited(on: vm) }
                .disabled(!all.canAdd)
            Button("Rename\u{2026}") { naming = .rename(edited.id) }
            Divider()
            Button("Delete\u{2026}", role: .destructive) { confirmingDelete = true }
                .disabled(!all.canDelete)
        } label: {
            Label("Layouts", systemImage: "ellipsis.circle")
        }
        .fixedSize()
        .help(all.canAdd ? "Add, duplicate, rename or delete layouts"
                         : "You have \(HomeLayoutSet.maxLayouts) layouts, the most Notchy keeps. Delete one to add another.")
    }

    /// Picks a layout to edit; with unsaved changes, asks first.
    private func requestEdit(_ id: String) {
        guard id != editedID else { return }
        if hasUnsavedChanges { pendingSwitch = id } else { store.edit(id, in: all, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather, apps: liveApps) }
    }

    private func deleteEdited() {
        let id = edited.id
        let next = firstOther?.id
        withAnimation(NotchViewModel.spring) { _ = vm.updateHomeLayouts { $0.delete(id) } }
        if let next { store.edit(next, in: vm.homeLayouts, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather, apps: liveApps) }
    }

    private func finishNaming(_ naming: HomeLayoutNaming, _ name: String?) {
        self.naming = nil
        guard let name else { return }
        switch naming {
        case .new:
            store.addLayout(named: name, on: vm)
        case .rename(let id):
            vm.updateHomeLayouts { $0.rename(id, to: name) }
        }
    }
}

/// Asks for a layout's name (new or renamed), with the reason it can't be used under the field.
private struct HomeLayoutNameSheet: View {
    let naming: HomeLayoutNaming
    let set: HomeLayoutSet
    let onDone: (String?) -> Void
    @State private var name = ""

    private var renamingID: String? { if case .rename(let id) = naming { id } else { nil } }
    private var problem: String? {
        guard let clean = HomeLayoutSet.cleanName(name) else { return "Type a name." }
        if let id = renamingID { return set.renameProblem(id, to: clean) }
        return set.isTaken(clean) ? "You already have a layout called \u{201C}\(clean)\u{201D}." : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(renamingID == nil ? "New layout" : "Rename layout").font(.headline)
            if renamingID == nil {
                Text("It starts with the tiles you see in the editor. You can change them after.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("Name, like Work or School", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if problem == nil { onDone(name) } }
                .onChange(of: name) { _, new in
                    if new.count > HomeLayoutSet.maxNameLength { name = String(new.prefix(HomeLayoutSet.maxNameLength)) }
                }
            Text(name.isEmpty ? " " : (problem ?? " "))
                .font(.system(size: 11)).foregroundStyle(.orange)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onDone(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(renamingID == nil ? "Create" : "Rename") { onDone(name) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear {
            if let id = renamingID { name = set.layout(id: id)?.name ?? "" }
            else { name = HomeLayoutSet.uniqueName("Layout \(set.layouts.count + 1)", among: set.layouts.map(\.name)) }
        }
    }
}

// MARK: Home's layout menu (the island)

/// On Home's Edit row, when there's more than one layout: the layout in use, and a menu to switch.
struct HomeLayoutMenu: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let set = vm.homeLayouts
        Menu {
            ForEach(set.layouts) { layout in
                Button {
                    withAnimation(NotchViewModel.spring) { _ = vm.selectHomeLayout(layout.id) }
                } label: {
                    if layout.id == set.activeID { Label(layout.name, systemImage: "checkmark") } else { Text(layout.name) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(set.active.name).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(0.08)))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Switch Home's layout")
        .accessibilityLabel("Home layout: \(set.active.name)")
    }
}
