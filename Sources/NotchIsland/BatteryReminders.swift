import AppKit
import SwiftUI

/// Decides when to remind someone that the battery is getting low. Pure logic (no IOKit, no UI), so it's easy to test.
///
/// A reminder fires at 20% and again at 10%, while the Mac runs on battery. Each level fires once per discharge:
/// plugging in the charger starts a new one. If the level drops past both at once (the Mac was asleep), only the
/// more urgent reminder shows.
struct BatteryReminderState: Equatable {
    /// How urgent a reminder is. Orange = needs you, red = critical (see CLAUDE.md).
    enum Severity: Int, Equatable { case low = 20, critical = 10 }

    struct Reminder: Equatable {
        let severity: Severity
        /// The real level (it can be below the threshold if the Mac was asleep or Notchy was just opened).
        let level: Int
        let lowPowerModeOn: Bool

        /// One line for the pop-up (under 45 characters).
        var text: String {
            lowPowerModeOn ? "Battery at \(level)% · Low Power Mode is on" : "Battery at \(level)% · Turn on Low Power Mode"
        }
        var symbol: String { severity == .critical ? "battery.0percent" : "battery.25percent" }
        var tint: Color { severity == .critical ? .red : .orange }
        /// Clicking only does something when Low Power Mode isn't on yet.
        var offersLowPowerMode: Bool { !lowPowerModeOn }
    }

    private(set) var fired: Set<Severity> = []

    /// Feed every battery reading; returns a reminder when one is due.
    /// Opening Notchy below a level counts as crossing it, so the first reading can fire (once).
    mutating func update(level: Int, onAC: Bool, hasBattery: Bool, lowPowerModeOn: Bool) -> Reminder? {
        guard hasBattery else { return nil }
        if onAC { fired = []; return nil } // plugged in: the next discharge starts fresh
        let crossed: [Severity] = [.low, .critical].filter { level <= $0.rawValue }
        guard let urgent = crossed.last, !fired.contains(urgent) else { return nil }
        fired.formUnion(crossed)
        return Reminder(severity: urgent, level: level, lowPowerModeOn: lowPowerModeOn)
    }

    /// The settings toggle is hidden on Macs without a battery.
    static func isSettingVisible(hasBattery: Bool) -> Bool { hasBattery }
}

/// Turns on macOS Low Power Mode. macOS only lets administrators change it (`pmset`), so Notchy asks through
/// the standard macOS password prompt. The command is a fixed string: nothing typed by the user, read from a
/// file, or produced by an AI ever reaches it.
enum LowPowerMode {
    static let command = "/usr/bin/pmset -a lowpowermode 1"
    /// A constant script; never build this from variables.
    static let script = "do shell script \"\(command)\" with administrator privileges"
    /// System Settings → Battery.
    static let batterySettingsURL = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!

    /// The password prompt waits for the person, so it gets its own queue (the shared AppleScript queue
    /// drives Music and Spotify and must not be held up).
    private static let queue = DispatchQueue(label: "notchisland.lowpower", qos: .userInitiated)

    static var isOn: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    /// Calls `completion(true)` on the main thread if Low Power Mode was turned on, `false` if the person cancelled
    /// the password prompt or it failed.
    static func enable(completion: @escaping (Bool) -> Void) {
        queue.async {
            var error: NSDictionary?
            let ok = NSAppleScript(source: script)?.executeAndReturnError(&error) != nil && error == nil
            DispatchQueue.main.async { completion(ok) }
        }
    }

    static func openBatterySettings() { NSWorkspace.shared.open(batterySettingsURL) }
}
