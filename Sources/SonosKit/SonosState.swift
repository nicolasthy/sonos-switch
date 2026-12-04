public enum PlaybackState: Sendable, Hashable {
    case playing
    case paused
    case stopped
    case transitioning
    case other(String)

    init(soapValue: String) {
        switch soapValue {
        case "PLAYING": self = .playing
        case "PAUSED_PLAYBACK": self = .paused
        case "STOPPED": self = .stopped
        case "TRANSITIONING": self = .transitioning
        default: self = .other(soapValue)
        }
    }
}

public struct RoomState: Sendable, Hashable {
    public let uuid: String
    public let volume: Int
    public let muted: Bool
    public let transport: PlaybackState

    public init(uuid: String, volume: Int, muted: Bool, transport: PlaybackState) {
        self.uuid = uuid
        self.volume = volume
        self.muted = muted
        self.transport = transport
    }
}

public struct GroupAudio: Sendable, Hashable {
    public let coordinatorUUID: String
    public let volume: Int
    public let muted: Bool

    public init(coordinatorUUID: String, volume: Int, muted: Bool) {
        self.coordinatorUUID = coordinatorUUID
        self.volume = volume
        self.muted = muted
    }
}

public struct SonosState: Sendable, Equatable {
    public var groups: [ZoneGroup]
    public var rooms: [String: RoomState]
    public var groupAudio: [String: GroupAudio]

    public static let empty = SonosState(groups: [], rooms: [:], groupAudio: [:])

    public init(groups: [ZoneGroup], rooms: [String: RoomState], groupAudio: [String: GroupAudio]) {
        self.groups = groups
        self.rooms = rooms
        self.groupAudio = groupAudio
    }

    public func member(uuid: String) -> ZoneMember? {
        groups.lazy.flatMap(\.members).first { $0.uuid == uuid }
    }
}
