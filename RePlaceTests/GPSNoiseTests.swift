import Testing
@testable import RePlace

@MainActor
struct GPSNoiseTests {
    private let spot = Spot(latitude: 52.5, longitude: 13.4)

    @Test func itStaysWithinAFewMetersAndKeepsMoving() {
        var noise = GPSNoise(seed: 1)
        let spots = (0..<2000).map { _ in noise.shift(spot, after: 1) }
        let errors = spots.map { RouteMath.distance($0, spot) }
        #expect((errors.max() ?? 99) <= GPSNoise.maxError + 0.05)
        let average = errors.reduce(0, +) / Double(errors.count)
        #expect((1.5...5).contains(average))
        // It wanders instead of jumping.
        let steps = zip(spots, spots.dropFirst()).map { RouteMath.distance($0, $1) }
        #expect(steps.reduce(0, +) / Double(steps.count) < 1)
        #expect(steps.allSatisfy { $0 > 0 })
    }

    @Test func itBeginsWithoutAJump() {
        var noise = GPSNoise(seed: 2)
        #expect(noise.shift(spot, after: 0) == spot)
    }
}
