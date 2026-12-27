import AppIntents
import Foundation
import SwiftUI

// MARK: - Home layouts from Shortcuts and Focus (App Intents)
//
// Two actions, both limited to picking one of the person's own saved layouts by id:
// - "Set Notchy Home layout" (`SetHomeLayoutIntent`), for Shortcuts and Shortcuts' Focus automations;
// - "Notchy Home layout" (`HomeLayoutFocusFilter`), a Focus filter: System Settings → Focus → a Focus → Add Filter.
//
// An id that isn't one of the saved layouts (a deleted layout, anything made up) is refused and changes nothing.
// Nothing here can add, change or delete a layout.
//
// Built with Command Line Tools only, so there's no Xcode to write the metadata the system reads to find these
// actions (Metadata.appintents). `scripts/appintents-metadata.sh` makes it at build time from this file and fails the
// build when the two disagree. Change a type name, title or parameter here and update `scripts/appintents_metadata.py`
// in the same change (the build tells you if you forget).

/// Where the actions act: the running Notchy's view model (set at launch). Before it exists (the system launched
/// Notchy just to run an action), they read and write the saved layouts, which the view model loads when it starts.
@MainActor enum HomeLayoutIntentTarget {
    static weak var viewModel: NotchViewModel?
    /// Where layouts are read and saved while there's no view model (tests swap in their own).
    static var defaults: UserDefaults = AppDefaults.store

    static var layouts: HomeLayoutSet {
        if let viewModel { return viewModel.homeLayouts }
        return isDemoMode ? .demoSample : HomeLayoutsStore.load(from: defaults)
    }

    /// Picks a layout (`focus`: for a Focus filter, remembering the layout from before). Throws for an unknown id.
    static func select(_ id: String, focus: Bool) throws {
        guard HomeLayoutSet.isValidID(id), layouts.layout(id: id) != nil else { throw HomeLayoutIntentError.unknownLayout }
        if let viewModel {
            _ = withAnimation(NotchViewModel.spring) {
                if focus { viewModel.applyFocusHomeLayout(id) } else { viewModel.selectHomeLayout(id) }
            }
            return
        }
        guard !isDemoMode else { return }
        var set = HomeLayoutsStore.load(from: defaults)
        if focus { set.applyFocus(id) } else { set.activate(id) }
        HomeLayoutsStore.save(set, to: defaults)
    }

    /// The Focus ended, or its filter has no layout: back to the layout from before.
    static func endFocus() {
        if let viewModel {
            withAnimation(NotchViewModel.spring) { _ = viewModel.applyFocusHomeLayout(nil) }
            return
        }
        guard !isDemoMode else { return }
        var set = HomeLayoutsStore.load(from: defaults)
        set.endFocus()
        HomeLayoutsStore.save(set, to: defaults)
    }

    static func entities() -> [HomeLayoutEntity] { layouts.layouts.map(HomeLayoutEntity.init) }
}

enum HomeLayoutIntentError: Error, CustomLocalizedStringResourceConvertible {
    case unknownLayout

    var localizedStringResource: LocalizedStringResource {
        "That Home layout isn't in Notchy anymore. Pick a layout again in this action."
    }
}

/// One saved layout, as Shortcuts and Focus show it.
struct HomeLayoutEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Home layout"
    static let defaultQuery = HomeLayoutQuery()

    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(_ layout: SavedHomeLayout) { self.init(id: layout.id, name: layout.name) }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

/// Lists the saved layouts for the pickers in Shortcuts and Focus, and finds them by id.
struct HomeLayoutQuery: EntityQuery {
    init() {}

    func entities(for identifiers: [String]) async throws -> [HomeLayoutEntity] {
        let all = await MainActor.run { HomeLayoutIntentTarget.entities() }
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func suggestedEntities() async throws -> [HomeLayoutEntity] {
        await MainActor.run { HomeLayoutIntentTarget.entities() }
    }
}

/// "Set Notchy Home layout": for Shortcuts, including a Focus automation (Shortcuts → Automation → Focus).
struct SetHomeLayoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Notchy Home layout"
    static let description: IntentDescription? = IntentDescription("Switches Notchy's Home to one of your saved layouts.")

    @Parameter(title: "Layout") var layout: HomeLayoutEntity

    init() {}

    @MainActor func perform() async throws -> some IntentResult {
        try HomeLayoutIntentTarget.select(layout.id, focus: false)
        return .result()
    }
}

/// "Notchy Home layout": a Focus filter. While the Focus is on, Home shows the layout picked here; when it ends, Home
/// goes back to the layout from before (unless you picked one yourself meanwhile).
struct HomeLayoutFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Notchy Home layout"
    static let description: IntentDescription? = IntentDescription("Shows one of your Home layouts while this Focus is on.")

    @Parameter(title: "Layout") var layout: HomeLayoutEntity?

    init() {}

    var displayRepresentation: DisplayRepresentation {
        if let layout { return DisplayRepresentation(title: "Home: \(layout.name)") }
        return DisplayRepresentation(title: "Home layout")
    }

    @MainActor func perform() async throws -> some IntentResult {
        if let layout { try HomeLayoutIntentTarget.select(layout.id, focus: true) } else { HomeLayoutIntentTarget.endFocus() }
        return .result()
    }
}

/// Every App Intents type, referenced once at launch so the release build's dead-code stripping keeps them (the system
/// finds them by name, never through Notchy's own code).
enum NotchyAppIntents {
    static let types: [Any.Type] = [HomeLayoutEntity.self, HomeLayoutQuery.self, SetHomeLayoutIntent.self,
                                    HomeLayoutFocusFilter.self]
}
