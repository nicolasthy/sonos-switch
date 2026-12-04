import Foundation
import Testing
@testable import SpotifyKit

private let t0 = Date(timeIntervalSince1970: 1_765_000_000)

private func snapshot(
    uri: String = "spotify:track:T1",
    type: String = "track",
    local: Bool = false,
    context: String? = nil,
    progressMs: Int = 61_234,
    playing: Bool = true,
    queue: [String] = []
) -> SpotifyPlaybackSnapshot {
    SpotifyPlaybackSnapshot(
        deviceName: "Mac", trackURI: uri, trackTitle: "T", itemType: type, isLocal: local, contextURI: context,
        progressMs: progressMs, snapshotAt: t0, isPlaying: playing, shuffle: false, queueTrackURIs: queue
    )
}

@Suite struct SpotifyPlaybackTests {
    @Test func positionAddsElapsedTimeWhilePlaying() {
        #expect(snapshot().positionMs(at: t0.addingTimeInterval(2.5)) == 63_734)
        #expect(snapshot().positionMs(at: t0.addingTimeInterval(2.5), latencyCompensationMs: 300) == 64_034)
    }

    @Test func positionFreezesWhenPaused() {
        #expect(snapshot(playing: false).positionMs(at: t0.addingTimeInterval(30)) == 61_234)
    }

    @Test func positionNeverGoesBackwardsOnClockSkew() {
        #expect(snapshot().positionMs(at: t0.addingTimeInterval(-3)) == 61_234)
    }

    @Test func relTimeFormatsAndTruncatesToSeconds() {
        #expect(SpotifyPlaybackSnapshot.relTime(0) == "0:00:00")
        #expect(SpotifyPlaybackSnapshot.relTime(61_999) == "0:01:01")
        #expect(SpotifyPlaybackSnapshot.relTime(3_600_000) == "1:00:00")
        #expect(SpotifyPlaybackSnapshot.relTime(5_025_000) == "1:23:45")
        #expect(SpotifyPlaybackSnapshot.relTime(-5) == "0:00:00")
    }

    @Test(arguments: [
        ("spotify:playlist:P1", SpotifyHandoffContext.playlist(id: "P1")),
        ("spotify:album:A1", .album(id: "A1")),
        ("spotify:artist:R1", .tracks),
        ("spotify:track:T9", .tracks),
        ("spotify:show:S1", .tracks),
        ("spotify:user:me:collection", .tracks),
        ("spotify:playlist:", .tracks),
    ])
    func contextKindSelection(uri: String, expected: SpotifyHandoffContext) {
        #expect(snapshot(context: uri).handoffContext == expected)
    }

    @Test func missingContextFallsBackToTracks() {
        #expect(snapshot(context: nil).handoffContext == .tracks)
    }

    @Test func episodesAndNonTracksAreUnsupported() {
        #expect(throws: SpotifyHandoffError.unsupportedItem(type: "episode")) {
            try snapshot(uri: "spotify:episode:E1", type: "episode").validateForHandoff()
        }
    }

    @Test func localFilesAreUnsupported() {
        #expect(throws: SpotifyHandoffError.localTrack) {
            try snapshot(uri: "spotify:local:a:b:c:100", local: true).validateForHandoff()
        }
        #expect(throws: SpotifyHandoffError.localTrack) {
            try snapshot(uri: "spotify:local:a:b:c:100").validateForHandoff()
        }
    }

    @Test func upcomingTracksKeepOrderSkipNonTracksAndCapAtTwenty() {
        let queue = (1...30).map { "spotify:track:T\($0)" } + ["spotify:episode:E"]
        let ids = snapshot(queue: ["spotify:episode:E0"] + queue).upcomingTrackIDs
        #expect(ids.count == SpotifyHandoffContext.maxUpcomingTracks)
        #expect(ids.first == "T1")
        #expect(ids.last == "T20")
    }

    @Test func uriParsing() {
        #expect(SpotifyURI("spotify:track:ABC") == SpotifyURI(kind: .track, id: "ABC"))
        #expect(SpotifyURI("spotify:local:a:b") == nil)
        #expect(SpotifyURI("https://open.spotify.com/track/x") == nil)
        #expect(SpotifyURI("spotify:track:") == nil)
    }

    @Test func snapshotUsesPlayerTimestampWhenClockIsClose() throws {
        let state = try #require(try PlayerState.parse(Data(APIFixtures.playerPlayingTrack.utf8)))
        let stamp = Date(timeIntervalSince1970: 1_765_000_000)
        #expect(state.timestamp == stamp)
        let close = SpotifyPlaybackSnapshot.from(state: state, queued: [], fetchedAt: stamp.addingTimeInterval(1))
        #expect(close?.snapshotAt == stamp)
        let skewed = SpotifyPlaybackSnapshot.from(state: state, queued: [], fetchedAt: stamp.addingTimeInterval(60))
        #expect(skewed?.snapshotAt == stamp.addingTimeInterval(60))
    }

    @Test func snapshotNeedsAnItem() throws {
        let state = try #require(try PlayerState.parse(Data(APIFixtures.playerNullItem.utf8)))
        #expect(SpotifyPlaybackSnapshot.from(state: state, queued: [], fetchedAt: t0) == nil)
    }
}
