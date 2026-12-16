import Foundation
import MapKit
import Observation
import SwiftUI

/// The state of the app and the logic behind the buttons. This file holds the chosen device and
/// place, the waypoints and the planning of a route. Sending positions to the iPhone is in
/// `AppModel+Simulation.swift`, favorites and saved routes are in `AppModel+Library.swift`.
@Observable
final class AppModel {
    // MARK: Device and place

    var devices: [Device] = [] {
        didSet { rememberSelectedDevice() }
    }
    var selectedDeviceID: String? {
        didSet { rememberSelectedDevice() }
    }
    /// The chosen device. It stays the same when it disconnects, so a paused route or a Reset never
    /// goes to another device by itself.
    private(set) var selectedDevice: Device?
    var isSelectedDeviceConnected: Bool { devices.contains { $0.id == selectedDeviceID } }
    var spot: Spot? {
        didSet {
            if let spot { coordText = spot.text }
            if spot != oldValue { clearStatus() }
        }
    }
    /// Name of the chosen place if it came from a search or a favorite; used to name favorites.
    var spotName: String?
    var coordText = ""
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            suggestions.query = query
            suggestionsVisible = !query.trimmingCharacters(in: .whitespaces).isEmpty
            searchResults = []
        }
    }
    let suggestions = SearchSuggestions()
    var suggestionsVisible = false
    var searchResults: [MKMapItem] = []
    var favorites: [Favorite] = []
    var savedRoutes: [SavedRoute] = []
    /// The last message about something that happened; empty if there is nothing to report.
    /// Set it with `report(_:_:)` so it gets the right symbol.
    var status = "" {
        didSet { statusKind = .info }
    }
    private(set) var statusKind = StatusKind.info
    /// What the symbol beside the status shows.
    var statusStyle: StatusKind {
        if !status.isEmpty { return statusKind }
        return isReady ? .ready : .info
    }

    /// Shows a message together with what kind of message it is.
    func report(_ message: String, _ kind: StatusKind) {
        status = message
        statusKind = kind
    }
    /// What the map shows: the last message, or what to do next.
    var statusText: String { Self.withoutFinalPeriod(status.isEmpty ? hint : status) }

    /// The pill reads like a label, so its last sentence ends without a period. An ellipsis stays.
    static func withoutFinalPeriod(_ text: String) -> String {
        text.hasSuffix(".") && !text.hasSuffix("..") ? String(text.dropLast()) : text
    }
    var isBusy = false
    var isSimulating = false

    // MARK: Route settings and state

    var mode: TargetMode = .point {
        didSet {
            if mode != oldValue { clearStatus() }
            saveSession()
        }
    }
    var waypoints: [Spot] = [] {
        didSet {
            if waypoints != oldValue { clearStatus() }
            scheduleRouteRefresh()
            saveSession()
        }
    }
    var followRoads = true {
        didSet {
            limitSpeed()
            scheduleRouteRefresh()
            saveSession()
        }
    }
    /// Whether motorways are preferred or avoided (driving speeds only).
    var motorways = MotorwayPreference.prefer {
        didSet {
            guard motorways != oldValue else { return }
            limitSpeed()
            scheduleRouteRefresh()
            saveSession()
        }
    }
    var speedKmh = 5.0 {
        didSet {
            guard speedKmh != oldValue else { return }
            saveSession()
            schedulePaceEstimate()
            // Walking and driving use different road networks.
            if (oldValue >= Self.drivingThresholdKmh) != (speedKmh >= Self.drivingThresholdKmh) {
                scheduleRouteRefresh()
            }
        }
    }
    /// Vary the speed and stop now and then, like in real traffic.
    var naturalPace = false {
        didSet {
            saveSession()
            schedulePaceEstimate()
        }
    }
    /// Use `motorwayKmh` on motorways and `speedKmh` on all other roads.
    var motorwayTempo = false {
        didSet {
            limitSpeed()
            saveSession()
            schedulePaceEstimate()
        }
    }
    var motorwayKmh = 130.0 {
        didSet {
            let limited = min(max(motorwayKmh, Self.motorwayRange.lowerBound), Self.motorwayRange.upperBound)
            if limited != motorwayKmh { motorwayKmh = limited }
            saveSession()
            schedulePaceEstimate()
        }
    }
    /// Send positions that are a few meters off, like those of a real receiver.
    var gpsNoise = false {
        didSet { saveSession() }
    }
    /// The path the device will follow: road geometry or straight lines between waypoints.
    private(set) var routePath: [Spot] = [] {
        didSet {
            routeDistance = RouteMath.length(of: routePath)
            routeLine = MKPolyline(coordinates: routePath.map(\.coordinate), count: routePath.count)
        }
    }
    /// The path as the map draws it. Stored, so the map does not build it again for every step
    /// while a route runs.
    private(set) var routeLine = MKPolyline()
    /// Motorways and turns along `routePath`, or empty if unknown.
    private(set) var routeMarks: [RoadMark] = []
    /// Length of the current route path in meters. Stored, because adding up thousands of points
    /// on every redraw (once a second while a route runs) would be wasted work.
    private(set) var routeDistance = 0.0
    /// Main roads of the planned path, e.g. `["A43"]`. Empty for straight lines.
    private(set) var routeRoads: [String] = []
    /// Seconds the whole route and the rest of it take if the speed varies; otherwise nil.
    var paceDuration: Double?
    var paceRemaining: Double?
    var isMoving = false
    /// True after Pause (or an interrupted run) while the route can be continued.
    var isPaused = false
    var progress = 0.0
    var movingPosition: Spot?
    /// The speed at `movingPosition`. It comes from the schedule of the route.
    var movingSpeedKmh = 0.0
    /// What the map shows as the current speed, or nil if there is no route under way.
    var currentSpeedKmh: Double? { isMoving ? movingSpeedKmh : isPaused ? 0 : nil }
    var isCalculatingRoute = false
    /// Shows the hint about routes over Wi-Fi; the route has not been started yet.
    var isWiFiHintShown = false

    // MARK: Current position

    /// The position last sent to the iPhone, while that simulation may still be active. Kept
    /// across launches for the same reason as `lastSetAt`.
    var simulatedSpot: Spot? {
        didSet {
            if let data = simulatedSpot.flatMap({ try? JSONEncoder().encode($0) }) {
                defaults.set(data, forKey: Key.simulatedSpot)
            } else {
                defaults.removeObject(forKey: Key.simulatedSpot)
            }
        }
    }
    /// The position of this Mac, shown while nothing is simulated. Never stored or sent.
    var realSpot: Spot?
    /// Counts up when the map should move to the current position.
    var focusRequest = 0

    // MARK: Time stamps

    /// When the single location was last set (or the last route ended). Kept across launches,
    /// because the simulated location stays on the iPhone until it is reset.
    var lastSetAt: Date?
    /// When the current route was started, and when it arrived.
    var routeStartedAt: Date?
    var routeFinishedAt: Date?

    // MARK: Internals (internal rather than private: shared with AppModel+Simulation.swift)

    /// From this speed on routes are planned for a car, below it for a pedestrian.
    static let drivingThresholdKmh = 20.0
    /// Seconds between two simulated positions.
    static let tick = 1.0
    /// After a gap in the connection the device jumps to where it should be by now, at most this
    /// many ticks ahead. A longer gap (the Mac was asleep) moves the schedule instead.
    static let maxCatchUpTicks = 330
    /// A running route waits this long for a lost connection to come back before it is paused.
    static let reconnectPatience = Duration.seconds(300)
    /// More waypoints than this switch "Follow roads" off after an import: routing hundreds of
    /// points through Apple Maps would be slow and pointless.
    static let maxRoutedWaypoints = 25

    let defaults: UserDefaults
    let notifier: Notifier
    let sounds: SoundPlayer
    let locator: Locator
    /// Sends one step of a route to a device, with speed and direction. A closure, so that tests
    /// need no device.
    var sendMovement: (_ device: String, _ movement: Movement) async -> DeviceCtl.Result = { device, movement in
        await DeviceCtl.retrying { await DeviceCtl.move(device: device, movement) }
    }
    /// The same with only the position, for devices that refuse the other one.
    var sendPosition: (_ device: String, _ spot: Spot) async -> DeviceCtl.Result = { device, spot in
        await DeviceCtl.retrying {
            await DeviceCtl.setLocation(device: device, latitude: spot.latitude, longitude: spot.longitude)
        }
    }
    /// Whether a device accepts a speed; unknown until the first step was sent to it.
    var acceptsSpeed: [String: Bool] = [:]
    /// Tells the device after a pause that it stands still.
    var standStillTask: Task<Void, Never>?
    /// The device the simulation was sent to, and the watch that decides about alerts for it.
    var simulatedDeviceID: String?
    var connectionWatch = ConnectionWatch()
    var notificationsRequested = false
    var routeTask: Task<Void, Never>?
    var refreshTask: Task<Void, Never>?
    var paceTask: Task<Void, Never>?
    /// Decides where the stops and slower stretches are. Fixed until the route changes or ends, so
    /// the estimate shown before the start is the trip that is driven.
    var paceSeed = UInt64.random(in: .min ... .max)
    var sleepActivity: NSObjectProtocol?
    /// Earlier states of the waypoint list, for undo.
    private var waypointHistory: [[Spot]] = []
    /// Meters of the route path the device has already covered.
    var travelled = 0.0

    enum Key {
        static let favorites = "favorites"
        static let savedRoutes = "savedRoutes"
        static let lastSet = "lastSetAt"
        static let simulatedSpot = "simulatedSpot"
        static let session = "session"
        static let wifiHintShown = "wifiHintShown"
    }

    /// What is remembered from one launch to the next.
    private struct Session: Codable {
        var mode: TargetMode
        var speedKmh: Double
        var followRoads: Bool
        var preferMotorways: Bool  // what older versions read
        var waypoints: [Spot]
        // Optional: missing in sessions saved before version 1.4.5.
        var naturalPace: Bool?
        var motorwayTempo: Bool?
        var motorwayKmh: Double?
        // Missing before version 1.4.6.
        var motorways: MotorwayPreference?
        var gpsNoise: Bool?
    }

    init(defaults: UserDefaults = .standard, notifier: Notifier = .system, sounds: SoundPlayer = .system,
         locator: Locator = .system) {
        self.defaults = defaults
        self.notifier = notifier
        self.sounds = sounds
        self.locator = locator
        if let data = defaults.data(forKey: Key.favorites),
           let saved = try? JSONDecoder().decode([Favorite].self, from: data) {
            favorites = saved
        } else {
            favorites = [
                Favorite(name: "Brandenburg Gate, Berlin", spot: Spot(latitude: 52.516275, longitude: 13.377704)),
                Favorite(name: "Eiffel Tower, Paris", spot: Spot(latitude: 48.858370, longitude: 2.294481)),
            ]
        }
        if let data = defaults.data(forKey: Key.savedRoutes),
           let saved = try? JSONDecoder().decode([SavedRoute].self, from: data) {
            savedRoutes = saved
        }
        if let data = defaults.data(forKey: Key.session),
           let session = try? JSONDecoder().decode(Session.self, from: data) {
            // Assigned in init, so the property observers (and with them the route planning) do not run yet.
            mode = session.mode
            speedKmh = min(max(session.speedKmh, SpeedScale.minimum), SpeedScale.maximum)
            followRoads = session.followRoads
            motorways = session.motorways ?? (session.preferMotorways ? .prefer : .fastest)
            gpsNoise = session.gpsNoise ?? false
            waypoints = session.waypoints
            naturalPace = session.naturalPace ?? false
            motorwayTempo = session.motorwayTempo ?? false
            motorwayKmh = session.motorwayKmh ?? motorwayKmh
        }
        lastSetAt = defaults.object(forKey: Key.lastSet) as? Date
        if let data = defaults.data(forKey: Key.simulatedSpot) {
            simulatedSpot = try? JSONDecoder().decode(Spot.self, from: data)
        }
        if let lastSetAt {
            // The simulated location stays on the iPhone after the app quits, so be honest about it.
            isSimulating = true
            report(String(localized: "A location was set \(lastSetAt.stamp) and may still be active. Press Reset to end it."), .warning)
        } else if simulatedSpot != nil {  // quit in the middle of a route
            isSimulating = true
            report(String(localized: "A simulated location may still be active. Press Reset to end it."), .warning)
        }
        if !waypoints.isEmpty { scheduleRouteRefresh() }
    }

    private func saveSession() {
        let session = Session(mode: mode, speedKmh: speedKmh, followRoads: followRoads,
                              preferMotorways: motorways == .prefer, waypoints: waypoints,
                              naturalPace: naturalPace, motorwayTempo: motorwayTempo, motorwayKmh: motorwayKmh,
                              motorways: motorways, gpsNoise: gpsNoise)
        if let data = try? JSONEncoder().encode(session) { defaults.set(data, forKey: Key.session) }
    }

    // MARK: Devices

    /// Reloads the list of connected iPhones. The quiet variant (used by the automatic refresh)
    /// leaves the status line alone and does nothing while the iPhone is being sent positions, so
    /// it does not compete with the simulation.
    func refreshDevices(announce: Bool = true) async {
        if !announce && (isMoving || isBusy) { return }
        let hadDevices = !devices.isEmpty
        devices = await DeviceCtl.listDevices().filter(\.connected)
        if selectedDeviceID == nil { selectedDeviceID = devices.first?.id }
        observeConnection()
        let noDevice = String(localized: "No iPhone connected. Plug it in, unlock it and reload.")
        if devices.isEmpty {
            if announce || hadDevices { report(noDevice, .warning) }
        } else if !hadDevices, status == noDevice {
            status = ""
        }
    }

    private func rememberSelectedDevice() {
        if let device = devices.first(where: { $0.id == selectedDeviceID }) {
            selectedDevice = device
        } else if selectedDevice?.id != selectedDeviceID {
            selectedDevice = nil
        }
    }

    // MARK: Hint

    /// True if everything is chosen and only the main button is left to press.
    var isReady: Bool {
        guard isSelectedDeviceConnected, !isRouteActive else { return false }
        return mode == .point ? Spot(parsing: coordText) != nil : waypoints.count >= 2 && !isCalculatingRoute
    }

    /// The next step, as long as there is no message to show.
    private var hint: String {
        if !isSelectedDeviceConnected { return String(localized: "Choose a device and a location.") }
        if mode == .point {
            return isReady ? String(localized: "Ready. Press “Set Location”.") : String(localized: "Choose a location.")
        }
        if waypoints.count < 2 { return String(localized: "Add at least two waypoints.") }
        return isReady ? String(localized: "Ready. Press “Start Route”.") : String(localized: "Calculating route…")
    }

    /// An older message no longer fits once the user has chosen something else.
    private func clearStatus() {
        if !isRouteActive { status = "" }
    }

    // MARK: Choosing a place

    func applyCoordText() {
        guard let parsed = Spot(parsing: coordText) else {
            report(String(localized: "Invalid coordinates. Format: 52.516275, 13.377704"), .error)
            return
        }
        spotName = nil
        spot = parsed
    }

    func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        suggestionsVisible = false
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        do {
            let response = try await MKLocalSearch(request: request).start()
            searchResults = Array(response.mapItems.prefix(6))
            if searchResults.isEmpty { report(String(localized: "Nothing found for “\(text)”."), .warning) }
        } catch {
            report(String(localized: "Search failed: \(error.localizedDescription)"), .error)
        }
    }

    /// A click on the map: sets the target in point mode, adds a waypoint in route mode.
    /// The map is not recentered, because the user is already looking at that spot.
    func mapTapped(_ newSpot: Spot) {
        spotName = nil
        if mode == .route {
            addWaypoint(newSpot)
        } else {
            spot = newSpot
        }
        if !(mode == .route && isRouteActive) { play(.pick) }  // locked waypoints take no tap
    }

    /// A place picked from the search results or the favorites. The map moves there.
    func select(_ newSpot: Spot, name: String? = nil) {
        spot = newSpot
        spotName = name
        if mode == .route { addWaypoint(newSpot) }
        play(.pick)
    }

    func choose(_ item: MKMapItem) {
        let coordinate = item.location.coordinate
        select(Spot(latitude: coordinate.latitude, longitude: coordinate.longitude), name: item.name)
        searchResults = []
        if let name = item.name { query = name }
        suggestionsVisible = false
    }

    /// A suggestion from the list under the address field: look up where it is, then choose it.
    func choose(_ suggestion: MKLocalSearchCompletion) async {
        do {
            let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion)).start()
            if let item = response.mapItems.first { choose(item) }
        } catch {
            report(String(localized: "Search failed: \(error.localizedDescription)"), .error)
        }
    }

    // MARK: Route: waypoints and estimates

    /// True while a route is running or paused; the waypoints are locked then.
    var isRouteActive: Bool { isMoving || isPaused }

    /// True if the chosen speed plans the route for a car.
    var isDriving: Bool { speedKmh >= Self.drivingThresholdKmh }

    /// Lowers the speed if it is more than the slider offers with the current settings.
    private func limitSpeed() {
        if speedKmh > speedLimitKmh { speedKmh = speedLimitKmh }
    }

    /// Estimated travel time of the whole route in seconds at the chosen speed.
    var routeDuration: Double { paceDuration ?? seconds(for: routeDistance) }

    /// When the route will end if it runs (or continues) at `start` with the chosen speed.
    func estimatedArrival(startingAt start: Date) -> Date {
        start.addingTimeInterval(paceRemaining ?? seconds(for: max(routeDistance - travelled, 0)))
    }

    private func seconds(for distance: Double) -> Double {
        speedKmh > 0 ? distance / (speedKmh / 3.6) : 0
    }

    var canUndoWaypoints: Bool { !waypointHistory.isEmpty && !isRouteActive }

    /// Remembers the current waypoints so the next change can be undone.
    func recordWaypoints() {
        waypointHistory.append(waypoints)
        if waypointHistory.count > 50 { waypointHistory.removeFirst() }
    }

    func addWaypoint(_ newSpot: Spot) {
        guard !isRouteActive else { return }
        recordWaypoints()
        waypoints.append(newSpot)
    }

    func removeWaypoint(at index: Int) {
        guard !isRouteActive, waypoints.indices.contains(index) else { return }
        recordWaypoints()
        waypoints.remove(at: index)
        play(.remove)
    }

    func clearWaypoints() {
        guard !isRouteActive, !waypoints.isEmpty else { return }
        recordWaypoints()
        waypoints.removeAll()
        movingPosition = nil
        progress = 0
        play(.remove)
    }

    /// Call once when the user starts dragging a waypoint, so the whole drag is one undo step.
    func beginMovingWaypoint() {
        guard !isRouteActive else { return }
        recordWaypoints()
    }

    func moveWaypoint(at index: Int, to newSpot: Spot) {
        guard !isRouteActive, waypoints.indices.contains(index) else { return }
        waypoints[index] = newSpot
    }

    var canReverseWaypoints: Bool { waypoints.count >= 2 && !isRouteActive }

    /// Turns the route around, so the iPhone can take the same way back. One undo step.
    func reverseWaypoints() {
        guard canReverseWaypoints else { return }
        recordWaypoints()
        waypoints.reverse()
        movingPosition = nil
        progress = 0
        play(.pick)
    }

    func undoWaypoints() {
        guard canUndoWaypoints, let previous = waypointHistory.popLast() else { return }
        waypoints = previous
        play(.remove)
    }

    // MARK: Main action

    /// What the big button does: it depends on the mode and on whether a route is running.
    enum PrimaryAction {
        case setLocation, startRoute, pause, resume

        var title: LocalizedStringKey {
            switch self {
            case .setLocation: "Set Location"
            case .startRoute: "Start Route"
            case .pause: "Pause"
            case .resume: "Continue"
            }
        }
    }

    var primaryAction: PrimaryAction {
        if mode == .point { return .setLocation }
        if isMoving { return .pause }
        return isPaused ? .resume : .startRoute
    }

    var isPrimaryActionEnabled: Bool {
        switch primaryAction {
        case .setLocation: !isBusy && isSelectedDeviceConnected && !coordText.isEmpty
        case .startRoute: !isBusy && isSelectedDeviceConnected && waypoints.count >= 2 && !isCalculatingRoute
        case .pause: true
        case .resume: !isBusy && isSelectedDeviceConnected
        }
    }

    var canReset: Bool { !isBusy && isSelectedDeviceConnected }

    func performPrimaryAction() {
        guard isPrimaryActionEnabled else { return }
        switch primaryAction {
        case .setLocation:
            Task { await apply() }
        case .startRoute, .resume:
            if shouldShowWiFiHint {
                defaults.set(true, forKey: Key.wifiHintShown)
                isWiFiHintShown = true
                return
            }
            play(.open)
            startRoute()
        case .pause:
            play(.close)  // here, because Set Location and Reset also pause on their way
            Task {
                await pauseRoute()
                await standStill()
            }
        }
    }

    /// True until the hint was shown once: over Wi-Fi single steps of a route can get stuck.
    private var shouldShowWiFiHint: Bool {
        selectedDevice?.transport == .network && defaults.object(forKey: Key.wifiHintShown) == nil
    }

    // MARK: Route: planning

    /// Recomputes the route path after the waypoints, road mode or speed changed.
    func scheduleRouteRefresh() {
        refreshTask?.cancel()
        guard !isRouteActive else { return }
        progress = 0
        travelled = 0
        routeStartedAt = nil
        routeFinishedAt = nil
        paceSeed = .random(in: .min ... .max)
        usePath(nil)
        isCalculatingRoute = false
        guard followRoads, waypoints.count >= 2 else { return }
        refreshTask = Task {
            try? await Task.sleep(for: .milliseconds(400))  // debounce quick successive clicks
            guard !Task.isCancelled else { return }
            isCalculatingRoute = true
            let planned = await plannedRoute()
            guard !Task.isCancelled else { return }
            isCalculatingRoute = false
            if let planned {
                usePath(planned)
            } else {
                report(String(localized: "Could not calculate roads. Using straight lines instead."), .warning)
            }
        }
    }

    /// Follows the planned roads, or straight lines between the waypoints if there are none.
    func usePath(_ planned: PlannedRoute?) {
        routePath = planned?.path ?? waypoints
        routeRoads = planned?.roads ?? []
        routeMarks = planned?.marks ?? []
        paceDuration = nil
        paceRemaining = nil
        schedulePaceEstimate()
    }

    /// The route along roads, or nil if Apple Maps could not provide it.
    func plannedRoute() async -> PlannedRoute? {
        await RoutePlanner.route(through: waypoints, driving: isDriving, motorways: motorways)
    }
}
