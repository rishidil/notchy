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

/// The reminder state plus a guard against a flapping charger. Plugging in starts a new discharge (so the same level can
/// fire again), which is right for a real charge but not for a cable that keeps dropping out at 19%.
struct BatteryReminderPolicy {
    /// The same reminder level stays quiet for this long, even across plug and unplug.
    static let cooldown: TimeInterval = 30 * 60
    private(set) var state = BatteryReminderState()
    private var gate = RepeatGate(cooldown: BatteryReminderPolicy.cooldown)

    /// A reminder that is due and not in its quiet period. This only decides: the quiet period starts when the
    /// pop-up is really on screen (`displayed(_:)`), so a reminder that was held and then thrown away (plugged in
    /// meanwhile) doesn't silence the next real one.
    mutating func update(level: Int, onAC: Bool, hasBattery: Bool, lowPowerModeOn: Bool,
                         now: Date = Date()) -> BatteryReminderState.Reminder? {
        guard let reminder = state.update(level: level, onAC: onAC, hasBattery: hasBattery, lowPowerModeOn: lowPowerModeOn) else { return nil }
        return gate.isQuiet(Self.key(reminder), now: now) ? nil : reminder
    }

    /// The reminder is on screen: the same level stays quiet for `cooldown` now.
    mutating func displayed(_ reminder: BatteryReminderState.Reminder, now: Date = Date()) {
        gate.record(Self.key(reminder), now: now)
    }

    private static func key(_ r: BatteryReminderState.Reminder) -> String { "battery.\(r.severity.rawValue)" }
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

    /// The password prompt waits for the person, so it runs in its own `osascript` process (with the constant script as
    /// an argument, no shell) on its own queue: Music and Spotify's AppleScript queue is never held up, and
    /// NSAppleScript is never run on two threads at once.
    private static let queue = DispatchQueue(label: "notchisland.lowpower", qos: .userInitiated)

    static var isOn: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    /// Calls `completion(true)` on the main thread if Low Power Mode was turned on, `false` if the person cancelled
    /// the password prompt or it failed.
    static func enable(completion: @escaping (Bool) -> Void) {
        queue.async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-e", script]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            var ok = false
            do {
                try task.run()
                task.waitUntilExit()
                ok = task.terminationStatus == 0 // non-zero when the prompt is cancelled or pmset fails
            } catch {}
            DispatchQueue.main.async { completion(ok) }
        }
    }

    static func openBatterySettings() { NSWorkspace.shared.open(batterySettingsURL) }
}
