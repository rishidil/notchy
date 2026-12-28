import CoreLocation
import Foundation
import Testing
@testable import NotchIsland

/// When the Mac's location can't be had, the weather still works: the tab and tile offer a city instead.
@Suite struct WeatherCityPickerTests {
    private static func scratchDefaults() -> (UserDefaults, String) {
        let name = "notchy.tests.weather-city.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    /// macOS couldn't find the Mac (no Wi-Fi nearby, a Mac mini, a network error) and the Weather tab only said
    /// "Couldn't find your location" with Try again, which never helps: there was no way to pick a city. Every way
    /// the first location can fail now leads to "Where are you?" with "Choose a city".
    @Test @MainActor func aMacThatCantFindItsLocationIsOfferedACity() {
        let codes: [CLError.Code] = [.locationUnknown, .network, .denied, .headingFailure, .deferredFailed, .promptDeclined]
        let auths: [CLAuthorizationStatus] = [.authorizedAlways, .denied, .restricted, .notDetermined]
        for code in codes {
            for auth in auths {
                let (defaults, name) = Self.scratchDefaults()
                defer { UserDefaults().removePersistentDomain(forName: name) }
                let weather = WeatherService(defaults: defaults)
                weather.locate = {}
                weather.authorization = { auth }
                var sent = 0
                weather.send = { _, _ in sent += 1 } // nothing leaves the Mac
                weather.start(polls: false)
                weather.locationManager(CLLocationManager(), didFailWithError: CLError(code))
                #expect(weather.status == .needsLocation, "[\(code.rawValue), \(auth.rawValue)] \(weather.status)")
                #expect(sent == 0, "[\(code.rawValue), \(auth.rawValue)] a forecast was asked for with no place")
                weather.stop()
            }
        }
        let reason = NotchViewModel.weatherHiddenReason(.needsLocation)
        #expect(reason.contains("Pick a city") && reason.contains("Settings → Features → Weather"))
    }

    /// With Location already allowed (macOS just couldn't tell where the Mac is), the tab and tile said to turn on
    /// Location, which goes nowhere. Only with Location off do they say to turn it on.
    @Test func onlyAMacWithLocationOffIsToldToTurnItOn() {
        let all: [CLAuthorizationStatus] = [.notDetermined, .restricted, .denied, .authorizedAlways]
        for status in all {
            let off = WeatherService.locationOff(status)
            #expect(off == (status == .denied || status == .restricted))
            let hint = WeatherTab.noLocationHint(locationOff: off)
            let reason = NotchViewModel.weatherHiddenReason(.needsLocation, locationOff: off)
            #expect(hint.contains("Choose a city") && reason.contains("Pick a city"), "[\(status.rawValue)] no city offered")
            #expect(hint.contains("turn on Location") == off, "[\(status.rawValue)] \(hint)")
            #expect(reason.contains("allow Location") == off, "[\(status.rawValue)] \(reason)")
            #expect(!hint.contains("!") && !reason.contains("!"))
        }
    }

    /// The Weather tab's "Choose a city" opened Settings at the top of Features, leaving someone to find the
    /// Weather section at the bottom. It now asks Features to open the city picker.
    @Test @MainActor func chooseACityOpensTheCityPicker() {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        #expect(!vm.weather.cityPickerRequested)
        vm.openWeatherCityPicker()
        #expect(vm.weather.cityPickerRequested && vm.lastOpenedSettingsPage == .features && !vm.isExpanded)
    }

    /// A city picked after the location failed gets its forecast, and the Mac's location is never used for it.
    @Test @MainActor func aCityPickedAfterLocationFailedLoadsItsForecast() {
        let (defaults, name) = Self.scratchDefaults()
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let weather = WeatherService(defaults: defaults)
        defer { weather.stop() }
        weather.locate = {}
        weather.authorization = { .denied }
        var sent: [URL] = []
        weather.send = { url, _ in sent.append(url) }
        weather.start(polls: false)
        weather.locationManager(CLLocationManager(), didFailWithError: CLError(.denied))
        #expect(weather.status == .needsLocation && sent.isEmpty)
        weather.setPlace(.init(name: "Lisbon", detail: "Portugal", latitude: 38.72, longitude: -9.14))
        let latitude = sent.last.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "latitude" }?.value }
        #expect(sent.count == 1 && latitude == "38.720" && weather.placeName == "Lisbon")
    }
}
