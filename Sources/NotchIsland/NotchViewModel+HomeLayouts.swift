import Foundation
import SwiftUI

// MARK: - Home layouts on the view model
//
// `homeLayouts` is the list of named layouts; `homeLayout` stays the one Home draws (the layout in use), so everything
// that draws Home is unchanged. Every change goes through `updateHomeLayouts`, which saves (never in tests or the demo)
// and keeps `homeLayout` in step.

extension NotchViewModel {
    /// The layouts to start with: the saved ones (an older single layout becomes "Everyday"), except in tests and the
    /// demo, which never read them.
    static func initialHomeLayouts(isolatedForTests: Bool, demo: Bool, defaults: UserDefaults = .standard) -> HomeLayoutSet {
        isolatedForTests || demo ? .single(nil) : HomeLayoutsStore.load(from: defaults)
    }

    /// Applies a change to the layouts. Saves it and updates Home when anything changed. Returns the change's result.
    @discardableResult func updateHomeLayouts<T>(_ change: (inout HomeLayoutSet) -> T) -> T {
        var next = homeLayouts
        let result = change(&next)
        guard next != homeLayouts else { return result }
        if Self.savesHomeLayout(isolatedForTests: isolatedForTests, demo: isDemoMode) { HomeLayoutsStore.save(next) }
        homeLayouts = next
        let active = next.active.layout
        if active != homeLayout { homeLayout = active }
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

    /// The demo's layouts: shown, never saved.
    func demoSetHomeLayouts(_ set: HomeLayoutSet) {
        if set != homeLayouts { homeLayouts = set }
        if set.active.layout != homeLayout { homeLayout = set.active.layout }
    }
}
