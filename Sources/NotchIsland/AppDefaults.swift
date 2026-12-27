import Foundation

/// Where Notchy keeps its settings. Use this, never `UserDefaults.standard` (a test fails on any other use).
///
/// The demo (`--demo`, `--snapshots`) gets a store of its own, emptied each time it starts, so it reads none of the
/// person's settings and nothing it changes reaches them. It once read the person's notch size, tabs and saved
/// shelf, and a click on a demo switch, a mute or a dropped file was written straight into their settings (where a
/// running Notchy picked it up).
enum AppDefaults {
    /// The demo's own settings, separate from the app's (`dev.notchisland.app`).
    static let demoSuite = "dev.notchisland.app.demo"

    static let store: UserDefaults = make(demo: isDemoMode)

    /// The person's settings, or (`demo`) an empty store that shares nothing with them.
    static func make(demo: Bool, suite: String = demoSuite) -> UserDefaults {
        guard demo else { return .standard }
        // A suite only fails for the app's own bundle ID or the global domain; `suite` is neither.
        let store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        return store
    }
}
