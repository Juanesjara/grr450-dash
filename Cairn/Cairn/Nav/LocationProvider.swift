import Foundation
import CoreLocation

/// Continuous GPS for navigation. Uses background location (the same mode that keeps
/// the app alive with the screen off), best-for-navigation accuracy, and reports
/// each fix to `onUpdate` (consumed by `NavEngine`).
final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?
    @Published private(set) var authStatus: CLAuthorizationStatus = .notDetermined

    var onUpdate: ((CLLocation) -> Void)?

    private let manager = CLLocationManager()
    /// True between `start()` and `stop()`; used to (re)start updates once
    /// authorization arrives.
    private(set) var isRunning = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.distanceFilter = kCLDistanceFilterNone
        // Blue status-bar pill while running in the background — also tells iOS the
        // background session is user-visible.
        manager.showsBackgroundLocationIndicator = true
        authStatus = manager.authorizationStatus
    }

    func requestAuthorization() { manager.requestAlwaysAuthorization() }

    /// Last fix, or the one iOS remembers when GPS isn't running.
    var lastKnown: CLLocation? { location ?? manager.location }

    /// One fix for the destination search, without keeping GPS on.
    func refresh() {
        guard !isRunning else { return }
        if manager.authorizationStatus == .notDetermined { requestAuthorization() } else { manager.requestLocation() }
    }

    func start() {
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        if !isRunning { DiagnosticsLog.shared.log("location", "started (auth=\(manager.authorizationStatus.rawValue))") }
        isRunning = true
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        if isRunning { DiagnosticsLog.shared.log("location", "stopped") }
        isRunning = false
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        location = loc
        onUpdate?(loc)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authStatus = manager.authorizationStatus
        DiagnosticsLog.shared.log("location", "authorization=\(manager.authorizationStatus.rawValue)")
        if isRunning, authStatus == .authorizedAlways || authStatus == .authorizedWhenInUse {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DiagnosticsLog.shared.log("location", "error: \(error.localizedDescription)")
    }
}
