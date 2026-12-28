import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

// Regression safety net: property-style checks that sweep every demo state, tab, size, look and screen, and every
// step of the island's spring, instead of single examples. Each suite names the class of bug it keeps from coming back.
// See CLAUDE.md, "Tests". The on-screen half of this is `scripts/motion-check.sh`.

// MARK: - The island's spring, as SwiftUI runs it

/// SwiftUI's `.spring(response:dampingFraction:)`: mass 1, stiffness (2π / response)², damping 4πζ / response. A new
/// target mid-flight keeps the current position and velocity (SwiftUI retargets springs the same way).
struct SpringModel {
    var response: Double
    var damping: Double

    /// `NotchViewModel.spring` and `NotchViewModel.handoverSpring` (CLAUDE.md, "Motion").
    static let island = SpringModel(response: 0.42, damping: 0.8)
    static let handover = SpringModel(response: 0.18, damping: 0.92)

    /// Displacement from the target and velocity, `t` seconds after starting at displacement `x0` with velocity `v0`.
    func step(x0: Double, v0: Double, t: Double) -> (x: Double, v: Double) {
        let w0 = 2 * Double.pi / response, a = damping * w0
        let wd = w0 * (1 - damping * damping).squareRoot()
        let b = (v0 + a * x0) / wd
        let e = exp(-a * t), c = cos(wd * t), s = sin(wd * t)
        return (e * (x0 * c + b * s), e * ((-a * x0 + b * wd) * c + (-a * b - x0 * wd) * s))
    }
}

/// One animated value of the island (width, height, offset), retargeted like SwiftUI does.
struct AnimatedValue {
    private(set) var target: Double
    private var x0 = 0.0, v0 = 0.0, start = 0.0
    private var spring = SpringModel.island

    init(_ value: Double) { target = value }

    func value(at t: Double) -> Double { target + spring.step(x0: x0, v0: v0, t: max(0, t - start)).x }

    mutating func retarget(_ new: Double, at t: Double, spring: SpringModel) {
        let now = self.spring.step(x0: x0, v0: v0, t: max(0, t - start))
        let position = target + now.x
        target = new
        x0 = position - new
        v0 = now.v
        start = t
        self.spring = spring
    }
}

// MARK: - The window around the island, as NotchWindowController sizes it

/// Replays `NotchWindowController.fitIslandWindow` and its delayed shrink with the same pure function
/// (`NotchViewModel.islandWindowStep`), or the fixed canvas when the window doesn't follow the island.
struct WindowModel {
    let screen: CGRect
    let fitsIsland: Bool
    private(set) var frame: CGRect = .zero
    private var lastTarget: CGRect = .null
    private var shrinkAt: Double?
    private var smallest: CGSize?

    init(screen: CGRect, fitsIsland: Bool) {
        self.screen = screen
        self.fitsIsland = fitsIsland
    }

    /// The view model changed (`objectWillChange`, received on the main queue).
    mutating func changed(to target: CGRect, at t: Double) {
        guard fitsIsland else {
            frame = target // the canvas: `layout()` sets it straight away
            return
        }
        guard let step = NotchViewModel.islandWindowStep(current: frame, lastTarget: lastTarget, target: target, screen: screen,
                                                         smallest: smallest)
        else { return }
        lastTarget = target
        smallest = step.shrinkLater ? step.smallest : nil
        if let now = step.setNow { frame = now }
        shrinkAt = step.shrinkLater ? t + NotchWindowController.islandSettleDelay : nil
    }

    /// Runs the delayed shrink when it's due.
    mutating func advance(to t: Double) {
        guard let due = shrinkAt, t >= due else { return }
        shrinkAt = nil
        smallest = nil
        if !lastTarget.isNull, frame != lastTarget { frame = lastTarget }
    }
}

// MARK: - Sweep fixtures

/// Where the island is shown: a hidden render (website clips: the fixed canvas, nothing measured), a Mac with Apple's
/// Dynamic Island (simulated, resting pill or Now Playing open below the band), or a regular notch.
enum ScreenKind: String, CaseIterable {
    case offscreen, dynamicIsland, dynamicIslandNowPlaying, notch
}

struct IslandConfig: CustomStringConvertible {
    var size: NotchSize
    var dynamicIsland: Bool
    var look: IslandLook
    var screen: ScreenKind

    var description: String { "\(size.rawValue) \(dynamicIsland ? "DI" : "notch") \(look.rawValue) \(screen.rawValue)" }

    /// The window follows the island only with a Dynamic Island on screen; hidden renders keep the canvas.
    var fitsIsland: Bool { dynamicIsland && screen != .offscreen }

    static var all: [IslandConfig] {
        var out: [IslandConfig] = []
        for size in NotchSize.allCases {
            for look in IslandLook.allCases {
                for screen in [ScreenKind.offscreen, .dynamicIsland, .dynamicIslandNowPlaying] {
                    out.append(IslandConfig(size: size, dynamicIsland: true, look: look, screen: screen))
                }
                for screen in [ScreenKind.offscreen, .notch] {
                    out.append(IslandConfig(size: size, dynamicIsland: false, look: look, screen: screen))
                }
            }
        }
        return out
    }
}

/// What the island is heading for after a change: the drawn shape, where it sits, and the window Notchy picks for it.
struct IslandTarget: Equatable {
    var shape: CGSize
    var offsetX: CGFloat
    var offsetY: CGFloat
    var window: CGRect
    var visible: Bool
    var expanded: Bool
    var tab: NotchTab
}

enum IslandSweep {
    /// A 14-inch MacBook Pro's screen, as AppKit reports it.
    static let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    /// Closed states (live activities and pop-ups) and open states the demo can show. States that save settings, post
    /// notifications or need a real screen (`snap`, `look-*`, `tabs-*`, file drags) are left out.
    static let closedStates = ["idle", "hud", "brightness", "notification", "ai-off", "music", "agents-live", "agents-compact",
                               "agent-done", "sports-live", "voice", "claude-live", "claude-done", "approval-live",
                               "approval-compact", "agents-needs-you", "timer-live", "battery-low", "battery-critical"]
    static let openStates = ["home", "claude", "action", "brief", "ai-quick", "pomodoro", "lyrics", "approval", "question",
                             "hud-open", "drop", "drop-claude", "calendar-week", "calendar-month", "home-custom",
                             "home-gallery-0", "home-gallery-2", "brief-mail"] // every tile at every size, a page at a time
    static var tabStates: [String] { NotchTab.allCases.map { "tab-\($0.rawValue)" } }

    /// A view model laid out like `config`, with `measureIsland` set the way `NotchWindowController.layout` sets it.
    @MainActor static func model(_ config: IslandConfig) -> NotchViewModel {
        let vm = NotchViewModel(hasDynamicIsland: config.dynamicIsland, isolatedForTests: true)
        DemoData.apply(to: vm) // the demo's sample data (in memory only), as `--demo` loads it
        vm.hasNotch = true
        vm.notchSize = config.dynamicIsland ? CGSize(width: 185, height: 38) : CGSize(width: 185, height: 32)
        vm.demoSetIslandLook(config.look)
        switch config.screen {
        case .offscreen, .notch:
            vm.measureIsland = { nil }
        case .dynamicIsland, .dynamicIslandNowPlaying:
            let expanded = config.screen == .dynamicIslandNowPlaying
            vm.measureIsland = { [weak vm] in
                guard let vm else { return nil }
                return DynamicIsland.simulatedMeasurement(cutout: vm.notchSize.width, bandHeight: vm.notchSize.height,
                                                          musicPlaying: vm.music.isPlaying && vm.music.hasTrack, expanded: expanded)
            }
        }
        if config.size != .large {
            var minimal = MinimalConfig()
            minimal.size = config.size
            for kind in NotchActivityKind.choices { minimal.set(kind, on: true, for: config.size, largeTabs: Set(vm.largeNotchTabs)) }
            vm.minimal = minimal
            vm.demoSetSize(config.size)
        }
        measure(vm)
        return vm
    }

    /// The regular measurement, applied directly (`updateIsland` measures only while the display is awake).
    @MainActor static func measure(_ vm: NotchViewModel) {
        guard vm.hasDynamicIsland else { return }
        vm.applyIsland(vm.measureIsland?(), animation: .linear(duration: 0))
    }

    /// Shows a demo state the way `--demo --show` does, then re-measures (as the controller's island timer would).
    @MainActor static func show(_ state: String, on vm: NotchViewModel) {
        if state == "idle" {
            // Back to nothing going on, like the demo's `size-` states do, so each closed state shows on its own.
            vm.timer.cancel(); vm.voice.cancel(); vm.assistant.demoStopStreaming(); vm.agents.demoClearWaiting()
            vm.dismissTransient()
        }
        DemoData.apply(state: state, on: vm)
        measure(vm)
    }

    @MainActor static func target(_ vm: NotchViewModel, _ config: IslandConfig) -> IslandTarget {
        let window: CGRect
        if config.fitsIsland {
            window = vm.islandWindowFrame(screenFrame: screen)
        } else {
            let canvas = CGSize(width: NotchViewModel.canvasWidth, height: vm.canvasHeight)
            window = CGRect(x: screen.midX - canvas.width / 2, y: screen.maxY - canvas.height, width: canvas.width, height: canvas.height)
        }
        return IslandTarget(shape: vm.shapeSize, offsetX: vm.bodyOffsetX, offsetY: vm.panelOffsetY, window: window,
                            visible: !vm.isHiddenIdle, expanded: vm.isExpanded, tab: vm.tab)
    }

    /// The scripted journey every config goes through: each closed state and back to idle, open and close, Home → AI →
    /// Home, every tab from Home and back, and the open states. Mirrors `scripts/motion-check.sh`.
    static var journey: [String] {
        var steps: [String] = []
        for state in closedStates { steps += [state, "idle"] }
        steps += ["home", "idle", "home", "tab-claude", "home", "claude", "home"]
        for tab in tabStates { steps += [tab, "home"] }
        for state in openStates { steps += [state, "home"] }
        steps += ["idle", "timer-live", "home", "idle"]
        return steps
    }
}

