import CoreLocation
import SwiftUI

/// Weather from Open-Meteo (free, no account or API key). Location comes from Core Location,
/// or from a city the user picks in Settings.
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Place: Codable, Equatable, Identifiable, Hashable {
        var name: String
        var detail: String
        var latitude: Double
        var longitude: Double
        var id: String { "\(latitude),\(longitude)" }
    }

    struct Current: Equatable {
        var temperature: Double
        /// nil when the reply left it out.
        var feelsLike: Double?
        var code: Int
        var isDay: Bool
        var wind: Double?
        var humidity: Double?
    }

    struct Hour: Identifiable, Equatable {
        var id: Date { time }
        var time: Date
        var temperature: Double
        var code: Int
        var isDay: Bool
        var precipitation: Int
    }

    struct Day: Identifiable, Equatable {
        var id: Date { date }
        var date: Date
        var code: Int
        var high: Double
        var low: Double
        var precipitation: Int
    }

    enum Status: Equatable { case idle, loading, ready, needsLocation, failed(String) }

    @Published private(set) var current: Current?
    @Published private(set) var hours: [Hour] = []
    @Published private(set) var days: [Day] = []
    @Published private(set) var placeName: String?
    @Published private(set) var status: Status = .idle
    @Published private(set) var manualPlace: Place?
    @Published private(set) var useFahrenheit: Bool
    @Published private(set) var locationStatus: CLAuthorizationStatus = .notDetermined
    /// The forecast place's time zone, from the reply. A day in `days` is midnight there, so its weekday and "Today"
    /// are worked out there too: a city far from this Mac's time zone would otherwise show the neighbouring weekday.
    @Published private(set) var placeTimeZone: TimeZone = .current
    /// Set by the Weather tab's "Choose a city": Settings → Features opens the city picker (and clears this).
    @Published var cityPickerRequested = false

    private let manager = CLLocationManager()
    private var coordinate: CLLocationCoordinate2D?
    /// When macOS last said where the Mac is. A MacBook travels: an older location is asked for again.
    private var coordinateDate: Date?
    static let locationMaxAge: TimeInterval = 30 * 60
    /// Asks macOS where the Mac is now (tests count the asks instead).
    var locate: (() -> Void)?
    /// The clock (tests move it).
    var now: () -> Date = Date.init
    /// Whether Notchy may use Location (tests answer for macOS).
    lazy var authorization: () -> CLAuthorizationStatus = { [unowned self] in self.manager.authorizationStatus }
    private var timer: Timer?
    private var lastFetch: Date?
    private(set) var isRunning = false
    /// Counts starts and stops: a forecast asked for before a stop is dropped, even if the service started again since.
    private var activation = 0
    private let defaults: UserDefaults
    /// Sends one forecast request (tests swap it, so nothing leaves the Mac).
    var send: (URL, @escaping (Data?, Error?) -> Void) -> Void = { url, done in
        URLSession.shared.dataTask(with: url) { data, _, error in done(data, error) }.resume()
    }

    /// `defaults` is where the unit and picked city are kept (tests pass their own).
    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
        if let f = defaults.object(forKey: "weatherFahrenheit") as? Bool {
            useFahrenheit = f
        } else {
            useFahrenheit = Self.defaultFahrenheit(macSetting: Self.macTemperatureSetting(),
                                                   measurementSystem: Locale.current.measurementSystem)
        }
        if let data = defaults.data(forKey: "weatherPlace") {
            manualPlace = try? JSONDecoder().decode(Place.self, from: data)
        }
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationStatus = manager.authorizationStatus
    }

    // MARK: Lifecycle

    /// Whether it refreshes every 15 minutes by itself. Off (a Weather tile on Home with the Weather tab off): it loads
    /// once and then only while Home is open, so nothing runs while the island is closed.
    private(set) var polls = true

    func start(polls: Bool = true) {
        guard !isDemoMode else { return }
        guard !isRunning else { setPolls(polls); return }
        isRunning = true
        activation += 1
        self.polls = polls
        refresh()
        if polls { timer = Timer.every(15 * 60) { [weak self] _ in self?.refresh() } }
    }

    /// Turns the 15-minute refresh on (catching up first if the forecast is old) or off. Only while started.
    func setPolls(_ on: Bool) {
        guard isRunning, on != polls else { return }
        polls = on
        timer?.invalidate()
        timer = nil
        guard on else { return }
        refreshIfStale()
        timer = Timer.every(15 * 60) { [weak self] _ in self?.refresh() }
    }

    func stop() {
        isRunning = false
        activation += 1
        polls = true
        timer?.invalidate()
        timer = nil
    }

    func refreshIfStale() {
        guard isRunning else { return }
        if lastFetch.map({ Date().timeIntervalSince($0) > 10 * 60 }) ?? true { refresh() }
    }

    func refresh() {
        if let p = manualPlace {
            placeName = p.name
            fetch(latitude: p.latitude, longitude: p.longitude)
        } else if let c = coordinate, !Self.needsFreshLocation(since: coordinateDate, now: now()) {
            fetch(latitude: c.latitude, longitude: c.longitude)
        } else {
            // First time, or the Mac may have moved since: ask where it is (the answer fetches the forecast, and if
            // there's no answer the last place is used).
            requestLocation()
        }
    }

    // MARK: Settings

    /// The unit to start with before one is picked in Settings: the Mac's own Temperature setting (System Settings →
    /// General → Language & Region → Temperature) when it's set, otherwise the region's measurement system (°F only for
    /// US units). A US English Mac set to Celsius once showed °F.
    static func defaultFahrenheit(macSetting: String?, measurementSystem: Locale.MeasurementSystem) -> Bool {
        switch macSetting {
        case "Fahrenheit": true
        case "Celsius": false
        default: measurementSystem == .us
        }
    }

    /// macOS keeps the Temperature setting in the global preferences ("Celsius" or "Fahrenheit"), only once it's been
    /// changed from the region's default.
    static func macTemperatureSetting() -> String? {
        CFPreferencesCopyAppValue("AppleTemperatureUnit" as CFString, kCFPreferencesAnyApplication) as? String
    }

    func setFahrenheit(_ on: Bool) {
        let was = useFahrenheit
        useFahrenheit = on
        defaults.set(on, forKey: "weatherFahrenheit")
        // What's on screen switches at once (and stays right offline), instead of showing the old numbers in the new
        // unit until the next forecast arrives.
        if was != on { convertShown(toFahrenheit: on) }
        if isRunning { refresh() }
    }

    /// A temperature in the other unit.
    static func convert(_ t: Double, toFahrenheit: Bool) -> Double { toFahrenheit ? t * 9 / 5 + 32 : (t - 32) * 5 / 9 }
    /// A wind speed in the other unit (mph for °F, km/h for °C).
    static func convertWind(_ w: Double, toFahrenheit: Bool) -> Double { toFahrenheit ? w / 1.609344 : w * 1.609344 }

    private func convertShown(toFahrenheit f: Bool) {
        let t = { Self.convert($0, toFahrenheit: f) }
        if var c = current {
            c.temperature = t(c.temperature)
            c.feelsLike = c.feelsLike.map(t)
            c.wind = c.wind.map { Self.convertWind($0, toFahrenheit: f) }
            current = c
        }
        hours = hours.map { var h = $0; h.temperature = t(h.temperature); return h }
        days = days.map { var d = $0; d.high = t(d.high); d.low = t(d.low); return d }
    }

    /// nil = use the Mac's location.
    func setPlace(_ place: Place?) {
        manualPlace = place
        if let place, let data = try? JSONEncoder().encode(place) {
            defaults.set(data, forKey: "weatherPlace")
        } else {
            defaults.removeObject(forKey: "weatherPlace")
            placeName = nil
        }
        current = nil
        if isRunning { refresh() }
    }

    func search(_ query: String, completion: @escaping ([Place]) -> Void) {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "6"),
                        .init(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en")]
        struct Response: Decodable {
            struct R: Decodable { let name: String; let latitude: Double; let longitude: Double; let admin1: String?; let country: String? }
            let results: [R]?
        }
        URLSession.shared.dataTask(with: c.url!) { data, _, _ in
            let results = data.flatMap { try? JSONDecoder().decode(Response.self, from: $0) }?.results ?? []
            let places = results.map {
                Place(name: $0.name, detail: [$0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "),
                      latitude: $0.latitude, longitude: $0.longitude)
            }
            DispatchQueue.main.async { completion(places) }
        }.resume()
    }

    // MARK: Location

    /// Whether the Mac's location is too old to trust (or unknown).
    static func needsFreshLocation(since date: Date?, now: Date) -> Bool {
        guard let date else { return true }
        return now.timeIntervalSince(date) > locationMaxAge
    }

    func requestLocation() {
        guard !isDemoMode else { return } // the demo's weather is a sample: no location
        if let locate { return locate() }
        switch manager.authorizationStatus {
        case .notDetermined:
            status = .loading
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            status = .needsLocation
        default:
            status = current == nil ? .loading : status
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        locationStatus = manager.authorizationStatus
        guard isRunning, manualPlace == nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .denied, .restricted: status = .needsLocation
        default: manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Stopped meanwhile (the Weather tab turned off, or its Home tile removed): the location goes nowhere.
        guard Self.usesLocation(running: isRunning, manualPlace: manualPlace), let loc = locations.last else { return }
        let moved = coordinate.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: loc) > 1000 } ?? true
        coordinate = loc.coordinate
        coordinateDate = now()
        fetch(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)
        // The place name is looked up again only when the Mac really moved. (Tests, which set `locate`, never call
        // Apple's geocoder.)
        guard moved || placeName == nil, locate == nil else { return }
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] marks, _ in
            DispatchQueue.main.async {
                self?.placeName = marks?.first?.locality ?? marks?.first?.name
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard manualPlace == nil else { return }
        // Location was turned off: the last place is never sent again, and the tile asks for Location.
        if (error as? CLError)?.code == .denied || [.denied, .restricted].contains(authorization()) {
            status = .needsLocation
            return
        }
        // Asked again (the last location was old) and got no answer: the last place is better than nothing.
        if let c = coordinate { return fetch(latitude: c.latitude, longitude: c.longitude) }
        // macOS can't tell where this Mac is (no Wi-Fi nearby, a Mac mini, Location Services off for everyone): the
        // tile and tab offer to choose a city, since trying again won't find it either.
        status = .needsLocation
    }

    // MARK: Forecast

    /// Whether Location is off for Notchy (denied, or not allowed on this Mac).
    static func locationOff(_ status: CLAuthorizationStatus) -> Bool { status == .denied || status == .restricted }

    /// Whether a location from macOS is used to ask for the forecast: only while running, and only with no city picked.
    static func usesLocation(running: Bool, manualPlace: Place?) -> Bool { running && manualPlace == nil }

    private func fetch(latitude: Double, longitude: Double) {
        // Nothing is sent while stopped; a reply to a request sent before a stop is dropped.
        guard isRunning else { return }
        let sentIn = activation, sentFahrenheit = useFahrenheit
        if current == nil { status = .loading }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.3f", latitude)),
            .init(name: "longitude", value: String(format: "%.3f", longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"),
            .init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "6"),
            .init(name: "temperature_unit", value: useFahrenheit ? "fahrenheit" : "celsius"),
            .init(name: "wind_speed_unit", value: useFahrenheit ? "mph" : "kmh"),
        ]
        send(c.url!) { [weak self] data, error in
            let parsed = data.flatMap { try? JSONDecoder().decode(ForecastResponse.self, from: $0) }
            DispatchQueue.main.async {
                guard let self, self.isRunning, sentIn == self.activation else { return }
                guard let parsed, self.apply(parsed, fahrenheit: sentFahrenheit) else {
                    if self.current == nil { self.status = .failed(error == nil ? "Weather unavailable" : "You're offline") }
                    return
                }
            }
        }
    }

    /// Shows what the reply holds. Returns false (and changes nothing) when it holds nothing to show for right now.
    /// `fahrenheit`: the unit the forecast was asked for. The unit may have been switched while it was on its way, so
    /// its numbers are converted to the one picked now.
    private func apply(_ r: ForecastResponse, fahrenheit: Bool) -> Bool {
        let tz = Self.timeZone(identifier: r.timezone, offset: r.utc_offset_seconds)
        let hourFmt = DateFormatter()
        hourFmt.locale = Locale(identifier: "en_US_POSIX")
        hourFmt.timeZone = tz
        hourFmt.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let dayFmt = DateFormatter()
        dayFmt.locale = hourFmt.locale
        dayFmt.timeZone = tz
        dayFmt.dateFormat = "yyyy-MM-dd"

        // A temperature no place on Earth has, in either unit, is treated as missing: shown or rounded to a whole number,
        // a value like 1e20 would crash Notchy.
        func sane(_ t: Double??) -> Double? { (t ?? nil).flatMap { Self.plausible($0) ? $0 : nil } }
        // Codes, day/night and chances of rain are whole numbers; anything else in their place counts as missing.
        func whole(_ w: Whole??) -> Int? { (w ?? nil)?.value }
        func chance(_ w: Whole??) -> Int { whole(w).map { min(100, max(0, $0)) } ?? 0 }
        // The reply is the network's: any value can be null or missing, and its lists can be shorter than `time` or hold
        // gaps. A missing hour or day is skipped, never read past the end of a list.
        let now = Date().addingTimeInterval(-3600)
        let newHours = (r.hourly.map { hourly in (hourly.time ?? []).indices.compactMap { i -> Hour? in
            guard let text = hourly.time?[i], let t = hourFmt.date(from: text), t > now,
                  let temperature = sane(hourly.temperature_2m?[safe: i]),
                  let code = whole(hourly.weather_code?[safe: i]) else { return nil }
            return Hour(time: t, temperature: temperature, code: code,
                        isDay: (whole(hourly.is_day?[safe: i]) ?? 1) == 1,
                        precipitation: chance(hourly.precipitation_probability?[safe: i]))
        } } ?? []).prefix(8).map { $0 }
        let newDays = r.daily.map { daily in (daily.time ?? []).indices.compactMap { i -> Day? in
            guard let text = daily.time?[i], let d = dayFmt.date(from: text),
                  let code = whole(daily.weather_code?[safe: i]),
                  let high = sane(daily.temperature_2m_max?[safe: i]),
                  let low = sane(daily.temperature_2m_min?[safe: i]) else { return nil }
            return Day(date: d, code: code, high: high, low: low,
                       precipitation: chance(daily.precipitation_probability_max?[safe: i]))
        } } ?? []
        // Right now: what the reply says, with a missing temperature or sky taken from this hour's forecast.
        let c = r.current
        let thisHour = newHours.first
        let newCurrent = (sane(c?.temperature_2m) ?? thisHour?.temperature).flatMap { temperature in
            (c?.weather_code?.value ?? thisHour?.code).map { code in
                Current(temperature: temperature, feelsLike: sane(c?.apparent_temperature), code: code,
                        isDay: c?.is_day?.value.map { $0 == 1 } ?? thisHour?.isDay ?? true,
                        wind: c?.wind_speed_10m.flatMap { (0..<2000).contains($0) ? $0 : nil },
                        humidity: c?.relative_humidity_2m.flatMap { (0...100).contains($0) ? $0 : nil })
            }
        }
        // Nothing to show for right now (no hours either): it counts as failed, so an old "now" is never shown as fresh
        // and the next refresh asks again.
        guard let newCurrent else { return false }
        current = newCurrent
        hours = newHours
        days = newDays
        if placeTimeZone != tz { placeTimeZone = tz }
        lastFetch = Date()
        status = .ready
        if fahrenheit != useFahrenheit { convertShown(toFahrenheit: useFahrenheit) }
        return true
    }

    /// The place's time zone: by name (it knows daylight saving), else by its offset from GMT, else this Mac's.
    static func timeZone(identifier: String?, offset: Int?) -> TimeZone {
        identifier.flatMap(TimeZone.init(identifier:)) ?? offset.flatMap(TimeZone.init(secondsFromGMT:)) ?? .current
    }

    /// The forecast place's calendar (this Mac's calendar, in the place's time zone).
    var placeCalendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = placeTimeZone
        return calendar
    }

    /// A forecast day's short weekday ("Mon"), as it is at the place.
    func weekday(_ day: Date) -> String {
        day.formatted(Date.FormatStyle(timeZone: placeTimeZone).weekday(.abbreviated))
    }

    /// A forecast hour ("5 PM"), as the clock reads at the place, like the day labels.
    static func hourName(_ time: Date, in timeZone: TimeZone) -> String {
        time.formatted(Date.FormatStyle(timeZone: timeZone).hour())
    }

    /// "Now" for the hour that `now` falls in, else the hour at the place.
    func hourLabel(_ time: Date, now: Date = Date()) -> String {
        placeCalendar.isDate(time, equalTo: now, toGranularity: .hour) ? "Now" : Self.hourName(time, in: placeTimeZone)
    }

    /// "Today" for the place's today, else its weekday.
    func dayLabel(_ day: Date, now: Date = Date()) -> String {
        placeCalendar.isDate(day, inSameDayAs: now) ? "Today" : weekday(day)
    }

    /// The forecast for the place's day that `now` falls in.
    func day(at now: Date) -> Day? {
        let calendar = placeCalendar
        return days.first { calendar.isDate($0.date, inSameDayAs: now) }
    }

    func applyDemo() {
        placeName = "Cupertino"
        current = Current(temperature: 68, feelsLike: 67, code: 1, isDay: true, wind: 6, humidity: 48)
        let base = Calendar.current.date(bySetting: .minute, value: 0, of: Date()) ?? Date()
        let temps: [Double] = [68, 70, 71, 71, 69, 66, 63, 61]
        let codes = [1, 1, 2, 2, 3, 3, 61, 61]
        hours = temps.indices.map { Hour(time: base.addingTimeInterval(Double($0) * 3600), temperature: temps[$0],
                                         code: codes[$0], isDay: $0 < 5, precipitation: $0 >= 6 ? 60 : 5) }
        let dayData: [(Int, Double, Double)] = [(1, 72, 54), (61, 64, 51), (3, 66, 50), (0, 74, 53), (2, 71, 55), (0, 75, 56)]
        let today = Calendar.current.startOfDay(for: Date())
        days = dayData.indices.map {
            Day(date: today.addingTimeInterval(Double($0) * 86400), code: dayData[$0].0, high: dayData[$0].1,
                low: dayData[$0].2, precipitation: dayData[$0].0 == 61 ? 70 : 10)
        }
        useFahrenheit = true
        placeTimeZone = .current
        status = .ready
    }

    /// The demo's Weather tab with no location and no city (`weather-no-location`).
    func applyDemoNoLocation() {
        current = nil
        hours = []
        days = []
        placeName = nil
        status = .needsLocation
    }

    // MARK: Formatting

    func format(_ t: Double) -> String { Self.degrees(t) }

    /// Whether a temperature (°C or °F) is one a forecast can really have.
    static func plausible(_ t: Double) -> Bool { (-150...200).contains(t) }

    /// A temperature as a whole number of degrees ("-3°"), or "–°" for one no forecast can have (never a crash).
    static func degrees(_ t: Double) -> String { plausible(t) ? "\(Int(t.rounded()))°" : "–°" }

    static func symbol(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 65, 82: "cloud.heavyrain.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    static func describe(code: Int) -> String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51...57: "Drizzle"
        case 65, 82: "Heavy rain"
        case 61...67, 80...82: "Rain"
        case 71...77, 85, 86: "Snow"
        case 95...99: "Thunderstorms"
        default: "—"
        }
    }
}

