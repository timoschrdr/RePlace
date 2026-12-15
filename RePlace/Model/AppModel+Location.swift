import Foundation

/// Where the iPhone is right now, for the marker on the map.
extension AppModel {
    /// The simulated position while a simulation is active, otherwise the real one (that of the
    /// Mac). Nil if it is not known.
    var currentSpot: Spot? { isSimulating ? simulatedSpot : realSpot }

    /// Looks up the real position and moves the map to where the iPhone is. With `announce` the
    /// status line explains why the real position cannot be shown.
    func showCurrentLocation(announce: Bool) async {
        if !isSimulating {
            switch await locator.current() {
            case .found(let spot):
                realSpot = spot
            case .denied:
                realSpot = nil
                if announce {
                    report(String(localized: "To see the real position, allow RePlace. under System Settings → Privacy & Security → Location Services."), .warning)
                }
            case .unavailable:
                if announce, realSpot == nil {
                    report(String(localized: "The position of this Mac is not available right now."), .warning)
                }
            }
        }
        if currentSpot != nil { focusRequest += 1 }
    }
}
