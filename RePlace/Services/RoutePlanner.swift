import MapKit

/// A path along roads and the names of the main roads it uses.
struct PlannedRoute {
    var path: [Spot]
    /// Main road of each leg, e.g. `["A43"]`. Consecutive duplicates are merged.
    var roads: [String]
    /// Motorways and turns, one entry per point of `path`, or empty if nothing is known.
    var marks: [RoadMark] = []

    static func + (head: PlannedRoute, tail: PlannedRoute) -> PlannedRoute {
        var roads = head.roads
        for road in tail.roads where roads.last != road { roads.append(road) }
        return PlannedRoute(path: head.path + tail.path, roads: roads, marks: head.marks + tail.marks)
    }
}

/// Plans a path along roads through the waypoints the user clicked, using Apple Maps.
///
/// Routing every pair of waypoints on its own gives chaotic results: a click next to a road is
/// snapped to a different spot each time, so the route detours, turns around or leaves the
/// motorway. Instead the whole trip is routed from the first to the last waypoint, and
/// intermediate waypoints are only used where the route would otherwise miss them.
enum RoutePlanner {
    /// An intermediate waypoint closer than this to the planned route counts as "on the way".
    static let viaTolerance = 150.0
    /// The same for a route over a motorway: clicks next to a motorway cannot be reached from it
    /// (there are no ramps in between), so they are given more room instead of leaving the motorway.
    static let motorwayViaTolerance = 600.0
    /// A motorway alternative is taken over the fastest route if it is at most this many times slower.
    static let motorwayTimeFactor = 2.0
    /// Maximum number of times the trip is split at a missed waypoint.
    private static let maxDepth = 8

    /// - Parameters:
    ///   - driving: Route for a car instead of for a pedestrian.
    ///   - motorways: When driving, whether to prefer or avoid motorways. Avoiding is a wish:
    ///     without another way Apple Maps may still use one.
    /// - Returns: `nil` if Apple Maps could not provide a route.
    static func route(through waypoints: [Spot], driving: Bool, motorways: MotorwayPreference) async -> PlannedRoute? {
        guard waypoints.count >= 2 else { return PlannedRoute(path: waypoints, roads: []) }
        let options = Options(driving: driving, motorways: driving ? motorways : .fastest)
        guard var planned = await plan(waypoints[...], options: options, depth: 0) else { return nil }
        let kept = RouteMath.indicesWithoutSpikes(in: planned.path)
        planned.path = kept.map { planned.path[$0] }
        planned.marks = kept.map { planned.marks[$0] }
        return planned
    }