/// Demo mode (`--demo`, `--snapshots`) showed this Mac's real battery (65% in one website frame, 66% in the next), and
/// its real volume and brightness in the HUD. The demo and test fixtures now read none of them: every demo state, in
/// every configuration, shows the same sample readings, and sample calendars only.
@Suite("Regression net: the demo never shows this Mac's real readings", .serialized)
struct DemoReadingsInvariantTests {
    @Test @MainActor func everyDemoStateShowsOnlySampleReadings() async {
        #expect(!NotchViewModel.readsMac(demo: true, isolatedForTests: false), "the demo reads the Mac's battery, volume, brightness")
        #expect(!NotchViewModel.readsMac(demo: false, isolatedForTests: true), "test fixtures read the Mac's battery, volume, brightness")
        #expect(NotchViewModel.readsMac(demo: false, isolatedForTests: false), "the app itself must still read them")
        for config in IslandConfig.all where config.look == .black && config.screen != .offscreen {
            try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
            for state in IslandSweep.journey {
                IslandSweep.show(state, on: vm)
                let b = vm.battery
                #expect(b.hasBattery && b.level == BatteryMonitor.sample.level && b.isCharging == BatteryMonitor.sample.charging
                        && b.onAC == BatteryMonitor.sample.onAC,
                        "[\(config)] \(state): battery \(b.level)% charging \(b.isCharging) on AC \(b.onAC), not the sample")
                #expect(vm.volume.volume == VolumeController.sample && !vm.volume.muted,
                        "[\(config)] \(state): volume \(vm.volume.volume), not the sample")
                #expect(vm.brightness.level == BrightnessController.sample,
                        "[\(config)] \(state): brightness \(vm.brightness.level), not the sample")
                #expect(vm.calendar.calendars.allSatisfy { $0.id == "demo" }, "[\(config)] \(state): a real calendar")
            }
        }
    }

    /// The demo's app shelf, notifications and files showed apps from the Mac that ran it (its saved shelf, Cursor's
    /// icon, the document icons of its own apps), so the website's clips showed one Mac's apps. In every demo state,
    /// every app and icon the demo shows is a fixed sample, and none is looked up on this Mac.
    @Test @MainActor func everyDemoStateShowsOnlySampleApps() async {
        for config in IslandConfig.all where config.look == .black && config.screen != .offscreen {
            try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
            for state in IslandSweep.journey {
                IslandSweep.show(state, on: vm)
                #expect(vm.shelf.apps.map(\.id) == SampleApps.shelf, "[\(config)] \(state): shelf \(vm.shelf.apps.map(\.id))")
                #expect(vm.shelf.apps.allSatisfy { $0.url == nil }, "[\(config)] \(state): a shelf app is an app on this Mac")
                #expect(vm.shelf.running.isSubset(of: SampleApps.shelf), "[\(config)] \(state): this Mac's running apps")
                var shown = vm.notifications.history
                if case .notification(let item) = vm.transient { shown.append(item) }
                for n in shown {
                    let sample = SampleApps.app(n.bundleID) != nil && n.appURL == nil
                    let sampleIcon = n.icon != nil && n.icon === SampleApps.icon(n.bundleID)
                    #expect(sample && sampleIcon, "[\(config)] \(state): notification from \(n.bundleID) isn't a sample app")
                }
                let sampleFiles = vm.files.items.allSatisfy { $0.sample }
                #expect(sampleFiles, "[\(config)] \(state): a file icon from this Mac's apps")
            }
        }
        #expect(HomeBuilderDraft.demoApps.allSatisfy { SampleApps.app($0) != nil }, "Settings → Home's demo lists real apps")
    }

    /// A demo shelf keeps to its sample apps whatever it's asked to do: nothing on this Mac is added, opened or shown.
    @Test @MainActor func theDemoShelfNeverReachesThisMacsApps() {
        let shelf = AppShelf(persists: false, readsMac: false)
        #expect(shelf.apps.isEmpty && shelf.running.isEmpty, "a shelf that doesn't read the Mac read the saved shelf")
        shelf.applyDemo()
        #expect(shelf.setApps(["com.apple.finder", "sample.notchy.mail"]) == ["sample.notchy.mail"])
        shelf.reset()
        #expect(shelf.apps.map(\.id) == SampleApps.shelf)
        for id in SampleApps.all.keys {
            #expect(AppShelf.makeApp(id)?.url == nil && SampleApps.icon(id) != nil, "\(id) resolved to an installed app")
        }
    }
}

/// In demo mode the Dark Mode and Keep Awake switches showed this Mac's real appearance and Keep Awake session, and
/// flipping them changed the real Mac (its appearance, a power assertion, Amphetamine). Every demo state now shows the
/// sample switches, and flipping them changes only the sample.
@Suite("Regression net: the demo's switches never read or change the Mac", .serialized)
struct DemoSwitchesInvariantTests {
    @Test @MainActor func demoSwitchesShowAndChangeOnlyTheSample() async {
        for config in IslandConfig.all where config.look == .black && config.screen != .offscreen {
            try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
            #expect(!vm.toggles.readsMac, "[\(config)] the demo's switches read the Mac")
            for state in IslandSweep.journey {
                IslandSweep.show(state, on: vm)
                #expect(vm.toggles.darkMode == SystemToggles.sample.darkMode && vm.toggles.keepAwake == SystemToggles.sample.keepAwake,
                        "[\(config)] \(state): Dark Mode \(vm.toggles.darkMode), Keep Awake \(vm.toggles.keepAwake), not the sample")
            }
        }
        // Flipping them changes the sample and nothing else: no script, no power assertion, no Amphetamine.
        let fake = FakeKeepAwake()
        fake.installed = true
        let toggles = SystemToggles(readsMac: false, backend: fake.backend)
        #expect(!toggles.usesAmphetamine, "the demo looked for Amphetamine on the Mac")
        toggles.toggleDarkMode()
        #expect(toggles.darkMode == !SystemToggles.sample.darkMode, "the demo's Dark Mode switch didn't flip")
        toggles.toggleKeepAwake()
        #expect(toggles.keepAwake, "the demo's Keep Awake switch didn't turn on")
        toggles.startKeepAwake(minutes: 30, now: Date(timeIntervalSince1970: 0))
        #expect(toggles.keepAwakeUntil == Date(timeIntervalSince1970: 1800), "the demo's Keep Awake shows no time left")
        toggles.keepAwakeDurationEnded()
        #expect(!toggles.keepAwake, "the demo's Keep Awake didn't end with its time")
        toggles.toggleKeepAwake(); toggles.toggleKeepAwake()
        toggles.refreshKeepAwake()
        #expect(!toggles.keepAwake && toggles.assertionID == nil)
        #expect(fake.scripts.isEmpty && fake.created.isEmpty && fake.released.isEmpty,
                "the demo reached the Mac: \(fake.scripts.map(\.source)), assertions \(fake.created)")
    }

    /// The Screen Time demo used a real app's bundle ID and looked up its name and icon on whatever Mac ran it: on
    /// one Mac the top app read "Grok Build". Every app the demo lists, on every day of its week, is a fixed sample
    /// with its own name and symbol, and none resolves to an app installed on this Mac.
    @Test @MainActor func theScreenTimeDemoShowsOnlySampleApps() {
        let tracker = ScreenTimeTracker()
        tracker.applyDemo()
        let week = (0..<7).map { Calendar.current.date(byAdding: .day, value: -$0, to: Date())! }
        #expect(!tracker.usage().isEmpty, "the demo shows no apps today")
        for day in week {
            for app in tracker.usage(for: day) {
                let sample = ScreenTimeTracker.sampleApps[app.bundleID]
                #expect(sample != nil, "\(app.bundleID) on \(day) isn't a sample app")
                #expect(app.appURL == nil && app.icon == nil, "\(app.bundleID) resolved to an installed app")
                #expect(app.name == sample?.name && app.symbol == sample?.symbol, "\(app.bundleID) shows \(app.name)")
            }
        }
    }
}

/// One failure found by a sweep, with enough to reproduce it.
struct SweepFailure: CustomStringConvertible {
    var config: String
    var step: String
    var time: Double
    var detail: String
    var description: String { "[\(config)] \(step) at t=\(String(format: "%.3f", time)) s: \(detail)" }
}

/// What the island heads for at each step of the journey, per config: the view model is driven once per config and
/// the result reused by every sweep (the springs and the window are replayed without it). Yields between configs so
/// the main actor stays free for other suites' timing-sensitive tests.
@MainActor enum JourneyCache {
    private static var store: [String: [(step: String, target: IslandTarget)]] = [:]

    static func snapshots(_ config: IslandConfig) async -> [(step: String, target: IslandTarget)] {
        if let cached = store[config.description] { return cached }
        await Task.yield()
        let vm = IslandSweep.model(config)
        defer { vm.timer.cancel(); vm.voice.cancel(); vm.dismissTransient(); vm.collapse() }
        var out = [("start", IslandSweep.target(vm, config))]
        for (n, step) in IslandSweep.journey.enumerated() {
            IslandSweep.show(step, on: vm)
            out.append((step, IslandSweep.target(vm, config)))
            // Let go of the main actor now and then, so timing-sensitive tests in other suites keep their pace.
            if n % 2 == 1 { try? await Task.sleep(nanoseconds: 1_000_000) }
        }
        store[config.description] = out
        return out
    }
}

/// Replays one config's journey with the given gap between changes, sampling the spring at 120 Hz.
func runJourney(_ snapshots: [(step: String, target: IslandTarget)], fitsIsland: Bool, gap: Double,
                check: (_ step: String, _ t: Double, _ island: CGRect, _ window: CGRect, _ target: IslandTarget, _ settled: Bool) -> Void,
                onChange: ((_ step: String, _ from: IslandTarget, _ to: IslandTarget) -> Void)? = nil) {
    guard var target = snapshots.first?.target else { return }
    var width = AnimatedValue(Double(target.shape.width)), height = AnimatedValue(Double(target.shape.height))
    var offY = AnimatedValue(Double(target.offsetY)), offX = AnimatedValue(Double(target.offsetX))
    var window = WindowModel(screen: IslandSweep.screen, fitsIsland: fitsIsland)
    window.changed(to: target.window, at: 0)
    window.advance(to: 10)
    let dt = 1.0 / 120
    var t = 0.0
    for (step, next) in snapshots.dropFirst() {
        onChange?(step, target, next)
        target = next
        width.retarget(Double(next.shape.width), at: t, spring: .island)
        height.retarget(Double(next.shape.height), at: t, spring: .island)
        offY.retarget(Double(next.offsetY), at: t, spring: .island)
        offX.retarget(Double(next.offsetX), at: t, spring: .island)
        window.changed(to: next.window, at: t)
        let end = t + gap
        while t < end - 1e-9 {
            window.advance(to: t)
            let w = width.value(at: t), h = height.value(at: t)
            let island = NotchViewModel.islandRect(in: window.frame, shape: CGSize(width: w, height: h),
                                                   offsetX: CGFloat(offX.value(at: t)), offsetY: CGFloat(offY.value(at: t)))
            check(step, t, island, window.frame, next, end - t <= dt + 1e-9)
            t += dt
        }
    }
}

// MARK: - Scrolled lists

/// Scrolled lists that open somewhere other than their top (the week at today, the AI tab at the latest question)
/// must land there whatever size they first appear at: they appear while the island is still growing or shrinking, and
/// the demo's frames for the website must come out the same every time.
@Suite("Regression net: scrolled lists open where they should", .serialized)
struct OpeningScrollInvariantTests {
    /// Every scroll view's vertical offset inside `root`.
    @MainActor static func scrollOffsets(_ root: NSView) -> [CGFloat] {
        var out: [CGFloat] = []
        func walk(_ v: NSView) {
            if let s = v as? NSScrollView { out.append(s.contentView.bounds.origin.y) }
            v.subviews.forEach(walk)
        }
        walk(root)
        return out
    }

