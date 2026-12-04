public struct SonosSpeaker: Sendable, Hashable {
    public let roomName: String
    public let uuid: String
    public let host: String
    public let modelName: String

    public init(roomName: String, uuid: String, host: String, modelName: String) {
        self.roomName = roomName
        self.uuid = uuid
        self.host = host
        self.modelName = modelName
    }
}
