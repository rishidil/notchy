import AppKit
import SwiftUI

/// Volume, brightness, the charger and headphones on a Mac with Apple's island: the change itself (not the slow island
/// poll) moves Notchy out of the way, and a short burst of measurements follows Apple's island until it's back (see `AppleHUDHandover`).
extension NotchViewModel {
    /// Quicker than `spring`, so Notchy and Apple's island move together, like one surface handing over. Apple's HUD
    /// pops in within a frame or two, so Notchy has to be out of the way about as fast.
    static let handoverSpring = Animation.spring(response: 0.18, dampingFraction: 0.92)

    /// A volume or brightness change (`key: false`: CoreAudio, DisplayServices), or its key (`key: true`, only with
    /// Accessibility). Lays out Apple's last HUD size in the same turn, before it's measured (see `AppleHUDHandover` for
    /// when a change event may), then the burst corrects it with real measurements.
    func appleHUDChanged(_ kind: AppleHUDHandover.Kind, key: Bool) {
        // Only while Apple's island shows this and some of Notchy is on screen beside it.
        guard hasDynamicIsland, !shows(kind.item), Efficiency.shared.isAwake,
              !isHiddenIdle, let measureIsland else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A loose cable flapping: don't measure for it, and let a running burst end (see `AppleHUDHandover.admits`).
        guard hudHandover.admits(kind, key: key, at: now) else { return }
        // A running burst is already measuring: don't add a measurement per key repeat.
        let current = hudHandover.isActive ? nil : islandTracker.sample(measureIsland())
        guard case .apply(let layout, let next)? = hudHandover.begin(kind, at: now, current: current, key: key) else { return }
        applyIsland(layout, animation: Self.handoverSpring)
        // Measure soon, but never later than a timer that's already due sooner.
        if let due = handoverTimer?.fireDate, due.timeIntervalSinceNow <= next { return }
        scheduleHandover(after: next)
    }

    /// A Bluetooth device just connected: if it may be one Apple's island announces (AirPods, Beats headphones), follow
    /// Apple's card the way a HUD is followed. Headphones whose maker isn't known yet (a first pairing, looked up a
    /// moment later) count too: a burst Apple's island doesn't grow for only measures, and moves nothing. Other devices
    /// are Notchy's own pop-up.
    func appleIslandAnnounces(_ device: BluetoothService.Device) {
        let maybeApple = device.audioRole == .headphones && device.isAppleVendor != false
        guard maybeApple || IslandOwnership.item(for: device) == .headphonesConnected else { return }
        appleHUDChanged(.headphones, key: false)
    }