    /// Hosts `view` in a window at `start` points tall, then resizes it to `end` the way the island's spring does.
    @MainActor static func host<V: View>(_ view: V, width: CGFloat = 600, start: CGFloat, end: CGFloat) async -> (NSWindow, NSView) {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: max(start, end)), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false // the test owns it
        let container = NSView(frame: window.contentLayoutRect)
        window.contentView = container
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: width, height: start)
        container.addSubview(host)
        host.layoutSubtreeIfNeeded()
        let step: CGFloat = start < end ? 40 : -40
        for h in stride(from: start, through: end, by: step) {
            host.frame.size.height = h
            host.layoutSubtreeIfNeeded()
            await drainMainQueue(after: 0) // what the resize queued (SwiftUI's onChange) has run
        }
        host.frame.size.height = end
        host.layoutSubtreeIfNeeded()
        await drainMainQueue(after: 0)
        return (window, host)
    }

    /// The first scroll view inside `root`.
    /// The whole list shows without scrolling: laid out (some content) and no taller than what's visible.
    @MainActor static func fitsWithoutScrolling(_ root: NSView) -> Bool {
        guard let s = scrollView(in: root), let doc = s.documentView else { return false }
        return doc.frame.height > 0 && doc.frame.height <= s.contentView.bounds.height + 0.5
    }

    @MainActor static func scrollView(in root: NSView) -> NSScrollView? {
        if let s = root as? NSScrollView { return s }
        for v in root.subviews { if let s = scrollView(in: v) { return s } }
        return nil
    }

    /// Scrolls like a person does. With a trackpad AppKit announces a live scroll; a mouse wheel just turns over the
    /// list (the watcher's wheel monitor sees it). Then the clip view moves the way the scroll would.
    @MainActor static func personScrolls(_ root: NSView, to y: CGFloat, wheel: Bool = false) {
        guard let s = scrollView(in: root) else { return }
        if wheel, let window = s.window {
            // A wheel turn over the middle of the list, through AppKit's event dispatch (and so the app's monitors).
            let center = window.convertPoint(toScreen: s.convert(CGPoint(x: s.bounds.midX, y: s.bounds.midY), to: nil))
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 10, wheel2: 0, wheel3: 0) {
                cg.location = CGPoint(x: center.x, y: top - center.y) // Quartz counts down from the top
                if let event = NSEvent(cgEvent: cg) { NSApp.sendEvent(event) }
            }
        } else {
            NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: s)
        }
        s.contentView.scroll(to: CGPoint(x: 0, y: y))
        s.reflectScrolledClipView(s.contentView)
    }

    /// The website's week frame sometimes showed Monday at the top with the last day cut off: the list scrolled to
    /// today only when it appeared, and when it appeared taller than the whole week (mid-resize) that scroll did
    /// nothing. Sweeps today at every position in the week and every height the list can first appear at: it always
    /// settles exactly where it does when it opens at its final size.
    @Test @MainActor func theWeekListAlwaysSettlesOnToday() async {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let events = DemoData.demoEvents(now: Date())
        for todayIndex in 1..<7 {
            let days = (0..<7).map { cal.date(byAdding: .day, value: $0 - todayIndex, to: today)! }
            let byDay = CalendarRange.group(events, days: days)
            let list = { WeekList(days: days, byDay: byDay, loaded: true, calendar: CalendarService()) }
            let (refWindow, reference) = await Self.host(list(), start: 200, end: 200)
            await waitUntil { Self.scrollOffsets(reference).contains { $0 > 0 } }
            let expected = Self.scrollOffsets(reference)
            #expect(expected.count == 1 && expected[0] > 0, "[today is day \(todayIndex + 1)] the week didn't scroll to today")
            for start: CGFloat in [0, 30, 120, 260, 400, 800] {
                let (window, host) = await Self.host(list(), start: start, end: 200)
                let settled = await waitUntil { Self.scrollOffsets(host) == expected }
                #expect(settled, "[today is day \(todayIndex + 1), appeared \(Int(start)) pt tall] scrolled to \(Self.scrollOffsets(host)), not \(expected)")
                // Once the person scrolls (trackpad or mouse wheel), a later resize (Apple's island growing for the
                // volume) leaves it alone.
                Self.personScrolls(host, to: 0, wheel: start >= 120)
                host.frame.size.height = 180
                host.layoutSubtreeIfNeeded()
                await drainMainQueue(after: 0)
                #expect(Self.scrollOffsets(host) == [0], "[today is day \(todayIndex + 1), appeared \(Int(start)) pt tall] a resize undid the person's scroll: \(Self.scrollOffsets(host))")
                window.close()
            }
            refWindow.close()
        }
    }

    /// The website's week frame still showed Sunday with Thursday cut off after the list learned to settle: the demo's
    /// snapshots draw the island in a panel nobody sees, and there SwiftUI's `scrollTo` never landed (only the running
    /// app shows it; `--demo --snapshots` is the end-to-end check). So the week also moves its scroll view itself, through
    /// `OpeningRow`. Sweeps the opening row through a list with no SwiftUI scroll at all: it lands that row at the top,
    /// stops at the end when the row is near it, and leaves the list alone once the person has scrolled.
    @Test @MainActor func theWeekListOpensOnTodayWithoutSwiftUIScrolling() async {
        let rowHeight: CGFloat = 30, spacing: CGFloat = 5, rows = 10, height: CGFloat = 150
        let content = CGFloat(rows) * rowHeight + CGFloat(rows - 1) * spacing
        for marked in 0..<rows {
            for personScrolled in [false, true] {
                let opening = OpeningRow()
                let scrolled = PersonScrolled()
                let list = ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: spacing) {
                        ForEach(0..<rows, id: \.self) { i in
                            if i == marked {
                                Color.white.frame(height: rowHeight).marksOpeningRow(opening)
                            } else {
                                Color.gray.frame(height: rowHeight)
                            }
                        }
                    }
                }
                let (window, host) = await Self.host(list, start: height, end: height)
                if personScrolled { Self.personScrolls(host, to: 20); scrolled.value = true }
                opening.scrollToTop(unless: scrolled)
                await drainMainQueue(after: 0) // the scroll it queued has run (or been skipped)
                let expected = personScrolled ? 20 : min(CGFloat(marked) * (rowHeight + spacing), content - height)
                let landed = await waitUntil { Self.scrollOffsets(host) == [expected] }
                #expect(landed, "[row \(marked)\(personScrolled ? ", after the person scrolled" : "")] scrolled to \(Self.scrollOffsets(host)), not \(expected)")
                // Another layout pass (the island settling by a point) doesn't undo it.
                host.frame.size.height = height - 1
                host.layoutSubtreeIfNeeded()
                host.frame.size.height = height
                host.layoutSubtreeIfNeeded()
                await drainMainQueue(after: 0)
                #expect(Self.scrollOffsets(host) == [expected], "[row \(marked)] a layout pass moved it to \(Self.scrollOffsets(host))")
                window.close()
            }
        }
    }

    /// The website's AI frames cut off the top of the answer: the tab opened at the end of the conversation, so a long
    /// answer hid its question and the "Q3 Planning.pdf" attachment under the top edge. Sweeps every demo conversation
    /// (one exchange, and with an earlier one above it), every height the tab can first appear at and two final sizes:
    /// it opens at the latest question, the same as when it opens at its final size, also once the lazy rows below the
    /// fold are measured. (Leaving a person's own scroll alone is the shared `ScrollSettling`, swept with the week.)
    @Test @MainActor func theAITabOpensAtTheLatestQuestion() async {
        let vm = IslandSweep.model(IslandConfig.all.first { $0.look == .black && $0.screen == .notch && $0.size == .large }!)
        defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
        for state in ["claude", "ai-quick", "action"] {
            for earlier in [false, true] {
                IslandSweep.show(state, on: vm)
                vm.assistant.demoStopStreaming()
                if earlier {
                    vm.assistant.demoSetMessages([
                        .init(role: .user, text: "What did we decide about the offsite?"),
                        .init(role: .assistant, text: "Fort Mason on the 8th, all day. Maya books the room and lunch.", engine: .onDevice),
                    ] + vm.assistant.messages)
                }
                let config = "\(state)\(earlier ? " after an earlier exchange" : "")"
                // The target itself: the latest question, at the top (not the first one, not the end).
                let target = AssistantTab.openingScroll(vm.assistant.messages, streaming: false)
                let latest = vm.assistant.messages.last { $0.role == .user }
                #expect(latest != nil && target.id == AnyHashable(latest!.id) && target.anchor == .top,
                        "[\(config)] the tab opens at \(target), not the latest question")
                for end: CGFloat in [180, 260] {
                    let tab = { AssistantTab(claude: vm.assistant).environmentObject(vm) }
                    let (refWindow, reference) = await Self.host(tab(), start: end, end: end)
                    // (Waits for the reference to scroll down to the latest question, unless it all fits: then it never
                    // scrolls, and waiting for a scroll would only run out the patience.)
                    if earlier { await waitUntil { Self.scrollOffsets(reference).contains { $0 > 0 } || Self.fitsWithoutScrolling(reference) } }
                    let expected = Self.scrollOffsets(reference)
                    if !earlier {
                        #expect(expected.allSatisfy { $0 == 0 }, "[\(config), \(Int(end)) pt] the question isn't at the top: \(expected)")
                    }
                    for start: CGFloat in [0, 60, 400, 800] {
                        let (window, host) = await Self.host(tab(), start: start, end: end)
                        // Compared with where the reference is now, not where it was first read: on a slow runner the
                        // reference can still be settling (its lazy rows measured late) when `expected` was taken.
                        let settled = await waitUntil { Self.scrollOffsets(host) == Self.scrollOffsets(reference) }
                        #expect(settled, "[\(config), appeared \(Int(start)) pt, \(Int(end)) pt] scrolled to \(Self.scrollOffsets(host)), not \(Self.scrollOffsets(reference))")
                        window.close()
                    }
                    refWindow.close()
                }
            }
        }
    }

    /// Opened while an answer streams in, the tab follows the end. When the answer finishes without another word (its
    /// row only loses the "working" line), it stays at the end: it doesn't jump back up to the question.
    @Test @MainActor func aFinishingAnswerStaysAtItsEnd() async {
        let vm = IslandSweep.model(IslandConfig.all.first { $0.look == .black && $0.screen == .notch && $0.size == .large }!)
        defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse(); vm.assistant.demoStopStreaming() }
        IslandSweep.show("claude", on: vm)
        let exchange = vm.assistant.messages
        vm.assistant.demoStreaming()
        vm.assistant.demoSetMessages(exchange) // the long demo answer, still streaming
        let (window, host) = await Self.host(AssistantTab(claude: vm.assistant).environmentObject(vm), start: 180, end: 180)
        defer { window.close() }
        // The end: the content's height less what shows.
        func end() -> CGFloat {
            guard let s = Self.scrollView(in: host), let doc = s.documentView else { return 0 }
            return max(0, doc.frame.height - s.contentView.bounds.height)
        }
        let atEnd = await waitUntil { end() > 0 && abs((Self.scrollOffsets(host).first ?? 0) - end()) < 1 }
        #expect(atEnd, "opened while streaming, the tab isn't at the end (\(end())): \(Self.scrollOffsets(host))")
        let streaming = Self.scrollOffsets(host).first ?? 0
        vm.assistant.demoStopStreaming()
        await drainMainQueue(after: 0)
        host.layoutSubtreeIfNeeded()
        await drainMainQueue(after: 0)
        #expect((Self.scrollOffsets(host).first ?? 0) >= streaming - 30,
                "the finished answer jumped from \(streaming) to \(Self.scrollOffsets(host)), back toward its question")
    }
}

// MARK: - Window and motion invariants (bugs 1, 4, 9: clicks swallowed, drift, the island dropping)

