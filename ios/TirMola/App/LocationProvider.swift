import CoreLocation
import Observation

@Observable @MainActor
final class LocationProvider: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var coordinate: CLLocationCoordinate2D?
    private(set) var denied = false
    private(set) var unavailable = false
    @ObservationIgnored private let manager = CLLocationManager()
    /// Yolda gelen her konum.
    @ObservationIgnored private var onFix: ((CLLocation) -> Void)?
    @ObservationIgnored private var latest: CLLocation?

    /// Yolda saniyede bir, en iyi doğrulukla ve ekran kilitliyken de konum alınır; bitince pil için eski hâline döner.
    func beginDriving(_ handler: @escaping (CLLocation) -> Void) {
        onFix = handler
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        if let latest, abs(latest.timestamp.timeIntervalSinceNow) < 10 { handler(latest) }
    }

    func endDriving() {
        onFix = nil
        manager.allowsBackgroundLocationUpdates = false
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 50
        manager.activityType = .other
        manager.pausesLocationUpdatesAutomatically = true
        coordinate = latest?.coordinate ?? coordinate
    }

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
        latest = fix
        // Yolda her saniye bütün ekranları tazelememek için yalnızca belirgin değişimde.
        if onFix == nil || coordinate.map({ RouteTracker.distance($0, fix.coordinate) > 200 }) ?? true { coordinate = fix.coordinate }
        unavailable = false
        onFix?(fix)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        unavailable = true
        if (error as? CLError)?.code == .denied {
            coordinate = nil
            denied = true
        }
    }
}
