import CoreLocation
import Observation

/// The phone's GPS, for where the train is and how fast it goes.
@Observable
class SpeedManager: NSObject, CLLocationManagerDelegate {
    // MARK: - Properties

    private(set) var lastLocation: CLLocation?

    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
    }

    // MARK: - Methods

    func startMonitoring() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
    }

    func stopMonitoring() {
        locationManager.stopUpdatingLocation()
        lastLocation = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        lastLocation = locations.last ?? lastLocation
    }
}
