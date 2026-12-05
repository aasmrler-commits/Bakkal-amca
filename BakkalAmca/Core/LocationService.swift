import Foundation
import CoreLocation

/// Tek seferlik konum + adres.
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    @MainActor
    func current() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            // izin penceresinin cevabını bekle
            for _ in 0..<60 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if manager.authorizationStatus != .notDetermined { break }
            }
        }
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways else {
            return nil
        }
        if continuation != nil { return nil }
        return await withCheckedContinuation { c in
            continuation = c
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        continuation?.resume(returning: locations.last)
        continuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        continuation?.resume(returning: nil)
        continuation = nil
    }

    static func address(for location: CLLocation) async -> String? {
        guard let p = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return nil }
        return [p.name, p.subLocality, p.locality, p.administrativeArea, p.country]
            .compactMap { $0 }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .joined(separator: ", ")
    }
}
