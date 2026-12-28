import Foundation
import Testing
@testable import NotchIsland

/// The forecast's days are named as they are at the forecast place, wherever this Mac is.
@Suite("Weather day labels", .serialized)
struct WeatherDayLabelTests {
    /// A forecast for a city far from this Mac's time zone named its days a weekday off: each day is midnight at the
    /// place, and the Mac read that moment in its own time zone (Kiritimati's Monday is still Sunday in California).
    /// Sweeps places from GMT−11 to GMT+14, so whatever time zone this Mac is in, some of them are a day apart.
    @Test @MainActor func aFarAwayCityShowsItsOwnWeekdays() async throws {
        let places = ["Pacific/Pago_Pago", "America/Los_Angeles", "America/New_York", "Europe/London",
                      "Asia/Kolkata", "Asia/Tokyo", "Pacific/Auckland", "Pacific/Kiritimati"]
        let dayTimes = ["2026-12-27", "2026-12-28", "2026-12-29"]
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        // Each day's weekday, from noon UTC that day: the same name the place gives it, in this Mac's language.
        let expected = dayTimes.map { text -> String in
            let parts = text.split(separator: "-").map { Int($0)! }
            let noon = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))!
            return noon.formatted(Date.FormatStyle(timeZone: utc.timeZone).weekday(.abbreviated))
        }
        for place in places {
            let tz = TimeZone(identifier: place)!
            let weather = try await WeatherReplyHelper.load(WeatherReplyHelper.reply(
                timezone: place, offset: tz.secondsFromGMT(for: Date()), days: dayTimes))
            #expect(weather.days.count == 3, "[\(place)]")
            #expect(weather.days.map { weather.weekday($0.date) } == expected, "[\(place)] \(weather.days.map { weather.weekday($0.date) })")
            // "Today" is the place's today: midday there on the 28th.
            var there = Calendar(identifier: .gregorian)
            there.timeZone = tz
            let middayThere = there.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
            #expect(weather.days.map { weather.dayLabel($0.date, now: middayThere) } == [expected[0], "Today", expected[2]],
                    "[\(place)]")
            #expect(weather.day(at: middayThere)?.high == 6, "[\(place)] the brief reads the place's today")
        }
    }

    /// The hour labels used this Mac's clock while the day labels used the city's, so a forecast for Tokyo read "3 AM,
    /// 4 AM" on a Mac in California under Tokyo's "Mon". Every hour in the Weather tab, the Home tile and "Rain at …" now
    /// reads as the clock does at the place, and "Now" is the hour it is now. Sweeps places from GMT−11 to GMT+14,
    /// including half- and quarter-hour zones, so whatever time zone this Mac is in, most of them differ from it.
    @Test @MainActor func aFarAwayCityShowsItsOwnHours() async throws {
        let places = ["Pacific/Pago_Pago", "America/Los_Angeles", "America/New_York", "Europe/London", "Asia/Kolkata",
                      "Asia/Kathmandu", "Asia/Tokyo", "Australia/Adelaide", "Pacific/Auckland", "Pacific/Kiritimati"]
        var differed = 0
        for place in places {
            let tz = TimeZone(identifier: place)!
            let weather = try await WeatherReplyHelper.load(WeatherReplyHelper.reply(
                timezone: place, offset: tz.secondsFromGMT(for: Date()), days: ["2026-12-27", "2026-12-28", "2026-12-29"]))
            #expect(weather.hours.count == 2, "[\(place)]")
            let atPlace = weather.hours.map { $0.time.formatted(Date.FormatStyle(timeZone: tz).hour()) }
            let early = weather.hours[0].time.addingTimeInterval(-6 * 3600)
            #expect(weather.hours.map { weather.hourLabel($0.time, now: early) } == atPlace, "[\(place)] Weather tab")
            #expect(weather.hourLabel(weather.hours[0].time, now: weather.hours[0].time.addingTimeInterval(600)) == "Now")
            let glance = WeatherGlance.hours(weather.hours, now: early, count: 6, timeZone: weather.placeTimeZone) { "\(Int($0))°" }
            #expect(glance.map(\.label) == atPlace, "[\(place)] Home tile \(glance.map(\.label))")
            let rainy = weather.hours.map { WeatherService.Hour(time: $0.time, temperature: $0.temperature, code: 61, isDay: true,
                                                                precipitation: 80) }
            #expect(WeatherGlance.rainSoon(rainy, now: weather.hours[0].time.addingTimeInterval(-600), raining: false,
                                           timeZone: weather.placeTimeZone) == "Rain at \(atPlace[0])", "[\(place)]")
            if atPlace != weather.hours.map({ $0.time.formatted(.dateTime.hour()) }) { differed += 1 }
        }
        #expect(differed >= places.count / 2, "the sweep didn't reach time zones other than this Mac's")
    }

    /// A reply with no time zone name uses its offset from GMT.
    @Test func aReplyWithoutAZoneNameUsesItsOffset() {
        #expect(WeatherService.timeZone(identifier: nil, offset: 50400).secondsFromGMT() == 50400)
        #expect(WeatherService.timeZone(identifier: "Not/AZone", offset: -39600).secondsFromGMT() == -39600)
        #expect(WeatherService.timeZone(identifier: "Asia/Tokyo", offset: 0).identifier == "Asia/Tokyo")
    }
}

/// Answers a forecast request with a reply built here; nothing leaves the Mac.
enum WeatherReplyHelper {
    static func reply(timezone: String, offset: Int, days: [String]) -> Data {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.timeZone = TimeZone(secondsFromGMT: offset)
        fmt.dateFormat = "yyyy-MM-dd'T'HH:00"
        let hourTimes = (0..<2).map { fmt.string(from: Date().addingTimeInterval(Double($0 + 1) * 3600)) }
        let json: [String: Any] = [
            "utc_offset_seconds": offset, "timezone": timezone,
            "current": ["temperature_2m": 3.0, "apparent_temperature": 1.0, "weather_code": 0, "is_day": 1,
                        "wind_speed_10m": 5.0, "relative_humidity_2m": 60.0],
            "hourly": ["time": hourTimes, "temperature_2m": [1.0, 2.0], "weather_code": [0, 1]],
            "daily": ["time": days, "weather_code": days.map { _ in 0 },
                      "temperature_2m_max": days.indices.map { Double($0 + 5) },
                      "temperature_2m_min": days.indices.map { Double($0) }],
        ]
        return try! JSONSerialization.data(withJSONObject: json)
    }

    @MainActor static func load(_ data: Data) async throws -> WeatherService {
        let suite = "notchy.tests.weather.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let place = WeatherService.Place(name: "Somewhere", detail: "", latitude: 1, longitude: 2)
        defaults.set(try JSONEncoder().encode(place), forKey: "weatherPlace")
        let weather = WeatherService(defaults: defaults)
        weather.send = { _, done in done(data, nil) }
        weather.start(polls: false)
        await drainMainQueue(after: 0)
        weather.stop()
        return weather
    }
}
