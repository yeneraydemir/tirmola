import CoreLocation
import Observation

@Observable @MainActor
final class LocationProvider: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var coordinate: CLLocationCoordinate2D?
    private(set) var denied = false
    private(set) var unavailable = false
    @ObservationIgnored private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.distanceFilter = 50
        locationManagerDidChangeAuthorization(manager)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        denied = false
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            unavailable = false
            manager.startUpdatingLocation()
        default:
            manager.stopUpdatingLocation()
            coordinate = nil
            denied = true
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, fix.horizontalAccuracy >= 0,
              abs(fix.timestamp.timeIntervalSinceNow) < 60 else { return }
        coordinate = fix.coordinate
        unavailable = false
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        unavailable = true
        if (error as? CLError)?.code == .denied {
            coordinate = nil
            denied = true
        }
    }
}