    func scheduleHandover(after seconds: TimeInterval) {
        handoverTimer?.invalidate()
        // A one-shot timer with little tolerance: the burst's pace changes as Apple's island moves or holds still.
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.handoverTick() }
        timer.tolerance = seconds * 0.1
        RunLoop.main.add(timer, forMode: .common)
        handoverTimer = timer
    }

    func handoverTick() {
        handoverTimer = nil
        guard hasDynamicIsland, Efficiency.shared.isAwake, let measureIsland else {
            hudHandover.cancel()
            return
        }
        switch hudHandover.sample(islandTracker.sample(measureIsland()), at: ProcessInfo.processInfo.systemUptime) {
        case .apply(let measured, let next):
            applyIsland(measured, animation: Self.handoverSpring)
            scheduleHandover(after: next)
        case .finish(let measured):
            applyIsland(measured, animation: Self.handoverSpring)
        }
    }

    /// Volume and brightness keys, so Notchy moves the moment one is pressed: before the volume changes, and even at
    /// full volume or brightness, when nothing changes but Apple's island still shows the HUD. Listens only (the key
    /// still goes to macOS), only on Macs with Apple's island, and costs nothing between key presses. macOS only
    /// delivers these with Accessibility allowed (for hold-to-talk, say); Notchy never asks for it just for this.
    /// Without it, the volume and brightness change events above do the job a moment later.
    func updateMediaKeyMonitor() {
        let wanted = hasDynamicIsland && !isDemoMode
        guard wanted == mediaKeyMonitors.isEmpty else { return }
        guard wanted else {
            mediaKeyMonitors.forEach(NSEvent.removeMonitor)
            mediaKeyMonitors = []
            hudHandover.cancel()
            handoverTimer?.invalidate()
            handoverTimer = nil
            return
        }
        let handle: (NSEvent) -> Void = { [weak self] event in
            guard let kind = AppleHUDHandover.kind(subtype: event.subtype.rawValue, data1: event.data1) else { return }
            self?.appleHUDChanged(kind, key: true)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined, handler: handle) {
            mediaKeyMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .systemDefined, handler: { handle($0); return $0 }) {
            mediaKeyMonitors.append(local)
        }
    }

    /// Demo only (`--show …,apple-hud`): plays Apple's volume indicator through the real hand-over, with Apple's island
    /// read from a script instead of the screen: it grows for 0.25 s, holds for 1.2 s and shrinks back, as Apple's does.
    func demoAppleHUD(key: Bool = false) {
        guard isDemoMode, hasDynamicIsland else { return }
        demoScriptAppleIsland(widen: 150, lower: 46, hold: 1.2)
        appleHUDChanged(.volume, key: key)
    }

    /// Demo only: Apple's island, read from a script for three seconds (`scriptedAppleIsland`): it grows by `widen` ×
    /// `lower` points over 0.25 s, holds for `hold` seconds and shrinks back, the way Apple's own HUD, charging and Now
    /// Playing pills do. The whole curve goes to the motion log at once, on its own clock (60 readings a second, then an
    /// `apple end` line), so `scripts/motion-analyze.py` sees Apple's island move even while Notchy isn't measuring it.
    func demoScriptAppleIsland(widen: CGFloat, lower: CGFloat, hold: Double) {
        guard isDemoMode, hasDynamicIsland else { return }
        let real = demoRealReader
        let rest = islandTracker.sample(real?()) ?? DynamicIsland.Measurement(width: 200, bottom: notchSize.height)
        let curve = Self.scriptedAppleIsland(rest: rest, widen: widen, lower: lower, hold: hold)
        let start = ProcessInfo.processInfo.systemUptime
        if MotionLog.isOn {
            MotionLog.appleScripts += 1
            let now = Date(), script = MotionLog.appleScripts
            for frame in 0...Int((0.5 + hold) * 60) + 1 {
                let t = Double(frame) / 60
                MotionLog.apple(curve(t), at: now.addingTimeInterval(t), script: script)
            }
            MotionLog.appleEnd(at: now.addingTimeInterval(3), script: script)
        }
        demoReadIsland(from: { curve(ProcessInfo.processInfo.systemUptime - start) }, real: real, for: 3)
    }

    /// Apple's island `t` seconds into a scripted change: smoothly `widen` × `lower` points bigger over 0.25 s, held for
    /// `hold` seconds, then back to `rest` over 0.25 s. Its top edge doesn't move.
    static func scriptedAppleIsland(rest: DynamicIsland.Measurement, widen: CGFloat, lower: CGFloat,
                                    hold: Double) -> (Double) -> DynamicIsland.Measurement {
        { t in
            let f: CGFloat = t < 0.25 ? CGFloat(max(0, t) / 0.25) : (t < 0.25 + hold ? 1 : max(0, 1 - CGFloat((t - 0.25 - hold) / 0.25)))
            let e = f * f * (3 - 2 * f)
            return DynamicIsland.Measurement(width: (rest.width + widen * e).rounded(), bottom: (rest.bottom + lower * e).rounded(),
                                             top: rest.top)
        }
    }

    /// Demo only: the reader of Apple's island from the screen. A demo still running (its script still in place) isn't
    /// the real reading: this is the one it saved.
    var demoRealReader: (() -> DynamicIsland.Measurement?)? {
        measureIslandChanges == demoHUDInstalled ? demoHUDOriginal : measureIsland
    }

    /// Demo only (`apple-hud`, `space-switch`): reads Apple's island from `script` for `seconds`, then from `real` again,
    /// unless a layout change or a later demo has already put another reading in place (a later demo restores it in
    /// turn, keeping the same real reader).
    func demoReadIsland(from script: @escaping () -> DynamicIsland.Measurement?,
                        real: (() -> DynamicIsland.Measurement?)?, for seconds: Double) {
        measureIsland = script
        let installed = measureIslandChanges
        demoHUDOriginal = real
        demoHUDInstalled = installed
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.measureIslandChanges == installed else { return }
            self.demoHUDOriginal = nil
            self.measureIsland = real
        }
    }
}
