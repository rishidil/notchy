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

    /// A reply missing a whole block or list shows the rest; one with nothing to show for right now still fails, so the
    /// tab offers Try Again instead of waiting forever.
    @Test @MainActor func aMissingBlockStillShowsTheRest() async throws {
        let cases: [(String, [String], ready: Bool, hours: Int, days: Int)] = [
            ("no current", ["current"], true, 4, 3),
            ("no daily", ["daily"], true, 4, 0),
            ("no hourly", ["hourly"], true, 0, 3),
            ("no offset", ["utc_offset_seconds"], true, 4, 3),
            ("no current or hourly", ["current", "hourly"], false, 0, 0),
            ("empty", ["current", "hourly", "daily", "utc_offset_seconds"], false, 0, 0),
        ]
        // A list missing inside a block skips only what needs it.
        let lists: [(String, String, String, hours: Int, days: Int)] = [
            ("no hourly codes", "hourly", "weather_code", 0, 3), ("no hourly times", "hourly", "time", 0, 3),
            ("no hourly temperatures", "hourly", "temperature_2m", 0, 3), ("a null hourly time", "hourly", "time-null", 3, 3),
            ("no daily highs", "daily", "temperature_2m_max", 4, 0), ("no daily times", "daily", "time", 4, 0),
        ]
        for (name, block, key, hours, days) in lists {
            let weather = try await Self.load(Self.reply { json in
                var b = json[block] as! [String: Any]
                if key == "time-null" { var times = b["time"] as! [Any]; times[0] = NSNull(); b["time"] = times } else { b[key] = nil }
                json[block] = b
            })
            #expect(weather.status == .ready && weather.current != nil, "[\(name)] \(weather.status)")
            #expect(weather.hours.count == hours && weather.days.count == days,
                    "[\(name)] \(weather.hours.count) hours, \(weather.days.count) days")
        }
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

extension WeatherReplyTests {
    /// A later reply with nothing for right now counts as failed: the last forecast stays whole (its hours aren't
    /// cleared under an old "now"), and it doesn't count as a fresh forecast.
    @Test @MainActor func aLaterEmptyReplyKeepsTheLastForecastAndAsksAgain() async throws {
        let suite = "notchy.tests.weather.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let boston = WeatherService.Place(name: "Boston", detail: "MA", latitude: 42.36, longitude: -71.06)
        defaults.set(try JSONEncoder().encode(boston), forKey: "weatherPlace")
        let weather = WeatherService(defaults: defaults)
        defer { weather.stop() }
        var replies = [Self.reply(), Self.reply { json in json["current"] = nil; json["hourly"] = nil }]
        var sent = 0
        weather.send = { _, done in sent += 1; done(replies.removeFirst(), nil) }
        weather.start(polls: false)
        await drainMainQueue(after: 0)
        let first = weather.current
        #expect(first != nil && weather.hours.count == 4)
        weather.refresh()
        await drainMainQueue(after: 0)
        #expect(weather.current == first && weather.hours.count == 4 && weather.days.count == 3, "the last forecast stays")
        #expect(sent == 2 && weather.status == .ready)
    }
}

