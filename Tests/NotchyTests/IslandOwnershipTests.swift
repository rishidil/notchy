import Foundation
import Testing
@testable import NotchIsland

@Suite("Island ownership")
struct IslandOwnershipTests {
    typealias Item = IslandOwnership.Item
    typealias Native = IslandOwnership.Native
    private func owner(_ item: Item, island: Bool = true, native: Native = .init()) -> IslandOwnership.Owner {
        IslandOwnership.owner(of: item, hasDynamicIsland: island, native: native)
    }
    private static let destinations: [IslandStatus.Destination?] = [nil, .timer, .claude, .agents]

    /// `apple`: true / false once the maker record is read, nil when it couldn't be.
    /// `classUnknown`: the device gave no usable class of device, so only the maker ID and the name are left.
    private func device(_ kind: BluetoothService.Kind, _ name: String = "Thing", apple: Bool? = nil,
                        classUnknown: Bool = false) -> BluetoothService.Device {
        let role: BluetoothService.AudioRole?
        switch kind {
        case .airpods, .airpodsPro, .airpodsMax, .headphones: role = .headphones
        case .speaker: role = .speaker
        default: role = .other
        }
        return .init(id: "aa", name: name, isConnected: true, kind: kind, battery: .init(main: 80), isAppleVendor: apple,
                     audioRole: classUnknown ? nil : role)
    }

    /// A device built the way the Bluetooth service builds it: class bits, name and maker ID in, ownership out.
    private func owned(_ name: String, major: Int, minor: Int, vendor: Int?, source: Int? = 1) -> IslandOwnership.Item {
        let apple = vendor.flatMap { BluetoothService.isAppleVendor(id: $0, source: source) }
        let d = BluetoothService.makeDevice(id: "aa", name: name, isConnected: true, major: major, minor: minor,
                                            isAppleVendor: apple)
        return IslandOwnership.item(for: d)
    }

    @Test func theMakersIDDecidesNotTheName() {
        // Renamed AirPods and Beats headphones still come from Apple, so Apple's island announces them.
        for kind in [BluetoothService.Kind.headphones, .airpods, .airpodsPro, .airpodsMax] {
            #expect(IslandOwnership.item(for: device(kind, "Sam's Earbuds", apple: true)) == .headphonesConnected)
        }
        // A known non-Apple maker is never Apple-owned, whatever the name says.
        for kind in [BluetoothService.Kind.headphones, .airpods, .airpodsPro, .airpodsMax] {
            #expect(IslandOwnership.item(for: device(kind, "Beats AirPods Pro", apple: false)) == .deviceConnected)
        }
        // The name is only the fallback when the class and the ID are both unknown.
        #expect(IslandOwnership.item(for: device(.headphones, "Beats Studio Pro", classUnknown: true)) == .headphonesConnected)
        #expect(IslandOwnership.item(for: device(.airpodsPro, "AirPods Pro", classUnknown: true)) == .headphonesConnected)
        #expect(IslandOwnership.item(for: device(.headphones, "Sam's Earbuds", classUnknown: true)) == .deviceConnected)
        // A known class without a readable maker ID doesn't fall back to the name.
        #expect(IslandOwnership.item(for: device(.airpodsPro, "AirPods Pro")) == .deviceConnected)
        // Not Apple: Notchy announces them.
        #expect(IslandOwnership.item(for: device(.headphones, "Sony WH-1000XM5")) == .deviceConnected)
        #expect(IslandOwnership.item(for: device(.headphones, "Sony WH-1000XM5", apple: false)) == .deviceConnected)
        // Speakers stay Notchy's, Beats or not: it isn't confirmed that Apple's island announces them.
        for apple in [true, false, nil] as [Bool?] {
            #expect(IslandOwnership.item(for: device(.speaker, "Beats Pill", apple: apple)) == .deviceConnected)
            #expect(IslandOwnership.item(for: device(.speaker, "JBL Flip", apple: apple)) == .deviceConnected)
        }
        // Apple's other gear isn't announced in Apple's island either, so it stays with Notchy.
        for kind in [BluetoothService.Kind.keyboard, .mouse, .trackpad, .phone, .computer, .controller, .other] {
            #expect(IslandOwnership.item(for: device(kind, "Apple thing", apple: true)) == .deviceConnected)
        }
        // A renamed pair is hidden at the notch, a renamed non-Apple one is shown.
        #expect(!NotchViewModel.admits(.device(device(.headphones, "Earbuds", apple: true)), hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.admits(.device(device(.headphones, "Earbuds", apple: false)), hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.admits(.device(device(.headphones, "Earbuds")), hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.admits(.device(device(.headphones, "Earbuds", apple: true)), hasDynamicIsland: false, native: .init()))
    }

    @Test func vendorIDsAreReadByTheirSource() {
        #expect(BluetoothService.isAppleVendor(id: 0x004C, source: 1) == true)
        #expect(BluetoothService.isAppleVendor(id: 0x004C, source: nil) == true)
        #expect(BluetoothService.isAppleVendor(id: 0x05AC, source: 2) == true)
        #expect(BluetoothService.isAppleVendor(id: 0x05AC, source: 1) == false)
        #expect(BluetoothService.isAppleVendor(id: 0x004C, source: 2) == false)
        #expect(BluetoothService.isAppleVendor(id: 0x054C, source: 2) == false) // Sony
        #expect(BluetoothService.isAppleVendor(id: 0x004C, source: 7) == nil) // unknown numbering: ask the name
    }

