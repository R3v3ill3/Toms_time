import CoreLocation
import Observation
import TomsTimeCore
import WidgetKit

@MainActor @Observable
final class Model: NSObject {
    private(set) var place = Store.place
    private(set) var tides = Store.tides
    private(set) var isLocating = false
    private(set) var message: String?

    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer // tides use a 5 km grid
        #if DEBUG
        // TT_PLACE="lat,lng,name" in the environment skips location, for simulators and screenshots.
        if let parts = ProcessInfo.processInfo.environment["TT_PLACE"]?.split(separator: ","), parts.count == 3,
           let lat = Double(parts[0]), let lng = Double(parts[1]) {
            place = Place(latitude: lat, longitude: lng, name: String(parts[2]))
            Store.place = place
        }
        #endif
    }

    /// Called whenever the app comes to the front.
    func wake() {
        if let place, Date().timeIntervalSince(place.updated) < 600 {
            Task { await refresh() }
        } else {
            locate()
        }
    }

    func locate() {
        message = nil
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            message = "Location is off for Tom’s Time. Turn it on in Settings, Privacy & Security, Location Services."
            Task { await refresh() }
        default:
            isLocating = true
            manager.requestLocation()
        }
    }

    private func refresh() async {
        let reached = await Store.refreshTides()
        tides = Store.tides
        if !reached { message = "Tides could not be loaded. Check your connection." }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func arrived(latitude: Double, longitude: Double) async {
        isLocating = false
        let old = place
        var new = Place(latitude: latitude, longitude: longitude)
        if old?.gridQuery == new.gridQuery { new.name = old?.name ?? "" }
        place = new
        Store.place = new
        await refresh()
        if new.name.isEmpty {
            let marks = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: latitude, longitude: longitude))
            if let name = marks?.first?.locality ?? marks?.first?.name, place == new {
                new.name = name
                place = new
                Store.place = new
            }
        }
    }

    private func failed() async {
        isLocating = false
        message = place == nil ? "Your location could not be found. Try again outdoors."
                               : "Your location could not be updated. Showing the last place."
        await refresh()
    }
}

extension Model: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status != .notDetermined, self.place == nil { self.locate() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        let (lat, lng) = (c.latitude, c.longitude)
        Task { @MainActor in await self.arrived(latitude: lat, longitude: lng) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in await self.failed() }
    }
}
