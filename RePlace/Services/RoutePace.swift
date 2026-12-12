import Foundation

/// What is known about a point of a route along roads.
nonisolated struct RoadMark: OptionSet {
    let rawValue: UInt8
    /// The stretch that begins at this point is a motorway.
    static let motorway = RoadMark(rawValue: 1)
    /// The route turns into another road here, so there is a crossing.
    static let turn = RoadMark(rawValue: 2)
}

/// Works out when the device is where if the speed is not the same all the way: a higher speed on
/// motorways, and stops and slower stretches like in real traffic.
///
/// The whole schedule is computed once, before the route starts. While it runs there is nothing
/// left to calculate, and the arrival time is known in advance. The same seed always gives the
/// same trip.
nonisolated struct RoutePace: Equatable {
    /// Speed on normal roads, the upper limit if `natural` is on.
    var speedKmh: Double
    /// Speed on motorways, or nil to use `speedKmh` there too.
    var motorwayKmh: Double?
    /// Random stops and slower stretches.
    var natural: Bool
    var seed: UInt64

    /// True if the speed is the same everywhere; then no schedule is needed.
    var isConstant: Bool { !natural && motorwayKmh == nil }

    /// A stretch with one target speed (m/s). It begins with `entry` as the highest speed allowed
    /// and after waiting for `hold` seconds.
    private struct Stretch {
        var start: Double
        var speed: Double
        var entry = Double.infinity
        var hold = 0.0
    }

    /// The positions of the device, one every `tick` seconds. Standing still repeats a position.
    /// The distances count from `offset`, the meters already covered before a pause.
    /// - Parameter marks: One per point of `path`, or empty if nothing is known about the roads.
    func stops(along path: [Spot], marks: [RoadMark], from offset: Double = 0, tick: Double) -> [RouteMath.Stop] {
        guard let first = path.first, let last = path.last else { return [] }
        var reached = [0.0]  // distance of every point from the start
        reached.reserveCapacity(path.count)
        for (a, b) in zip(path, path.dropFirst()) { reached.append(reached[reached.count - 1] + RouteMath.distance(a, b)) }
        let total = reached[reached.count - 1]
        guard total > offset else { return [RouteMath.Stop(spot: total > 0 ? last : first, distance: 0)] }

        let known = marks.count == path.count ? marks : [RoadMark](repeating: [], count: path.count)
        var stretches = stretches(reached: reached, marks: known, total: total)

        // Go back from the end, so that braking begins early enough for the next slower stretch.
        var next = natural ? 0 : Double.infinity
        for i in stretches.indices.reversed() {
            let end = i + 1 < stretches.count ? stretches[i + 1].start : total
            let before = i > 0 ? stretches[i - 1].speed : .infinity
            let braking = (next * next + 2 * Self.braking * (end - stretches[i].start)).squareRoot()
            stretches[i].entry = min(stretches[i].entry, stretches[i].speed, before, braking)
            next = stretches[i].hold > 0 ? 0 : stretches[i].entry
        }

        var result: [RouteMath.Stop] = []
        var segment = 1  // the path segment the device is on
        func record(_ distance: Double, speed: Double) {
            while segment < path.count - 1, reached[segment] < distance { segment += 1 }
            let length = reached[segment] - reached[segment - 1]
            let t = length > 0 ? min(max((distance - reached[segment - 1]) / length, 0), 1) : 1
            result.append(RouteMath.Stop(spot: RouteMath.interpolate(path[segment - 1], path[segment], t),
                                         distance: distance - offset, speed: speed))
        }

        var current = stretches.lastIndex { $0.start <= offset } ?? 0
        var position = offset
        var speed = natural ? 0 : stretches[current].speed
        let step = tick / Double(Self.stepsPerTick)
        record(position, speed: speed)
        var steps = 0
        while position < total {
            let following = current + 1 < stretches.count ? stretches[current + 1] : nil
            let exit = following.map { $0.hold > 0 ? 0 : $0.entry } ?? (natural ? 0 : .infinity)
            let room = max((following?.start ?? total) - position, 0)
            let limit = min(stretches[current].speed, (exit * exit + 2 * Self.braking * room).squareRoot())
            speed = max(min(speed + Self.acceleration * step, limit), Self.crawl)
            position += speed * step
            steps += 1
            while current + 1 < stretches.count, position >= stretches[current + 1].start {
                current += 1
                guard stretches[current].hold > 0 else { continue }
                position = stretches[current].start
                speed = 0
                for _ in 0..<Int(stretches[current].hold / tick) { record(position, speed: 0) }
            }
            if position < total, steps % Self.stepsPerTick == 0 { record(position, speed: speed) }
        }
        result.append(RouteMath.Stop(spot: last, distance: total - offset, speed: natural ? 0 : speed))
        return result
    }

    private static let acceleration = 1.6  // m/s²
    private static let braking = 2.0
    /// The slowest movement, so that the device really arrives at a stop.
    private static let crawl = 0.25
    private static let stepsPerTick = 5

    /// Splits the route where the target speed changes, sorted by distance.
    private func stretches(reached: [Double], marks: [RoadMark], total: Double) -> [Stretch] {
        var random = SeededGenerator(state: seed)
        let driving = speedKmh >= 20
        var result: [Stretch] = []
        var lastHold = 0.0

        /// A stop, unless it is too close to the start, the end or the one before.
        func hold(at distance: Double) -> Double {
            let room = driving ? 60.0 : 20.0
            guard distance - lastHold > room, total - distance > room else { return 0 }
            lastHold = distance
            return driving ? .random(in: 8...45, using: &random) : .random(in: 5...25, using: &random)
        }

        var index = 0
        while index < reached.count - 1 {
            // A run of points on the same kind of road, up to the next turn.
            let motorway = marks[index].contains(.motorway)
            var end = index + 1
            while end < reached.count - 1, marks[end].contains(.motorway) == motorway, !marks[end].contains(.turn) { end += 1 }
            let runStart = reached[index], runEnd = reached[end]
            let atTurn = index > 0 && marks[index].contains(.turn)
            index = end
            guard runEnd > runStart else { continue }

            let speed = (motorway ? motorwayKmh ?? speedKmh : speedKmh) / 3.6
            guard natural else {
                result.append(Stretch(start: runStart, speed: speed))
                continue
            }

            var stretch = Stretch(start: runStart, speed: speed)
            if atTurn, !motorway {
                if Double.random(in: 0..<1, using: &random) < 0.4 { stretch.hold = hold(at: runStart) }
                if speedKmh > 10 { stretch.entry = .random(in: 10...25, using: &random) / 3.6 }
            }
            // Within the run: a new target speed every few seconds, and a stop now and then.
            // Mostly close to the set speed, and only now and then clearly slower.
            let usual = motorway ? 0.92...1.04 : 0.93...1.06
            let slower = motorway ? 0.82...0.92 : driving ? 0.65...0.88 : 0.75...0.9
            let pause = driving ? 40.0...140.0 : 120.0...400.0
            var nextHold = runStart + speed * .random(in: pause, using: &random)
            while stretch.start < runEnd {
                let isSlower = Double.random(in: 0..<1, using: &random) < 0.22
                stretch.speed = speed * min(.random(in: isSlower ? slower : usual, using: &random), 1)
                result.append(stretch)
                var next = stretch.start + speed * .random(in: 8...25, using: &random)
                stretch = Stretch(start: next, speed: speed)
                if !motorway, next >= nextHold {
                    next = nextHold
                    stretch.start = next
                    if next < runEnd { stretch.hold = hold(at: next) }
                    nextHold = next + speed * .random(in: pause, using: &random)
                }
            }
        }
        return result
    }
}

/// SplitMix64: small, fast and the same numbers for the same seed.
nonisolated struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
