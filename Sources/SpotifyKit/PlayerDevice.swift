import Foundation

public struct PlayerDevice: Sendable, Equatable, Decodable {
    public let id: String?
    public let name: String
    public let type: String
    public let isActive: Bool
    public let isRestricted: Bool
    public let volumePercent: Int?

    public init(id: String?, name: String, type: String, isActive: Bool = false, isRestricted: Bool = false, volumePercent: Int? = nil) {
        self.id = id
        self.name = name
        self.type = type
        self.isActive = isActive
        self.isRestricted = isRestricted
        self.volumePercent = volumePercent
    }

    public var transferTarget: SpotifyDevice? {
        id.map { SpotifyDevice(id: $0, name: name, type: type, isActive: isActive, isRestricted: isRestricted, volumePercent: volumePercent) }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, type
        case isActive = "is_active"
        case isRestricted = "is_restricted"
        case volumePercent = "volume_percent"
    }
}
