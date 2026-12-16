import Foundation

/// How fast the device moves along the route: one speed everywhere, or a schedule with a separate
/// motorway speed and natural variation (see `RoutePace`).
extension AppModel {
    /// With a separate motorway speed, normal roads are driven at most this fast.
    static let maxRoadKmh = 70.0
    /// What the motorway slider offers, in steps of 5 km/h.
    static let motorwayRange = 80.0...160.0

    /// The highest speed the slider offers.
    var speedLimitKmh: Double { followRoads && motorwayTempo && motorways != .avoid ? Self.maxRoadKmh : SpeedScale.maximum }

    /// True if motorways have their own speed on the current route.
    var usesMotorwaySpeed: Bool { motorwayTempo && motorways != .avoid && followRoads && isDriving }

    var pace: RoutePace {
        RoutePace(speedKmh: speedKmh, motorwayKmh: usesMotorwaySpeed ? motorwayKmh : nil, natural: naturalPace, seed: paceSeed)
    }

    /// Computes the whole schedule away from the main thread, so long routes do not block the window.
    func paceStops(from offset: Double) async -> [RouteMath.Stop] {
        let pace = pace, path = routePath, marks = routeMarks, tick = Self.tick
        return await Task.detached(priority: .userInitiated) {
            pace.stops(along: path, marks: marks, from: offset, tick: tick)
        }.value
    }

    /// Updates the estimated times after the route or a speed setting changed. With one speed
    /// everywhere they follow from the length of the route and nothing is computed.
    func schedulePaceEstimate() {
        paceTask?.cancel()
        guard !isMoving else { return }
        guard !pace.isConstant, routePath.count > 1 else {
            paceDuration = nil
            paceRemaining = nil
            return
        }
        paceTask = Task {
            try? await Task.sleep(for: .milliseconds(150))  // debounce dragging the slider
            guard !Task.isCancelled else { return }
            let whole = await paceStops(from: 0).count - 1
            let rest = travelled > 0 ? await paceStops(from: travelled).count - 1 : whole
            guard !Task.isCancelled else { return }
            paceDuration = Double(whole) * Self.tick
            paceRemaining = Double(rest) * Self.tick
        }
    }
}