    @Test func withoutAppleIslandNotchyOwnsEverything() {
        for item in Item.allCases {
            for live in Self.destinations {
                for pending in Self.destinations {
                    #expect(owner(item, island: false, native: .init(live: live, pending: pending)) == .notchy)
                }
            }
        }
        // Music is still a live activity, with its own artwork, whenever it plays.
        #expect(NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: false, lyricsInNotch: false, lyricSynced: false))
    }

    @Test func appleOwnsWhatMacOSShowsThere() {
        for item in [Item.music, .volumeHUD, .brightnessHUD, .headphonesConnected] {
            #expect(owner(item) == .apple)
            #expect(owner(item, native: .init(live: .timer)) == .apple)
        }
        // Playing music shows no Notchy activity, even with a Live Activity in Apple's island.
        #expect(!NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: true, lyricsInNotch: false, lyricSynced: false))
        // The lyric is Notchy's own extra (Apple's island has none), and only while there's a synced line.
        #expect(owner(.lyricLine) == .notchy)
        #expect(NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: true, lyricsInNotch: true, lyricSynced: true))
    }

    @Test func onlyAirPodsAndBeatsHeadphonesAreAppleOwned() {
        for kind in [BluetoothService.Kind.airpods, .airpodsPro, .airpodsMax] {
            #expect(IslandOwnership.item(for: device(kind, apple: true)) == .headphonesConnected)
        }
        #expect(IslandOwnership.item(for: device(.headphones, "Beats Studio Pro", apple: true)) == .headphonesConnected)
        // Everything else connects without an announcement in Apple's island: Notchy keeps its pop-up.
        let others: [BluetoothService.Kind] = [.headphones, .speaker, .keyboard, .mouse, .trackpad, .phone, .controller,
                                                      .computer, .other]
        for kind in others {
            let d = device(kind, "Sony WH-1000XM5")
            #expect(IslandOwnership.item(for: d) == .deviceConnected)
            #expect(NotchViewModel.admits(.device(d), hasDynamicIsland: true, native: .init()))
        }
        #expect(!NotchViewModel.admits(.device(device(.airpodsPro, "AirPods Pro", apple: true)), hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.admits(.device(device(.airpodsPro, "AirPods Pro", apple: true)), hasDynamicIsland: false, native: .init()))
    }

    @Test func theBluetoothClassDecidesOwnershipNotTheName() {
        let apple = 0x004C, sony = 0x012D
        // Normal AirPods (headset 0x01 / headphones 0x06) are Apple's, with or without their usual name.
        #expect(owned("AirPods Pro", major: 0x04, minor: 0x06, vendor: apple) == .headphonesConnected)
        #expect(owned("Sam's AirPods", major: 0x04, minor: 0x01, vendor: apple) == .headphonesConnected)
        #expect(owned("AirPods", major: 0x04, minor: 0x02, vendor: apple) == .headphonesConnected)
        // Apple headphones renamed "Mouse" are still Apple's (the name would have made them a mouse).
        let renamed = BluetoothService.makeDevice(id: "aa", name: "Mouse", isConnected: true, major: 0x04, minor: 0x06,
                                                  isAppleVendor: true)
        #expect(renamed.kind == .mouse) // the icon follows the name...
        #expect(renamed.audioRole == .headphones) // ...the role follows the class
        #expect(IslandOwnership.item(for: renamed) == .headphonesConnected)
        #expect(!NotchViewModel.admits(.device(renamed), hasDynamicIsland: true, native: .init()))
        // A Beats speaker renamed "AirPods" stays Notchy's (it's a loudspeaker 0x05, not headphones).
        let speaker = BluetoothService.makeDevice(id: "aa", name: "AirPods", isConnected: true, major: 0x04, minor: 0x05,
                                                  isAppleVendor: true)
        #expect(speaker.kind == .airpods)
        #expect(speaker.audioRole == .speaker)
        #expect(IslandOwnership.item(for: speaker) == .deviceConnected)
        #expect(NotchViewModel.admits(.device(speaker), hasDynamicIsland: true, native: .init()))
        // Non-Apple headphones, however named, stay Notchy's.
        #expect(owned("Sony WH-1000XM5", major: 0x04, minor: 0x06, vendor: sony) == .deviceConnected)
        #expect(owned("AirPods Max", major: 0x04, minor: 0x06, vendor: sony) == .deviceConnected)
        // Beats speaker, portable and hi-fi audio: Notchy's.
        #expect(owned("Beats Pill+", major: 0x04, minor: 0x05, vendor: apple) == .deviceConnected)
        #expect(owned("Beats Pill+", major: 0x04, minor: 0x07, vendor: apple) == .deviceConnected)
        #expect(owned("Beats Pill+", major: 0x04, minor: 0x0A, vendor: nil) == .deviceConnected)
        // Apple's keyboards and mice (major 0x05 peripheral), even with a headphone-ish name.
        #expect(owned("AirPods keyboard", major: 0x05, minor: 0x10, vendor: apple) == .deviceConnected)
        // Class unreadable (0) and maker unknown: the name is the last resort. Maker known: the name is ignored.
        #expect(owned("AirPods Pro", major: 0, minor: 0, vendor: nil) == .headphonesConnected)
        #expect(owned("Beats Studio", major: 0, minor: 0, vendor: nil) == .headphonesConnected)
        #expect(owned("Sam's Earbuds", major: 0, minor: 0, vendor: nil) == .deviceConnected)
        #expect(owned("AirPods Pro", major: 0, minor: 0, vendor: sony) == .deviceConnected)
    }

