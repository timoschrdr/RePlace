import Foundation

/// The small error of a real GPS receiver: the position wanders around the true one by a few
/// meters, slowly and without jumping back and forth, also while the device stands still.
nonisolated struct GPSNoise {
    /// Typical error in meters per direction, and the most it can be.
    static let typicalError = 2.5
    static let maxError = 8.0
    /// Seconds after which the error has mostly changed into another one.
    private static let memory = 60.0

    private var random: SeededGenerator
    /// The current error in meters to the east and to the north. It begins at zero, so switching
    /// the simulation on or continuing it causes no jump.
    private var east = 0.0
    private var north = 0.0

    init(seed: UInt64 = .random(in: .min ... .max)) {
        random = SeededGenerator(state: seed)
    }

    /// Lets `seconds` pass and returns where the receiver now believes to be.
    mutating func shift(_ spot: Spot, after seconds: Double) -> Spot {
        let keep = exp(-max(seconds, 0) / Self.memory)
        let change = Self.typicalError * sqrt(1 - keep * keep)
        east = east * keep + gaussian() * change
        north = north * keep + gaussian() * change
        let error = hypot(east, north)
        if error > Self.maxError {
            east *= Self.maxError / error
            north *= Self.maxError / error
        }
        let metersPerDegree = 111_195.0
        let longitude = spot.longitude + east / (metersPerDegree * max(cos(spot.latitude * .pi / 180), 0.01))
        return Spot(latitude: min(max(spot.latitude + north / metersPerDegree, -90), 90),
                    longitude: longitude > 180 ? longitude - 360 : longitude < -180 ? longitude + 360 : longitude)
    }

    /// A normally distributed number around 0 (Box-Muller).
    private mutating func gaussian() -> Double {
        sqrt(-2 * log(.random(in: 1e-12...1, using: &random))) * cos(.random(in: 0..<(2 * .pi), using: &random))
    }
}
