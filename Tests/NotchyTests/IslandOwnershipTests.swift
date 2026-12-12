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

    private func device(_ kind: BluetoothService.Kind, _ name: String = "Thing") -> BluetoothService.Device {
        .init(id: "aa", name: name, isConnected: true, kind: kind, battery: .init(main: 80))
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

    @Test func onlyAirPodsAndBeatsAreAppleOwned() {
        for kind in [BluetoothService.Kind.airpods, .airpodsPro, .airpodsMax] {
            #expect(IslandOwnership.item(for: device(kind)) == .headphonesConnected)
        }
        #expect(IslandOwnership.item(for: device(.headphones, "Beats Studio Pro")) == .headphonesConnected)
        // Everything else connects without an announcement in Apple's island: Notchy keeps its pop-up.
        let others: [BluetoothService.Kind] = [.headphones, .speaker, .keyboard, .mouse, .trackpad, .phone, .controller,
                                                      .computer, .other]
        for kind in others {
            let d = device(kind, "Sony WH-1000XM5")
            #expect(IslandOwnership.item(for: d) == .deviceConnected)
            #expect(NotchViewModel.admits(.device(d), hasDynamicIsland: true, native: .init()))
        }
        #expect(!NotchViewModel.admits(.device(device(.airpodsPro, "AirPods Pro")), hasDynamicIsland: true, native: .init()))
        #expect(NotchViewModel.admits(.device(device(.airpodsPro, "AirPods Pro")), hasDynamicIsland: false, native: .init()))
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
        for item in [Item.timerDone, .voice, .notification, .battery, .sports, .meetingSoon, .otherPopUp, .deviceConnected, .lyricLine] {
            #expect(owner(item, native: .init(live: .timer, pending: .agents)) == .notchy)
            #expect(owner(item) == .notchy)
        }
    }

    @Test func everyItemHasADecision() {
        // A new item must be placed deliberately: this fails to compile in `owner(of:)` if it isn't, and this keeps the
        // count in step with the table.
        #expect(Item.allCases.count == 17)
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
        let airpods = device(.airpodsPro, "AirPods Pro")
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
        #expect(activity { $0.native = live; $0.transient = .battery } == .battery(level: 100, onAC: false))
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

    @MainActor
    private final class Fake: IslandPublishing {
        var reject = false
        var holdUpdate = false
        var gate: CheckedContinuation<Void, Never>?
        var onDismiss: (() -> Void)?
        enum Rejected: Error { case no }
        func start(_ status: IslandStatus, dismissed: @escaping () -> Void) throws {
            if reject { throw Rejected.no }
            onDismiss = dismissed
        }
        func update(_ status: IslandStatus) async {
            if holdUpdate { await withCheckedContinuation { gate = $0 } }
        }
        func end() async {}
        func release() { holdUpdate = false; gate?.resume(); gate = nil }
        func waitForGate() async {
            for _ in 0..<200 where gate == nil { await Task.yield(); try? await Task.sleep(for: .milliseconds(5)) }
        }
    }

    /// What the view model would hold: the session's two callbacks.
    @MainActor
    private final class Mirror {
        var native = Native()
        let session: IslandActivitySession
        init(_ fake: Fake, limit: Duration = .seconds(3)) {
            var box: Mirror?
            session = IslandActivitySession(publisher: fake, pendingLimit: limit,
                                            onChange: { box?.native.live = $0 }, onPending: { box?.native.pending = $0 })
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
        let mirror = Mirror(fake, limit: .milliseconds(40))
        mirror.session.set(.agents(running: 1, waiting: 0))
        await mirror.session.settle()
        fake.holdUpdate = true
        mirror.session.set(.timer(.timer, end: Date().addingTimeInterval(300)), timerID: UUID())
        await fake.waitForGate()
        #expect(mirror.native.pending == .timer)
        for _ in 0..<100 where mirror.native.pending != nil { try? await Task.sleep(for: .milliseconds(10)) }
        // macOS hasn't answered: Notchy shows its own timer again.
        #expect(mirror.native == .init(live: .agents))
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
}