    @Test func theNameFallbackOnlyRecognizesAirPodsAndBeatsHeadphones() {
        for name in ["Sam's AirPods Pro", "AirPods", "AirPods Max", "Beats Studio Pro", "Beats Solo 3", "Beats Fit Pro",
                     "Beats Flex", "Powerbeats Pro", "Beats Studio Buds", "Beats X", "beats solo4"] {
            #expect(owned(name, major: 0, minor: 0, vendor: nil) == .headphonesConnected, "\(name)")
        }
        // Anything that could be a speaker, or only contains "beats", keeps Notchy's pop-up.
        for name in ["Heartbeats Speaker", "Beats Pill", "Beats Pill+", "Beats Pill AirPods", "Heartbeats", "Beats",
                     "Beats Speaker", "Drumbeats", "Beatsmith", "Sam's Earbuds", "JBL Flip"] {
            #expect(owned(name, major: 0, minor: 0, vendor: nil) == .deviceConnected, "\(name)")
        }
    }

    @Test func aHeadphoneConnectionThatAppleShowsIsNeverRecordedAsAnnounced() {
        let airpods = device(.airpodsPro, "AirPods Pro", apple: true)
        let sony = device(.headphones, "Sony WH-1000XM5")
        // On a Mac with Apple's island, Apple's island shows AirPods: Notchy shows nothing, so it's not announced.
        #expect(!NotchViewModel.showsDevicePopup(airpods, isExpanded: false, hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.showsDevicePopup(sony, isExpanded: false, hasDynamicIsland: true, native: .init()))
        // Without Apple's island Notchy shows it, unless the open island has no room.
        #expect(NotchViewModel.showsDevicePopup(airpods, isExpanded: false, hasDynamicIsland: false, native: .init()))
        #expect(!NotchViewModel.showsDevicePopup(airpods, isExpanded: true, hasDynamicIsland: false, native: .init()))
        // A pop-up that never showed leaves the connection free to be announced when it really can be.
        var announcer = DeviceAnnouncer()
        #expect(announcer.connected("aa", sinceLaunch: 60) == .verify)
        let stillThere = announcer.verified("aa", stillConnected: true)
        #expect(stillThere)
        if NotchViewModel.showsDevicePopup(airpods, isExpanded: false, hasDynamicIsland: true, native: .init()) { announcer.shown("aa") }
        #expect(announcer.connected("aa", sinceLaunch: 60) == .verify)
    }

    @Test func audioRolesFollowTheBluetoothClass() {
        let roles: [(Int, Int, BluetoothService.AudioRole?)] = [
            (0x04, 0x01, .headphones), (0x04, 0x02, .headphones), (0x04, 0x06, .headphones),
            (0x04, 0x05, .speaker), (0x04, 0x07, .speaker), (0x04, 0x0A, .speaker), (0x04, 0x0F, .speaker),
            (0x04, 0x08, .other), (0x04, 0x09, .other), (0x04, 0x04, .other),
            (0x04, 0x00, nil), (0, 0, nil), (0x1F, 0, nil),
            (0x05, 0x10, .other), (0x02, 0x03, .other), (0x01, 0x03, .other),
        ]
        for (major, minor, role) in roles {
            #expect(BluetoothService.audioRole(major: major, minor: minor) == role, "major \(major) minor \(minor)")
        }
    }

