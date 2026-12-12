import Foundation

/// A saved place in the favorites list.
struct Favorite: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var spot: Spot
}

/// A saved route: its waypoints and the speed settings it was planned with.
struct SavedRoute: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var waypoints: [Spot]
    var speedKmh: Double
    // Optional: missing in routes saved before version 1.4.5.
    var naturalPace: Bool?
    var motorwayTempo: Bool?
    var motorwayKmh: Double?
}

/// How a route for a car treats motorways.
enum MotorwayPreference: String, Codable, CaseIterable {
    /// Take one if Apple Maps offers it, even if a route through town is a little faster.
    case prefer
    case fastest
    case avoid
}

/// Whether a click on the map sets a single location or adds a waypoint to a route.
enum TargetMode: String, Codable, Hashable {
    case point
    case route
}