@Suite("Regression net: the window always holds the island", .serialized)
struct WindowInvariantTests {
    /// Gaps between changes: settled (every spring finishes), quick enough to interrupt springs mid-flight, and a change
    /// after the spring has mostly landed but before the window's delayed shrink (`islandSettleDelay`).
    static let gaps: [Double] = [1.0, 0.13, 0.4]

    /// At every 120 Hz step of every open, close and tab-switch spring, in every state, size, look and screen, the
    /// window Notchy picks contains the island it draws (nothing is clipped while it animates).
    @Test func theWindowContainsTheIslandAtEverySpringStep() async {
        var failures: [SweepFailure] = []
        for config in IslandConfig.all {
            let snapshots = await JourneyCache.snapshots(config)
            for gap in Self.gaps {
                runJourney(snapshots, fitsIsland: config.fitsIsland, gap: gap) { step, t, island, window, target, _ in
                    guard target.visible, failures.count < 20 else { return }
                    // Half a point for rounding: the window is sized on whole points.
                    if !window.insetBy(dx: -0.5, dy: -0.5).contains(island) {
                        failures.append(SweepFailure(config: "\(config) gap \(gap)", step: step, time: t,
                                                     detail: "island \(island) outside window \(window)"))
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.count) clipped steps, first: \(failures.prefix(5).map(\.description))")
    }

    /// The island closes and, before the window's delayed shrink, reopens taller (#66): the window still has its old open
    /// size, but the island springs up from its closed size, so its overshoot needs room for that whole change. Sweeps
    /// open heights and close-to-reopen gaps on a Dynamic Island Mac, every 120 Hz step.
    @Test func reopeningTallerRightAfterClosingStaysInsideTheWindow() {
        let screen = IslandSweep.screen
        func target(_ width: CGFloat, _ height: CGFloat, expanded: Bool) -> IslandTarget {
            let shape = CGSize(width: width, height: height)
            return IslandTarget(shape: shape, offsetX: 0, offsetY: 0,
                                window: NotchViewModel.islandWindowFrame(screen: screen, body: shape, offsetY: 0),
                                visible: true, expanded: expanded, tab: .home)
        }
        let closed = target(300, 38, expanded: false)
        var failures: [SweepFailure] = []
        for (first, second) in [(358, 468), (408, 488), (456, 528), (300, 700)] as [(CGFloat, CGFloat)] {
            for gap in [0.05, 0.13, 0.25, 0.4, 0.55] {
                let snapshots = [("start", closed), ("open", target(652, first, expanded: true)), ("close", closed),
                                 ("reopen taller", target(652, second, expanded: true))]
                runJourney(snapshots, fitsIsland: true, gap: gap) { step, t, island, window, _, _ in
                    if !window.insetBy(dx: -0.5, dy: -0.5).contains(island), failures.count < 10 {
                        failures.append(SweepFailure(config: "\(first) → \(second) gap \(gap)", step: step, time: t,
                                                     detail: "island \(island) outside window \(window)"))
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5).map(\.description))")
    }

    /// Once the island has settled, a Dynamic Island window is no bigger than the island plus the documented headroom
    /// (2 pt of rounding each way, an even width): transparent canvas around it would swallow clicks and touches meant
    /// for other apps (the 780 × 900 pt window of 1.23.0).
    @Test func aSettledWindowIsNoBiggerThanTheIsland() async {
        var failures: [SweepFailure] = []
        for config in IslandConfig.all where config.fitsIsland {
            let snapshots = await JourneyCache.snapshots(config)
            runJourney(snapshots, fitsIsland: config.fitsIsland, gap: 1.0) { step, t, _, window, target, settled in
                guard settled, failures.count < 20 else { return }
                let maxWidth = target.shape.width + 4, maxHeight = target.offsetY + target.shape.height + 4
                if window != target.window || window.width > maxWidth || window.height > maxHeight {
                    failures.append(SweepFailure(config: "\(config)", step: step, time: t,
                                                 detail: "window \(window.size) for island \(target.shape) offset \(target.offsetY)"))
                }
                // Nowhere near the middle of the screen, where the old window swallowed clicks, unless the island is there.
                let middle = CGPoint(x: IslandSweep.screen.midX, y: IslandSweep.screen.midY)
                let island = NotchViewModel.islandRect(in: window, shape: target.shape, offsetX: target.offsetX, offsetY: target.offsetY)
                if window.contains(middle) && !island.insetBy(dx: -4, dy: -4).contains(middle) {
                    failures.append(SweepFailure(config: "\(config)", step: step, time: t, detail: "window covers the screen's middle"))
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5).map(\.description))")
    }

    /// The window's top edge never leaves the screen's top and its center never moves, through every resize, and the
    /// island's SwiftUI view inside it (`IslandCanvasView.contentFrame`) keeps its canvas size, top center on the
    /// screen's top center. A resized SwiftUI view shows its old picture at the bottom of the new size until it has
    /// drawn again: the AI tab dropping about 30 pt and springing back in 1.25.0. A tab switch never moves the island's
    /// top edge either (only Apple's island growing below the band may).
    @Test func theIslandStaysPinnedToTheScreenTop() async {
        var failures: [SweepFailure] = []
        for config in IslandConfig.all {
            let snapshots = await JourneyCache.snapshots(config)
            for gap in Self.gaps {
                runJourney(snapshots, fitsIsland: config.fitsIsland, gap: gap, check: { step, t, island, window, target, _ in
                    guard failures.count < 20 else { return }
                    let screen = IslandSweep.screen
                    if window.maxY != screen.maxY || window.midX != screen.midX {
                        failures.append(SweepFailure(config: "\(config)", step: step, time: t, detail: "window \(window) moved off the top center"))
                    }
                    // Where AppKit puts the island's SwiftUI view in this window (flipped: y counts down from the top).
                    let canvas = config.fitsIsland
                        ? CGSize(width: NotchViewModel.canvasWidth, height: NotchViewModel.islandCanvasHeight) : window.size
                    let content = IslandCanvasView.contentFrame(window: window.size, canvas: canvas)
                    let view = CGRect(x: window.minX + content.minX, y: window.maxY - content.maxY,
                                      width: content.width, height: content.height)
                    if view.size != canvas || view.maxY != screen.maxY || view.midX != screen.midX {
                        failures.append(SweepFailure(config: "\(config)", step: step, time: t,
                                                     detail: "island view \(view) resized or moved (canvas \(canvas), window \(window))"))
                    }
                    if target.visible, island.maxY > screen.maxY + 0.5 {
                        failures.append(SweepFailure(config: "\(config)", step: step, time: t, detail: "island above the screen: \(island)"))
                    }
                }, onChange: { step, from, to in
                    if from.expanded && to.expanded && from.offsetY != to.offsetY {
                        failures.append(SweepFailure(config: "\(config)", step: step, time: 0,
                                                     detail: "tab switch \(from.tab) → \(to.tab) moved the top edge \(from.offsetY) → \(to.offsetY)"))
                    }
                })
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5).map(\.description))")
    }

    // How long SwiftUI takes to draw again after a resize can't be seen offscreen; the check above makes sure no resize
    // reaches it. `scripts/motion-check.sh` watches the real screen for the rest (top edge, jumps, blank frames).
}

// MARK: - Live activities (bug 7: big two-line activities beside Apple's island)

@Suite("Regression net: live activities beside Apple's island are one line", .serialized)
struct LiveActivityInvariantTests {
    /// Steady activities (timer, agents, the AI working, a live score, a meeting soon) sit beside Apple's pill in one
    /// capsule exactly as tall as the band, at every size, look and Apple's-island state. Pop-ups keep their own slim
    /// line, never more than one line plus their buttons.
    @Test @MainActor func everyClosedActivityIsOneLineOnADynamicIslandMac() async {
        var failures: [String] = []
        for config in IslandConfig.all where config.dynamicIsland && config.screen != .offscreen {
            try? await Task.sleep(nanoseconds: 1_000_000)
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient() }
            for state in IslandSweep.closedStates {
                try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
                IslandSweep.show(state, on: vm)
                #expect(!vm.isExpanded, "\(state) should be closed")
                let size = vm.collapsedSize, band = vm.bandHeight
                switch vm.activity {
                case .none:
                    if size.height != band { failures.append("[\(config)] \(state): idle island \(size) taller than the band \(band)") }
                case .timer, .agents, .claude, .sports, .event, .battery:
                    if vm.transient == nil, vm.isFloating ? size.height > band : size.height != band {
                        failures.append("[\(config)] \(state): \(vm.activity) is \(size.height) pt tall, band \(band)")
                    }
                    if vm.showsLineBelow { failures.append("[\(config)] \(state): \(vm.activity) adds a line under the band") }
                default:
                    // Pop-ups, notifications, the HUD, the lyric and voice: one slim line (a notification's buttons
                    // make it the tallest, 62 pt over the band at Large).
                    if size.height > band + 62 { failures.append("[\(config)] \(state): \(vm.activity) is \(size.height) pt tall") }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(8))")
    }
}

// MARK: - Keyboard focus (bugs 2 and 3: frozen menus, typing in the wrong app, the island blinking)

/// Records what `KeyboardHandback` does to the panel and the sink.
@MainActor final class RecordingWindow: HandbackWindow {
    var calls: [String] = []
    func makeKeyAndOrderFront(_ sender: Any?) { calls.append("key") }
    func orderOut(_ sender: Any?) { calls.append("out") }
}

@Suite("Regression net: keyboard focus across every tab", .serialized)
struct FocusInvariantTests {
    /// Entering and leaving every tab, from every tab, and closing: the panel is key only on a tab with a text field,
    /// lets go the moment it leaves one, and is never ordered off screen to do it (that blinked the island).
    @Test @MainActor func everyTabTransitionHandsTheKeyboardBack() {
        let panel = RecordingWindow(), sink = RecordingWindow()
        var panelIsKey = false
        var failures: [String] = []
        func settle(expanded: Bool, tab: NotchTab, label: String) {
            let wants = FocusRules.panelWantsKey(expanded: expanded, tab: tab, hiddenRender: false)
            if FocusRules.panelDropsKey(wantsKey: wants, panelIsKey: panelIsKey) {
                KeyboardHandback.drop(from: panel, via: sink)
                panelIsKey = false
            }
            // Worst case: the person clicks the text field the moment it may take the keyboard.
            if wants { panelIsKey = true }
            if panelIsKey && !(expanded && FocusRules.textFieldTabs.contains(tab)) { failures.append("\(label): key without a text field") }
        }
        for from in NotchTab.allCases {
            for to in NotchTab.allCases {
                settle(expanded: true, tab: from, label: "open \(from)")
                settle(expanded: true, tab: to, label: "\(from) → \(to)")
                settle(expanded: false, tab: to, label: "close on \(to)")
                if panelIsKey { failures.append("closed on \(to) but the panel kept the keyboard") }
            }
        }
        // Hidden renders (website clips) never take the keyboard.
        for tab in NotchTab.allCases { #expect(!FocusRules.panelWantsKey(expanded: true, tab: tab, hiddenRender: true)) }
        #expect(failures.isEmpty, "\(failures.prefix(5))")
        #expect(!panel.calls.contains("out"), "the island was ordered off screen to drop the keyboard")
        #expect(!panel.calls.isEmpty || sink.calls.count > 0)
        #expect(sink.calls.count % 2 == 0 && !sink.calls.isEmpty)
    }

    /// Every text field in the island belongs to a tab the panel takes the keyboard for. A new one anywhere else would
    /// never get typing (or typing would go to the app behind). Settings' own window is free to have fields.
    @Test func everyTextFieldInTheIslandIsOnATabThatTakesTheKeyboard() throws {
        let islandViews: [String: NotchTab] = ["TodoTab": .todo, "AgentsTab": .agents, "AssistantTab": .claude]
        let settingsViews: Set<String> = ["SportsPicker", "HomeLayoutNameSheet"]
        let settingsFiles: Set<String> = ["SettingsView.swift", "DeveloperView.swift", "MinimalSettings.swift"]
        for (_, tab) in islandViews { #expect(FocusRules.textFieldTabs.contains(tab)) }
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/NotchIsland")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        var found = 0
        for file in files where !settingsFiles.contains(file.lastPathComponent) {
            var owner = ""
            for line in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n") {
                if let type = Self.topLevelType(line) { owner = type }
                guard line.contains("TextField(") || line.contains("TextEditor(") || line.contains("SecureField(") else { continue }
                found += 1
                #expect(islandViews[owner] != nil || settingsViews.contains(owner),
                        "\(file.lastPathComponent): a text field in \(owner), which isn't a tab the panel takes the keyboard for")
            }
        }
        #expect(found >= 3)
    }

    private static func topLevelType(_ line: String) -> String? {
        for prefix in ["struct ", "private struct ", "fileprivate struct ", "final class ", "class ", "extension "] where line.hasPrefix(prefix) {
            return line.dropFirst(prefix.count).prefix { $0.isLetter || $0.isNumber || $0 == "_" }.description
        }
        return nil
    }
}

// MARK: - Idle (bug 8: a poll storm; CLAUDE.md "Idle means idle")

@Suite("Regression net: nothing repeats once the island is idle", .serialized)
struct IdleInvariantTests {
    /// After every demo state and tab has been shown and the island has gone back to idle, none of the repeating timers
    /// those states started is still scheduled.
    @Test @MainActor func noRepeatingTimerOutlivesTheDemo() async {
        for config in IslandConfig.all where config.look == .black && config.screen != .offscreen {
            try? await Task.sleep(nanoseconds: 1_000_000)
            // What runs before anything is shown: the services' own slow resyncs (music, updates, …). None of them may
            // poll faster than every 2 s while idle. Only timers this model starts count (other suites run meanwhile).
            var vm: NotchViewModel!
            let standing = RepeatingTimers.recording {
                vm = IslandSweep.model(config)
                IslandSweep.show("idle", on: vm)
            }.filter(\.isValid)
            #expect(standing.allSatisfy { $0.timeInterval >= 2 }, "[\(config)] idle polling: \(standing.map(\.timeInterval))")
            var started: [Timer] = []
            for (n, state) in IslandSweep.journey.enumerated() {
                started += RepeatingTimers.recording { IslandSweep.show(state, on: vm) }
                if n % 2 == 1 { try? await Task.sleep(nanoseconds: 1_000_000) } // keep the main actor free for other suites
            }
            // Back to idle: no timer running, no pop-up, closed.
            let back = RepeatingTimers.recording {
                vm.timer.cancel()
                vm.dismissTransient()
                IslandSweep.show("idle", on: vm)
            }
            let standingIDs = Set(standing.map(ObjectIdentifier.init))
            let left = (started + back).filter { $0.isValid && !standingIDs.contains(ObjectIdentifier($0)) }
            #expect(left.isEmpty, "[\(config)] \(left.count) repeating timers still scheduled: \(left.map(\.timeInterval))")
            for t in left { t.invalidate() }
        }
    }

    /// The agents service checks T3 Code more often only while its tab is on screen: told on every tab switch, in
    /// every size and screen, and never for a closed island.
    @Test @MainActor func theAgentsServiceIsToldWhenItsTabIsOnScreen() async {
        for expanded in [false, true] {
            for tab in NotchTab.allCases {
                #expect(NotchViewModel.agentsTabShown(expanded: expanded, tab: tab) == (expanded && tab == .agents))
            }
        }
        for config in IslandConfig.all where config.look == .black && config.screen != .offscreen {
            try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
            for state in IslandSweep.tabStates {
                IslandSweep.show(state, on: vm)
                #expect(vm.agentsShown == (vm.isExpanded && vm.tab == .agents), "[\(config)] \(state): agents told \(vm.agentsShown)")
                IslandSweep.show("home", on: vm)
                #expect(!vm.agentsShown, "[\(config)] \(state) → home: agents still told the tab is on screen")
            }
        }
    }

    /// Closing the island on the Agents tab slows the agents' checks again, as switching tabs does.
    /// Every way the island closes (a click outside, Esc, touch auto-close, the menu bar) goes through `collapse()`.
    @Test @MainActor func closingTheIslandOnTheAgentsTabSlowsItsChecksAgain() {
        for config in IslandConfig.all where config.look == .black && config.screen != .offscreen && config.size == .large {
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient() }
            IslandSweep.show("tab-agents", on: vm)
            #expect(vm.agentsShown, "[\(config)] the Agents tab is open")
            vm.collapse()
            #expect(!vm.agentsShown, "[\(config)] closed, but the agents service still checks as if its tab were on screen")
            vm.expand()
            #expect(vm.agentsShown, "[\(config)] opened again on the Agents tab, but the agents service wasn't told")
            vm.collapse()
        }
    }

    /// Every test model followed the person's real Spotify and Music: it read them over AppleScript (which crashed the
    /// test process with a main-queue assertion while Spotify was open), took their playback notifications, and kept a
    /// resync timer. Test models in every configuration now leave the music apps alone (pressing play in one doesn't
    /// reach them either); the app's own controller keeps the default and still follows them.
    @Test @MainActor func testModelsNeverTouchTheRealMusicApps() {
        for config in IslandConfig.all where config.look == .black {
            let vm = IslandSweep.model(config)
            #expect(!vm.music.listensToPlayers, "[\(config)] a test model follows the real Spotify and Music")
        }
    }

    /// Every Agents check while nothing changed redrew the whole island: without T3 Code installed each 3-second check
    /// re-published "no `t3` command" and "loaded", and with T3 Code idle each check re-published "loaded" and an empty
    /// selection. Sweeps the thread lists a check can see: once published, the same list publishes nothing again.
    @Test @MainActor func anIdleAgentsCheckRedrawsNothing() {
        let agents = AgentsService()
        agents.overrideCLI(nil)
        agents.remoteSessionSaved = { false } // never reads the real T3 Code connection
        agents.pendingReader = { _ in nil } // nor T3 Code's database, when a published list picks a thread
        defer { agents.stop() }
        var changes = 0
        let sub = agents.objectWillChange.sink { changes += 1 }
        defer { sub.cancel() }

        // T3 Code isn't installed.
        agents.locateCLI = { nil }
        agents.start(polls: false)
        changes = 0
        for _ in 0..<5 { agents.refresh(force: false) }
        #expect(changes == 0, "no T3 Code: \(changes) redraws from checks that found nothing new")

        // T3 Code is installed and idle: the same list on every check.
        func thread(_ id: String, _ status: String, pending: Int = 0) -> AgentsService.AgentThread {
            var t = AgentsService.AgentThread(id: id, projectID: "p", projectTitle: "api", projectPath: "/p", title: id,
                                              status: status, model: "", updatedAt: Date(timeIntervalSince1970: 1_000), settled: true)
            t.pendingRequests = pending
            return t
        }
        let lists: [[AgentsService.AgentThread]] = [
            [], [thread("a", "completed")], [thread("a", "running"), thread("b", "completed")],
            [thread("a", "running", pending: 1), thread("b", "completed")],
        ]
        for list in lists {
            agents.publish(list)
            changes = 0
            for _ in 0..<5 { agents.publish(list) }
            #expect(changes == 0, "\(list.map(\.id)): \(changes) redraws from checks that found nothing new")
        }
    }

    /// Without calendar access (denied, or not answered yet), every 30-second calendar check cleared the next event and
    /// the agenda again, and each clear redrew the whole island. Checks that find nothing new now publish nothing.
    /// (Runs where the test runner has no calendar access, as on CI; with access the denied path can't be reached.)
    @Test @MainActor func aCalendarCheckWithoutAccessRedrawsNothing() {
        let calendar = CalendarService()
        guard !calendar.authorized else { return }
        calendar.refresh()
        var changes = 0
        let sub = calendar.objectWillChange.sink { changes += 1 }
        defer { sub.cancel() }
        for _ in 0..<5 { calendar.refresh() }
        #expect(changes == 0, "\(changes) redraws from calendar checks without access")
    }

    /// "Meeting soon" counted down to the first timed event that hadn't ended, which could be one already under way:
    /// a long focus block or a timed "Out of office" hid the meeting starting in five minutes (it was "-90 minutes"
    /// away). Sweeps an earlier event that started minutes, an hour or days ago, with and without an all-day event,
    /// and every minute before the meeting: the countdown is always the meeting's.
    @Test @MainActor func aMeetingSoonStillShowsWhileALongerEventIsUnderWay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func event(_ id: String, start: TimeInterval, length: TimeInterval, allDay: Bool = false) -> CalendarService.EventInfo {
            CalendarService.EventInfo(id: id, title: id, start: now.addingTimeInterval(start), end: now.addingTimeInterval(start + length),
                                      isAllDay: allDay, color: nil, location: nil, meetingURL: nil)
        }
        for runningSince: TimeInterval in [-90, -3600, -3 * 86400] {
            for withAllDay in [false, true] {
                for minutes in 0...12 {
                    let meeting = event("Meeting", start: TimeInterval(minutes * 60 - (minutes == 0 ? 20 : 0)), length: 1800)
                    var agenda = [event("Running", start: runningSince, length: 5 * 86400), meeting]
                    if withAllDay { agenda.insert(event("Holiday", start: -3600 * 5, length: 86400, allDay: true), at: 0) }
                    agenda.sort { $0.start < $1.start }
                    let config = "running since \(Int(runningSince)) s, all-day \(withAllDay), meeting in \(minutes) min"
                    let found = CalendarService.minutesToNextStart(agenda, now: now)
                    #expect(found == minutes, "[\(config)] counted down to \(found.map(String.init) ?? "nothing")")
                    var inputs = NotchViewModel.ActivityInputs()
                    inputs.eventMinutes = found
                    let expected: LiveActivity = minutes <= 10 ? .event(minutes: minutes) : .none
                    #expect(NotchViewModel.activity(inputs) == expected, "[\(config)] the island showed the wrong thing")
                }
            }
        }
        #expect(CalendarService.minutesToNextStart([event("Running", start: -60, length: 3600)], now: now) == nil)

        // Through the island itself: the countdown and its color are the meeting's.
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        let real = Date()
        let running = CalendarService.EventInfo(id: "Running", title: "Focus", start: real.addingTimeInterval(-3600),
                                                end: real.addingTimeInterval(7200), isAllDay: false, color: .systemBlue,
                                                location: nil, meetingURL: nil)
        let meeting = CalendarService.EventInfo(id: "Meeting", title: "Standup", start: real.addingTimeInterval(5 * 60 - 30),
                                                end: real.addingTimeInterval(1800), isAllDay: false, color: .systemRed,
                                                location: nil, meetingURL: nil)
        vm.calendar.applyDemo([running, meeting])
        #expect(vm.activity == .event(minutes: 5), "the island showed \(vm.activity)")
        #expect(vm.calendar.startingNext?.color == .systemRed, "the countdown isn't in the meeting's color")
    }

    /// A run-loop timer counts only the time the Mac is awake. With the lid closed past a timer's end, the island sat
    /// at 0:00 after waking and the timer finished minutes late (a Pomodoro phase too). Sweeps a plain timer and a
    /// Pomodoro, running or paused, waking before or after the end: an end that passed during sleep finishes on wake,
    /// anything else carries on, and nothing acts on a wake once no timer runs.
    @Test @MainActor func aTimerThatEndedDuringSleepFinishesWhenTheMacWakes() {
        for pomodoro in [false, true] {
            for paused in [false, true] {
                for sleptPastEnd in [false, true] {
                    let config = "\(pomodoro ? "Pomodoro" : "timer"), \(paused ? "paused" : "running"), slept \(sleptPastEnd ? "past" : "before") the end"
                    let center = NotificationCenter()
                    var clock = Date()
                    let timer = TimerService(wakeCenter: center, now: { clock })
                    timer.chime = {}
                    var finished = 0, phases: [PomodoroPhase] = []
                    timer.onFinish = { finished += 1 }
                    timer.onPhaseChange = { phases.append($0) }
                    defer { timer.cancel() }
                    if pomodoro { timer.startPomodoro() } else { timer.start(seconds: 25 * 60) }
                    if paused { timer.pause() }
                    clock = clock.addingTimeInterval(sleptPastEnd ? 4 * 60 * 60 : 60)
                    center.post(name: NSWorkspace.didWakeNotification, object: nil)
                    let ends = sleptPastEnd && !paused
                    if pomodoro {
                        #expect(phases.count == (ends ? 1 : 0), "[\(config)] phases: \(phases)")
                        #expect(timer.isActive, "[\(config)] the Pomodoro stopped")
                    } else {
                        #expect(finished == (ends ? 1 : 0), "[\(config)] finished \(finished) times")
                        #expect(timer.isActive == !ends, "[\(config)] still showing: \(timer.isActive)")
                    }
                    // Once nothing runs, a wake does nothing.
                    timer.cancel()
                    let before = (finished, phases.count)
                    center.post(name: NSWorkspace.didWakeNotification, object: nil)
                    #expect(before == (finished, phases.count) && !timer.isActive, "[\(config)] a wake after cancel acted")
                }
            }
        }
    }

    /// While music played, every player event and every 20-second resync wrote the title, artist, album, duration,
    /// play state, position and artwork again, about six extra redraws of the whole island each time. A report that
    /// says what the island already shows now publishes nothing, playing or paused, from either player.
    @Test @MainActor func musicResyncsThatChangeNothingRedrawNothing() {
        for app in PlayerApp.allCases {
            for state in ["playing", "paused"] {
                let music = MusicController(listensToPlayers: false)
                var s = MusicController.Snapshot(state: state)
                s.title = "Song"; s.artist = "Artist"; s.album = "Album"; s.duration = 200; s.position = 42
                music.apply(s, from: app)
                #expect(music.hasTrack && music.isPlaying == (state == "playing"), "[\(app.name) \(state)] track not applied")
                var changes = 0
                let sub = music.objectWillChange.sink { changes += 1 }
                defer { sub.cancel() }
                // The same report again (a resync), and one whose position is a moment later (the round trip).
                if state == "playing" { s.position = 42.3 }
                for _ in 0..<5 { music.apply(s, from: app) }
                #expect(changes == 0, "[\(app.name) \(state)] \(changes) redraws from resyncs that changed nothing")
                // A real change (the next track) still shows.
                s.title = "Next song"; s.position = 0
                music.apply(s, from: app)
                #expect(changes > 0 && music.title == "Next song", "[\(app.name) \(state)] the next track didn't show")
                // Drift beyond the tolerance is corrected.
                s.position = 30
                music.apply(s, from: app)
                #expect(abs(music.position(at: Date()) - 30) < 1, "[\(app.name) \(state)] a real position jump was ignored")
            }
        }
    }

    /// Spotify can report the next track with no artwork link while the previous track's cover is still downloading.
    /// The late download then put the old cover on the new track. Sweeps both players, a next track with and without
    /// a link, and the old cover loaded or still on its way: the island only ever shows the cover of the track it's
    /// playing (none while the next one loads), a report without a link (Spotify's own notifications, on every pause)
    /// keeps the cover and fetches nothing again, and a link that arrives in a later report is still fetched.
    @Test @MainActor func aLateCoverForThePreviousTrackNeverShowsOnTheNextOne() {
        final class Downloads {
            var pending: [(title: String, done: (MusicController.ArtworkFetch) -> Void)] = []
            var started: [String] = []
            func finish(_ title: String, failing: Bool = false) {
                guard let i = pending.firstIndex(where: { $0.title == title }) else { return }
                pending.remove(at: i).done(.cover(failing ? nil : Downloads.cover(title)))
            }
            static var covers: [String: NSImage] = [:]
            static func cover(_ title: String) -> NSImage {
                if let c = covers[title] { return c }
                let c = NSImage(size: NSSize(width: 4, height: 4))
                covers[title] = c
                return c
            }
        }
        for app in PlayerApp.allCases {
            for nextHasArt in app == .spotify ? [false, true] : [true] {
                for oldLoaded in [true, false] {
                    let config = "\(app.name), next \(nextHasArt ? "with" : "without") a link, old cover \(oldLoaded ? "loaded" : "on its way")"
                    let music = MusicController(listensToPlayers: false)
                    let downloads = Downloads()
                    music.artworkLoader = { _, s, done in
                        downloads.started.append(s.title)
                        downloads.pending.append((s.title, done))
                    }
                    func report(_ title: String, art: Bool, state: String = "playing") {
                        var s = MusicController.Snapshot(state: state)
                        s.title = title; s.album = "Album"; s.duration = 200
                        if art { s.artURL = "https://example.com/\(title).jpg" }
                        music.apply(s, from: app)
                    }
                    report("Old", art: true)
                    if oldLoaded { downloads.finish("Old") }
                    // Paused and played again: Spotify's notifications, with no link.
                    report("Old", art: false, state: "paused")
                    report("Old", art: false)
                    #expect(music.artwork === (oldLoaded ? Downloads.cover("Old") : nil), "[\(config)] a pause changed the cover")
                    #expect(downloads.started == ["Old"], "[\(config)] the same cover was fetched again: \(downloads.started)")

                    report("New", art: nextHasArt)
                    #expect(music.title == "New", "[\(config)] the next track didn't show")
                    #expect(music.artwork == nil, "[\(config)] the previous cover still shows while the next one loads")
                    downloads.finish("Old")
                    #expect(music.artwork == nil, "[\(config)] the previous track's cover shows on the new one")
                    if !nextHasArt {
                        // Spotify sends the link in the follow-up read: it's fetched then.
                        report("New", art: true)
                    }
                    downloads.finish("New")
                    #expect(music.artwork === Downloads.cover("New"), "[\(config)] the new track doesn't show its own cover")
                    report("New", art: false, state: "paused")
                    report("New", art: true)
                    #expect(music.artwork === Downloads.cover("New") && downloads.started.filter { $0 == "New" }.count == 1,
                            "[\(config)] the new cover was dropped or fetched again: \(downloads.started)")

                    // The same title and album by another artist (a cover version) is another track: its own cover.
                    func reportBy(_ artist: String, art: Bool) {
                        var s = MusicController.Snapshot(state: "playing")
                        s.title = "New"; s.album = "Album"; s.artist = artist; s.duration = 200
                        if art { s.artURL = "https://example.com/\(artist).jpg" }
                        music.apply(s, from: app)
                    }
                    reportBy("Someone else", art: true)
                    #expect(music.artwork == nil && downloads.started.filter { $0 == "New" }.count == 2,
                            "[\(config)] another artist's track kept the previous cover: \(downloads.started)")
                    if app == .spotify {
                        // A failed download is tried again on the next report with a link, and only then.
                        downloads.finish("New", failing: true)
                        reportBy("Someone else", art: false)
                        #expect(downloads.started.filter { $0 == "New" }.count == 2, "[\(config)] retried without a link")
                        reportBy("Someone else", art: true)
                        #expect(downloads.started.filter { $0 == "New" }.count == 3, "[\(config)] a failed cover was never tried again")
                    }
                }
            }
        }
    }

    /// In Apple Music the artwork read asks for the *current* track's cover. After a fast skip that read could run
    /// once Music was already on another song (or before it had moved to the new one), and that song's cover landed
    /// on the track the island showed. Sweeps a skip of every length and every point at which the read runs: the
    /// island shows a cover only when it's the cover of the track it shows, and a read that found another track is
    /// asked again on the next report, so the right cover still arrives.
    @Test @MainActor func aFastSkipInAppleMusicNeverPutsAnotherSongsCoverOnTheTrack() {
        final class FakeMusic {
            var current = ""            // the song Music is on right now
            var pending: [(asked: MusicController.Snapshot, done: (MusicController.ArtworkFetch) -> Void)] = []
            static var covers: [String: NSImage] = [:]
            static func cover(_ title: String) -> NSImage {
                if let c = covers[title] { return c }
                let c = NSImage(size: NSSize(width: 4, height: 4))
                covers[title] = c
                return c
            }
            /// A real 1 × 1 image, so the reply parses like Music's does.
            static let pixel: Data = {
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 4, bitsPerPixel: 32)!
                return rep.representation(using: .png, properties: [:])!
            }()
            /// Runs the oldest read the way the real script does: it reads whatever song Music is on now.
            func runNextRead() {
                guard !pending.isEmpty else { return }
                let read = pending.removeFirst()
                let reply = NSAppleEventDescriptor.list()
                reply.insert(NSAppleEventDescriptor(string: current), at: 1)
                reply.insert(NSAppleEventDescriptor(string: "Artist"), at: 2)
                reply.insert(NSAppleEventDescriptor(string: "Album"), at: 3)
                reply.insert(NSAppleEventDescriptor(descriptorType: typeData, data: FakeMusic.pixel)!, at: 4)
                // The real parser decides whether this cover is the asking track's; the fake hands back the cover of
                // the song it actually read, so the test can tell whose cover the island shows.
                switch MusicController.musicArtwork(from: reply, for: read.asked) {
                case .otherTrack: read.done(.otherTrack)
                case .cover(let img): read.done(.cover(img == nil ? nil : FakeMusic.cover(current)))
                }
            }
        }
        for skips in 1...3 {
            for readAfter in 0...skips { // how many skips happen before the first pending read runs
                let config = "\(skips) skip(s), read runs after \(readAfter)"
                let music = MusicController(listensToPlayers: false)
                let fake = FakeMusic()
                var shownCoverOf: [ObjectIdentifier: String] = [:]
                music.artworkLoader = { _, s, done in fake.pending.append((s, done)) }
                func report(_ title: String) {
                    var s = MusicController.Snapshot(state: "playing")
                    s.title = title; s.artist = "Artist"; s.album = "Album"; s.duration = 200
                    music.apply(s, from: .music)
                }
                let songs = (0...skips).map { "Song \($0)" }
                for song in songs { shownCoverOf[ObjectIdentifier(FakeMusic.cover(song))] = song }
                func check(_ step: String) {
                    if let art = music.artwork {
                        #expect(shownCoverOf[ObjectIdentifier(art)] == music.title,
                                "[\(config)] \(step): \(shownCoverOf[ObjectIdentifier(art)] ?? "?")'s cover shows on \(music.title)")
                    }
                }
                fake.current = songs[0]
                report(songs[0])
                // Music skips ahead before (some of) the reads run; its notification for each song follows.
                for (i, song) in songs.dropFirst().enumerated() {
                    fake.current = song
                    if i + 1 == readAfter { while !fake.pending.isEmpty { fake.runNextRead(); check("read mid-skip") } }
                    // The read can also run between Music moving on and its notification arriving.
                    fake.runNextRead(); check("read before the notification")
                    report(song); check("notification")
                }
                while !fake.pending.isEmpty { fake.runNextRead(); check("late read") }
                // The follow-up report after the notification asks again, and the right cover arrives.
                report(songs.last!)
                while !fake.pending.isEmpty { fake.runNextRead(); check("follow-up read") }
                #expect(music.artwork === FakeMusic.cover(songs.last!), "[\(config)] the track never got its own cover")
            }
        }
    }

    /// Music's artwork reply: a match gives the cover, a track with no artwork gives none, and any difference in
    /// name, artist or album means Music had moved on.
    @Test func musicsArtworkReplyIsCheckedAgainstTheTrackThatAsked() {
        var s = MusicController.Snapshot(state: "playing")
        s.title = "A"; s.artist = "B"; s.album = "C"
        func reply(_ items: [String], data: Data? = nil) -> NSAppleEventDescriptor {
            let d = NSAppleEventDescriptor.list()
            for (i, v) in items.enumerated() { d.insert(NSAppleEventDescriptor(string: v), at: i + 1) }
            if let data { d.insert(NSAppleEventDescriptor(descriptorType: typeData, data: data)!, at: items.count + 1) }
            return d
        }
        let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 4, bitsPerPixel: 32)!.representation(using: .png, properties: [:])
        func isCover(_ r: MusicController.ArtworkFetch) -> Bool { if case .cover(let i) = r { return i != nil }; return false }
        func isNone(_ r: MusicController.ArtworkFetch) -> Bool { if case .cover(let i) = r { return i == nil }; return false }
        func isOther(_ r: MusicController.ArtworkFetch) -> Bool { if case .otherTrack = r { return true }; return false }
        #expect(isNone(MusicController.musicArtwork(from: nil, for: s)))
        #expect(isNone(MusicController.musicArtwork(from: reply([]), for: s)))
        #expect(isNone(MusicController.musicArtwork(from: reply(["A", "B", "C"]), for: s)))
        #expect(isCover(MusicController.musicArtwork(from: reply(["A", "B", "C"], data: png), for: s)))
        for other in [["X", "B", "C"], ["A", "X", "C"], ["A", "B", "X"]] {
            #expect(isOther(MusicController.musicArtwork(from: reply(other, data: png), for: s)), "\(other)")
        }
    }