    @Test func liveActivityHidesNotchysCopyOnlyWhileMacOSShowsItOrIsAboutTo() {
        // Nothing accepted yet, or rejected / dismissed: Notchy shows it itself.
        for item in [Item.timer, .agentsNeedYou, .agentsRunning, .aiWorking] {
            #expect(owner(item) == .notchy)
        }
        for native in [Native(live: .timer), Native(pending: .timer)] { #expect(owner(.timer, native: native) == .liveActivity) }
        for native in [Native(live: .agents), Native(pending: .agents)] {
            #expect(owner(.agentsNeedYou, native: native) == .liveActivity)
            #expect(owner(.agentsRunning, native: native) == .liveActivity)
        }
        for native in [Native(live: .claude), Native(pending: .claude)] { #expect(owner(.aiWorking, native: native) == .liveActivity) }
        // A Live Activity only covers what it shows: a timer there doesn't hide an agent that needs you.
        #expect(owner(.agentsNeedYou, native: .init(live: .timer)) == .notchy)
        #expect(owner(.agentsNeedYou, native: .init(live: .claude)) == .notchy)
        #expect(owner(.timer, native: .init(live: .agents)) == .notchy)
        #expect(owner(.aiWorking, native: .init(live: .agents)) == .notchy)
    }

    @Test func notchysOwnMomentsStayNotchys() {
        for item in [Item.timerDone, .voice, .notification, .batteryReminder, .sports, .meetingSoon, .otherPopUp, .deviceConnected, .lyricLine] {
            #expect(owner(item, native: .init(live: .timer, pending: .agents)) == .notchy)
            #expect(owner(item) == .notchy)
        }
    }

    @Test func theChargerPopUpNeverSitsUnderApplesChargingIsland() {
        // Apple's island shows its own charging pill when the charger goes in; Notchy's pop-up drew under it
        // (two batteries, one blurred and cut off). Apple's island owns it; Macs without one keep Notchy's.
        #expect(owner(.battery) == .apple)
        #expect(owner(.battery, native: .init(live: .timer, pending: .agents)) == .apple)
        #expect(!NotchViewModel.admits(.battery, hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.admits(.battery, hasDynamicIsland: false, native: .init()))
        #expect(activity { $0.transient = .battery } == .none)
        #expect(activity { $0.hasDynamicIsland = false; $0.transient = .battery } == .battery(level: 100, onAC: false))
    }

    @Test func everyItemHasADecision() {
        // A new item must be placed deliberately: this fails to compile in `owner(of:)` if it isn't, and this keeps the
        // count in step with the table.
        #expect(Item.allCases.count == 18)
    }

    @Test func popUpsMapToTheirOwner() {
        func note(_ bundle: String, _ title: String = "t") -> NotificationItem {
            NotificationItem(id: 1, bundleID: bundle, title: title, subtitle: "", body: "")
        }
        // Call banners (ringing, missed, voicemail) can't be told apart, so none are hidden.
        for bundle in ["com.apple.FaceTime", "com.apple.TelephonyUtilities", "com.apple.mail"] {
            #expect(IslandOwnership.item(for: .notification(note(bundle))) == .notification)
            #expect(NotchViewModel.admits(.notification(note(bundle, "Missed call")), hasDynamicIsland: true, native: .init()))
        }
        #expect(IslandOwnership.item(for: .hud(.volume)) == .volumeHUD)
        #expect(IslandOwnership.item(for: .hud(.brightness)) == .brightnessHUD)
        #expect(IslandOwnership.item(for: .battery) == .battery)
        #expect(IslandOwnership.item(for: .timerDone) == .timerDone)
        // "An agent needs you" is an ordinary pop-up, so a Live Activity can't hide it.
        #expect(IslandOwnership.item(for: .toast(symbol: "x", text: "y", tint: .orange)) == .otherPopUp)
        #expect(NotchViewModel.admits(.toast(symbol: "x", text: "y", tint: .orange), hasDynamicIsland: true,
                                      native: .init(live: .agents)))
    }

    // MARK: What shows in the band (NotchViewModel.activity)

    private func activity(_ edit: (inout NotchViewModel.ActivityInputs) -> Void) -> LiveActivity {
        var i = NotchViewModel.ActivityInputs(transient: nil, hasDynamicIsland: true)
        edit(&i)
        return NotchViewModel.activity(i)
    }

    @Test func anAgentThatNeedsYouShowsWhileTheTimerIsInApplesIsland() {
        let shown = activity { $0.native = .init(live: .timer); $0.timerActive = true; $0.agentsWaiting = 1; $0.agentsRunning = 2 }
        #expect(shown == .agents(running: 2, waiting: 1))
        // The timer alone: Apple's island has it, Notchy shows nothing.
        #expect(activity { $0.native = .init(live: .timer); $0.timerActive = true } == .none)
        // Not accepted: Notchy shows the timer itself.
        #expect(activity { $0.timerActive = true } == .timer)
        // Without Apple's island nothing is hidden.
        #expect(activity { $0.hasDynamicIsland = false; $0.native = .init(live: .timer); $0.timerActive = true } == .timer)
    }

    @Test func connectingDevicesFollowTheirOwner() {
        let airpods = device(.airpodsPro, "AirPods Pro", apple: true)
        let keyboard = device(.keyboard, "Magic Keyboard")
        #expect(activity { $0.transient = .device(airpods) } == .none)
        #expect(activity { $0.transient = .device(keyboard) } == .device(keyboard))
        #expect(activity { $0.hasDynamicIsland = false; $0.transient = .device(airpods) } == .device(airpods))
        // Apple's island flipping on closes a pop-up that's already on screen (the view model dismisses it when
        // `admits` turns false).
        #expect(NotchViewModel.admits(.device(airpods), hasDynamicIsland: false, native: .init()))
        #expect(!NotchViewModel.admits(.device(airpods), hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.admits(.device(keyboard), hasDynamicIsland: true, native: .init()))
        #expect(!NotchViewModel.admits(.hud(.volume), hasDynamicIsland: true, native: .init()))
    }

