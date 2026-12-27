import Foundation
import Testing
@testable import NotchIsland

/// Settings → Features → Weather → Units, and how the forecast is read and shown in each. Nothing leaves the Mac: each
/// test answers the forecast request itself and looks at what was asked for.
@Suite("Weather units and parsing", .serialized)
struct WeatherUnitsTests {
    /// A weather service with its own settings (`fahrenheit` nil: never chosen) and a picked city, answering every
    /// request with `reply` and recording what was asked.
    @MainActor static func service(fahrenheit: Bool?, reply: Data = WeatherReplyTests.reply(),
                                   asked: @escaping (URLComponents) -> Void = { _ in }) throws -> (WeatherService, String) {
        let suite = "notchy.tests.weather-units.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        if let fahrenheit { defaults.set(fahrenheit, forKey: "weatherFahrenheit") }
        let boston = WeatherService.Place(name: "Boston", detail: "MA", latitude: 42.36, longitude: -71.06)
        defaults.set(try JSONEncoder().encode(boston), forKey: "weatherPlace")
        let weather = WeatherService(defaults: defaults)
        weather.send = { url, done in
            if let c = URLComponents(url: url, resolvingAgainstBaseURL: false) { asked(c) }
            done(reply, nil)
        }
        return (weather, suite)
    }

    static func value(_ name: String, in c: URLComponents) -> String? { c.queryItems?.first { $0.name == name }?.value }

    /// Celsius asks for °C and km/h, Fahrenheit for °F and mph, and the reply's numbers are shown as they came, in that
    /// unit: temperatures, feels-like, highs and lows, and the wind.
    @Test @MainActor func eachUnitAsksForItsOwnTemperatureAndWindUnits() async throws {
        for fahrenheit in [false, true] {
            var asked: URLComponents?
            let (weather, suite) = try Self.service(fahrenheit: fahrenheit) { asked = $0 }
            defer { weather.stop(); UserDefaults().removePersistentDomain(forName: suite) }
            weather.start(polls: false)
            await drainMainQueue(after: 0)
            let c = try #require(asked, "nothing was asked for")
            #expect(Self.value("temperature_unit", in: c) == (fahrenheit ? "fahrenheit" : "celsius"))
            #expect(Self.value("wind_speed_unit", in: c) == (fahrenheit ? "mph" : "kmh"))
            #expect(Self.value("latitude", in: c) == "42.360" && Self.value("longitude", in: c) == "-71.060")
            #expect(weather.useFahrenheit == fahrenheit)
            let now = try #require(weather.current)
            #expect(now.temperature == 3 && now.feelsLike == 1 && now.wind == 5 && now.humidity == 60 && now.code == 61 && !now.isDay)
            #expect(weather.days.map(\.high) == [5, 6, 7] && weather.days.map(\.low) == [0, 1, 2])
            #expect(weather.days.map(\.precipitation) == [0, 50, 90])
        }
    }

    /// The unit picked in Settings is kept, and wins over the Mac's region either way.
    @Test @MainActor func thePickedUnitIsKeptAndWinsOverTheRegion() throws {
        for fahrenheit in [false, true] {
            let (weather, suite) = try Self.service(fahrenheit: nil)
            defer { UserDefaults().removePersistentDomain(forName: suite) }
            weather.setFahrenheit(fahrenheit)
            let again = WeatherService(defaults: UserDefaults(suiteName: suite)!)
            #expect(again.useFahrenheit == fahrenheit, "a new start keeps \(fahrenheit ? "°F" : "°C")")
        }
    }

    /// Temperatures are shown rounded to the nearest degree, half away from zero, with no minus sign on a zero, for
    /// every tenth of a degree from -60 to 60.
    @Test @MainActor func temperaturesRoundToTheNearestDegree() throws {
        let (weather, suite) = try Self.service(fahrenheit: false)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        #expect(weather.format(-0.4) == "0°" && weather.format(0.4) == "0°")
        #expect(weather.format(2.5) == "3°" && weather.format(-2.5) == "-3°" && weather.format(-0.5) == "-1°")
        for tenth in -600...600 {
            let t = Double(tenth) / 10
            let text = weather.format(t)
            #expect(text.hasSuffix("°") && text != "-0°", "\(t) → \(text)")
            #expect(Int(text.dropLast()) == Int(t.rounded()), "\(t) → \(text)")
        }
    }

    /// Hours already past (more than an hour ago) are dropped, at most 8 hours are kept, in order, and a missing chance
    /// of rain reads as 0%.
    @Test @MainActor func onlyTheNextEightHoursAreKept() async throws {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd'T'HH:00"
        let offsets: [Int] = Array(-3...12) // three hours ago to twelve hours from now
        let times: [String] = offsets.map { fmt.string(from: Date().addingTimeInterval(Double($0) * 3600)) }
        let temperatures: [Double] = offsets.map { Double($0) }
        let ones: [Int] = offsets.map { _ in 1 }
        let hourly: [String: Any] = ["time": times, "temperature_2m": temperatures, "weather_code": ones, "is_day": ones]
        let reply = WeatherReplyTests.reply { json in json["hourly"] = hourly }
        let (weather, suite) = try Self.service(fahrenheit: false, reply: reply)
        defer { weather.stop(); UserDefaults().removePersistentDomain(forName: suite) }
        weather.start(polls: false)
        await drainMainQueue(after: 0)
        #expect(weather.hours.count == 8)
        #expect(weather.hours.allSatisfy { $0.time > Date().addingTimeInterval(-3600 - 60) })
        #expect(weather.hours.map(\.time) == weather.hours.map(\.time).sorted())
        #expect(weather.hours.allSatisfy { $0.precipitation == 0 })
    }

    /// Every sky code Open-Meteo sends has a symbol and a name, day and night; an unknown code falls back quietly.
    @Test func everyWeatherCodeHasASymbolAndAName() {
        let known = [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99]
        for code in known {
            #expect(WeatherService.describe(code: code) != "—", "\(code)")
            for day in [true, false] { #expect(!WeatherService.symbol(code: code, isDay: day).isEmpty) }
        }
        #expect(WeatherService.describe(code: 42) == "—" && WeatherService.symbol(code: 42, isDay: true) == "cloud.fill")
        #expect(WeatherService.symbol(code: 0, isDay: false) == "moon.stars.fill")
        #expect(WeatherService.symbol(code: 65, isDay: true) == "cloud.heavyrain.fill")
    }
}
