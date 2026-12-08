import Testing
@testable import NotchIsland

@Suite("Battery reminders")
struct BatteryTests {
    private func update(_ s: inout BatteryReminderState, _ level: Int, ac: Bool = false, battery: Bool = true,
                        lowPower: Bool = false) -> BatteryReminderState.Reminder? {
        s.update(level: level, onAC: ac, hasBattery: battery, lowPowerModeOn: lowPower)
    }

    @Test func staysQuietAboveTwentyPercent() {
        var s = BatteryReminderState()
        for level in stride(from: 100, to: 20, by: -1) { #expect(update(&s, level) == nil) }
    }

    @Test func firesOnceAtTwentyAndOnceAtTen() {
        var s = BatteryReminderState()
        #expect(update(&s, 21) == nil)
        #expect(update(&s, 20)?.severity == .low)
        #expect(update(&s, 19) == nil)
        #expect(update(&s, 11) == nil)
        #expect(update(&s, 10)?.severity == .critical)
        #expect(update(&s, 9) == nil)
        #expect(update(&s, 1) == nil)
    }

    @Test func doesNotRepeatWhileHoveringAroundTwenty() {
        var s = BatteryReminderState()
        #expect(update(&s, 20) != nil)
        #expect(update(&s, 19) == nil)
        #expect(update(&s, 20) == nil)
        #expect(update(&s, 19) == nil)
    }

    @Test func pluggingInStartsANewDischarge() {
        var s = BatteryReminderState()
        #expect(update(&s, 20) != nil)
        #expect(update(&s, 10) != nil)
        #expect(update(&s, 12, ac: true) == nil) // charging
        #expect(update(&s, 20) != nil)             // next discharge reminds again
        #expect(update(&s, 10) != nil)
    }

    @Test func nothingFiresWhilePluggedIn() {
        var s = BatteryReminderState()
        #expect(update(&s, 15, ac: true) == nil)
        #expect(update(&s, 5, ac: true) == nil)
    }

    @Test func droppingPastBothLevelsShowsOnlyTheUrgentOne() {
        var s = BatteryReminderState()
        #expect(update(&s, 30) == nil)
        let r = update(&s, 8) // e.g. after sleeping
        #expect(r?.severity == .critical && r?.level == 8)
        #expect(update(&s, 7) == nil)
    }

    @Test func openingNotchyBelowALevelRemindsOnce() {
        var s = BatteryReminderState()
        #expect(update(&s, 15)?.severity == .low)
        #expect(update(&s, 14) == nil)
    }

    @Test func lowPowerModeAlreadyOnIsStatedAndNotOffered() {
        var s = BatteryReminderState()
        let r = update(&s, 20, lowPower: true)
        #expect(r?.text == "Battery at 20% · Low Power Mode is on")
        #expect(r?.offersLowPowerMode == false)
    }

    @Test func reminderIsOfferedWhenLowPowerModeIsOff() {
        var s = BatteryReminderState()
        let r = update(&s, 20)
        #expect(r?.text == "Battery at 20% · Turn on Low Power Mode")
        #expect(r?.offersLowPowerMode == true)
    }

    @Test func textIsOneShortLine() {
        for level in [20, 10, 9, 1] {
            for lowPower in [false, true] {
                var s = BatteryReminderState()
                #expect((update(&s, level, lowPower: lowPower)?.text.count ?? 99) <= 45)
            }
        }
    }

    @Test func orangeAtTwentyRedAtTen() {
        var s = BatteryReminderState()
        let low = update(&s, 20), critical = update(&s, 10)
        #expect(low?.tint == .orange && critical?.tint == .red)
        #expect(low?.symbol != critical?.symbol)
    }

    @Test func macsWithoutABatteryNeverRemindAndHideTheSetting() {
        var s = BatteryReminderState()
        #expect(update(&s, 5, battery: false) == nil)
        #expect(BatteryReminderState.isSettingVisible(hasBattery: false) == false)
        #expect(BatteryReminderState.isSettingVisible(hasBattery: true))
    }
}

@Suite("Low Power Mode")
struct LowPowerModeTests {
    @Test func runsOneFixedCommandWithAdministratorPrivileges() {
        #expect(LowPowerMode.command == "/usr/bin/pmset -a lowpowermode 1")
        #expect(LowPowerMode.script == #"do shell script "/usr/bin/pmset -a lowpowermode 1" with administrator privileges"#)
    }

    @Test func fallsBackToTheBatteryPageInSystemSettings() {
        #expect(LowPowerMode.batterySettingsURL.scheme == "x-apple.systempreferences")
    }
}