extension WeatherReplyTests {
    /// Switching Settings → Features → Weather → Units showed the old numbers in the new unit (3 °C read as "3°" in
    /// Fahrenheit) until the next forecast arrived, and for good while offline. Both ways, offline: what's shown
    /// switches at once, temperatures, highs, lows, hours and wind.
    @Test @MainActor func switchingUnitsConvertsWhatsShownAtOnceEvenOffline() async throws {
        for startInFahrenheit in [false, true] {
            let suite = "notchy.tests.weather.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { UserDefaults().removePersistentDomain(forName: suite) }
            defaults.set(startInFahrenheit, forKey: "weatherFahrenheit")
            let boston = WeatherService.Place(name: "Boston", detail: "MA", latitude: 42.36, longitude: -71.06)
            defaults.set(try JSONEncoder().encode(boston), forKey: "weatherPlace")
            let weather = WeatherService(defaults: defaults)
            defer { weather.stop() }
            var online = true
            weather.send = { _, done in online ? done(Self.reply(), nil) : done(nil, URLError(.notConnectedToInternet)) }
            weather.start(polls: false)
            await drainMainQueue(after: 0)
            online = false
            weather.setFahrenheit(!startInFahrenheit)
            await drainMainQueue(after: 0)
            let f = !startInFahrenheit
            let t = { WeatherService.convert($0, toFahrenheit: f) }
            let c = try #require(weather.current)
            #expect(abs(c.temperature - t(3)) < 0.001 && abs((c.feelsLike ?? .nan) - t(1)) < 0.001, "\(c)")
            #expect(abs((c.wind ?? .nan) - WeatherService.convertWind(5, toFahrenheit: f)) < 0.001)
            #expect(weather.hours.map(\.temperature).map { $0.rounded() } == [7.0, 8, 9, 10].map { t($0).rounded() })
            #expect(weather.days.map(\.high).map { $0.rounded() } == [5.0, 6, 7].map { t($0).rounded() })
            #expect(weather.days.map(\.low).map { $0.rounded() } == [0.0, 1, 2].map { t($0).rounded() })
            #expect(weather.format(c.temperature) == (f ? "37°" : "-16°"))
            // And back again: the numbers return to the reply's.
            weather.setFahrenheit(startInFahrenheit)
            #expect(abs((weather.current?.temperature ?? .nan) - 3) < 0.001)
        }
    }

    /// A forecast asked for in one unit that arrives after a switch to the other is shown in the unit picked now.
    @Test @MainActor func aForecastArrivingAfterASwitchIsShownInTheNewUnit() async throws {
        let suite = "notchy.tests.weather.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "weatherFahrenheit")
        let boston = WeatherService.Place(name: "Boston", detail: "MA", latitude: 42.36, longitude: -71.06)
        defaults.set(try JSONEncoder().encode(boston), forKey: "weatherPlace")
        let weather = WeatherService(defaults: defaults)
        defer { weather.stop() }
        var waiting: [(Data?, Error?) -> Void] = []
        weather.send = { _, done in waiting.append(done) }
        weather.start(polls: false)
        weather.setFahrenheit(true) // asks again, in °F
        #expect(waiting.count == 2)
        waiting[0](Self.reply(), nil) // the °C answer arrives after the switch
        await drainMainQueue(after: 0)
        #expect(weather.useFahrenheit && abs((weather.current?.temperature ?? .nan) - 37.4) < 0.001)
    }

    /// A reply with an impossible temperature (1e20, as a broken or hostile server could send) crashed Notchy as soon as
    /// the forecast was shown: a whole number of degrees can't hold it. Every temperature field, both signs: the value
    /// counts as missing (the rest of the forecast shows), and showing or telling the forecast never crashes.
    @Test @MainActor func anImpossibleTemperatureNeverCrashesNotchy() async throws {
        let fields: [(String, String, hours: Int, days: Int)] = [
            ("current", "temperature_2m", 4, 3), ("current", "apparent_temperature", 4, 3),
            ("hourly", "temperature_2m", 3, 3), ("daily", "temperature_2m_max", 4, 2), ("daily", "temperature_2m_min", 4, 2),
        ]
        for (block, key, hours, days) in fields {
            for huge in [1e20, -1e20, 1e300] {
                let weather = try await Self.load(Self.reply { json in
                    var b = json[block] as! [String: Any]
                    if block == "current" { b[key] = huge } else { var list = b[key] as! [Double]; list[0] = huge; b[key] = list }
                    json[block] = b
                })
                let name = "\(block).\(key) = \(huge)"
                #expect(weather.status == .ready, "[\(name)] \(weather.status)")
                #expect(weather.hours.count == hours && weather.days.count == days, "[\(name)] \(weather.hours.count) h \(weather.days.count) d")
                guard let c = weather.current else { Issue.record("[\(name)] no current weather"); continue }
                let all = [c.temperature] + [c.feelsLike].compactMap { $0 } + weather.hours.map(\.temperature)
                    + weather.days.flatMap { [$0.high, $0.low] }
                #expect(all.allSatisfy(WeatherService.plausible), "[\(name)] \(all)")
                // A missing current temperature comes from this hour's forecast, as for a null.
                #expect(c.temperature == (key == "temperature_2m" && block == "current" ? 7 : 3), "[\(name)]")
                _ = all.map(weather.format) // shown: no crash
            }
        }
        // Formatting itself never crashes, whatever it's handed.
        for t in [Double.infinity, -.infinity, .nan, 1e20, -1e20, .greatestFiniteMagnitude] {
            #expect(WeatherService.degrees(t) == "–°", "\(t)")
        }
        #expect(WeatherService.degrees(-150) == "-150°" && WeatherService.degrees(200) == "200°")
    }
}

