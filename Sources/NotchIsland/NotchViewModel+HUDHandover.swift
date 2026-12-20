import AppKit
import SwiftUI

/// Volume and brightness on a Mac with Apple's island: the change itself (not the slow island poll) moves Notchy out of
/// the way, and a short burst of measurements follows Apple's island until it's back (see `AppleHUDHandover`).
extension NotchViewModel {
    /// Quicker than `spring`, so Notchy and Apple's island move together, like one surface handing over.
    static let handoverSpring = Animation.spring(response: 0.24, dampingFraction: 0.9)

    /// A volume or brightness change, or its key. `predict`: make room for Apple's last HUD size right away (not for
    /// changes Notchy made itself, which Apple's island may not show).
    func appleHUDChanged(_ kind: HUDKind, predict: Bool) {
        // Only while Apple's island shows this HUD and some of Notchy is on screen beside it.
        guard hasDynamicIsland, !shows(kind == .volume ? .volumeHUD : .brightnessHUD), Efficiency.shared.isAwake,
              !isHiddenIdle, let measureIsland else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let current = islandTracker.sample(measureIsland())
        applyIsland(hudHandover.begin(kind, at: now, current: current, predict: predict), animation: Self.handoverSpring)
        scheduleHandover(after: AppleHUDHandover.fastInterval)
    }

    private func scheduleHandover(after seconds: TimeInterval) {
        handoverTimer?.invalidate()
        // A one-shot timer with little tolerance: the burst's pace changes as Apple's island moves or holds still.
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.handoverTick() }
        timer.tolerance = seconds * 0.1
        RunLoop.main.add(timer, forMode: .common)
        handoverTimer = timer
    }

    private func handoverTick() {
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
    /// still goes to macOS), only on Macs with Apple's island, and costs nothing between key presses.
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
            self?.appleHUDChanged(kind, predict: true)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined, handler: handle) {
            mediaKeyMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .systemDefined, handler: { handle($0); return $0 }) {
            mediaKeyMonitors.append(local)
        }
    }
}
