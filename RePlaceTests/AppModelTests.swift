import Foundation
import Testing
@testable import RePlace

/// Tests of the model without a device and without network: roads are off, no device is chosen.
/// Preferences that live only in memory, so the tests never write a file into the user's
/// Library (a file-backed suite leaves an empty file behind).
final class MemoryDefaults: UserDefaults {
    private var store: [String: Any] = [:]

    init() { super.init(suiteName: "memory-\(UUID().uuidString)")! }

    override func object(forKey defaultName: String) -> Any? { store[defaultName] }
    override func data(forKey defaultName: String) -> Data? { store[defaultName] as? Data }
    override func set(_ value: Any?, forKey defaultName: String) { store[defaultName] = value }
    override func removeObject(forKey defaultName: String) { store[defaultName] = nil }
}


/// Collects the notifications the model asks for.
@MainActor
final class RecordingNotifier {
    private(set) var sent: [String] = []
    private(set) var accessRequests = 0
    var notifier: Notifier {
        Notifier(requestAccess: { [self] in accessRequests += 1 }, send: { [self] _, body in sent.append(body) })
    }
}

@MainActor
struct AppModelTests {
    private let defaults = MemoryDefaults()
    private let a = Spot(latitude: 51.0, longitude: 7.0)
    private let b = Spot(latitude: 51.1, longitude: 7.1)
    private let c = Spot(latitude: 51.2, longitude: 7.2)

    private func makeModel() -> AppModel {
        let model = AppModel(defaults: defaults, notifier: .silent, sounds: .silent, locator: .silent)
        model.followRoads = false
        return model
    }

    // MARK: waypoints

    @Test func undoWalksBackThroughEveryChange() {
        let model = makeModel()
        #expect(!model.canUndoWaypoints)
        model.addWaypoint(a); model.addWaypoint(b); model.addWaypoint(c)
        model.undoWaypoints()
        #expect(model.waypoints == [a, b])
        model.undoWaypoints(); model.undoWaypoints()
        #expect(model.waypoints.isEmpty && !model.canUndoWaypoints)
        model.undoWaypoints()
        #expect(model.waypoints.isEmpty)
    }

    @Test func aDragIsOneUndoStep() {
        let model = makeModel()
        model.addWaypoint(a); model.addWaypoint(b); model.addWaypoint(c)
        model.beginMovingWaypoint()
        for i in 1...10 { model.moveWaypoint(at: 1, to: Spot(latitude: 51.1 + Double(i) / 100, longitude: 7.1)) }
        #expect(model.waypoints[1] != b)
        model.undoWaypoints()
        #expect(model.waypoints == [a, b, c])
        model.moveWaypoint(at: 9, to: a)                      // out of range: ignored
        #expect(model.waypoints == [a, b, c])
    }

    @Test func removeAndClearCanBeUndone() {
        let model = makeModel()
        model.addWaypoint(a); model.addWaypoint(b); model.addWaypoint(c)
        model.removeWaypoint(at: 0)
        #expect(model.waypoints == [b, c])
        model.undoWaypoints()
        model.clearWaypoints(); model.clearWaypoints()        // the second clear records nothing
        model.undoWaypoints()
        #expect(model.waypoints == [a, b, c])
    }

    // MARK: places and coordinates

    @Test func coordinateTextIsAppliedAndNormalised() {
        let model = makeModel()
        model.coordText = "52,5 13,4"                         // German writing
        model.applyCoordText()
        #expect(model.spot == Spot(latitude: 52.5, longitude: 13.4))
        #expect(model.coordText == "52.500000, 13.400000")
    }

    @Test func invalidCoordinatesKeepTheOldPlaceAndSendNothing() async {
        let model = makeModel()
        model.selectedDeviceID = "no-such-device"             // would fail if anything were sent
        model.spot = a
        model.coordText = "nonsense"
        await model.apply()
        #expect(model.spot == a)
        #expect(!model.isSimulating)
        #expect(model.lastSetAt == nil)
        #expect(model.status == String(localized: "Invalid coordinates. Format: 52.516275, 13.377704"))
    }

    @Test func favoritesGetTheNameOfTheChosenPlace() {
        let model = makeModel()
        model.select(a, name: "Home")
        model.addFavorite()
        #expect(model.favorites.last?.name == "Home")
        model.mapTapped(b)                                      // a click on the map has no name
        model.mode = .point
        model.spot = b
        model.addFavorite()
        #expect(model.favorites.last?.name == b.text)
    }

