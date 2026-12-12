import Testing
@testable import RePlace

@MainActor
struct RoutePlannerTests {
    @Test(arguments: ["A43", "A 3", "A57", "AP-7", "M25", "E40", "I-95"])
    func motorwayNames(name: String) {
        #expect(RoutePlanner.isMotorway(name))
    }

    @Test(arguments: ["B1", "B226", "N7", "L551", "Cruismannstraße", "Am Hausacker", "Autobahn", "A", "A1234", "Alte Straße 5", ""])
    func otherRoadsAreNotMotorways(name: String) {
        #expect(!RoutePlanner.isMotorway(name))
    }

    // MARK: directions

    @Test(arguments: [
        "Rechts abbiegen und auf A43 Richtung Münster fahren", "Links halten auf A4", "Turn right to merge onto A43 toward Münster",
        "Links halten auf Autoroute du Soleil Richtung Aéroport Orly, Évry",
    ])
    func instructionsOntoAMotorway(text: String) {
        #expect(RoutePlanner.leadsToMotorway(text, britishIsles: false))
    }

    @Test(arguments: [
        "Rechts abbiegen auf Hauptstraße Richtung A43", "Links halten auf B219", "Turn left onto Main Street toward A43",
        "Ausfahrt 14 Richtung Saran nehmen", "Rechts abbiegen auf Autobahnstraße", "",
    ])
    func instructionsOntoOtherRoads(text: String) {
        #expect(!RoutePlanner.leadsToMotorway(text, britishIsles: false))
    }

    @Test func britishARoadsAreNotMotorways() {
        #expect(!RoutePlanner.leadsToMotorway("Take the third exit onto A4 toward Heathrow", britishIsles: true))
        #expect(!RoutePlanner.leadsToMotorway("Take exit 8 onto M40, A40 toward Oxford", britishIsles: true))
        #expect(RoutePlanner.leadsToMotorway("Take exit 4B to merge onto M25 N toward Oxford", britishIsles: true))
        #expect(RoutePlanner.leadsToMotorway("Merge onto A1(M)", britishIsles: true))
        #expect(RoutePlanner.isInBritishIsles(Spot(latitude: 51.5, longitude: -0.13)))
        #expect(!RoutePlanner.isInBritishIsles(Spot(latitude: 51.48, longitude: 7.2)))
    }

    @Test func anInstructionNamesTheRoadAfterItsStep() {
        let path = (0..<9).map { Spot(latitude: 51 + Double($0) / 100, longitude: 7) }
        let steps = [(1, ""), (3, "Rechts abbiegen auf Westring"), (3, "Auf A43 fahren"), (3, "Links halten auf B219"), (3, "Ziel")]
            .map { RoutePlanner.Step(pointCount: $0.0, instruction: $0.1) }
        let road: RoadMark = []
        #expect(RoutePlanner.marks(for: path, steps: steps, driving: true)
                == [road, road, .turn, road, .motorway, .motorway, .turn, road, road])
        let unmatched = RoutePlanner.marks(for: path, steps: Array(steps.dropLast()), driving: true)
        #expect(unmatched == [RoadMark](repeating: [], count: path.count))
    }
}
