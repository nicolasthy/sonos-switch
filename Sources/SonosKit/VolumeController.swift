public struct VolumeController: Sendable {
    private let soap: SOAPClient
    private let reader: StateReader

    public init(soap: SOAPClient = SOAPClient()) {
        self.soap = soap
        self.reader = StateReader(soap: soap)
    }

    public func roomVolume(_ member: ZoneMember) async throws -> Volume {
        Volume(clamping: try await reader.volume(host: member.host))
    }

    public func setRoomVolume(_ member: ZoneMember, _ volume: Volume) async throws {
        try await soap.call(
            host: member.host, service: .renderingControl, action: "SetVolume",
            arguments: [("InstanceID", "0"), ("Channel", "Master"), ("DesiredVolume", "\(volume.value)")]
        )
    }

    public func roomMuted(_ member: ZoneMember) async throws -> Bool {
        try await reader.muted(host: member.host)
    }

    public func setRoomMuted(_ member: ZoneMember, _ muted: Bool) async throws {
        try await soap.call(
            host: member.host, service: .renderingControl, action: "SetMute",
            arguments: [("InstanceID", "0"), ("Channel", "Master"), ("DesiredMute", muted ? "1" : "0")]
        )
    }

    public func groupVolume(_ group: ZoneGroup) async throws -> Volume {
        let coordinator = try Self.coordinator(of: group)
        return Volume(clamping: try await reader.groupVolume(coordinatorHost: coordinator.host))
    }

    public func setGroupVolume(_ group: ZoneGroup, _ volume: Volume) async throws {
        let coordinator = try Self.coordinator(of: group)
        try await soap.call(
            host: coordinator.host, service: .groupRenderingControl, action: "SetGroupVolume",
            arguments: [("InstanceID", "0"), ("DesiredVolume", "\(volume.value)")]
        )
    }

    private static func coordinator(of group: ZoneGroup) throws -> ZoneMember {
        guard let coordinator = group.coordinator else { throw VolumeError.noCoordinator(groupID: group.id) }
        return coordinator
    }
}
