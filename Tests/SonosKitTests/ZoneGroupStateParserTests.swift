import Testing
@testable import SonosKit

@Suite struct ZoneGroupStateParserTests {
    @Test func standaloneRooms() throws {
        let groups = try ZoneGroupStateParser.parse(Fixtures.standaloneZoneGroupState)
        #expect(groups.count == 2)
        #expect(groups[0].coordinator == ZoneMember(uuid: "RINCON_38420BF7C4CC01400", roomName: "Séjour", host: "192.168.1.19"))
        #expect(groups[1].members.map(\.roomName) == ["Bureau"])
        #expect(groups[1].coordinatorUUID == "RINCON_000E58FDC66601400")
    }

    @Test func groupedRoomsShareOneCoordinator() throws {
        let groups = try ZoneGroupStateParser.parse(Fixtures.groupedZoneGroupState)
        #expect(groups.count == 1)
        #expect(groups[0].members.map(\.roomName) == ["Living", "Kitchen"])
        #expect(groups[0].coordinator?.roomName == "Living")
    }

    @Test func bondedSatellitesAndInvisibleMembersAreHidden() throws {
        let groups = try ZoneGroupStateParser.parse(Fixtures.bondedZoneGroupState)
        #expect(groups.count == 1)
        #expect(groups[0].members.map(\.uuid) == ["RINCON_AAA01400"])
    }

    @Test func malformedThrows() {
        #expect(throws: SOAPError.malformedResponse) { try ZoneGroupStateParser.parse("<ZoneGroupState><oops>") }
    }
}
