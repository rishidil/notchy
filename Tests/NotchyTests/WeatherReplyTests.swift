import Foundation
import Testing
@testable import NotchIsland

/// What the weather service does with a forecast reply that's missing values. Nothing leaves the Mac: each test answers
/// the request itself.
@Suite("Weather replies", .serialized)
struct WeatherReplyTests {
    static let currentKeys = ["temperature_2m", "apparent_temperature", "weather_code", "is_day", "wind_speed_10m",
                              "relative_humidity_2m"]

    /// A forecast reply with 4 hours and 3 days; `change` edits it before it's sent.
    static func reply(_ change: (inout [String: Any]) -> Void = { _ in }) -> Data {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd'T'HH:00"
        let hourTimes = (0..<4).map { fmt.string(from: Date().addingTimeInterval(Double($0 + 1) * 3600)) }
        var json: [String: Any] = [
            "utc_offset_seconds": 0,
            "current": ["temperature_2m": 3.0, "apparent_temperature": 1.0, "weather_code": 61, "is_day": 0,
                        "wind_speed_10m": 5.0, "relative_humidity_2m": 60.0],
            "hourly": ["time": hourTimes, "temperature_2m": [7.0, 8.0, 9.0, 10.0], "weather_code": [3, 3, 2, 1],
                       "precipitation_probability": [0, 10, 20, 30], "is_day": [1, 1, 1, 1]],
            "daily": ["time": ["2026-12-27", "2026-12-28", "2026-12-29"], "weather_code": [0, 1, 2],
                      "temperature_2m_max": [5.0, 6.0, 7.0], "temperature_2m_min": [0.0, 1.0, 2.0],
                      "precipitation_probability_max": [0, 50, 90]],
        ]
        change(&json)
        return try! JSONSerialization.data(withJSONObject: json)
    }

    @MainActor static func load(_ data: Data) async throws -> WeatherService {
        let suite = "notchy.tests.weather.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let boston = WeatherService.Place(name: "Boston", detail: "MA", latitude: 42.36, longitude: -71.06)
        defaults.set(try JSONEncoder().encode(boston), forKey: "weatherPlace")
        let weather = WeatherService(defaults: defaults)
        weather.send = { _, done in done(data, nil) } // nothing leaves the Mac
        weather.start(polls: false)
        await drainMainQueue(after: 0)
        weather.stop()
        return weather
    }

    /// A `null` (or a missing key) in the reply's "current" values failed the whole forecast: the tab and tile said
    /// "Weather unavailable" although the hours and days were all there. Sweeps every current value, null and missing.
    @Test @MainActor func aNullCurrentValueStillShowsTheForecast() async throws {
        for key in Self.currentKeys {
            for missing in ["null", "missing"] {
                let weather = try await Self.load(Self.reply { json in
                    var current = json["current"] as! [String: Any]
                    if missing == "null" { current[key] = NSNull() } else { current[key] = nil }
                    json["current"] = current
                })
                let name = "\(key) \(missing)"
                #expect(weather.status == .ready, "[\(name)] \(weather.status)")
                #expect(weather.hours.count == 4 && weather.days.count == 3, "[\(name)] hours and days kept")
                guard let c = weather.current else { Issue.record("[\(name)] no current weather"); continue }
                // What's there is used; only a missing temperature or sky comes from this hour's forecast.
                #expect(c.temperature == (key == "temperature_2m" ? 7 : 3), "[\(name)]")
                #expect(c.code == (key == "weather_code" ? 3 : 61), "[\(name)]")
                #expect(c.isDay == (key == "is_day"), "[\(name)] night unless is_day is missing (then this hour's)")
                #expect(c.feelsLike == (key == "apparent_temperature" ? nil : 1), "[\(name)] feels-like skipped, not made up")
                #expect(c.wind == (key == "wind_speed_10m" ? nil : 5), "[\(name)]")
                #expect(c.humidity == (key == "relative_humidity_2m" ? nil : 60), "[\(name)]")
            }
        }
    }

    /// A reply missing a whole block shows the rest; one with nothing to show for right now still fails, so the tab
    /// offers Try Again instead of waiting forever.
    @Test @MainActor func aMissingBlockStillShowsTheRest() async throws {
        let cases: [(String, [String], ready: Bool, hours: Int, days: Int)] = [
            ("no current", ["current"], true, 4, 3),
            ("no daily", ["daily"], true, 4, 0),
            ("no hourly", ["hourly"], true, 0, 3),
            ("no offset", ["utc_offset_seconds"], true, 4, 3),
            ("no current or hourly", ["current", "hourly"], false, 0, 0),
            ("empty", ["current", "hourly", "daily", "utc_offset_seconds"], false, 0, 0),
        ]
        for (name, removed, ready, hours, days) in cases {
            let weather = try await Self.load(Self.reply { json in for key in removed { json[key] = nil } })
            if ready {
                #expect(weather.status == .ready && weather.current != nil, "[\(name)] \(weather.status)")
            } else {
                #expect(weather.status == .failed("Weather unavailable") && weather.current == nil, "[\(name)] \(weather.status)")
            }
            #expect(weather.hours.count == hours && weather.days.count == days,
                    "[\(name)] \(weather.hours.count) hours, \(weather.days.count) days")
        }
    }
}