extension WeatherReplyTests {
    /// An odd number where a whole one belongs (a 55.5% chance of rain, a sky code of 1e20, a word) failed the whole
    /// forecast: "Weather unavailable". Every whole-number field: the forecast shows, a fraction rounds, and anything
    /// else counts as missing (an hour or day without its sky is skipped; a missing chance of rain reads 0%).
    @Test @MainActor func anOddWholeNumberNeverHidesTheForecast() async throws {
        let fields: [(String, String)] = [("current", "weather_code"), ("current", "is_day"), ("hourly", "weather_code"),
                                          ("hourly", "precipitation_probability"), ("hourly", "is_day"),
                                          ("daily", "weather_code"), ("daily", "precipitation_probability_max")]
        for (block, key) in fields {
            for odd in [55.5 as Any, 1e20, -1e20, "rain", [1]] {
                let weather = try await Self.load(Self.reply { json in
                    var b = json[block] as! [String: Any]
                    if block == "current" { b[key] = odd } else { var list = b[key] as! [Any]; list[0] = odd; b[key] = list }
                    json[block] = b
                })
                let name = "\(block).\(key) = \(odd)"
                #expect(weather.status == .ready && weather.current != nil, "[\(name)] \(weather.status)")
                let fraction = (odd as? Double) == 55.5
                let skipsOne = key == "weather_code" && block != "current" && !fraction
                #expect(weather.hours.count == (skipsOne && block == "hourly" ? 3 : 4), "[\(name)] \(weather.hours.count) hours")
                #expect(weather.days.count == (skipsOne && block == "daily" ? 2 : 3), "[\(name)] \(weather.days.count) days")
                #expect((weather.hours.map(\.precipitation) + weather.days.map(\.precipitation)).allSatisfy { (0...100).contains($0) })
                if key == "precipitation_probability", fraction { #expect(weather.hours.first?.precipitation == 56) }
            }
        }
    }

    /// The first unit (before one is picked in Settings) ignored the Mac's own Temperature setting: a US English Mac set
    /// to Celsius showed °F. Every setting × every measurement system: the Mac's setting wins, otherwise the region's
    /// system (°F only for US units).
    @Test func theFirstUnitFollowsTheMacsTemperatureSetting() {
        for system in [Locale.MeasurementSystem.us, .uk, .metric] {
            #expect(WeatherService.defaultFahrenheit(macSetting: "Celsius", measurementSystem: system) == false, "\(system)")
            #expect(WeatherService.defaultFahrenheit(macSetting: "Fahrenheit", measurementSystem: system) == true, "\(system)")
            for unset in [nil, "", "Kelvin"] as [String?] {
                #expect(WeatherService.defaultFahrenheit(macSetting: unset, measurementSystem: system) == (system == .us), "\(system)")
            }
        }
        // Locales as people really set them: the region decides only while the Mac's setting is unset.
        for (id, fahrenheit) in [("en_US", true), ("en_GB", false), ("de_DE", false), ("ja_JP", false), ("en_CA", false),
                                 ("es_US", true), ("ar_SA", false), ("he_IL", false)] {
            let system = Locale(identifier: id).measurementSystem
            #expect(WeatherService.defaultFahrenheit(macSetting: nil, measurementSystem: system) == fahrenheit, "\(id)")
            #expect(WeatherService.defaultFahrenheit(macSetting: "Celsius", measurementSystem: system) == false, "\(id)")
        }
    }
}