    @Test func notchysOwnMomentsShowBesideLiveActivities() {
        let live = Native(live: .timer)
        #expect(activity { $0.native = live; $0.listening = true; $0.timerActive = true } == .listening)
        #expect(activity { $0.native = live; $0.transient = .timerDone } == .timerDone)
        let line = SportsLine(symbol: "s", text: "t")
        #expect(activity { $0.native = live; $0.timerActive = true; $0.sports = line } == .sports(line))
        #expect(activity { $0.native = live; $0.timerActive = true; $0.eventMinutes = 5 } == .event(minutes: 5))
    }

    @Test func ongoingActivityPicksWhatIsLeft() {
        let line = SportsLine(symbol: "s", text: "t")
        // The timer leads when Notchy shows it (it did before too).
        #expect(NotchViewModel.ongoingActivity(.init(timer: true, agentsWaiting: 1, music: true)) == .timer)
        // Timer in Apple's island: the state omits it, so an agent that needs you still shows in Notchy.
        #expect(NotchViewModel.ongoingActivity(.init(timer: false, agentsWaiting: 1, agentsRunning: 1))
                == .agents(running: 1, waiting: 1))
        // Everything covered by Live Activities: nothing in Notchy's band, but the rest still shows.
        #expect(NotchViewModel.ongoingActivity(.init(sports: line)) == .sports(line))
        #expect(NotchViewModel.ongoingActivity(.init()) == LiveActivity.none)
    }

    // MARK: The hand-over to Apple's island

    /// A clock the tests drive by hand: nothing here waits for real time, so a loaded CI machine can't make it flaky.
    @MainActor
    private final class ManualClock {
        private struct Waiter { let id: Int; let deadline: Duration; let continuation: CheckedContinuation<Void, Error> }
        private var now = Duration.zero
        private var nextID = 0
        private var waiters: [Waiter] = []
        var sleepers: Int { waiters.count }
        /// How many sleeps have begun, ever (a cancelled one may still be listed in `sleepers` for a moment).
        var sleepsBegun: Int { nextID }

        func sleep(for duration: Duration) async throws {
            nextID += 1
            let id = nextID
            let deadline = now + duration
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        waiters.append(Waiter(id: id, deadline: deadline, continuation: continuation))
                    }
                }
            } onCancel: {
                Task { @MainActor [self] in cancel(id) }
            }
        }

        private func cancel(_ id: Int) {
            guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
            waiters.remove(at: index).continuation.resume(throwing: CancellationError())
        }

        /// Moves time forward, wakes every sleeper whose time came, and lets what they trigger finish.
        func advance(_ duration: Duration) async {
            now += duration
            let due = waiters.filter { $0.deadline <= now }
            waiters.removeAll { $0.deadline <= now }
            for waiter in due { waiter.continuation.resume() }
            for _ in 0..<20 { await Task.yield() }
        }
    }

    @MainActor
    private final class Fake: IslandPublishing {
        var reject = false
        var holdUpdate = false
        var gate: CheckedContinuation<Void, Never>?
        /// The session's clock, so a held call can tell when the session's watch on it has begun.
        var clock: ManualClock?
        private var watchBegins = 0
        var onDismiss: (() -> Void)?
        var ended = 0
        enum Rejected: Error { case no }
        func start(_ status: IslandStatus, dismissed: @escaping () -> Void) throws {
            if reject { throw Rejected.no }
            onDismiss = dismissed
        }
        func update(_ status: IslandStatus) async {
            // The session starts watching this call (a sleep on its clock) just before making it, in a task of its own
            // that can only run once this call is waiting.
            watchBegins = (clock?.sleepsBegun ?? 0) + 1
            if holdUpdate { await withCheckedContinuation { gate = $0 } }
        }
        func end() async { ended += 1 }
        func release() { holdUpdate = false; gate?.resume(); gate = nil }
        /// Waits for the held call to begin and for the session to be watching it, so moving the clock on afterwards
        /// always reaches that watch (on a busy machine the watch's task can start after this test looks).
        func waitForGate() async {
            #expect(await waitUntil { self.gate != nil && (self.clock?.sleepsBegun ?? 0) >= self.watchBegins },
                    "the call never began")
        }
    }

    /// What the view model would hold: the session's two callbacks.
    @MainActor
    private final class Mirror {
        var native = Native()
        let session: IslandActivitySession
        let clock = ManualClock()
        init(_ fake: Fake, limit: Duration = .seconds(3)) {
            var box: Mirror?
            let clock = clock
            session = IslandActivitySession(publisher: fake, pendingLimit: limit,
                                            onChange: { box?.native.live = $0 }, onPending: { box?.native.pending = $0 },
                                            sleeper: { try await clock.sleep(for: $0) })
            fake.clock = clock
            box = self
        }
    }

    private func band(_ native: Native, timer: Bool = false, waiting: Int = 0) -> LiveActivity {
        var i = NotchViewModel.ActivityInputs(transient: nil, hasDynamicIsland: true)
        i.native = native
        i.timerActive = timer
        i.agentsWaiting = waiting
        i.agentsRunning = waiting
        return NotchViewModel.activity(i)
    }

    @MainActor @Test func aRequestHidesNotchysCopyFromTheMomentItIsWanted() async {
        let fake = Fake()
        let mirror = Mirror(fake)
        // Before the request even runs, the timer is already Apple's: no frame shows it in both places.
        mirror.session.set(.timer(.timer, end: Date().addingTimeInterval(300)), timerID: UUID())
        #expect(mirror.native == .init(pending: .timer))
        #expect(band(mirror.native, timer: true) == .none)
        await mirror.session.settle()
        #expect(mirror.native == .init(live: .timer))
        #expect(band(mirror.native, timer: true) == .none)
        await mirror.session.stop()
    }

    @MainActor @Test func aRejectedRequestGivesTheTimerBackWithNothingLost() async {
        let fake = Fake()
        fake.reject = true
        let mirror = Mirror(fake)
        mirror.session.set(.timer(.timer, end: Date().addingTimeInterval(300)), timerID: UUID())
        #expect(band(mirror.native, timer: true) == .none) // held back while the request is out
        await mirror.session.settle()
        #expect(mirror.native == Native())
        #expect(band(mirror.native, timer: true) == .timer)
        await mirror.session.stop()
    }

    @MainActor @Test func aDismissedActivityGivesItsActivityBack() async {
        let fake = Fake()
        let mirror = Mirror(fake)
        mirror.session.set(.timer(.timer, end: Date().addingTimeInterval(300)), timerID: UUID())
        await mirror.session.settle()
        fake.onDismiss?()
        await mirror.session.settle()
        #expect(mirror.native == Native())
        #expect(band(mirror.native, timer: true) == .timer)
        await mirror.session.stop()
    }

    @MainActor @Test func switchingWhatIsLiveNeverShowsItTwice() async {
        let fake = Fake()
        let mirror = Mirror(fake)
        mirror.session.set(.agents(running: 1, waiting: 0))
        await mirror.session.settle()
        #expect(mirror.native == .init(live: .agents))
        fake.holdUpdate = true
        mirror.session.set(.timer(.timer, end: Date().addingTimeInterval(300)), timerID: UUID())
        await fake.waitForGate()
        // The update is in flight: agents are still in Apple's island and the timer is on its way there.
        #expect(mirror.native == .init(live: .agents, pending: .timer))
        #expect(band(mirror.native, timer: true, waiting: 1) == .none)
        fake.release()
        await mirror.session.settle()
        #expect(mirror.native == .init(live: .timer))
        // Now the timer is Apple's and an agent that needs you shows beside it.
        #expect(band(mirror.native, timer: true, waiting: 1) == .agents(running: 1, waiting: 1))
        await mirror.session.stop()
    }

    @MainActor @Test func aRequestThatNeverAnswersIsGivenBackAfterTheLimit() async {
        let fake = Fake()
        let mirror = Mirror(fake)
        mirror.session.set(.agents(running: 1, waiting: 0))
        await mirror.session.settle()
        fake.holdUpdate = true
        mirror.session.set(.timer(.timer, end: Date().addingTimeInterval(300)), timerID: UUID())
        await fake.waitForGate()
        #expect(mirror.native.pending == .timer)
        await mirror.clock.advance(.seconds(2))
        #expect(mirror.native == .init(live: .agents, pending: .timer)) // still inside the hold
        await mirror.clock.advance(.seconds(1))
        // macOS hasn't answered: Notchy shows its own timer again, and no longer counts the old activity as current.
        #expect(mirror.native == .init())
        #expect(band(mirror.native, timer: true) == .timer)
        fake.release()
        await mirror.session.settle()
        #expect(mirror.native == .init(live: .timer))
        await mirror.session.stop()
    }

    @MainActor @Test func aRejectedOrDismissedLiveActivityFallsBackToNotchy() async {
        let end = Date().addingTimeInterval(300)
        for reject in [true, false] {
            let fake = Fake()
            fake.reject = reject
            let mirror = Mirror(fake)
            mirror.session.set(.timer(.timer, end: end), timerID: UUID())
            await mirror.session.settle()
            if reject {
                #expect(mirror.native.live == nil)
            } else {
                #expect(mirror.native.live == .timer)
                #expect(owner(.timer, native: mirror.native) == .liveActivity)
                fake.onDismiss?() // swiped away
                await mirror.session.settle()
                #expect(mirror.native.live == nil)
            }
            #expect(mirror.native.pending == nil)
            #expect(owner(.timer, native: mirror.native) == .notchy)
            await mirror.session.stop()
        }
    }

    // MARK: Pending bookkeeping

    /// Records every callback, in order.
    @MainActor
    private final class Log {
        var pending: [IslandStatus.Destination?] = []
        var live: [IslandStatus.Destination?] = []
        let session: IslandActivitySession
        let clock = ManualClock()
        init(_ fake: Fake, limit: Duration = .seconds(3)) {
            var box: Log?
            let clock = clock
            session = IslandActivitySession(publisher: fake, pendingLimit: limit,
                                            onChange: { box?.live.append($0) }, onPending: { box?.pending.append($0) },
                                            sleeper: { try await clock.sleep(for: $0) })
            fake.clock = clock
            box = self
        }
    }

    private let end = Date().addingTimeInterval(300)

    @MainActor @Test func aNewDestinationAfterARejectionReportsOnlyTheNewOne() async {
        let fake = Fake()
        fake.reject = true
        let log = Log(fake)
        log.session.set(.timer(.timer, end: end), timerID: UUID())
        await log.session.settle()
        #expect(log.pending == [.timer, nil])
        fake.reject = false
        log.pending = []
        log.session.set(.agents(running: 1, waiting: 0))
        // One report, straight to the new destination: never the old one again first.
        #expect(log.pending == [.agents])
        await log.session.settle()
        #expect(log.pending == [.agents, nil])
        #expect(log.live == [.agents])
        await log.session.stop()
    }

    @MainActor @Test func aNewDestinationAfterADismissalReportsOnlyTheNewOne() async {
        let fake = Fake()
        let log = Log(fake)
        log.session.set(.timer(.timer, end: end), timerID: UUID())
        await log.session.settle()
        fake.onDismiss?()
        await log.session.settle()
        log.pending = []
        log.session.set(.agents(running: 1, waiting: 0))
        #expect(log.pending == [.agents])
        await log.session.stop()
    }

    @MainActor @Test func aDestinationChangeStartsTheHoldAgain() async {
        let fake = Fake()
        fake.holdUpdate = true
        let mirror = Mirror(fake)
        mirror.session.set(.agents(running: 1, waiting: 0))
        await mirror.session.settle()
        mirror.session.set(.timer(.timer, end: end), timerID: UUID())
        await fake.waitForGate()
        await mirror.clock.advance(.seconds(3))
        #expect(mirror.native.pending == nil) // gave up on the timer
        fake.release()
        await mirror.session.settle()
        // A later, different request is held back for a fresh period.
        fake.holdUpdate = false
        mirror.session.set(.paused(.timer, seconds: 5), timerID: nil)
        mirror.session.set(.agents(running: 2, waiting: 0))
        #expect(mirror.native.pending == .agents)
        await mirror.session.stop()
    }

    @MainActor @Test func aNewTimerReplacingAPendingOneReportsNothingExtraAndStillEndsAtTheLimit() async {
        let fake = Fake()
        fake.holdUpdate = true
        let log = Log(fake)
        log.session.set(.agents(running: 1, waiting: 0))
        await log.session.settle()
        log.session.set(.timer(.timer, end: end), timerID: UUID())
        await fake.waitForGate()
        await log.clock.advance(.seconds(2))
        log.session.set(.timer(.focus, end: end.addingTimeInterval(60)), timerID: UUID())
        #expect(log.session.pending == .timer)
        #expect(log.pending == [.agents, nil, .timer]) // one report for the timer: the replacement adds none
        await log.clock.advance(.seconds(1)) // the platform call has now been unanswered for the whole limit
        #expect(log.session.pending == nil)
        #expect(log.pending == [.agents, nil, .timer, nil])
        fake.release()
        await log.session.stop()
    }

    @MainActor @Test func rapidAThenBThenAEndsOnAWithNothingLeftPending() async {
        let fake = Fake()
        fake.holdUpdate = true
        let mirror = Mirror(fake)
        mirror.session.set(.agents(running: 1, waiting: 0))
        await mirror.session.settle()
        #expect(mirror.native == .init(live: .agents))
        mirror.session.set(.timer(.timer, end: end), timerID: UUID()) // A -> B
        await fake.waitForGate()
        mirror.session.set(.agents(running: 2, waiting: 0)) // B -> A while B is still in flight
        // Wanted is the same as what's showing again, so nothing is held back.
        #expect(mirror.native == .init(live: .agents))
        fake.holdUpdate = false
        fake.release()
        await mirror.session.settle()
        #expect(mirror.native == .init(live: .agents))
        #expect(mirror.session.pending == nil)
        await mirror.session.stop()
    }

    @MainActor @Test func stoppingWhileARequestIsPendingClearsEverything() async {
        let fake = Fake()
        fake.holdUpdate = true
        let mirror = Mirror(fake)
        mirror.session.set(.agents(running: 1, waiting: 0))
        await mirror.session.settle()
        mirror.session.set(.timer(.timer, end: end), timerID: UUID())
        await fake.waitForGate()
        #expect(mirror.native.pending == .timer)
        fake.holdUpdate = false
        fake.release()
        await mirror.session.stop()
        #expect(mirror.native == .init())
        #expect(mirror.session.pending == nil)
    }

    @MainActor @Test func aCallThatNeverReturnsDoesNotHoldNotchyBackForever() async {
        let fake = Fake()
        let log = Log(fake)
        log.session.set(.agents(running: 1, waiting: 0))
        await log.session.settle()
        fake.holdUpdate = true
        log.pending = []
        log.live = []
        log.session.set(.timer(.timer, end: end), timerID: UUID())
        await fake.waitForGate() // the update to the timer never comes back
        await log.clock.advance(.seconds(3))
        #expect(log.pending == [.timer, nil])
        #expect(log.live == [nil]) // the stale activity is no longer treated as current
        // Further changes while stuck are not held back again and again.
        log.session.set(.agents(running: 3, waiting: 1))
        log.session.set(.timer(.focus, end: end), timerID: UUID())
        #expect(log.session.pending == nil)
        await log.clock.advance(.seconds(30))
        #expect(log.pending == [.timer, nil])
        // Quitting still queues the end behind the stuck call (the app bounds how long it waits).
        let quit = Task { @MainActor in await log.session.stop() }
        // When the platform finally answers, everything settles.
        fake.holdUpdate = false
        fake.release()
        await quit.value
        await log.session.settle()
        #expect(log.session.pending == nil)
    }

    @MainActor @Test func aStuckUpdateToTheSameDestinationIsGivenBackToo() async {
        // Pausing, extending or replacing a timer, a new agent count, or the AI moving to its next step all keep the
        // destination. The update still never returns, so Apple's island would keep showing the old time.
        let fake = Fake()
        let log = Log(fake)
        let id = UUID()
        log.session.set(.timer(.timer, end: end), timerID: id)
        await log.session.settle()
        #expect(log.live == [.timer])
        fake.holdUpdate = true
        log.session.set(.paused(.timer, seconds: 30), timerID: id)
        await fake.waitForGate()
        #expect(log.session.pending == nil) // same destination: nothing is being handed over
        await log.clock.advance(.seconds(2))
        #expect(log.live == [.timer])
        await log.clock.advance(.seconds(1))
        #expect(log.live == [.timer, nil]) // Notchy shows its own, up-to-date copy again
        fake.holdUpdate = false
        fake.release()
        await log.session.settle()
        #expect(log.live == [.timer, nil, .timer])
        await log.session.stop()
    }

    @MainActor @Test func quittingBehindAStuckCallStillSendsTheEndWhenItReturns() async {
        // The app gives stop() 2 s, less than the 3 s stall limit, so a call can be late (stalled) when the user quits.
        // stop() must still wait for the end, so a call that returns inside the app's grace gets cleaned up.
        let fake = Fake()
        let log = Log(fake)
        log.session.set(.agents(running: 1, waiting: 0))
        await log.session.settle()
        fake.holdUpdate = true
        log.session.set(.agents(running: 2, waiting: 0))
        await fake.waitForGate()
        await log.clock.advance(.seconds(3)) // the call is now late: the session is stalled
        var finished = false
        let quit = Task { @MainActor in
            await log.session.stop()
            finished = true
        }
        await Task.yield()
        #expect(!finished) // still waiting for the end behind the stuck call
        fake.holdUpdate = false
        fake.release()
        await quit.value
        #expect(finished)
        #expect(log.live.last == .some(nil)) // Apple's island no longer holds an activity
        #expect(fake.ended > 0)
    }

    @MainActor @Test func aSlowSessionStaysStalledUntilACallComesBackInTime() async {
        // The AI streams thinking, searching, writing while macOS is persistently slow. Notchy's own copy must not
        // blink back off each time a late call returns and the next one starts.
        let fake = Fake()
        let log = Log(fake)
        log.session.set(.ai(.thinking))
        await log.session.settle()
        fake.holdUpdate = true
        log.session.set(.ai(.searching))
        await fake.waitForGate()
        await log.clock.advance(.seconds(3))
        #expect(log.live == [.claude, nil])
        log.session.set(.ai(.writing))
        fake.release() // the late call returns; the next update starts and is slow too
        fake.holdUpdate = true
        await fake.waitForGate()
        #expect(log.live == [.claude, nil]) // still stalled: no blink back on
        await log.clock.advance(.seconds(3))
        #expect(log.live == [.claude, nil]) // and the second late call doesn't change that
        fake.holdUpdate = false
        fake.release() // the last call returns with nothing behind it
        await log.session.settle()
        #expect(log.live == [.claude, nil, .claude])
        await log.session.stop()
    }

    @MainActor @Test func aCallThatAnswersInTimeEndsTheStall() async {
        let fake = Fake()
        let log = Log(fake)
        log.session.set(.ai(.thinking))
        await log.session.settle()
        fake.holdUpdate = true
        log.session.set(.ai(.searching))
        await fake.waitForGate()
        await log.clock.advance(.seconds(3))
        #expect(log.live == [.claude, nil])
        log.session.set(.ai(.writing))
        fake.release() // late call returns; a fast one follows
        fake.holdUpdate = false
        await log.session.settle()
        #expect(log.live == [.claude, nil, .claude])
        await log.session.stop()
    }

    @MainActor @Test func aSingleLateCallThenQuietRecovers() async {
        let fake = Fake()
        let log = Log(fake)
        log.session.set(.ai(.thinking))
        await log.session.settle()
        fake.holdUpdate = true
        log.session.set(.ai(.searching))
        await fake.waitForGate()
        await log.clock.advance(.seconds(3))
        #expect(log.live == [.claude, nil])
        fake.holdUpdate = false
        fake.release()
        await log.session.settle()
        #expect(log.live == [.claude, nil, .claude])
        await log.session.stop()
    }
}
