import Foundation

public struct SpotifyDevice: Sendable, Equatable, Decodable {
    public let id: String
    public let name: String
    public let type: String
    public let isActive: Bool
    public let isRestricted: Bool
    public let volumePercent: Int?

    public init(id: String, name: String, type: String, isActive: Bool = false, isRestricted: Bool = false, volumePercent: Int? = nil) {
        self.id = id
        self.name = name
        self.type = type
        self.isActive = isActive
        self.isRestricted = isRestricted
        self.volumePercent = volumePercent
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, type
        case isActive = "is_active"
        case isRestricted = "is_restricted"
        case volumePercent = "volume_percent"
    }

    public static func parseList(_ data: Data) throws -> [SpotifyDevice] {
        guard let body = try? JSONDecoder().decode(Body.self, from: data) else { throw SpotifyError.malformedResponse }
        return body.devices.compactMap(\.device)
    }

    private struct Body: Decodable {
        let devices: [Lossy]
    }

    private struct Lossy: Decodable {
        let device: SpotifyDevice?

        init(from decoder: any Decoder) throws {
            device = try? SpotifyDevice(from: decoder)
        }
    }
}