    /// With the System tab open, each one-second sample published CPU, memory, network, disk and thermal readings and
    /// their graphs one by one: about ten redraws of the whole island a second. A sample now redraws at most once, and a
    /// reading that's already shown (the demo's, set again) redraws nothing.
    @Test @MainActor func theSystemTabRedrawsAtMostOncePerSample() {
        let system = SystemMonitor()
        var changes = 0
        let sub = system.objectWillChange.sink { changes += 1 }
        defer { sub.cancel() }
        let samples = 5
        for _ in 0..<samples { system.sample() }
        #expect(changes <= samples, "\(changes) redraws from \(samples) System samples")
        // (CPU needs its tick counter to move between samples, which a fast loop on a quiet CI runner may not see.)
        #expect(system.memoryHistory.count == samples && system.memoryUsed > 0, "samples not shown")

        let demo = SystemMonitor()
        demo.applyDemo()
        var demoChanges = 0
        let demoSub = demo.objectWillChange.sink { demoChanges += 1 }
        defer { demoSub.cancel() }
        demo.applyDemo()
        #expect(demoChanges == 0, "\(demoChanges) redraws from setting the same demo readings again")
    }

    @Test @MainActor func theHookSeesTimersAndForgetsStoppedOnes() {
        let t = Timer.every(3600) { _ in }
        #expect(RepeatingTimers.active.contains { $0 === t })
        t.invalidate()
        #expect(!RepeatingTimers.active.contains { $0 === t })
    }
}

