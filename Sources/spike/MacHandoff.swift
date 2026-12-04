import Foundation
import SonosKit
import SpotifyKit

struct MacHandoff: HandoffMac {
    let api: SpotifyAPI
    let nowProvider: @Sendable () -> Date

    func readSource() async throws -> HandoffSource {
        let snapshot = try await Self.snapshot(api: api, now: nowProvider)
        let context: HandoffContext = switch snapshot.handoffContext {
        case .playlist(let id): .playlist(id: id)
        case .album(let id): .album(id: id)
        case .tracks: .tracks(upcoming: snapshot.upcomingTrackIDs)
        }
        return HandoffSource(
            trackID: snapshot.trackID ?? "",
            context: context,
            isPlaying: snapshot.isPlaying,
            position: { snapshot.positionMs(at: $0) }
        )
    }

    func pause() async throws {
        guard let state = try await api.playerState(), let id = state.device.id else { throw SpotifyHandoffError.nothingPlaying }
        if state.isPlaying { try await api.pause(on: id) }
    }

    static func snapshot(api: SpotifyAPI, now: @Sendable () -> Date) async throws -> SpotifyPlaybackSnapshot {
        let fetchedAt = now()
        async let state = api.playerState()
        async let queue = api.queue()
        guard let state = try await state else { throw SpotifyHandoffError.nothingPlaying }
        guard state.device.type == "Computer" else { throw SpotifyHandoffError.notActiveOnThisMac(activeDevice: state.device.name) }
        guard let snapshot = SpotifyPlaybackSnapshot.from(state: state, queued: (try? await queue) ?? [], fetchedAt: fetchedAt) else {
            throw SpotifyHandoffError.nothingPlaying
        }
        try snapshot.validateForHandoff()
        return snapshot
    }
}
