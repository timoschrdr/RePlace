import Foundation

/// What the user keeps: favorite places, saved routes and routes imported from a file.
extension AppModel {
    // MARK: Favorites and saved routes

    /// Saves the current location, named after the chosen place or else its coordinates.
    @discardableResult
    func addFavorite() -> Favorite? {
        guard let spot else { return nil }
        let name = spotName?.trimmingCharacters(in: .whitespaces)
        let favorite = Favorite(name: name?.isEmpty == false ? name! : spot.text, spot: spot)
        favorites.append(favorite)
        save(favorites, key: Key.favorites)
        play(.save)
        return favorite
    }

    /// Gives a favorite a new name. An empty name keeps the old one.
    func renameFavorite(_ favorite: Favorite, to newName: String) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = favorites.firstIndex(where: { $0.id == favorite.id }) else { return }
        // The chosen place carries the favorite's name; keep it in step.
        if spot == favorites[index].spot, spotName == favorites[index].name {
            spotName = name
        }
        favorites[index].name = name
        save(favorites, key: Key.favorites)
    }

    func removeFavorite(_ favorite: Favorite) {
        favorites.removeAll { $0.id == favorite.id }
        save(favorites, key: Key.favorites)
        play(.remove)
    }

    func saveRoute() {
        guard waypoints.count >= 2 else { return }
        let distance = Measurement(value: routeDistance, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
        let name = String(localized: "Route \(savedRoutes.count + 1) · \(distance)")
        savedRoutes.append(SavedRoute(name: name, waypoints: waypoints, speedKmh: speedKmh, naturalPace: naturalPace,
                                      motorwayTempo: motorwayTempo, motorwayKmh: motorwayKmh))
        save(savedRoutes, key: Key.savedRoutes)
        play(.save)
    }

    func removeSavedRoute(_ route: SavedRoute) {
        savedRoutes.removeAll { $0.id == route.id }
        save(savedRoutes, key: Key.savedRoutes)
        play(.remove)
    }

    func load(_ route: SavedRoute) {
        guard !isRouteActive else { return }
        recordWaypoints()
        mode = .route
        // Older routes do not know these settings; they were saved with one speed everywhere.
        naturalPace = route.naturalPace ?? false
        motorwayTempo = route.motorwayTempo ?? false
        motorwayKmh = route.motorwayKmh ?? motorwayKmh
        // As with an import: asking Apple Maps about so many points would be slow and pointless.
        if route.waypoints.count > Self.maxRoutedWaypoints { followRoads = false }
        speedKmh = min(route.speedKmh, speedLimitKmh)
        waypoints = route.waypoints
        play(.pick)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    /// Uses the points of an imported file as the new route. Returns false if there are too few.
    @discardableResult
    func importRoute(_ spots: [Spot]) -> Bool {
        guard !isRouteActive else { return false }
        guard spots.count >= 2 else {
            report(String(localized: "That file has no route with at least two points."), .error)
            play(.bump)
            return false
        }
        recordWaypoints()
        mode = .route
        if spots.count > Self.maxRoutedWaypoints { followRoads = false }
        waypoints = spots
        report(String(localized: "Imported a route with \(spots.count) points."), .success)
        play(.save)
        return true
    }
}
