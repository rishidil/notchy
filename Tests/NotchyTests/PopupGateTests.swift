import Foundation
import Testing
@testable import NotchIsland

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

// `#expect` can't call a mutating method directly, so each state-changing call goes through one of these.
private func pass(_ g: inout RepeatGate, _ key: String, cooldown: TimeInterval? = nil, now: Date) -> Bool {
    g.pass(key, cooldown: cooldown, now: now)
}
private func connected(_ a: inout DeviceAnnouncer, _ id: String, sweep: Bool = false, now: Date) -> Bool {
    a.connected(id, initialSweep: sweep, now: now)
}
private func allow(_ a: inout AgentAnnouncer, _ t: AgentsService.Transition, _ id: String, now: Date) -> Bool {
    a.allow(t, threadID: id, now: now)
}
private func remind(_ p: inout BatteryReminderPolicy, _ level: Int, ac: Bool = false, now: Date) -> BatteryReminderState.Reminder? {
    p.update(level: level, onAC: ac, hasBattery: true, lowPowerModeOn: false, now: now)
}

@Suite("Pop-ups: repeat gate")
struct RepeatGateTests {
    @Test func theSameKeyPopsUpOnceThenAgainAfterTheCooldown() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(!pass(&gate, "a", now: at(30)))
        #expect(!pass(&gate, "a", now: at(59)))
        #expect(pass(&gate, "a", now: at(60)))
    }

    @Test func aSuppressedSightingDoesNotExtendAPlainCooldown() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(!pass(&gate, "a", now: at(50)))
        #expect(pass(&gate, "a", now: at(61))) // counted from the pop-up at 0, not from the sighting at 50
    }

    @Test func aRenewingGateStaysQuietWhileSomethingKeepsFlapping() {
        var gate = RepeatGate(cooldown: 60, renewOnRepeat: true)
        #expect(pass(&gate, "a", now: at(0)))
        for t in stride(from: 50.0, through: 500, by: 50) { #expect(!pass(&gate, "a", now: at(t))) }
        #expect(pass(&gate, "a", now: at(500 + 61)))
    }

    @Test func differentKeysAreIndependent() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(pass(&gate, "b", now: at(1)))
        #expect(!pass(&gate, "a", now: at(2)))
    }

    @Test func aClockSetBackNeverSilencesAKeyForGood() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(1000)))
        #expect(pass(&gate, "a", now: at(0))) // the clock went back: treated as long ago
    }

    @Test func aPerKeyCooldownOverridesTheDefault() {
        var gate = RepeatGate(cooldown: 60)
        #expect(pass(&gate, "a", now: at(0)))
        #expect(pass(&gate, "a", cooldown: 10, now: at(10)))
    }

    @Test func theTableStaysBounded() {
        var gate = RepeatGate(cooldown: 60, maxEntries: 50)
        for i in 0..<2000 { _ = pass(&gate, "k\(i)", now: at(Double(i))) }
        #expect(gate.count <= 50)
        // The newest keys are the ones remembered.
        #expect(!pass(&gate, "k1999", now: at(2000)))
    }
}

@Suite("Pop-ups: Bluetooth devices")
struct DeviceAnnouncerTests {
    private let iPhone = "aa-bb-cc-dd-ee-01"
    private let airpods = "aa-bb-cc-dd-ee-02"

    @Test func sixReconnectsInTwoMinutesPopUpOnce() {
        // The reported bug: an iPhone drops and rejoins Bluetooth every ~20 seconds for Handoff.
        var a = DeviceAnnouncer()
        var popUps = 0
        for i in 0..<6 {
            if connected(&a, iPhone, now: at(Double(i) * 20)) { popUps += 1 }
            a.disconnected(iPhone, now: at(Double(i) * 20 + 10))
        }
        #expect(popUps == 1)
    }

    @Test func aDifferentDeviceStillPopsUp() {
        var a = DeviceAnnouncer()
        #expect(connected(&a, iPhone, now: at(0)))
        #expect(connected(&a, airpods, now: at(5)))
        #expect(!connected(&a, iPhone, now: at(30)))
        #expect(!connected(&a, airpods, now: at(30)))
    }

    @Test func itPopsUpAgainOnceTheCooldownHasPassed() {
        var a = DeviceAnnouncer()
        #expect(connected(&a, iPhone, now: at(0)))
        a.disconnected(iPhone, now: at(60))
        #expect(!connected(&a, iPhone, now: at(90)))
        // Away for a while (ten quiet minutes after the last sighting), then back: a real new connection.
        #expect(connected(&a, iPhone, now: at(90 + DeviceAnnouncer.cooldown + 1)))
    }

    @Test func aDeviceThatFlapsForAnHourNeverRepeats() {
        var a = DeviceAnnouncer()
        var popUps = 0
        for minute in 0..<60 {
            if connected(&a, iPhone, now: at(Double(minute) * 60)) { popUps += 1 }
            a.disconnected(iPhone, now: at(Double(minute) * 60 + 20))
        }
        #expect(popUps == 1)
    }

    @Test func aDeviceAlreadyConnectedAtLaunchIsNotAnnouncedEvenIfItRejoins() {
        var a = DeviceAnnouncer()
        #expect(!connected(&a, iPhone, sweep: true, now: at(0))) // reported at launch
        #expect(!connected(&a, iPhone, now: at(30)))                    // dropped and rejoined
        #expect(connected(&a, airpods, now: at(31)))                    // a device that wasn't there pops up
    }

