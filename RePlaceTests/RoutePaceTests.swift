import Foundation
import Testing
@testable import RePlace

@MainActor
struct RoutePaceTests {
    private func point(_ east: Double, _ north: Double) -> Spot {
        let lat0 = 51.5, lon0 = 7.2
        return Spot(latitude: lat0 + north / 110_574, longitude: lon0 + east / (111_320 * cos(lat0 * .pi / 180)))
    }

    /// 3 km of road with a turn every 500 m, 10 km of motorway, 2 km of road.
    private var trip: (path: [Spot], marks: [RoadMark]) {
        let path = (0...150).map { point(Double($0) * 100, 0) }
        let marks = (0...150).map { i -> RoadMark in
            if (30..<130).contains(i) { return .motorway }
            return i % 5 == 0 && i > 0 ? .turn : []
        }
        return (path, marks)
    }

    /// Meters covered in each second.
    private func steps(_ stops: [RouteMath.Stop]) -> [Double] {
        zip(stops, stops.dropFirst()).map { $1.distance - $0.distance }
    }

    @Test(arguments: [1, 7, 42, 4711] as [UInt64])
    func naturalPaceStaysBelowTheLimitAndStopsOnlyOffTheMotorway(seed: UInt64) throws {
        let pace = RoutePace(speedKmh: 50, motorwayKmh: 130, natural: true, seed: seed)
        let stops = pace.stops(along: trip.path, marks: trip.marks, tick: 1)
        #expect(stops.first?.spot == trip.path.first)
        #expect(stops.last?.spot == trip.path.last)
        var holds = 0
        for (stop, step) in zip(stops, steps(stops)) {
            #expect(step >= 0)
            let onMotorway = stop.distance > 2995 && stop.distance < 13_005
            #expect(step <= (onMotorway ? 130 : 50) / 3.6 + 0.6)
            #expect(stop.speed <= (onMotorway ? 130 : 50) / 3.6 + 0.6)
            if step == 0 {
                holds += 1
                #expect(!onMotorway)
            }
        }
        #expect(holds >= 8)                                      // at least one stop on 5 km of road
        #expect(try #require(steps(stops).max()) > 110 / 3.6)     // the motorway is really used
    }

    @Test func speedChangesSmoothly() {
        let stops = RoutePace(speedKmh: 50, motorwayKmh: 130, natural: true, seed: 3)
            .stops(along: trip.path, marks: trip.marks, tick: 1)
        let speeds = steps(stops).dropLast()                     // the last step is cut off by the end
        for (a, b) in zip(speeds, speeds.dropFirst()) { #expect(abs(a - b) < 3.5) }
    }

    @Test func theSpeedOfAStopMatchesTheMovement() {
        let stops = RoutePace(speedKmh: 50, motorwayKmh: 130, natural: true, seed: 3)
            .stops(along: trip.path, marks: trip.marks, tick: 1)
        #expect(stops.first?.speed == 0 && stops.last?.speed == 0)
        for (step, stop) in zip(steps(stops), stops.dropFirst()).dropLast() { #expect(abs(step - stop.speed) < 2.5) }
    }

    @Test func naturalPaceIsMostlyCloseToTheSetSpeed() {
        let moving = (1...20).flatMap { seed in
            RoutePace(speedKmh: 40, natural: true, seed: seed).stops(along: trip.path, marks: [], tick: 1).map { $0.speed * 3.6 }
        }.filter { $0 > 0 }
        #expect(moving.reduce(0, +) / Double(moving.count) > 33)
        #expect((moving.max() ?? 0) > 39.5)
    }

    @Test func theSameSeedGivesTheSameTrip() {
        func stops(_ seed: UInt64) -> [RouteMath.Stop] {
            RoutePace(speedKmh: 50, natural: true, seed: seed).stops(along: trip.path, marks: trip.marks, tick: 1)
        }
        #expect(stops(1) == stops(1))
        #expect(stops(1) != stops(2))
    }

    @Test func onlyMotorwaySpeedHasNoStops() {
        let stops = RoutePace(speedKmh: 50, motorwayKmh: 130, natural: false, seed: 1)
            .stops(along: trip.path, marks: trip.marks, tick: 1)
        #expect(steps(stops).dropLast().allSatisfy { $0 > 13 })
        let expected = 5000 / (50 / 3.6) + 10_000 / (130 / 3.6)
        #expect(abs(Double(stops.count - 1) - expected) < 20)
    }

    @Test func aPausedTripContinuesWhereItStopped() throws {
        let pace = RoutePace(speedKmh: 50, motorwayKmh: 130, natural: true, seed: 5)
        let stops = pace.stops(along: trip.path, marks: trip.marks, from: 4321, tick: 1)
        let first = try #require(stops.first), last = try #require(stops.last)
        #expect(first.distance == 0 && RouteMath.distance(first.spot, point(4321, 0)) < 15)
        #expect(last.spot == trip.path.last)
        #expect(abs(last.distance - (RouteMath.length(of: trip.path) - 4321)) < 0.01)
    }

    @Test func shortAndUnknownRoutesWork() {
        let pace = RoutePace(speedKmh: 5, natural: true, seed: 1)
        #expect(pace.stops(along: [], marks: [], tick: 1).isEmpty)
        #expect(pace.stops(along: [point(0, 0), point(0, 0)], marks: [], tick: 1).count == 1)
        let walk = pace.stops(along: [point(0, 0), point(30, 0)], marks: [], tick: 1)
        #expect(walk.last?.spot == point(30, 0) && walk.count > 20)
    }

    @Test func aLongRouteIsComputedQuickly() {
        let path = (0..<2000).map { point(Double($0) * 100, 0) }
        let duration = ContinuousClock().measure {
            _ = RoutePace(speedKmh: 50, natural: true, seed: 1).stops(along: path, marks: [], tick: 1)
        }
        #expect(duration < .seconds(1))                          // 200 km; unoptimized test build
        print("PACE 200 km:", duration)
    }
}
