import Foundation

public struct SpotifyURI: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        case track, playlist, album, artist, episode, show
    }

    public let kind: Kind
    public let id: String

    public init(kind: Kind, id: String) {
        self.kind = kind
        self.id = id
    }

    public init?(_ raw: String) {
        guard raw.hasPrefix("spotify:") else { return nil }
        let parts = raw.dropFirst("spotify:".count).split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let kind = Kind(rawValue: parts[0]), !parts[1].isEmpty else { return nil }
        self.kind = kind
        self.id = parts[1]
    }

    public var raw: String { "spotify:\(kind.rawValue):\(id)" }
}

public struct SpotifyPlaybackSnapshot: Sendable, Equatable {
    public let deviceName: String
    public let trackURI: String
    public let trackTitle: String
    public let itemType: String
    public let isLocal: Bool
    public let contextURI: String?
    public let progressMs: Int
    public let snapshotAt: Date
    public let isPlaying: Bool
    public let shuffle: Bool
    public let queueTrackURIs: [String]
    public let deviceID: String?

    public init(
        deviceName: String,
        trackURI: String,
        trackTitle: String,
        itemType: String,
        isLocal: Bool,
        contextURI: String?,
        progressMs: Int,
        snapshotAt: Date,
        isPlaying: Bool,
        shuffle: Bool,
        queueTrackURIs: [String],
        deviceID: String? = nil
    ) {
        self.deviceName = deviceName
        self.trackURI = trackURI
        self.trackTitle = trackTitle
        self.itemType = itemType
        self.isLocal = isLocal
        self.contextURI = contextURI
        self.progressMs = progressMs
        self.snapshotAt = snapshotAt
        self.isPlaying = isPlaying
        self.shuffle = shuffle
        self.queueTrackURIs = queueTrackURIs
        self.deviceID = deviceID
    }

    public func positionMs(at now: Date, latencyCompensationMs: Int = 0) -> Int {
        guard isPlaying else { return progressMs }
        let elapsedMs = max(0, Int(now.timeIntervalSince(snapshotAt) * 1000))
        return progressMs + elapsedMs + latencyCompensationMs
    }

    public static func relTime(_ milliseconds: Int) -> String {
        let totalSeconds = max(0, milliseconds) / 1000
        let hours = totalSeconds / 3600
        let minutes = totalSeconds % 3600 / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }

    public static let maxClockSkew: TimeInterval = 5

    public static func from(state: PlayerState, queued: [PlayerItem], fetchedAt: Date) -> SpotifyPlaybackSnapshot? {
        guard let item = state.item else { return nil }
        return SpotifyPlaybackSnapshot(
            deviceName: state.device.name,
            trackURI: item.uri,
            trackTitle: item.name,
            itemType: item.type,
            isLocal: item.isLocal,
            contextURI: state.contextURI,
            progressMs: state.progressMs ?? 0,
            snapshotAt: state.timestamp.flatMap { abs($0.timeIntervalSince(fetchedAt)) <= maxClockSkew ? $0 : nil } ?? fetchedAt,
            isPlaying: state.isPlaying,
            shuffle: state.shuffle,
            queueTrackURIs: queued.map(\.uri),
            deviceID: state.device.id
        )
    }
}

public enum SpotifyHandoffContext: Sendable, Equatable {
    case playlist(id: String)
    case album(id: String)
    case tracks

    public static let maxUpcomingTracks = 20
}

public enum SpotifyHandoffError: Error, Equatable, Sendable {
    case nothingPlaying
    case notActiveOnThisMac(activeDevice: String)
    case unsupportedItem(type: String)
    case localTrack

    public var message: String {
        switch self {
        case .nothingPlaying: "Spotify has no current item, start playback on this Mac first"
        case .notActiveOnThisMac(let device): "Spotify is active on '\(device)', not on this Mac"
        case .unsupportedItem(let type): "\(type) playback cannot be handed off, only tracks are supported"
        case .localTrack: "local files cannot be streamed by Sonos"
        }
    }
}

extension SpotifyPlaybackSnapshot {
    public func validateForHandoff() throws(SpotifyHandoffError) {
        guard itemType == "track" else { throw .unsupportedItem(type: itemType) }
        guard !isLocal, SpotifyURI(trackURI)?.kind == .track else { throw .localTrack }
    }

    public var handoffContext: SpotifyHandoffContext {
        guard let uri = contextURI.flatMap(SpotifyURI.init) else { return .tracks }
        switch uri.kind {
        case .playlist: return .playlist(id: uri.id)
        case .album: return .album(id: uri.id)
        case .artist, .track, .episode, .show: return .tracks
        }
    }

    public var trackID: String? { SpotifyURI(trackURI)?.id }

    public var upcomingTrackIDs: [String] {
        queueTrackURIs.compactMap { SpotifyURI($0) }.filter { $0.kind == .track }.prefix(SpotifyHandoffContext.maxUpcomingTracks).map(\.id)
    }
}