    @Test func favoritesCanBeRenamedAndKeepTheirNameAfterARestart() throws {
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, notifier: .silent)
        model.select(a, name: "Home")
        let favorite = try #require(model.addFavorite())
        model.renameFavorite(favorite, to: "  Office  ")
        #expect(model.favorites.last?.name == "Office")
        #expect(model.spotName == "Office")
        model.renameFavorite(favorite, to: "   ")               // empty: the old name stays
        #expect(model.favorites.last?.name == "Office")
        #expect(AppModel(defaults: defaults, notifier: .silent).favorites.last?.name == "Office")
    }

    @Test func theRouteLengthFollowsThePath() {
        let model = makeModel()
        model.mode = .route
        model.addWaypoint(a)
        #expect(model.routeDistance == 0)
        model.addWaypoint(b)
        #expect(model.routeDistance == RouteMath.length(of: [a, b]))
        model.clearWaypoints()
        #expect(model.routeDistance == 0)
    }

    // MARK: main action

    @Test func mainActionFollowsTheModeAndTheState() {
        let model = makeModel()
        #expect(model.primaryAction == .setLocation && !model.isPrimaryActionEnabled)
        model.mode = .route
        #expect(model.primaryAction == .startRoute && !model.isPrimaryActionEnabled && !model.canReset)
        model.performPrimaryAction()
        #expect(!model.isMoving)
        model.isMoving = true
        #expect(model.primaryAction == .pause && model.isPrimaryActionEnabled)
        model.isMoving = false; model.isPaused = true
        #expect(model.primaryAction == .resume)
    }

    // MARK: estimates

    @Test func estimatedArrivalIsLengthOverSpeed() {
        let model = makeModel()
        model.speedKmh = 36                                     // 10 m/s
        model.addWaypoint(a); model.addWaypoint(b)
        let seconds = model.routeDistance / 10
        let now = Date()
        #expect(abs(model.estimatedArrival(startingAt: now).timeIntervalSince(now) - seconds) < 0.01)
        #expect(model.isDriving)
        model.speedKmh = 5
        #expect(!model.isDriving)
    }

    // MARK: saved routes, import, persistence

    @Test func savedRoutesCanBeLoadedAndDeleted() {
        let model = makeModel()
        model.speedKmh = 50
        model.addWaypoint(a); model.addWaypoint(c)
        model.saveRoute()
        #expect(model.savedRoutes.count == 1)
        model.clearWaypoints(); model.speedKmh = 5
        model.load(model.savedRoutes[0])
        #expect(model.waypoints == [a, c] && model.speedKmh == 50 && model.mode == .route)
        model.removeSavedRoute(model.savedRoutes[0])
        #expect(model.savedRoutes.isEmpty)
    }

    @Test func importReplacesTheRouteAndTurnsOffRoadsForLongTracks() {
        let model = makeModel()
        #expect(!model.importRoute([a]))                        // too few points
        #expect(model.importRoute([a, b, c]))
        #expect(model.waypoints == [a, b, c] && model.mode == .route)
        model.undoWaypoints()
        #expect(model.waypoints.isEmpty)

        model.followRoads = true
        let track = (0..<100).map { Spot(latitude: 51 + Double($0) / 1000, longitude: 7) }
        #expect(model.importRoute(track))
        #expect(!model.followRoads)
    }

    @Test func theSessionIsRemembered() {
        let first = makeModel()
        first.mode = .route
        first.speedKmh = 70
        first.motorways = .avoid
        first.gpsNoise = true
        first.addWaypoint(a); first.addWaypoint(b)
        first.saveRoute()
        first.addFavorite()                                     // no spot: nothing happens, still fine

        let second = AppModel(defaults: defaults)
        #expect(second.mode == .route && second.speedKmh == 70 && second.motorways == .avoid && second.gpsNoise)
        #expect(second.waypoints == [a, b])
        #expect(!second.followRoads)
        #expect(second.savedRoutes.count == 1)
        #expect(second.routePath == [a, b])                     // straight lines, as roads are off
    }

    @Test func theMotorwaySpeedLimitsTheOtherRoads() {
        let model = makeModel()
        model.followRoads = true
        model.speedKmh = 120
        model.motorwayTempo = true
        #expect(model.speedKmh == 70 && model.speedLimitKmh == 70 && model.usesMotorwaySpeed)
        model.motorways = .avoid                                // then there is no motorway to set a speed for
        #expect(!model.usesMotorwaySpeed && model.speedLimitKmh == SpeedScale.maximum)
        model.speedKmh = 120
        model.motorways = .fastest
        #expect(model.speedKmh == 70 && model.usesMotorwaySpeed)
        model.speedKmh = 5                                      // on foot there is no motorway
        #expect(!model.usesMotorwaySpeed && model.pace.isConstant)
        model.followRoads = false                               // without roads there is nothing to limit
        #expect(model.speedLimitKmh == SpeedScale.maximum)
    }

    @Test func paceSettingsAreRememberedWithSessionAndRoute() {
        let first = makeModel()
        first.addWaypoint(a); first.addWaypoint(b)
        first.naturalPace = true; first.motorwayTempo = true; first.motorwayKmh = 110
        first.saveRoute()
        let second = AppModel(defaults: defaults)
        #expect(second.naturalPace && second.motorwayTempo && second.motorwayKmh == 110)
        second.naturalPace = false; second.motorwayTempo = false; second.motorwayKmh = 130
        second.load(second.savedRoutes[0])
        #expect(second.naturalPace && second.motorwayTempo && second.motorwayKmh == 110)
    }

    @Test func routesAndSessionsOfOlderVersionsStillLoad() throws {
        let spots = #"[{"latitude":51,"longitude":7},{"latitude":51.1,"longitude":7.1}]"#
        defaults.set(Data(#"[{"id":"\#(UUID().uuidString)","name":"Old","waypoints":\#(spots),"speedKmh":120}]"#.utf8), forKey: "savedRoutes")
        defaults.set(Data(#"{"mode":"route","speedKmh":50,"followRoads":false,"preferMotorways":true,"waypoints":\#(spots)}"#.utf8), forKey: "session")
        let model = AppModel(defaults: defaults, notifier: .silent, sounds: .silent, locator: .silent)
        #expect(model.waypoints.count == 2 && model.speedKmh == 50 && !model.naturalPace && !model.motorwayTempo)
        #expect(model.motorways == .prefer && !model.gpsNoise)
        model.load(try #require(model.savedRoutes.first))
        #expect(model.speedKmh == 120)
    }

    @Test func theSpeedIsShownOnlyDuringARoute() {
        let model = makeModel()
        model.movingSpeedKmh = 42
        #expect(model.currentSpeedKmh == nil)
        model.isMoving = true
        #expect(model.currentSpeedKmh == 42)
        model.isMoving = false; model.isPaused = true
        #expect(model.currentSpeedKmh == 0)
    }

    // MARK: running a route

    /// A model with a straight route of about 7 seconds that records what it would send.
    private func routeModel(send: @escaping (Int) -> DeviceCtl.Result) -> (AppModel, () -> [Spot]) {
        let model = makeModel()
        var sent: [Spot] = []
        var calls = 0
        model.mode = .route
        model.speedKmh = 36                                     // 10 m/s
        model.addWaypoint(Spot(latitude: 51, longitude: 7))
        model.addWaypoint(Spot(latitude: 51 + 65 / 111_250, longitude: 7))
        model.selectedDeviceID = "phone"
        model.sendMovement = { _, movement in
            calls += 1
            let result = send(calls)
            if result.ok { sent.append(movement.spot) }
            return result
        }
        model.sendPosition = { _, _ in DeviceCtl.Result(ok: false, output: "some unknown error") }
        return (model, { sent })
    }

    @Test func aRouteSurvivesADroppedConnectionAndCatchesUp() async {
        let (model, sent) = routeModel { call in
            DeviceCtl.Result(ok: !(3...5).contains(call), output: "some unknown error")
        }
        model.startRoute()
        await model.routeTask?.value
        #expect(!model.isPaused && model.routeFinishedAt != nil)
        #expect(sent().last == model.waypoints.last)
        let gaps = zip(sent(), sent().dropFirst()).map { RouteMath.distance($0, $1) }
        #expect((gaps.max() ?? 0) > 25)                         // the jump after three lost seconds
        #expect(sent().count <= 6)                              // of 8 positions: skipped, not sent late
    }

    @Test func appsSeeTheSpeedAndAPauseEndsIt() async throws {
        let (model, _) = routeModel { _ in DeviceCtl.Result(ok: true, output: "") }
        var sent: [Movement] = []
        model.sendMovement = { _, movement in
            sent.append(movement)
            return DeviceCtl.Result(ok: true, output: "")
        }
        model.startRoute()
        while sent.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let first = try #require(sent.first)
        #expect(abs(first.speed - 10) < 0.01 && (first.next?.latitude ?? 0) > first.spot.latitude)
        await model.pauseRoute()
        await model.standStill()
        let paused = try #require(model.simulatedSpot), end = try #require(model.waypoints.last)
        #expect(model.isPaused && sent.last == .standing(at: paused))
        model.startRoute()
        await model.routeTask?.value
        #expect(sent.last == .standing(at: end))
    }

    @Test func aDeviceThatRefusesASpeedStillGetsThePositions() async {
        let (model, _) = routeModel { _ in DeviceCtl.Result(ok: true, output: "") }
        var tries = 0, spots: [Spot] = []
        model.sendMovement = { _, _ in
            tries += 1
            return DeviceCtl.Result(ok: false, output: "not supported")
        }
        model.sendPosition = { _, spot in
            spots.append(spot)
            return DeviceCtl.Result(ok: true, output: "")
        }
        model.startRoute()
        await model.routeTask?.value
        #expect(tries == 1 && spots.count > 1 && spots.last == model.waypoints.last)
    }

    @Test func standingStillIsSentAsASinglePoint() {
        let a = Spot(latitude: -33.9, longitude: 0.00001), b = Spot(latitude: -33.8, longitude: 7)
        #expect(DeviceCtl.routeArguments(for: Movement(spot: a, next: b, speed: 0)).suffix(3) == ["--speed", "0.00", "--waypoints=-33.9000000,0.0000100"])
        #expect(DeviceCtl.routeArguments(for: Movement(spot: a, next: a, speed: 5)).last == "--waypoints=-33.9000000,0.0000100")
        #expect(DeviceCtl.routeArguments(for: Movement(spot: a, next: b, speed: 12.5)).suffix(3) == ["12.50", "--waypoints=-33.9000000,0.0000100", "-33.8000000,7.0000000"])
    }

    @Test func gpsInaccuracyShiftsTheRouteButNotItsEnd() async {
        let (model, sent) = routeModel { _ in DeviceCtl.Result(ok: true, output: "") }
        model.gpsNoise = true
        model.startRoute()
        await model.routeTask?.value
        let errors = sent().map { RouteMath.distance(from: $0, to: model.routePath) }
        #expect((errors.max() ?? 0) > 0.01 && (errors.max() ?? 0) <= GPSNoise.maxError + 0.1)
        #expect(sent().last == model.waypoints.last && model.simulatedSpot == model.waypoints.last)
    }

    @Test func aRouteThatCannotBeginReportsTheErrorAtOnce() async {
        let (model, sent) = routeModel { _ in DeviceCtl.Result(ok: false, output: "some unknown error") }
        model.startRoute()
        await model.routeTask?.value
        #expect(sent().isEmpty && !model.isPaused && !model.isMoving)
        #expect(model.status.contains("some unknown error"))
    }

    @Test func missingDeveloperModePausesTheRoute() async {
        let (model, _) = routeModel { DeviceCtl.Result(ok: $0 < 3, output: "Developer Mode is disabled") }
        model.startRoute()
        await model.routeTask?.value
        #expect(model.isPaused && !model.isMoving)
    }

    @Test func aRouteCanBePausedWhileReconnectingAndContinued() async throws {
        // The connection drops right after the first step. With a fixed wait the test depended on
        // timing: under load the route catches up and can reach its end before the drop.
        var isDropped = true
        let (model, sent) = routeModel { call in DeviceCtl.Result(ok: call == 1 || !isDropped, output: "timed out") }
        model.startRoute()
        while sent().isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .seconds(1.5))
        #expect(model.isMoving)                                 // still trying
        await model.pauseRoute()
        #expect(model.isPaused && !model.isMoving)
        isDropped = false
        model.startRoute()
        await model.routeTask?.value
        #expect(!model.isPaused && sent().last == model.waypoints.last)
    }

    @Test func theEstimateIncludesTheStops() async throws {
        let model = makeModel()
        model.speedKmh = 50
        model.addWaypoint(a); model.addWaypoint(b)
        let constant = model.routeDuration
        model.naturalPace = true
        await model.paceTask?.value
        #expect(model.routeDuration > constant)
        let now = Date()
        #expect(abs(model.estimatedArrival(startingAt: now).timeIntervalSince(now) - model.routeDuration) < 0.01)
        model.naturalPace = false
        #expect(model.routeDuration == constant)
    }

    @Test func aLocationFromAnEarlierLaunchIsReportedHonestly() {
        defaults.set(Date(), forKey: "lastSetAt")
        let model = AppModel(defaults: defaults)
        #expect(model.isSimulating)
        #expect(model.status.contains("may still be active") || model.status.contains("womöglich"))
    }

    @Test func theMapShowsTheRouteOnlyInRouteMode() {
        // The map reads `mode`, `routePath`, `waypoints` and `movingPosition`; the route data must
        // survive a switch to "Point" so that it is there again when "Route" is chosen.
        let model = makeModel()
        model.mode = .route
        model.addWaypoint(Spot(latitude: 51, longitude: 7)); model.addWaypoint(Spot(latitude: 51.1, longitude: 7.1))
        model.mode = .point
        #expect(model.waypoints.count == 2 && model.routePath.count == 2)
        model.mode = .route
        #expect(model.waypoints.count == 2 && model.routePath.count == 2)
    }

    @Test func aBigSavedRouteIsNotSentToAppleMaps() {
        let model = makeModel()
        #expect(model.importRoute((0..<100).map { Spot(latitude: 51 + Double($0) / 1000, longitude: 7) }))
        model.saveRoute()
        model.clearWaypoints()
        model.followRoads = true
        model.load(model.savedRoutes[0])
        #expect(!model.followRoads && model.waypoints.count == 100)
    }

    // MARK: devices

    private let phone = Device(id: "phone", name: "iPhone", model: "iPhone", connected: true, transport: .network)
    private let simulator = Device(id: "sim", name: "A Simulator", model: "iPhone", connected: true, isSimulator: true)

    @Test func theHintNamesTheNextStepUntilThereIsAMessage() {
        let model = makeModel()
        #expect(!model.isReady && model.statusText == AppModel.withoutFinalPeriod(String(localized: "Choose a device and a location.")))
        model.devices = [phone]
        model.selectedDeviceID = "phone"
        #expect(!model.isReady && model.statusText == AppModel.withoutFinalPeriod(String(localized: "Choose a location.")))
        model.mapTapped(a)
        #expect(model.isReady && model.statusText == AppModel.withoutFinalPeriod(String(localized: "Ready. Press “Set Location”.")))
        model.mode = .route
        model.mapTapped(a)
        #expect(!model.isReady && model.statusText == AppModel.withoutFinalPeriod(String(localized: "Add at least two waypoints.")))
        model.mapTapped(b)
        #expect(model.isReady && model.statusText == AppModel.withoutFinalPeriod(String(localized: "Ready. Press “Start Route”.")))
        model.status = "Something happened"
        #expect(model.statusText == "Something happened")
        model.undoWaypoints()                                   // the message no longer fits
        #expect(model.statusText == AppModel.withoutFinalPeriod(String(localized: "Add at least two waypoints.")))
    }

    @Test func theStatusEndsWithoutAPeriod() {
        #expect(AppModel.withoutFinalPeriod("Choose a location.") == "Choose a location")
        #expect(AppModel.withoutFinalPeriod("Route paused. Your iPhone stays here.") == "Route paused. Your iPhone stays here")
        #expect(AppModel.withoutFinalPeriod("The route continues …") == "The route continues …")
        #expect(AppModel.withoutFinalPeriod("Moving along the route: 41 %") == "Moving along the route: 41 %")
    }

    @Test func aRouteCanBeReversedAndTheReversalUndone() {
        let model = makeModel()
        model.mode = .route
        model.mapTapped(a)
        #expect(!model.canReverseWaypoints)                     // one waypoint has no direction
        model.mapTapped(b)
        model.reverseWaypoints()
        #expect(model.waypoints == [b, a])
        model.undoWaypoints()
        #expect(model.waypoints == [a, b])
    }

    @Test func theMotorwaySpeedStaysOnItsSlider() {
        let model = makeModel()
        model.motorwayKmh = 200
        #expect(model.motorwayKmh == AppModel.motorwayRange.upperBound)
        model.motorwayKmh = 30
        #expect(model.motorwayKmh == AppModel.motorwayRange.lowerBound)
        model.motorwayKmh = 145
        #expect(model.motorwayKmh == 145)
    }

    @Test func errorsAndSuccessLookDifferent() {
        let model = makeModel()
        #expect(model.statusStyle == .info)
        model.devices = [phone]
        model.selectedDeviceID = "phone"
        model.mapTapped(a)
        #expect(model.statusStyle == .ready)
        model.report("Failed", .error)
        #expect(model.statusStyle == .error && StatusKind.error.symbol != StatusKind.success.symbol)
        model.status = "Plain message"                         // without a kind it is neutral
        #expect(model.statusStyle == .info)
    }

        @Test func theChosenDeviceIsKeptWhenItDisconnects() {
        let model = makeModel()
        model.devices = [phone, simulator]
        model.selectedDeviceID = "phone"
        model.coordText = "51, 7"
        #expect(model.isPrimaryActionEnabled && model.canReset)
        model.devices = [simulator]
        #expect(model.selectedDeviceID == "phone" && model.selectedDevice == phone)
        #expect(!model.isSelectedDeviceConnected && !model.isPrimaryActionEnabled && !model.canReset)
        model.devices = [phone, simulator]
        #expect(model.isPrimaryActionEnabled)
        model.selectedDeviceID = "sim"
        #expect(model.selectedDevice == simulator)
    }

    @Test func realDevicesAreListedBeforeSimulators() {
        #expect([simulator, phone].sorted(by: Device.isListedBefore) == [phone, simulator])
    }

    @Test func theWiFiHintIsShownOnceBeforeARouteStarts() {
        let model = makeModel()
        model.mode = .route
        model.addWaypoint(a); model.addWaypoint(b)
        model.devices = [phone]
        model.selectedDeviceID = "phone"
        model.performPrimaryAction()
        #expect(model.isWiFiHintShown && !model.isMoving)

        let second = AppModel(defaults: defaults, notifier: .silent, sounds: .silent, locator: .silent)
        second.devices = [phone]
        second.selectedDeviceID = "phone"
        #expect(second.isPrimaryActionEnabled && !second.isWiFiHintShown)
        #expect(defaults.object(forKey: "wifiHintShown") as? Bool == true)
    }

    // MARK: connection loss

    private func simulatingModel(_ recorder: RecordingNotifier) -> AppModel {
        let model = AppModel(defaults: defaults, notifier: recorder.notifier)
        model.followRoads = false
        model.devices = [Device(id: "phone", name: "iPhone", model: "iPhone", connected: true)]
        model.selectedDeviceID = "phone"
        model.isSimulating = true
        model.noteSimulating(on: "phone")
        return model
    }

    @Test func aLostIPhoneIsAnnouncedOnceItStaysAway() {
        let recorder = RecordingNotifier()
        let model = simulatingModel(recorder)
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        model.devices = []
        model.observeConnection(now: t0)
        model.observeConnection(now: t0.addingTimeInterval(6))
        #expect(recorder.sent.isEmpty)                                       // not away long enough
        model.observeConnection(now: t0.addingTimeInterval(12))
        #expect(recorder.sent.count == 1)
        #expect(model.status.contains("Lost the connection") || model.status.contains("abgebrochen"))
        model.devices = [Device(id: "phone", name: "iPhone", model: "iPhone", connected: true)]
        model.observeConnection(now: t0.addingTimeInterval(20))
        #expect(recorder.sent.count == 1)                                    // coming back is no notification
    }

    @Test func aBriefDropAndASilentAppDoNotNotify() {
        let recorder = RecordingNotifier()
        let model = simulatingModel(recorder)
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        model.devices = []
        model.observeConnection(now: t0)
        model.devices = [Device(id: "phone", name: "iPhone", model: "iPhone", connected: true)]
        model.observeConnection(now: t0.addingTimeInterval(6))               // back in time
        model.devices = []
        model.observeConnection(now: t0.addingTimeInterval(100))
        model.isSimulating = false                                           // nothing simulated: nothing to lose
        model.observeConnection(now: t0.addingTimeInterval(200))
        #expect(recorder.sent.isEmpty)
    }

    @Test func notificationsAreRequestedOnlyOnce() {
        let recorder = RecordingNotifier()
        let model = simulatingModel(recorder)
        model.noteSimulating(on: "phone")
        model.noteSimulating(on: "phone")
        #expect(recorder.accessRequests == 1)
    }

    @Test func anInterruptedRouteNotifiesAtOnceUnlessItKeepsHappening() {
        let recorder = RecordingNotifier()
        let model = simulatingModel(recorder)
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        for i in 0..<4 {
            model.connectionInterrupted(now: t0.addingTimeInterval(Double(i) * 60))
            model.connectionWatch.clearObservation()                         // as if the iPhone came back between
            if i == 2 {                                                      // the first loss that is no longer notified
                #expect(model.status.contains("keeps dropping") || model.status.contains("immer wieder"))
            }
        }
        #expect(recorder.sent.count == 2)                                    // the third and fourth are silent
    }
}
