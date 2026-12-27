import Foundation

/// Who shows what when a Mac has Apple's Dynamic Island, in one place.
///
/// Apple's island owns what macOS itself shows there. Notchy's own live activities go into Apple's island as Live
/// Activities: Notchy holds its copy back while macOS has one (or while a request for it is in flight, so it doesn't
/// flash in both places), and shows it itself again if the request is rejected, dismissed, or takes too long. macOS
/// doesn't say whether an accepted Live Activity is really on screen, so that case can't be detected.
/// On Macs without Apple's island, Notchy owns everything.
enum IslandOwnership {
    /// Everything Notchy shows at the notch that can be shared with Apple's island. Every case is consulted by the real
    /// code paths (`NotchViewModel.activity`, `show`), so this table is the one source.
    enum Item: CaseIterable {
        case music              // Now Playing: artwork, title, equalizer
        case lyricLine          // the current lyric under Apple's island (Apple doesn't show lyrics)
        case volumeHUD
        case brightnessHUD
        case headphonesConnected // AirPods, Beats: Apple's island announces these
        case deviceConnected    // keyboards, mice, speakers, controllers, phones...: Apple's island doesn't
        case timer
        case agentsNeedYou
        case agentsRunning
        case aiWorking
        case timerDone          // pop-up with its own buttons
        case voice              // you're talking to the notch
        case notification       // other apps' notification previews, call banners included
        case battery            // the plug-in / unplug pop-up: Apple's island shows charging itself
        case batteryReminder    // low battery (20%, 10%): Apple's island doesn't warn, so it's Notchy's
        case sports
        case meetingSoon
        case otherPopUp         // answers ready, agent finished, agent needs you, updates, reminders
    }

    enum Owner: Equatable {
        /// Notchy shows it.
        case notchy
        /// Apple's island shows it on its own; Notchy hides its version.
        case apple
        /// Notchy put it into Apple's island as a Live Activity (showing, or being handed over right now); Notchy hides
        /// its own copy for now.
        case liveActivity
    }

    /// What Apple's island is showing for Notchy: `live` is the Live Activity macOS accepted, `pending` the one being
    /// requested or switched to right now (nil once it's accepted, rejected, dismissed, or has taken too long).
    struct Native: Equatable {
        var live: IslandStatus.Destination?
        var pending: IslandStatus.Destination?
        init(live: IslandStatus.Destination? = nil, pending: IslandStatus.Destination? = nil) {
            self.live = live
            self.pending = pending
        }
        func covers(_ destination: IslandStatus.Destination) -> Bool { live == destination || pending == destination }
    }

    /// The decision table. A missing, rejected or dismissed Live Activity always falls back to Notchy.
    static func owner(of item: Item, hasDynamicIsland: Bool, native: Native) -> Owner {
        guard hasDynamicIsland else { return .notchy }
        switch item {
        case .music, .volumeHUD, .brightnessHUD, .headphonesConnected, .battery:
            return .apple
        case .timer:
            return native.covers(.timer) ? .liveActivity : .notchy
        case .agentsNeedYou, .agentsRunning:
            return native.covers(.agents) ? .liveActivity : .notchy
        case .aiWorking:
            return native.covers(.claude) ? .liveActivity : .notchy
        case .lyricLine, .deviceConnected, .timerDone, .voice, .notification, .batteryReminder, .sports, .meetingSoon, .otherPopUp:
            return .notchy
        }
    }

    static func shows(_ item: Item, hasDynamicIsland: Bool, native: Native = Native()) -> Bool {
        owner(of: item, hasDynamicIsland: hasDynamicIsland, native: native) == .notchy
    }

    // Calls: macOS shows ringing and in-progress calls in Apple's island, but a notification's content doesn't reliably
    // tell a ringing call from a missed call or voicemail (ordinary banners), so every notification preview stays
    // Notchy's.

    /// Apple's island announces AirPods and Beats headphones. Other Bluetooth devices (keyboards, mice, trackpads,
    /// speakers, controllers, phones, computers, other headphones) don't get an announcement there, so their pop-up is
    /// Notchy's. Speakers always stay Notchy's: that Apple's island announces Beats speakers isn't confirmed.
    /// What the device is comes from its Bluetooth class (`audioRole`) and who made it from its maker ID, never from
    /// its name, so renaming a pair can't move the pop-up between Apple's island and Notchy. The name is only the
    /// fallback when both the class and the maker ID are unknown.
    static func item(for device: BluetoothService.Device) -> Item {
        if device.isAppleVendor == false { return .deviceConnected }
        switch device.audioRole {
        case .headphones?:
            return device.isAppleVendor == true ? .headphonesConnected : .deviceConnected
        case .speaker?, .other?:
            return .deviceConnected
        case nil:
            guard device.isAppleVendor == nil else { return .deviceConnected }
            return isRecognizedAppleHeadphoneName(device.name) ? .headphonesConnected : .deviceConnected
        }
    }

    /// The last-resort name check, for a device that gave neither a class nor a maker ID. Only names that are plainly
    /// AirPods or a Beats headphone line count; anything that could be a speaker, or that just contains "beats"
    /// ("Heartbeats Speaker"), stays Notchy's, so the pop-up is never lost.
    static func isRecognizedAppleHeadphoneName(_ name: String) -> Bool {
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let speakerWords = ["pill", "speaker", "boom", "soundbar", "homepod"]
        if words.contains(where: { word in speakerWords.contains { word.hasPrefix($0) } }) { return false }
        if words.contains(where: { $0.hasPrefix("airpods") || $0.hasPrefix("powerbeats") }) { return true }
        let lines = ["studio", "solo", "fit", "flex"]
        for (index, word) in words.enumerated() where word == "beats" {
            guard index + 1 < words.count else { continue }
            let next = words[index + 1]
            if next == "x" || lines.contains(where: { next.hasPrefix($0) }) { return true }
        }
        return false
    }

    static func item(for transient: Transient) -> Item {
        switch transient {
        case .hud(let kind): return kind == .volume ? .volumeHUD : .brightnessHUD
        case .device(let device): return item(for: device)
        case .notification: return .notification
        case .timerDone: return .timerDone
        case .battery: return .battery
        case .toast: return .otherPopUp
        }
    }

    /// Whether Notchy puts this pop-up on screen.
    static func admits(_ transient: Transient, hasDynamicIsland: Bool, native: Native) -> Bool {
        shows(item(for: transient), hasDynamicIsland: hasDynamicIsland, native: native)
    }
}
