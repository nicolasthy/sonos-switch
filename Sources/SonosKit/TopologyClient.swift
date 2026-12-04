public struct TopologyClient: Sendable {
    private let soap: SOAPClient

    public init(soap: SOAPClient = SOAPClient()) {
        self.soap = soap
    }

    public func zoneGroups(host: String) async throws -> [ZoneGroup] {
        let response = try await soap.call(host: host, service: .zoneGroupTopology, action: "GetZoneGroupState")
        guard let state = response["ZoneGroupState"] else { throw SOAPError.malformedResponse }
        return try ZoneGroupStateParser.parse(state)
    }
}
