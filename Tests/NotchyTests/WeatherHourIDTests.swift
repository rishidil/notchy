import Foundation
import Testing
@testable import NotchIsland

@Suite("Weather tile hours")
struct WeatherHourIDTests {
    /// The Weather tile told its hours apart by their label, so two hours with the same label ("1 AM" twice the night the
    /// clocks go back, or the same hour a day apart) had the same ID and SwiftUI could draw one of them twice. Sweeps
    /// two days of hours: every hour shown is its own.
    @Test func everyWeatherHourOnATileIsItsOwn() {
        let now = Date()
        let hours = (0..<48).map {
            WeatherService.Hour(time: now.addingTimeInterval(Double($0) * 3600), temperature: 20, code: 0, isDay: true, precipitation: 0)
        }
        for count in 1...48 {
            let shown = WeatherGlance.hours(hours, now: now, count: count, format: { "\(Int($0))°" })
            #expect(shown.count == count)
            #expect(Set(shown.map(\.id)).count == shown.count, "\(count) hours: IDs repeat")
        }
        // The labels themselves do repeat a day apart, which is why they can't be the ID.
        let day = WeatherGlance.hours(hours, now: now, count: 25, format: { "\(Int($0))°" })
        #expect(Set(day.map(\.label)).count < day.count)
    }
}
