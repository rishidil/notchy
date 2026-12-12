import Foundation

/// Who shows what when a Mac has Apple's Dynamic Island, in one place.
///
/// Apple's island owns what macOS itself shows there. Notchy's own live activities go into Apple's island as Live
/// Activities, and Notchy shows them itself only until macOS accepts one (or if it's rejected or dismissed), so
/// nothing is lost and nothing shows twice. On Macs without Apple's island, Notchy owns everything.
enum IslandOwnership {
    /// Everything Notchy could show at the notch, in the sense of "who is responsible for it".
    enum Item: CaseIterable {
        case music              // Now Playing: artwork, title, equalizer
        case lyricLine          // the current lyric under Apple's island (Apple doesn't show lyrics)
        case volumeHUD
        case brightnessHUD
        case deviceConnected    // AirPods and other Bluetooth connections
        case callNotification   // FaceTime, Phone
        case timer
        case agentsNeedYou
        case agentsRunning
        case aiWorking
        case timerDone          // pop-up with its own buttons
        case agentNeedsYouPopUp // one-shot alert with a sound; clicking it opens the request
        case voice              // you're talking to the notch
        case notification       // other apps' notification previews
        case battery
        case sports
        case meetingSoon
        case otherPopUp         // answers ready, agent finished, updates, reminders
    }

    enum Owner: Equatable {
        /// Notchy shows it.
        case notchy
        /// Apple's island shows it on its own; Notchy hides its version.
        case apple
        /// Notchy put it into Apple's island as a Live Activity and it's showing there; Notchy hides its own copy for now.
        case liveActivity
    }

    /// The decision table. `native` is what macOS is currently showing for Notchy (nil: nothing was accepted, or it was
    /// rejected or dismissed), so a missing Live Activity always falls back to Notchy.
    static func owner(of item: Item, hasDynamicIsland: Bool, native: IslandStatus.Destination?) -> Owner {
        guard hasDynamicIsland else { return .notchy }
        switch item {
        case .music, .volumeHUD, .brightnessHUD, .deviceConnected, .callNotification:
            return .apple
        case .timer:
            return native == .timer ? .liveActivity : .notchy
        case .agentsNeedYou, .agentsRunning:
            return native == .agents ? .liveActivity : .notchy
        case .aiWorking:
            return native == .claude ? .liveActivity : .notchy
        case .lyricLine, .timerDone, .agentNeedsYouPopUp, .voice, .notification, .battery, .sports, .meetingSoon, .otherPopUp:
            return .notchy
        }
    }

    static func shows(_ item: Item, hasDynamicIsland: Bool, native: IslandStatus.Destination?) -> Bool {
        owner(of: item, hasDynamicIsland: hasDynamicIsland, native: native) == .notchy
    }

    /// Calls belong to Apple's island. Their notification previews would show the same call twice.
    static let callBundleIDs: Set<String> = [
        "com.apple.FaceTime", "com.apple.mobilephone", "com.apple.TelephonyUtilities", "com.apple.InCallService",
    ]

    static func item(for notification: NotificationItem) -> Item {
        callBundleIDs.contains(notification.bundleID) ? .callNotification : .notification
    }

    /// The pop-up kinds that are Apple's to show. Everything else is Notchy's.
    static func item(for transient: Transient) -> Item {
        switch transient {
        case .hud(let kind): return kind == .volume ? .volumeHUD : .brightnessHUD
        case .device: return .deviceConnected
        case .notification(let n): return item(for: n)
        case .timerDone: return .timerDone
        case .battery: return .battery
        case .toast: return .otherPopUp
        }
    }
}
