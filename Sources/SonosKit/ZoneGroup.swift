public struct ZoneMember: Sendable, Hashable {
    public let uuid: String
    public let roomName: String
    public let host: String

    public init(uuid: String, roomName: String, host: String) {
        self.uuid = uuid
        self.roomName = roomName
        self.host = host
    }
}

public struct ZoneGroup: Sendable, Hashable {
    public let id: String
    public let coordinatorUUID: String
    public let members: [ZoneMember]

    public var coordinator: ZoneMember? { members.first { $0.uuid == coordinatorUUID } }

    public init(id: String, coordinatorUUID: String, members: [ZoneMember]) {
        self.id = id
        self.coordinatorUUID = coordinatorUUID
        self.members = members
    }
}
