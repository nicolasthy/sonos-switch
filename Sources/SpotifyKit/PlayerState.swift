import Foundation

public struct PlayerItem: Sendable, Equatable, Decodable {
    public let type: String
    public let uri: String
    public let name: String
    public let artists: [String]
    public let durationMs: Int
    public let isLocal: Bool

    public init(type: String, uri: String, name: String, artists: [String], durationMs: Int, isLocal: Bool = false) {
        self.isLocal = isLocal
        self.type = type
        self.uri = uri
        self.name = name
        self.artists = artists
        self.durationMs = durationMs
    }

    private enum CodingKeys: String, CodingKey {
        case type, uri, name, artists
        case durationMs = "duration_ms"
        case isLocal = "is_local"
    }

    private struct Artist: Decodable {
        let name: String
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        uri = try container.decode(String.self, forKey: .uri)
        name = try container.decode(String.self, forKey: .name)
        durationMs = try container.decode(Int.self, forKey: .durationMs)
        isLocal = try container.decodeIfPresent(Bool.self, forKey: .isLocal) ?? false
        artists = try container.decodeIfPresent([Artist].self, forKey: .artists)?.map(\.name) ?? []
    }
}

public struct PlayerState: Sendable, Equatable, Decodable {
    public let device: PlayerDevice
    public let isPlaying: Bool
    public let progressMs: Int?
    public let item: PlayerItem?
    public let contextURI: String?
    public let shuffle: Bool
    public let repeatState: String
    public let timestamp: Date?

    public init(
        device: PlayerDevice,
        isPlaying: Bool,
        progressMs: Int?,
        item: PlayerItem?,
        contextURI: String?,
        shuffle: Bool,
        repeatState: String,
        timestamp: Date? = nil
    ) {
        self.timestamp = timestamp
        self.device = device
        self.isPlaying = isPlaying
        self.progressMs = progressMs
        self.item = item
        self.contextURI = contextURI
        self.shuffle = shuffle
        self.repeatState = repeatState
    }

    private enum CodingKeys: String, CodingKey {
        case device, item, context
        case isPlaying = "is_playing"
        case timestamp
        case progressMs = "progress_ms"
        case shuffle = "shuffle_state"
        case repeatState = "repeat_state"
    }

    private struct Context: Decodable {
        let uri: String?
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        device = try container.decode(PlayerDevice.self, forKey: .device)
        isPlaying = try container.decode(Bool.self, forKey: .isPlaying)
        progressMs = try container.decodeIfPresent(Int.self, forKey: .progressMs)
        item = (try? container.decodeIfPresent(PlayerItem.self, forKey: .item)) ?? nil
        contextURI = try container.decodeIfPresent(Context.self, forKey: .context)?.uri
        shuffle = try container.decodeIfPresent(Bool.self, forKey: .shuffle) ?? false
        repeatState = try container.decodeIfPresent(String.self, forKey: .repeatState) ?? "off"
        timestamp = try container.decodeIfPresent(Double.self, forKey: .timestamp).map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    public static func parse(_ data: Data) throws -> PlayerState? {
        guard !data.isEmpty else { return nil }
        guard let state = try? JSONDecoder().decode(PlayerState.self, from: data) else { throw SpotifyError.malformedResponse }
        return state
    }
}
