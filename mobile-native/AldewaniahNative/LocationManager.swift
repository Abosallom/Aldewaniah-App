//  LocationManager.swift
//  One-shot location fetch for the check-in geofence (CoreLocation).

import Foundation
import CoreLocation

final class LocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var completion: ((CLLocation?) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// Requests permission if needed, then returns one location (or nil on failure).
    func requestOnce(_ done: @escaping (CLLocation?) -> Void) {
        completion = done
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()   // wait for delegate callback
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            finish(nil)
        }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            m.requestLocation()
        case .denied, .restricted:
            finish(nil)
        default:
            break
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        finish(locs.last)
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }

    private func finish(_ loc: CLLocation?) {
        let c = completion
        completion = nil
        DispatchQueue.main.async { c?(loc) }
    }

    /// Metres between two coordinates.
    static func distance(_ la1: Double, _ lo1: Double, _ la2: Double, _ lo2: Double) -> Double {
        CLLocation(latitude: la1, longitude: lo1)
            .distance(from: CLLocation(latitude: la2, longitude: lo2))
    }
}
