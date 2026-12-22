import Foundation
import SwiftUI

// MARK: - Home layouts on the view model
//
// `homeLayouts` is the list of named layouts; `homeLayout` stays the one Home draws (the layout in use), so everything
// that draws Home is unchanged. Every change (the Home builder's Save, switching from Settings, Home, Shortcuts or a
// Focus) goes through `updateHomeLayouts`, which saves to `homeLayoutDefaults` (nothing in tests or the demo), keeps
// `homeLayout` in step and starts or stops what the tiles in use need.

extension NotchViewModel {
    /// Applies a change to the layouts. Saves it and updates Home when anything changed. Returns the change's result.
    /// When the layout in use changes, starts what its tiles need (weather, agents, sports) and stops what no tile or
    /// tab needs any more, wherever the switch came from.
    @discardableResult func updateHomeLayouts<T>(_ change: (inout HomeLayoutSet) -> T) -> T {
        var next = homeLayouts
        let result = change(&next)
        guard next != homeLayouts else { return result }
        if let defaults = homeLayoutDefaults { HomeLayoutsStore.save(next, to: defaults) }
        homeLayouts = next
        let active = next.active.layout
        if active != homeLayout {
            homeLayout = active
            if !isolatedForTests { applyFeatureState() }
        }
        return result
    }

    /// Saves tiles into one layout (nil or empty: the standard tiles). Home changes only if it's the layout in use.
    func setHomeLayout(_ layout: HomeLayout?, forLayout id: String) {
        updateHomeLayouts { $0.setTiles(layout, for: id) }
    }

    /// The person picks the layout Home shows (Settings, Home's Edit row, Shortcuts). False for an unknown id.
    @discardableResult func selectHomeLayout(_ id: String) -> Bool {
        updateHomeLayouts { $0.activate(id) }
    }

    /// A Focus filter turned on with a layout (`id`), or ended / has no layout (nil: back to the layout from before).
    /// False for an unknown id (nothing changes).
    @discardableResult func applyFocusHomeLayout(_ id: String?) -> Bool {
        guard let id else {
            updateHomeLayouts { $0.endFocus() }
            return true
        }
        return updateHomeLayouts { $0.applyFocus(id) }
    }

    /// The apps tile's apps for Settings → Home's draft: the app shelf's (one list, shared by every layout), or the
    /// demo's sample apps.
    var homeBuilderApps: [String] { isDemoMode ? HomeBuilderDraft.demoApps : shelf.apps.map(\.id) }

    /// The demo's layouts: shown, never saved.
    func demoSetHomeLayouts(_ set: HomeLayoutSet) {
        if set != homeLayouts { homeLayouts = set }
        if set.active.layout != homeLayout { homeLayout = set.active.layout }
    }
}
