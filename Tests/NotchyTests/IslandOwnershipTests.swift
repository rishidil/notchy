import Foundation
import Testing
@testable import NotchIsland

@Suite("Island ownership")
struct IslandOwnershipTests {
    typealias Item = IslandOwnership.Item
    private func owner(_ item: Item, island: Bool = true, native: IslandStatus.Destination? = nil) -> IslandOwnership.Owner {
        IslandOwnership.owner(of: item, hasDynamicIsland: island, native: native)
    }

    @Test func withoutAppleIslandNotchyOwnsEverything() {
        for item in Item.allCases {
            for native in [nil, IslandStatus.Destination.timer, .claude, .agents] {
                #expect(owner(item, island: false, native: native) == .notchy)
            }
        }
        // Music is still a live activity, with its own artwork, whenever it plays.
        #expect(NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: false, lyricsInNotch: false, lyricSynced: false))
    }

    @Test func appleOwnsWhatMacOSShowsThere() {
        for item in [Item.music, .volumeHUD, .brightnessHUD, .deviceConnected, .callNotification] {
            #expect(owner(item) == .apple)
            #expect(owner(item, native: .timer) == .apple)
        }
        // Playing music shows no Notchy activity, even with a Live Activity in Apple's island.
        #expect(!NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: true, lyricsInNotch: false, lyricSynced: false))
        // The lyric is Notchy's own extra (Apple's island has none), and only while there's a synced line.
        #expect(owner(.lyricLine) == .notchy)
        #expect(NotchViewModel.showsMusicActivity(playing: true, dynamicIsland: true, lyricsInNotch: true, lyricSynced: true))
    }

    @Test func liveActivityHidesNotchysCopyOnlyWhileMacOSShowsIt() {
        // Nothing accepted yet, or rejected / dismissed: Notchy shows it itself.
        for item in [Item.timer, .agentsNeedYou, .agentsRunning, .aiWorking] {
            #expect(owner(item, native: nil) == .notchy)
        }
        #expect(owner(.timer, native: .timer) == .liveActivity)
        #expect(owner(.agentsNeedYou, native: .agents) == .liveActivity)
        #expect(owner(.agentsRunning, native: .agents) == .liveActivity)
        #expect(owner(.aiWorking, native: .claude) == .liveActivity)
        // A Live Activity only covers what it shows: a timer there doesn't hide an agent that needs you.
        #expect(owner(.agentsNeedYou, native: .timer) == .notchy)
        #expect(owner(.agentsNeedYou, native: .claude) == .notchy)
        #expect(owner(.timer, native: .agents) == .notchy)
        #expect(owner(.aiWorking, native: .agents) == .notchy)
    }

    @Test func notchysOwnMomentsStayNotchys() {
        for item in [Item.timerDone, .agentNeedsYouPopUp, .voice, .notification, .battery, .sports, .meetingSoon, .otherPopUp] {
            #expect(owner(item, native: .timer) == .notchy)
            #expect(owner(item, native: nil) == .notchy)
        }
    }

    @Test func everyItemHasADecision() {
        // A new item must be placed deliberately: this fails to compile in `owner(of:)` if it isn't, and this keeps the
        // count in step with the table.
        #expect(Item.allCases.count == 18)
    }

    @Test func popUpsMapToTheirOwner() {
        func item(_ n: NotificationItem) -> Item { IslandOwnership.item(for: n) }
        func note(_ bundle: String) -> NotificationItem { NotificationItem(id: 1, bundleID: bundle, title: "t", subtitle: "", body: "") }
        #expect(item(note("com.apple.FaceTime")) == .callNotification)
        #expect(item(note("com.apple.mobilephone")) == .callNotification)
        #expect(item(note("com.apple.mail")) == .notification)
        #expect(IslandOwnership.item(for: .hud(.volume)) == .volumeHUD)
        #expect(IslandOwnership.item(for: .hud(.brightness)) == .brightnessHUD)
        #expect(IslandOwnership.item(for: .battery) == .battery)
        #expect(IslandOwnership.item(for: .timerDone) == .timerDone)
        #expect(IslandOwnership.item(for: .toast(symbol: "x", text: "y", tint: .blue)) == .otherPopUp)
        let device = BluetoothService.Device(id: "aa", name: "AirPods", isConnected: true, kind: .headphones, battery: nil)
        #expect(IslandOwnership.item(for: .device(device)) == .deviceConnected)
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

    @MainActor
    private final class Fake: IslandPublishing {
        var reject = false
        var onDismiss: (() -> Void)?
        enum Rejected: Error { case no }
        func start(_ status: IslandStatus, dismissed: @escaping () -> Void) throws {
            if reject { throw Rejected.no }
            onDismiss = dismissed
        }
        func update(_ status: IslandStatus) async {}
        func end() async {}
    }

    @MainActor @Test func aRejectedOrDismissedLiveActivityFallsBackToNotchy() async {
        let end = Date().addingTimeInterval(300)
        for reject in [true, false] {
            let fake = Fake()
            fake.reject = reject
            var native: IslandStatus.Destination?
            let session = IslandActivitySession(publisher: fake) { native = $0 }
            session.set(.timer(.timer, end: end), timerID: UUID())
            await session.settle()
            if reject {
                #expect(native == nil)
            } else {
                #expect(native == .timer)
                #expect(owner(.timer, native: native) == .liveActivity)
                fake.onDismiss?() // swiped away
                await session.settle()
                #expect(native == nil)
            }
            #expect(owner(.timer, native: native) == .notchy)
            await session.stop()
        }
    }
}
