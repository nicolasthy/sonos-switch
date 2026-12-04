struct StateReader: Sendable {
    let soap: SOAPClient

    func volume(host: String) async throws -> Int {
        let response = try await soap.call(
            host: host, service: .renderingControl, action: "GetVolume",
            arguments: [("InstanceID", "0"), ("Channel", "Master")]
        )
        return try Self.int(response, "CurrentVolume")
    }

    func muted(host: String) async throws -> Bool {
        let response = try await soap.call(
            host: host, service: .renderingControl, action: "GetMute",
            arguments: [("InstanceID", "0"), ("Channel", "Master")]
        )
        return try Self.bool(response, "CurrentMute")
    }

    func transport(host: String) async throws -> PlaybackState {
        let response = try await soap.call(
            host: host, service: .avTransport, action: "GetTransportInfo",
            arguments: [("InstanceID", "0")]
        )
        guard let value = response["CurrentTransportState"] else { throw SOAPError.malformedResponse }
        return PlaybackState(soapValue: value)
    }

    func groupVolume(coordinatorHost host: String) async throws -> Int {
        let response = try await soap.call(
            host: host, service: .groupRenderingControl, action: "GetGroupVolume",
            arguments: [("InstanceID", "0")]
        )
        return try Self.int(response, "CurrentVolume")
    }

    func groupMuted(coordinatorHost host: String) async throws -> Bool {
        let response = try await soap.call(
            host: host, service: .groupRenderingControl, action: "GetGroupMute",
            arguments: [("InstanceID", "0")]
        )
        return try Self.bool(response, "CurrentMute")
    }

    private static func int(_ response: [String: String], _ key: String) throws -> Int {
        guard let value = response[key].flatMap({ Int($0) }) else { throw SOAPError.malformedResponse }
        return value
    }

    private static func bool(_ response: [String: String], _ key: String) throws -> Bool {
        switch response[key] {
        case "1": return true
        case "0": return false
        default: throw SOAPError.malformedResponse
        }
    }
}