    /// Whether a road name looks like a motorway: A43, AP-7, M25, E40, I-95.
    /// Federal and country roads (B1, N7) are deliberately not matched.
    static func isMotorway(_ name: String) -> Bool {
        name.range(of: #"^(?:AP|A|M|E|I)[\s-]?\d{1,3}\b"#, options: .regularExpression) != nil
    }

    /// Whether the road an instruction leads to is a motorway, e.g. "Take the ramp onto A43 toward
    /// Münster". Apple Maps has no field for the kind of road, only this text. If in doubt the
    /// answer is no, so a normal road is not driven at motorway speed.
    /// - Parameter britishIsles: There only the M roads are motorways; A roads are not.
    static func leadsToMotorway(_ instruction: String, britishIsles: Bool) -> Bool {
        // Names after "toward" are destinations, not the road itself.
        let road = instruction.replacing(/(?i)\s(?:Richtung|towards?)\s.*$/, with: "")
        let numbers = road.matches(of: /\b(AP|[A-Z])[\s\-]?\d{1,3}\b(\s?\(M\))?/)
        guard !numbers.isEmpty else {
            return road.contains(/(?i)\b(?:Autobahn|Autoroute|Autostrada|Autopista|Motorway)\b/)
        }
        return numbers.allSatisfy { number in
            number.2 != nil || (britishIsles ? ["M"] : ["AP", "A", "M", "E", "I"]).contains(String(number.1))
        }
    }

    /// Great Britain and Ireland, roughly.
    static func isInBritishIsles(_ spot: Spot) -> Bool {
        (49.9...61).contains(spot.latitude) && (-10.8...1.8).contains(spot.longitude)
    }

    /// One step of the directions: how many points its line has and what to do at its end.
    struct Step {
        var pointCount: Int
        var instruction: String
    }

    /// Finds the motorways and turns of a path. The lines of the steps follow each other along the
    /// path and share their end points; an instruction belongs to the *end* of its step and names
    /// the road of the next one.
    static func marks(for path: [Spot], steps: [Step], driving: Bool) -> [RoadMark] {
        var result = [RoadMark](repeating: [], count: path.count)
        // Without this match it would be unclear which points a step covers.
        guard let first = path.first, steps.reduce(1, { $0 + max($1.pointCount - 1, 0) }) == path.count else { return result }
        let britishIsles = isInBritishIsles(first)
        var start = 0
        var onMotorway = false
        for step in steps {
            let end = start + max(step.pointCount - 1, 0)
            if onMotorway { for index in start..<end { result[index].insert(.motorway) } }
            onMotorway = driving && leadsToMotorway(step.instruction, britishIsles: britishIsles)
            if end > 0, end < path.count - 1, !onMotorway { result[end].insert(.turn) }
            start = end
        }
        return result
    }

    private struct Options {
        var driving: Bool
        var motorways: MotorwayPreference
    }

    private static func plan(_ points: ArraySlice<Spot>, options: Options, depth: Int) async -> PlannedRoute? {
        guard let first = points.first, let last = points.last else { return nil }
        let direct: PlannedRoute
        if RouteMath.distance(first, last) < 30 {
            direct = PlannedRoute(path: [first, last], roads: [], marks: [[], []])  // a loop: nothing to route between start and end
        } else if let routed = await leg(from: first, to: last, options: options) {
            direct = routed
        } else {
            return nil
        }

        // The intermediate waypoint that the direct route misses by the most.
        let tolerance = options.motorways == .prefer && direct.roads.contains(where: isMotorway) ? motorwayViaTolerance : viaTolerance
        let missed = points.dropFirst().dropLast().enumerated()
            .map { (offset: $0.offset, miss: RouteMath.distance(from: $0.element, to: direct.path)) }
            .filter { $0.miss > tolerance }
            .max { $0.miss < $1.miss }
        guard let missed, depth < maxDepth else { return direct }

        // Split at that waypoint and plan both halves the same way.
        let split = points.startIndex + 1 + missed.offset
        guard let head = await plan(points[points.startIndex...split], options: options, depth: depth + 1),
              let tail = await plan(points[split...], options: options, depth: depth + 1)
        else { return nil }
        return head + tail
    }

    /// One route between two spots, without the raw end points (they are rarely on a road).
    private static func leg(from: Spot, to: Spot, options: Options) async -> PlannedRoute? {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: from.location, address: nil)
        request.destination = MKMapItem(location: to.location, address: nil)
        request.transportType = options.driving ? .automobile : .walking
        request.requestsAlternateRoutes = options.driving
        request.highwayPreference = options.motorways == .avoid ? .avoid : .any

        var routes: [MKRoute] = []
        for attempt in 0..<3 {
            if let found = try? await MKDirections(request: request).calculate().routes, !found.isEmpty {
                routes = found
                break
            }
            try? await Task.sleep(for: .milliseconds(600 * (attempt + 1)))  // Apple Maps rate limits bursts
        }
        guard let chosen = choose(from: routes, motorways: options.motorways) else { return nil }

        let polyline = chosen.polyline
        var coordinates = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: polyline.pointCount)
        polyline.getCoordinates(&coordinates, range: NSRange(location: 0, length: polyline.pointCount))
        let path = coordinates.map { Spot(latitude: $0.latitude, longitude: $0.longitude) }
        let steps = chosen.steps.map { Step(pointCount: $0.polyline.pointCount, instruction: $0.instructions) }
        return PlannedRoute(
            path: path,
            roads: chosen.name.isEmpty ? [] : [chosen.name],
            marks: marks(for: path, steps: steps, driving: options.driving)
        )
    }

    /// The fastest route, or the fastest motorway route if motorways are preferred and one is
    /// not much slower. If they are avoided, routes named after a motorway are the last choice.
    private static func choose(from routes: [MKRoute], motorways: MotorwayPreference) -> MKRoute? {
        guard let fastest = routes.min(by: { $0.expectedTravelTime < $1.expectedTravelTime }) else { return nil }
        if motorways == .avoid {
            return routes.filter { !isMotorway($0.name) }.min { $0.expectedTravelTime < $1.expectedTravelTime } ?? fastest
        }
        guard motorways == .prefer, !isMotorway(fastest.name),
              let motorway = routes.filter({ isMotorway($0.name) }).min(by: { $0.expectedTravelTime < $1.expectedTravelTime }),
              motorway.expectedTravelTime <= fastest.expectedTravelTime * motorwayTimeFactor
        else { return fastest }
        return motorway
    }
}