    @Test func aQuickDisconnectAndReconnectIsTheSameSession() {
        var a = DeviceAnnouncer()
        #expect(!connected(&a, airpods, sweep: true, now: at(0)))
        a.disconnected(airpods, now: at(3600))                          // connected for an hour, then drops
        #expect(!connected(&a, airpods, now: at(3605)))                   // back five seconds later
    }
}

@Suite("Pop-ups: agents")
struct AgentAnnouncerTests {
    @Test func aFlickeringThreadAnnouncesOnce() {
        var a = AgentAnnouncer()
        #expect(allow(&a, .needsInput, "t1", now: at(0)))
        #expect(!allow(&a, .needsInput, "t1", now: at(5)))
        #expect(!allow(&a, .needsInput, "t1", now: at(15)))
        #expect(allow(&a, .finished, "t1", now: at(16)))
        #expect(!allow(&a, .finished, "t1", now: at(40)))
    }

    @Test func anotherThreadAndALaterNeedStillAnnounce() {
        var a = AgentAnnouncer()
        #expect(allow(&a, .needsInput, "t1", now: at(0)))
        #expect(allow(&a, .needsInput, "t2", now: at(1)))
        #expect(allow(&a, .needsInput, "t1", now: at(AgentAnnouncer.needsYouCooldown + 1)))
        #expect(allow(&a, .finished, "t1", now: at(AgentAnnouncer.needsYouCooldown + 2)))
    }
}

@Suite("Pop-ups: charger")
struct PowerPopupTests {
    @Test func aLooseCableFlappingPopsUpOnce() {
        var gate = PowerPopup.makeGate()
        var popUps = 0
        for i in 0..<20 where pass(&gate, PowerPopup.key, now: at(Double(i) * 0.5)) { popUps += 1 }
        #expect(popUps == 1)
        #expect(pass(&gate, PowerPopup.key, now: at(10 + 6))) // a real change later
    }
}

@Suite("Pop-ups: battery reminders")
struct BatteryReminderPolicyTests {
    @Test func aFlappingChargerAtNineteenPercentRemindsOnce() {
        var p = BatteryReminderPolicy()
        var reminders = 0
        for i in 0..<6 {
            let t = at(Double(i) * 30)
            if remind(&p, 19, now: t) != nil { reminders += 1 }
            _ = remind(&p, 19, ac: true, now: t.addingTimeInterval(10)) // plugged in: new discharge
        }
        #expect(reminders == 1)
    }

    @Test func aRealChargeAndLaterDischargeRemindsAgain() {
        var p = BatteryReminderPolicy()
        #expect(remind(&p, 19, now: at(0)) != nil)
        _ = remind(&p, 60, ac: true, now: at(3600))
        #expect(remind(&p, 20, now: at(3600 + 2 * 3600)) != nil)
    }

    @Test func theCriticalReminderIsSeparateFromTheLowOne() {
        var p = BatteryReminderPolicy()
        #expect(remind(&p, 20, now: at(0))?.severity == .low)
        #expect(remind(&p, 10, now: at(60))?.severity == .critical)
    }
}

@Suite("Pop-ups: sports scores")
struct SportsScorePopupTests {
    private func game(_ away: String, _ home: String, state: SportsGame.State = .live, id: String = "hockey/nhl:g1") -> SportsGame {
        SportsGame(id: id, leagueID: "hockey/nhl", state: state, start: t0,
                   away: .init(teamID: "bos", abbreviation: "BOS", name: "bos", score: away),
                   home: .init(teamID: "nyr", abbreviation: "NYR", name: "nyr", score: home), detail: "")
    }

    private func toast(_ old: SportsGame, _ new: SportsGame, gate: inout RepeatGate, now: Date) -> String? {
        SportsPlan.nextScoreToast(old: [old.id: old], new: [new.id: new], followed: ["hockey/nhl": ["bos"]], gate: &gate, now: now)
    }

    @Test func aCorrectedAndRestoredScoreAnnouncesTheGoalOnce() {
        var gate = RepeatGate(cooldown: 30 * 60)
        #expect(toast(game("2", "2"), game("3", "2"), gate: &gate, now: at(0)) == "BOS scores · BOS 3 – 2 NYR")
        // The feed takes the goal back, then puts it back again.
        #expect(toast(game("3", "2"), game("2", "2"), gate: &gate, now: at(60)) == nil)
        #expect(toast(game("2", "2"), game("3", "2"), gate: &gate, now: at(120)) == nil)
    }

    @Test func aNewGoalOrAnotherGameStillAnnounces() {
        var gate = RepeatGate(cooldown: 30 * 60)
        #expect(toast(game("2", "2"), game("3", "2"), gate: &gate, now: at(0)) != nil)
        #expect(toast(game("3", "2"), game("4", "2"), gate: &gate, now: at(300)) == "BOS scores · BOS 4 – 2 NYR")
        #expect(toast(game("0", "0", id: "hockey/nhl:g2"), game("1", "0", id: "hockey/nhl:g2"), gate: &gate, now: at(301)) != nil)
    }
}
