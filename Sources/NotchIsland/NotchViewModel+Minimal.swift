import SwiftUI

/// Settings and rules for the notch's size (Large, Medium, Small). The pure parts live in `MinimalNotch.swift`.
extension NotchViewModel {
    /// Whether a kind of live activity may show at the size that's on (always true at Large).
    func allowsActivity(_ kind: NotchActivityKind?) -> Bool {
        guard minimal.size.isMinimal else { return true }
        return minimal.allows(kind, hudReplacesSystem: usesHUDReplacement, largeTabs: Set(largeNotchTabs), hasDynamicIsland: hasDynamicIsland)
    }

    /// Switches size with the island spring. The tabs and services follow the new size's choices.
    func setSize(_ size: NotchSize) {
        guard size != minimal.size else { return }
        applyingSettingsChange {
            withAnimation(Self.spring) {
                minimal.size = size
                if !tabs.contains(tab) { tab = tabs.first ?? .home }
            }
        }
        saveMinimal()
        applyFeatureState()
        updateIsland()
    }

    func setMinimalActivity(_ kind: NotchActivityKind, on: Bool, for size: NotchSize) {
        applyingSettingsChange { minimal.set(kind, on: on, for: size, largeTabs: Set(largeNotchTabs)) }
        saveMinimal()
        if size == minimal.size { applyFeatureState() }
    }

    func setMinimalTab(_ tab: NotchTab, on: Bool, for size: NotchSize) {
        applyingSettingsChange {
            withAnimation(Self.spring) {
                minimal.setTab(tab, on: on, for: size, largeTabs: Set(largeNotchTabs))
                if size == minimal.size, !tabs.contains(self.tab) { self.tab = tabs.first ?? .home }
            }
        }
        saveMinimal()
        if size == minimal.size { applyFeatureState() }
    }

    func resetMinimal(_ size: NotchSize) {
        applyingSettingsChange {
            withAnimation(Self.spring) {
                minimal.reset(size)
                if size == minimal.size, !tabs.contains(tab) { tab = tabs.first ?? .home }
            }
        }
        saveMinimal()
        if size == minimal.size { applyFeatureState() }
    }

    /// Whether a kind of activity shows at a size, as Settings draws it: on only if it's chosen and its tab is on.
    func showsActivity(_ kind: NotchActivityKind, at size: NotchSize) -> Bool {
        guard size.isMinimal else { return true }
        guard minimal.activities(for: size).contains(kind) else { return false }
        if let tab = kind.requiredTab { return minimalTabs(for: size).contains(tab) }
        return true
    }

    func minimalTabs(for size: NotchSize) -> [NotchTab] { minimal.tabs(for: size, largeTabs: Set(largeNotchTabs), order: tabOrder) }

    func saveMinimal() {
        guard !isDemoMode else { return }
        minimal.save()
    }

    /// Demo screenshots: switch size without saving it.
    func demoSetSize(_ size: NotchSize) {
        minimal.size = size
        if !tabs.contains(tab) { tab = tabs.first ?? .home }
    }
}