// MARK: - Apple's volume and brightness HUD (bug 5: lag when it appears)

@Suite("Regression net: handing the center to Apple's HUD")
struct HUDHandoverInvariantTests {
    typealias M = DynamicIsland.Measurement

    /// Apple's island over time: resting, growing to the HUD after `delay`, holding for `hold`, then back.
    static func apple(at t: Double, delay: Double, hold: Double, grown: M, rest: M) -> M? {
        t >= delay && t < delay + hold ? grown : rest
    }

    /// For many HUD timings, sizes and key/event starts: every layout covers what was just measured (Notchy never sits
    /// under Apple's grown island), it never measures faster than 30 times a second, and every burst ends on its own.
    @Test func everyBurstCoversAppleAndEnds() {
        let rest = M(width: 200, bottom: 35, top: 9)
        for grown in [M(width: 300, bottom: 70), M(width: 360, bottom: 35), M(width: 220, bottom: 110)] {
            for delay in [0.0, 0.05, 0.2, 0.5] {
                for hold in [0.0, 0.3, 1.5, 3.0, 6.0] {
                    for key in [true, false] {
                        var h = AppleHUDHandover()
                        for s in stride(from: -3.0, to: 0, by: 0.8) { h.noteSteady(rest, at: s) }
                        // Twice: the second burst starts from a learned size, and Apple's HUD may be bigger this time.
                        let sizes = [grown, M(width: grown.width + 60, bottom: grown.bottom + 20)]
                        for burst in 0..<2 {
                            let grown = sizes[burst]
                            let start = Double(burst) * 20
                            let label = "grown \(grown) delay \(delay) hold \(hold) key \(key) burst \(burst)"
                            let first = Self.apple(at: 0, delay: delay, hold: hold, grown: grown, rest: rest)
                            guard case .apply(let layout, var next)? = h.begin(.volume, at: start, current: first, key: key) else {
                                Issue.record("no layout at the change: \(label)"); continue
                            }
                            if let first { #expect(Self.covers(layout, first), "\(label)") }
                            if burst == 1, key, hold > 0 {
                                // Learned: the key press makes room for Apple's last HUD in the same moment (no lag).
                                #expect(Self.covers(layout, sizes[0]), "no room made at the key press: \(label)")
                            }
                            var t = 0.0
                            var finished = false
                            while t < AppleHUDHandover.maxDuration + 1 {
                                #expect(next >= AppleHUDHandover.fastInterval - 1e-9, "\(label)")
                                t += next
                                let reading = Self.apple(at: t, delay: delay, hold: hold, grown: grown, rest: rest)
                                switch h.sample(reading, at: start + t) {
                                case .apply(let shown, let n):
                                    if let reading { #expect(Self.covers(shown, reading), "\(label) t=\(t)") }
                                    next = n
                                case .finish(let shown):
                                    if let reading { #expect(Self.covers(shown, reading), "\(label) t=\(t)") }
                                    finished = true
                                }
                                if finished { break }
                            }
                            #expect(finished, "the burst never ended: \(label)")
                            #expect(!h.isActive)
                        }
                    }
                }
            }
        }
    }

    static func covers(_ layout: M?, _ reading: M) -> Bool {
        guard let layout else { return false }
        return layout.width >= reading.width && layout.bottom >= reading.bottom
    }
}

// MARK: - Desktop switches (bug 4: the island drifted, shrank and stretched)

@Suite("Regression net: switching desktops holds the island still", .serialized)
struct SpaceSwitchInvariantTests {
    /// Whatever Apple's island reads as mid-slide (missing, tiny, too wide, mid-animation), the regular measurement
    /// changes nothing while a switch is holding, open or closed, at every size.
    @Test @MainActor func passingReadingsNeverMoveTheIsland() async {
        let wild: [DynamicIsland.Measurement?] = [nil, .init(width: 20, bottom: 10), .init(width: 470, bottom: 36),
                                                 .init(width: 200, bottom: 300), .init(width: 120, bottom: 70)]
        for config in IslandConfig.all where config.dynamicIsland && config.screen == .dynamicIsland && config.look == .black {
            try? await Task.sleep(nanoseconds: 1_000_000)
            let vm = IslandSweep.model(config)
            for state in ["idle", "timer-live", "home", "tab-claude"] {
                try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
                IslandSweep.show(state, on: vm)
                let steady = IslandSweep.target(vm, config)
                _ = vm.spaceHold.begin()
                let real = vm.measureIsland
                for reading in wild {
                    vm.measureIsland = { reading }
                    vm.updateIsland()
                    #expect(IslandSweep.target(vm, config) == steady, "[\(config)] \(state): moved for \(String(describing: reading))")
                }
                vm.spaceHold.cancel()
                vm.measureIsland = real
            }
            vm.timer.cancel()
            vm.collapse()
        }
    }
}

/// Demo states that script Apple's island (`apple-hud`, `space-switch`, used back to back by the motion check) hand
/// the screen reader back when they end, even when one starts while the other is still running.
@Suite("Regression net: demo readings of Apple's island end")
struct DemoReaderInvariantTests {
    @Test @MainActor func overlappingDemoReadingsGiveBackTheRealReader() async {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.measureIsland = { DynamicIsland.Measurement(width: 200, bottom: 38) } // the screen
        vm.demoReadIsland(from: { DynamicIsland.Measurement(width: 350, bottom: 84) }, real: vm.demoRealReader, for: 0.15)
        try? await Task.sleep(nanoseconds: 50_000_000)
        // The second starts while the first is still in place: it must keep the screen reader, not the first script.
        vm.demoReadIsland(from: { DynamicIsland.Measurement(width: 80, bottom: 35) }, real: vm.demoRealReader, for: 0.15)
        #expect(vm.measureIsland?()?.width == 80)
        // Both hand back on the main queue at their deadlines; once a later block has run, both have had their turn.
        await drainMainQueue(after: 0.3)
        #expect(vm.measureIsland?()?.width == 200, "still reading a demo script after both ended")
    }
}

// MARK: - Liquid Glass (bug 6: flat gray)

@Suite("Regression net: Liquid Glass is never drawn subdued")
struct GlassInvariantTests {
    /// Whenever the island draws glass, its panel reports an active appearance (AppKit draws glass in an inactive window
    /// as flat gray frost), and Black never changes AppKit's own answer.
    @Test func glassAlwaysDrawsActive() {
        for look in IslandLook.allCases {
            for available in [true, false] {
                for reduce in [true, false] {
                    for raised in [true, false] {
                        let effective = look.effective(glassAvailable: available, reduceTransparency: reduce)
                        let active = IslandLook.keepsWindowActive(look: look, glassAvailable: available, reduceTransparency: reduce)
                        if IslandLook.drawsGlass(look: effective, raised: raised) {
                            #expect(active, "\(look) available \(available) reduce \(reduce)")
                        }
                        if effective == .black { #expect(!active) }
                    }
                }
            }
        }
    }
}

// MARK: - Settings → Home's preview (bug: "Save doesn't reflect, or it's messed up")

@Suite("Regression net: Settings → Home's preview is what the notch shows", .serialized)
struct HomePreviewInvariantTests {
    /// States that change which tiles have something to show (music, a timer, agents, a live game), open and closed.
    static let states = ["home", "music", "timer-live", "agents-live", "sports-live", "home-custom", "brief"]

    /// Seeded layouts with every kind of tile at random sizes and orders, plus the built-in ones, so tiles that hide
    /// land everywhere in the order.
    static var layouts: [HomeLayout] {
        var seed: UInt64 = 0x5eed
        func next() -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(truncatingIfNeeded: seed >> 33)
        }
        var out: [HomeLayout] = [.standard(dynamicIsland: true), .standard(dynamicIsland: false), .demoSample]
        for _ in 0..<12 {
            var tiles = HomeTileKind.allCases.map { kind -> HomeTile in
                let size = kind.sizes[abs(next()) % kind.sizes.count]
                return HomeTile(kind, size, hidesWhenEmpty: next() % 3 != 0)
            }
            for i in stride(from: tiles.count - 1, to: 0, by: -1) { tiles.swapAt(i, abs(next()) % (i + 1)) }
            out.append(HomeLayout(tiles: Array(tiles.prefix(4 + abs(next()) % 10))))
        }
        // Every kind at every size it offers (its first, second… size, or its biggest), with its default hiding: a Small
        // calendar shows on a free day while a Medium, Large or Wide one hides, so the preview must ask per size.
        let most = HomeTileKind.allCases.map(\.sizes.count).max() ?? 1
        for i in 0..<most {
            out.append(HomeLayout(tiles: HomeTileKind.allCases.map { HomeTile($0, $0.sizes[min(i, $0.sizes.count - 1)]) }))
        }
        return out
    }

    /// In every state, at Large on every screen kind, for every layout saved from Settings → Home: the open island packs
    /// exactly the tiles, places and sizes the preview drew, and every tile the preview leaves out is one the notch
    /// leaves out (and says why). Also on a free day (nothing left on the calendar), where a calendar's size decides
    /// whether it shows.
    @Test @MainActor func thePreviewMatchesTheOpenIslandInEveryState() async {
        var failures: [String] = []
        for config in IslandConfig.all where config.size == .large && config.look == .black {
            let vm = IslandSweep.model(config)
            defer { vm.timer.cancel(); vm.dismissTransient(); vm.collapse() }
            for state in Self.states {
              for freeDay in state == "home" || state == "brief" ? [false, true] : [false] {
                try? await Task.sleep(nanoseconds: 1_000_000) // keep the main actor free for other suites
                for layout in Self.layouts {
                    IslandSweep.show(state, on: vm)
                    if freeDay { vm.calendar.applyDemo([]) }
                    let state = freeDay ? "\(state) (free day)" : state
                    // Saved from Settings → Home: the builder's store hands it to the view model.
                    let store = HomeBuilderStore()
                    store.draft = HomeBuilderDraft(saved: layout, dynamicIsland: vm.hasDynamicIsland, weather: vm.homeStandardHasWeather)
                    vm.setHomeLayout(layout)
                    if !vm.isExpanded { vm.expand(allowBrief: false) }
                    vm.tab = .home
                    IslandSweep.measure(vm)
                    let draft = store.draft!
                    let packed = draft.previewArrangement(vm.homeTilesNow, width: vm.largeHomeGridWidth)
                    let preview = packed.items
                    let islandGrid = vm.homeGridArrangement(vm.activeHomeLayout!)
                    let island = islandGrid.items
                    if preview != island {
                        failures.append("[\(config)] \(state): preview \(preview.map(\.id)) ≠ island \(island.map(\.id))")
                    }
                    // The same height too (up to where Home scrolls), including when every tile is hidden.
                    let previewHeight = min(draft.previewGridHeight(arrangedHeight: packed.height), vm.homeGridMaxHeight)
                    if abs(previewHeight - vm.homeGridVisibleHeight(islandGrid)) > 0.5 {
                        failures.append("[\(config)] \(state): preview height \(previewHeight) ≠ island \(vm.homeGridVisibleHeight(islandGrid))")
                    }
                    let shown = Set(island.map(\.id))
                    for hidden in draft.hiddenTiles(vm.homeTilesNow) {
                        if shown.contains(hidden.tile.identity) { failures.append("[\(config)] \(state): \(hidden.tile.identity) marked hidden but shows") }
                        if hidden.reason.isEmpty { failures.append("[\(config)] \(state): \(hidden.tile.identity) hidden without a reason") }
                    }
                    vm.collapse()
                }
              }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(8))")
    }
}

/// The demo read the person's settings (notch size, tabs, saved shelf, muted apps) and wrote to them: a click on a demo
/// switch, a mute or a dropped file landed in the person's settings, where a running Notchy picked it up. The demo now
/// has a settings store of its own, emptied at every start, and every setting in the app goes through `AppDefaults`.
@Suite("Regression net: the demo never reads or changes your settings", .serialized)
struct DemoSettingsInvariantTests {
    @Test func theDemosSettingsShareNothingWithYours() {
        #expect(AppDefaults.make(demo: false) === UserDefaults.standard, "the app itself must use your settings")
        let suite = "dev.notchisland.app.demo.tests.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let key = "demoSettingsProbe.\(UUID().uuidString)"
        UserDefaults.standard.set("yours", forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let demo = AppDefaults.make(demo: true, suite: suite)
        #expect(demo !== UserDefaults.standard)
        #expect(demo.object(forKey: key) == nil, "the demo read your setting")
        demo.set("demo", forKey: key + ".written")
        #expect(UserDefaults.standard.object(forKey: key + ".written") == nil, "the demo's change reached your settings")
        #expect(UserDefaults.standard.string(forKey: key) == "yours", "the demo changed your setting")
        // Every start is a clean one: nothing from an earlier demo carries over.
        #expect(AppDefaults.make(demo: true, suite: suite).object(forKey: key + ".written") == nil)
    }

    /// Every setting the app reads or writes goes through `AppDefaults.store`, so none can skip the demo's store.
    @Test func everySettingGoesThroughTheAppsStore() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" && $0.lastPathComponent != "AppDefaults.swift" }
        #expect(files.count > 50, "found no sources at \(sources.path)")
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (n, line) in lines.enumerated() {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                let code = line.replacingOccurrences(of: " ", with: "")
                let banned = [#"UserDefaults\??\.standard"#, #"UserDefaults\??=\.standard"#, #"UserDefaults\(\)"#,
                              #"(defaults|from|to|store):\.standard\b"#]
                let skipsStore = banned.contains { code.range(of: $0, options: .regularExpression) != nil }
                    || (code.contains("@AppStorage(") && !code.contains("store:AppDefaults.store"))
                #expect(!skipsStore, "\(file.lastPathComponent):\(n + 1) skips AppDefaults.store: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
}

/// Controls in the demo reached the real Mac: play drove the real Spotify (and then showed its track), a question went
/// to a real AI that could add calendar events or start T3 Code chats, Check Now could replace the app, and Launch at
/// login, Allow All, the mic, Bluetooth, Join and file drops all acted for real. Every action that reaches outside
/// Notchy now stops first in the demo. (`isDemoMode` comes from the command line, so this checks each action's guard.)
@Suite("Regression net: the demo's controls never reach the Mac")
struct DemoControlsInvariantTests {
    /// (file, the action's first line): each must refuse in the demo before doing anything.
    static let fenced: [(String, String)] = [
        ("AssistantService.swift", "func saveKey("), ("AssistantService.swift", "func removeKey("),
        ("AssistantService.swift", "func testConnection("),
        ("AssistantActions.swift", "func createEvent("), ("AssistantActions.swift", "func deleteEvent("),
        ("SystemServices.swift", "func requestAccess("), ("SystemServices.swift", "static func join("),
        ("UpdateService.swift", "func check(userInitiated"), ("UpdateService.swift", "func install(_ release"),
        ("UpdateService.swift", "func loadReleases("), ("UpdateService.swift", "private func schedule("),
        ("NotchViewModel.swift", "func toggleLaunchAtLogin("), ("NotchViewModel.swift", "func openAccessibilitySettings("),
        ("HUDServices.swift", "static func requestTrust("), ("Permissions.swift", "static func requestAll("),
        ("VoiceService.swift", "func start(stillWanted"), ("BluetoothService.swift", "func toggleConnection("),
        ("AgentsService.swift", "func send(_ text"), ("AgentsService.swift", "func startThread("),
        ("AgentsService.swift", "func openInT3("), ("AgentsService.swift", "func addFolder("),
        ("WeatherService.swift", "func requestLocation("), ("FileShelf.swift", "func airDrop("),
    ]

    @Test func everyActionThatReachesTheMacStopsInTheDemo() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/NotchIsland")
        for (file, signature) in Self.fenced {
            let lines = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8).components(separatedBy: "\n")
            let starts = lines.indices.filter { lines[$0].contains(signature) }
            #expect(starts.count == 1, "\(file): \(signature) found \(starts.count) times")
            guard let start = starts.first else { continue }
            // The guard comes first, as code (not a comment): within the next few lines, before any real work.
            let head = lines[start...min(start + 4, lines.count - 1)].map { $0.components(separatedBy: "//").first ?? "" }
            #expect(head.contains { ($0.contains("guard ") && $0.contains("!isDemoMode")) || $0.contains("if !isDemoMode") },
                    "\(file): \(signature) acts in the demo")
        }
        // The rest is wired in the middle of bigger functions: the demo's music follows no real player, a question
        // gets the sample answer before any engine is asked, and drops never act on the files.
        let wiring: [(String, String)] = [
            ("NotchViewModel.swift", "music = MusicController(listensToPlayers: readsMac)"),
            ("AssistantService.swift", "if isDemoMode { finish(text: Self.demoAnswer"),
            ("NotchViewModel.swift", "if isDemoMode, [.airDrop, .compress, .copyPath, .mail].contains(action)"),
            ("SettingsView.swift", "let state = isDemoMode ? .granted : realState()"),
        ]
        for (file, snippet) in wiring {
            let text = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
            #expect(text.contains(snippet), "\(file) lost its demo wiring: \(snippet)")
        }
        let send = try String(contentsOf: dir.appendingPathComponent("AssistantService.swift"), encoding: .utf8)
        if let demo = send.range(of: "if isDemoMode { finish(text: Self.demoAnswer"), let ask = send.range(of: "self.engine(kind).ask(") {
            #expect(demo.lowerBound < ask.lowerBound, "a demo question reaches a real engine first")
        }
    }

    /// The demo's music has no real player (see the wiring above): play and pause change the sample track only.
    @Test @MainActor func theDemosMusicNeverReachesARealPlayer() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        DemoData.apply(to: vm)
        #expect(!vm.music.listensToPlayers, "the demo follows the real players")
        #expect(!NotchViewModel.readsMac(demo: true, isolatedForTests: false), "the demo's music would follow the real players")
        let playing = vm.music.isPlaying
        vm.music.playPause()
        #expect(vm.music.isPlaying == !playing && vm.music.title == "Midnight Drive", "play didn't change only the sample")
        vm.music.playPause()
        #expect(vm.music.isPlaying == playing)
    }
}
