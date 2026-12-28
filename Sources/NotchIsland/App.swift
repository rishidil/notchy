import AppKit

@main
enum NotchIslandMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // no Dock icon; a regular app only while Settings is open (AppFocus)
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchWindowController?
    private var islandSession: IslandActivitySession?
    private var pendingActivity: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = Efficiency.shared // start CPU self-monitoring and sleep/wake tracking
        controller = NotchWindowController()
        AppFocus.shared.openSettings = { [weak self] page in self?.controller?.viewModel.openSettings(page: page) }
        AppFocus.shared.start() // main menu, and handing activation back when Notchy has nothing on screen
        controller?.show()
        // Shortcuts and Focus filters switch Home's layout in this view model (see HomeLayoutIntents.swift).
        _ = NotchyAppIntents.types
        MainActor.assumeIsolated { HomeLayoutIntentTarget.viewModel = controller?.viewModel }
        if let pendingActivity {
            controller?.viewModel.handle(pendingActivity)
            self.pendingActivity = nil
        }
        #if NOTCHY_ACTIVITYKIT
        if #available(macOS 27.3, *), !isDemoMode, !DynamicIsland.isSimulated,
           Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool == true,
           let vm = controller?.viewModel {
            islandSession = NativeIsland.connect(to: vm)
        }
        #endif
        // `--demo --snapshots <folder>`: render the website's screenshots of the new screens, then quit.
        if isDemoMode, let i = CommandLine.arguments.firstIndex(of: "--snapshots"), i + 1 < CommandLine.arguments.count,
           let vm = controller?.viewModel {
            let dir = CommandLine.arguments[i + 1]
            // (demo state, file name). Order matters: timers and waiting agents would otherwise show up in later shots.
            var shots: [(String, String)] = [
                ("home", "warmup"), ("tab-home", "home"), ("claude", "claude"), ("action", "action"), ("brief", "brief"), ("brief-mail", "brief-mail"),
                ("ai-quick", "ai-quick"), ("drop-claude", "drop-claude"), ("drop", "drop"), ("tab-calendar", "calendar"),
                ("calendar-week", "calendar-week"), ("calendar-month", "calendar-month"),
                ("tab-weather", "weather"), ("tab-todo", "todo"), ("tab-agents", "agents"), ("tab-bluetooth", "bluetooth"),
                ("tab-system", "system"), ("tab-screenTime", "screentime"), ("tab-notifications", "notifications"),
                ("lyrics", "lyrics"), ("hud", "hud"), ("music", "music-live"), ("sports-live", "sports-live"), ("agents-live", "agents-live"),
                ("agents-compact", "agents-compact"),
                ("claude-live", "claude-live"), ("claude-done", "claude-done"), ("pomodoro", "timer"), ("approval", "approval"),
                ("question", "question"), ("approval-live", "approval-live"),
                ("agents-needs-you", "agents-needs-you"), ("approval-compact", "approval-compact"), ("voice", "voice"),
                ("tab-sports", "sports"), // last: it turns the Sports tab on, which adds an icon to every later header
            ]
            // The website's clips (`--transparent`) also need the closed notch and its pop-ups.
            if CommandLine.arguments.contains("--transparent") {
                shots.insert(("timer-live", "timer-live"), at: shots.firstIndex { $0.1 == "timer" }! + 1)
                shots += [("agent-done", "agent-done"), ("notification", "notification-pop"), ("device", "device-pop"),
                          ("brightness", "brightness"), ("battery-low", "battery-low"), ("battery-critical", "battery-critical")]
            }
            // Home from a custom layout (the demo sample, every tile size).
            shots.append(("home-custom", "home-custom"))
            // Settings → Home, the Home builder: as it opens, and with sample edits (rendered offscreen).
            shots += [("settings-home", "settings-home"), ("settings-home-editing", "settings-home-editing")]
            // Last, because it changes which tabs are on: Home with only the default tabs (they fit beside a Dynamic Island).
            shots.append(("home-default-tabs", "home-default-tabs"))
            // `--home-tiles`: only Home: every tile at every size (a page at a time), the standard and custom layouts, and
            // Settings → Home.
            if CommandLine.arguments.contains("--home-tiles") {
                let pages = HomeLayout.demoGallery(width: vm.largeHomeGridWidth).indices.map { ("home-gallery-\($0)", "home-gallery-\($0)") }
                shots = [("home", "warmup"), ("tab-home", "home")] + pages
                    + [("home-custom", "home-custom"), ("settings-home", "settings-home"), ("settings-home-editing", "settings-home-editing")]
                    + [("music-stream", "music-stream"), ("music-stream-large", "music-stream-large")] // a live stream: "Live", no times
            }
            // `--sizes`: only the Medium and Small notch (see `NotchSize`): closed activities and the open panel.
            if CommandLine.arguments.contains("--sizes") { shots = Self.sizeShots }
            // `--tab-styles` renders just the Tab buttons setting (Standard, then Large with six and with every tab).
            if CommandLine.arguments.contains("--tab-styles") {
                shots = [("home", "warmup"), ("tabs-standard", "tabs-standard"), ("tabs-large", "tabs-large"),
                         ("tabs-large-all", "tabs-large-all")]
            }
            // One shot at a time: each state starts only after the previous snapshot is written, and gets 1.8 s to settle.
            // (Fixed start times drifted when a big `--transparent` snapshot held the main thread, so a state and its
            // snapshot ran back to back and caught the previous screen.)
            func shoot(_ n: Int) {
                guard n < shots.count else { NSApp.terminate(nil); return }
                DemoData.showState(shots[n].0, on: vm)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
                    let path = "\(dir)/\(shots[n].1).png"
                    if shots[n].0.hasPrefix("settings-") { SettingsSnapshot.write(to: path) } else { self?.controller?.snapshot(to: path) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { shoot(n + 1) }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { shoot(0) }
        }
        // `--demo --show <state>[,<state>…]`: show demo states on the real screen, five seconds each, staying on the
        // last (for checking what offscreen snapshots can't capture, like Liquid Glass with `--glass`).
        // `--show-interval <seconds>` changes the five seconds (scripts/motion-check.sh steps faster).
        if isDemoMode, !rendersHidden, let i = CommandLine.arguments.firstIndex(of: "--show"), i + 1 < CommandLine.arguments.count,
           let vm = controller?.viewModel {
            let states = CommandLine.arguments[i + 1].split(separator: ",").map(String.init)
            let step = CommandLine.arguments.firstIndex(of: "--show-interval")
                .flatMap { $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil }
                .flatMap { $0.isFinite ? min(max($0, 0.5), 30) : nil } ?? 5 // "nan" and "inf" parse as numbers
            // From a timer, not the main queue, so each change runs in the same order as a click or touch: AppKit then
            // serves any main-queue work it queues before SwiftUI draws, exactly as it does for real input.
            for (n, state) in states.enumerated() {
                let timer = Timer(timeInterval: 3 + step * Double(n), repeats: false) { _ in DemoData.showState(state, on: vm) }
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        // First launch: let people choose what their notch shows.
        if !isDemoMode && !AppDefaults.store.bool(forKey: "hasCompletedOnboarding") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.controller?.viewModel.openSettings(welcome: true)
            }
        }
    }

    /// Demo states for `--sizes`, shown at Medium and Small (and Large for comparison).
    private static let sizeShots: [(String, String)] = {
        let closed = ["timer-live", "agents-live", "agents-compact", "approval-compact", "music", "claude-live", "voice", "notification",
                      "device", "hud", "battery-low", "sports-live", "agent-done", "claude-done", "ai-off"]
        let open = ["tab-home", "tab-timer", "tab-calendar", "tab-agents", "tab-claude", "tab-todo", "tab-notifications", "tab-sports", "brief"]
        var shots: [(String, String)] = [("home", "warmup")]
        for size in ["large", "medium", "small"] {
            shots.append(("size-\(size)-idle", "\(size)-idle"))
            for state in closed { shots.append(("size-\(size)-all-\(state)", "\(size)-\(state)")) }
            for state in open { shots.append(("size-\(size)-\(state)", "\(size)-\(state)")) }
        }
        return shots
    }()

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if controller == nil, IslandStatus.destination(for: url) != nil {
                pendingActivity = url
            } else {
                controller?.viewModel.handle(url)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let session = islandSession else { return .terminateNow }
        // A stalled system service must never hold up logout. Clean up any orphan on the next launch.
        let finish = { [weak self] in
            guard let self, self.islandSession != nil else { return }
            self.islandSession = nil
            sender.reply(toApplicationShouldTerminate: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { finish() }
        Task { @MainActor in
            await session.stop()
            finish()
        }
        return .terminateLater
    }
}
