import Foundation
import Testing
@testable import RePlace

@MainActor struct LocationTests {
    private let real = Spot(latitude: 52.5, longitude: 13.3)
    private let simulated = Spot(latitude: 48.8, longitude: 2.3)

    private func makeModel(_ defaults: MemoryDefaults, result: Locator.Result) -> AppModel {
        AppModel(defaults: defaults, notifier: .silent, sounds: .silent, locator: Locator(current: { result }))
    }

    @Test func theRealPositionShowsWhileNothingIsSimulated() async {
        let model = makeModel(MemoryDefaults(), result: .found(real))
        await model.showCurrentLocation(announce: false)
        #expect(model.currentSpot == real)
        #expect(model.focusRequest == 1)
        #expect(model.spot == nil && model.coordText.isEmpty)  // never becomes a target

        model.simulatedSpot = simulated
        model.isSimulating = true
        #expect(model.currentSpot == simulated)
    }

    @Test func theSimulatedPositionSurvivesARestart() {
        let defaults = MemoryDefaults()
        makeModel(defaults, result: .unavailable).simulatedSpot = simulated
        let second = makeModel(defaults, result: .unavailable)
        #expect(second.isSimulating)
        #expect(second.currentSpot == simulated)
    }

    @Test func aDeniedPermissionIsExplainedOnlyWhenAsked() async {
        let model = makeModel(MemoryDefaults(), result: .denied)
        let before = model.status
        await model.showCurrentLocation(announce: false)
        #expect(model.status == before)
        await model.showCurrentLocation(announce: true)
        #expect(model.status != before)
        #expect(model.currentSpot == nil && model.focusRequest == 0)
    }
}
