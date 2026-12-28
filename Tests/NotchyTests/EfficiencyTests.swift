import Foundation
import Testing
@testable import NotchIsland

/// Settings → General → Efficiency mode: Automatic switches on when Notchy itself uses more than 10% CPU for a minute,
/// and off again once it's calm; background timers skip work while the display is off and run at half rate meanwhile.
@Suite("Efficiency mode")
struct EfficiencyTests {
    static let limit = Efficiency.cpuLimit

    /// Feeds 30-second samples (nil: the display was off for that one) and returns whether it was on after each.
    static func run(_ samples: [Double?]) -> [Bool] {
        var trip = CPUTrip()
        return samples.map { sample in
            guard let sample else { trip.gap(); return trip.tripped }
            return trip.add(sample, limit: limit)
        }
    }

    /// Above 10% means above: 10% exactly never trips, a single busy sample never trips, two in a row do.
    @Test func itSwitchesOnAfterAFullMinuteAboveTenPercent() {
        #expect(Self.run([10, 10, 10, 10]) == [false, false, false, false])
        #expect(Self.run([50, 2, 50, 2, 50]).allSatisfy { !$0 }, "one busy sample at a time never trips")
        #expect(Self.run([10.1, 10.1]) == [false, true])
        #expect(Self.run([3, 12, 40]) == [false, false, true])
    }

    /// It recovers only after four samples (two minutes) below half the limit, in a row: a busy or middling sample
    /// starts the count again.
    @Test func itRecoversAfterTwoCalmMinutes() {
        let on = [20.0, 20]
        #expect(Self.run(on + [1, 1, 1, 1]) == [false, true, true, true, true, false])
        #expect(Self.run(on + [1, 1, 1, 6, 1, 1, 1, 1]).last == false)
        #expect(Self.run(on + [1, 1, 1, 6, 1, 1, 1]).last == true, "a 6% sample isn't calm (half the limit is 5%)")
        #expect(Self.run(on + [5, 5, 5, 5]).last == true, "5% exactly isn't below half")
        #expect(Self.run(on + [1, 1, 1, 1, 20, 20]).last == true, "and it trips again the same way")
    }

    /// A busy minute before the display slept and another after it woke were counted as one minute in a row, switching
    /// Efficiency mode on after a single busy sample on waking. The same for calm samples: a sleep breaks every run.
    @Test func aSleepBetweenTwoBusySamplesDoesntJoinThem() {
        #expect(Self.run([20, nil, 20]) == [false, false, false])
        #expect(Self.run([20, nil, 20, 20]).last == true)
        #expect(Self.run([20, 20, 1, 1, nil, 1, 1]).last == true, "two calm samples either side of a sleep aren't four")
        #expect(Self.run([20, 20, 1, 1, nil, 1, 1, 1, 1]).last == false)
        // Every pattern of busy (20%), calm (1%) and asleep over eight samples: it's on exactly when, since it last
        // went off, two busy samples came in a row, and four calm ones haven't come in a row since.
        for pattern in 0..<6561 {
            var n = pattern, samples: [Double?] = []
            for _ in 0..<8 { samples.append([20, 1, nil][n % 3]); n /= 3 }
            var tripped = false, over = 0, calm = 0
            for (i, s) in samples.enumerated() {
                switch s {
                case nil: over = 0; calm = 0
                case 20?: over += 1; calm = 0
                default: calm += 1; over = 0
                }
                if !tripped, over >= 2 { tripped = true } else if tripped, calm >= 4 { tripped = false }
                #expect(Self.run(Array(samples[...i])).last == tripped, "\(samples)")
            }
        }
    }

    /// Background timers (`Timer.every`) do nothing while the display is off, every tick while awake, and every other
    /// tick in Efficiency mode.
    @Test func timersSkipWorkWhileAsleepAndHalveInEfficiencyMode() {
        for tick in 1...20 {
            #expect(!Timer.runsTick(tick, awake: false, efficient: false) && !Timer.runsTick(tick, awake: false, efficient: true))
            #expect(Timer.runsTick(tick, awake: true, efficient: false))
            #expect(Timer.runsTick(tick, awake: true, efficient: true) == (tick % 2 == 1))
        }
        let ran = (1...100).filter { Timer.runsTick($0, awake: true, efficient: true) }.count
        #expect(ran == 50)
    }
}
