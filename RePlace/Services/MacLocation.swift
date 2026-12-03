import CoreLocation

/// Where this Mac is. devicectl cannot read the iPhone's own position, so the Mac next to it
/// stands in for the real location on the map. The position is only shown, never sent anywhere.
struct Locator {
    enum Result: Equatable {
        case found(Spot)
        /// The user did not allow it, or Location Services are off.
        case denied
        case unavailable
    }

    var current: @MainActor () async -> Result

    /// Finds nothing; used in tests.
    static let silent = Locator(current: { .unavailable })

    static let system = Locator(current: { await MacLocation.shared.current() })
}

private final class MacLocation: NSObject, CLLocationManagerDelegate {
    static let shared = MacLocation()

    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<Locator.Result, Never>] = []

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func current() async -> Locator.Result {
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { proceed() }
        }
    }

    /// Asks for permission first if that has not happened yet, then for one position.
    private func proceed() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()  // continues in the delegate
        case .denied, .restricted: finish(.denied)
        default: manager.requestLocation()
        }
    }

    private func finish(_ result: Locator.Result) {
        let continuations = waiting
        waiting = []
        for continuation in continuations { continuation.resume(returning: result) }
    }

    // Core Location calls these on the main thread, where the manager was created.

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard !waiting.isEmpty, self.manager.authorizationStatus != .notDetermined else { return }
            proceed()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        let spot = Spot(latitude: coordinate.latitude, longitude: coordinate.longitude)
        MainActor.assumeIsolated { finish(.found(spot)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let denied = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated { finish(denied ? .denied : .unavailable) }
    }
}