/// A whole number in the reply (a sky code, day or night, a chance of rain). Anything else there (55.5 rounds; 1e20, a
/// word or a list counts as missing) never fails the whole forecast.
private struct Whole: Decodable {
    let value: Int?
    init(from decoder: Decoder) throws {
        let d = try? decoder.singleValueContainer().decode(Double.self)
        value = d.flatMap { $0.isFinite && abs($0) <= 1_000_000 ? Int($0.rounded()) : nil }
    }
}

/// Every field is optional: a null or missing value skips only that value, never the whole forecast.
private struct ForecastResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double?
        let apparent_temperature: Double?
        let weather_code: Whole?
        let is_day: Whole?
        let wind_speed_10m: Double?
        let relative_humidity_2m: Double?
    }
    struct Hourly: Decodable {
        let time: [String?]?
        let temperature_2m: [Double?]?
        let weather_code: [Whole?]?
        let precipitation_probability: [Whole?]?
        let is_day: [Whole?]?
    }
    struct Daily: Decodable {
        let time: [String?]?
        let weather_code: [Whole?]?
        let temperature_2m_max: [Double?]?
        let temperature_2m_min: [Double?]?
        let precipitation_probability_max: [Whole?]?
    }
    let utc_offset_seconds: Int?
    /// The place's time zone name, such as "Asia/Tokyo" (asked for with `timezone=auto`).
    let timezone: String?
    let current: Current?
    let hourly: Hourly?
    let daily: Daily?
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
