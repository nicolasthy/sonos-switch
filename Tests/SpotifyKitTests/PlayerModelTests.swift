import Foundation
import Testing
@testable import SpotifyKit

@Test func devicesFixtureDecodesMacOnly() throws {
    let devices = try SpotifyDevice.parseList(Data(APIFixtures.devicesMacOnly.utf8))
    #expect(devices == [
        SpotifyDevice(id: "5ab2a02f06ca58264b2f647d83604f560f741bb7", name: "HH5CYWVCKV", type: "Computer", isActive: false, isRestricted: false, volumePercent: 100),
    ])
}

@Test func devicesFixtureKeepsNullVolumeAndSkipsMalformedEntries() throws {
    let devices = try SpotifyDevice.parseList(Data(APIFixtures.devicesMacAndSonos.utf8))
    #expect(devices.map(\.name) == ["HH5CYWVCKV", "Séjour"])
    #expect(devices[0].isActive)
    #expect(devices[1].volumePercent == nil)
}

@Test func emptyDevicesList() throws {
    #expect(try SpotifyDevice.parseList(Data(APIFixtures.devicesEmpty.utf8)).isEmpty)
}

@Test func nonJSONDevicesThrowsMalformed() {
    #expect(throws: SpotifyError.malformedResponse) { try SpotifyDevice.parseList(Data("<html>".utf8)) }
}

@Test func playingTrackState() throws {
    let state = try #require(try PlayerState.parse(Data(APIFixtures.playerPlayingTrack.utf8)))
    #expect(state.isPlaying)
    #expect(state.progressMs == 61234)
    #expect(state.device.name == "HH5CYWVCKV")
    #expect(state.contextURI == "spotify:album:5Z9iiGl2FcIfa3BMiv6OIw")
    #expect(state.item == PlayerItem(
        type: "track",
        uri: "spotify:track:4cOdK2wGLETKBW3PvgPWqT",
        name: "Never Gonna Give You Up",
        artists: ["Rick Astley"],
        durationMs: 213573
    ))
    #expect(!state.shuffle)
    #expect(state.repeatState == "off")
}

@Test func pausedTrackWithoutContext() throws {
    let state = try #require(try PlayerState.parse(Data(APIFixtures.playerPausedTrackNoContext.utf8)))
    #expect(!state.isPlaying)
    #expect(state.contextURI == nil)
    #expect(state.item?.artists == ["Rick Astley", "Guest"])
    #expect(state.shuffle)
    #expect(state.repeatState == "context")
    #expect(state.device.type == "Speaker")
}

@Test func episodeItemHasNoArtists() throws {
    let state = try #require(try PlayerState.parse(Data(APIFixtures.playerEpisode.utf8)))
    #expect(state.item?.type == "episode")
    #expect(state.item?.artists == [])
    #expect(state.item?.uri == "spotify:episode:1OTDCxL6VULehSqD0pMy6P")
}

@Test func nullItemIsNilNotAnError() throws {
    let state = try #require(try PlayerState.parse(Data(APIFixtures.playerNullItem.utf8)))
    #expect(state.item == nil)
    #expect(state.progressMs == nil)
}

@Test func emptyBodyMeansNoActivePlayer() throws {
    #expect(try PlayerState.parse(Data()) == nil)
}

@Test func garbagePlayerBodyThrowsMalformed() {
    #expect(throws: SpotifyError.malformedResponse) { try PlayerState.parse(Data("{}".utf8)) }
}

@Test func restrictedSonosDeviceWithNullIDParses() throws {
    let state = try #require(try PlayerState.parse(Data(APIFixtures.playerRestrictedSonos.utf8)))
    #expect(state.device == PlayerDevice(id: nil, name: "Fake Room", type: "Speaker", isActive: true, isRestricted: true, volumePercent: 0))
    #expect(state.device.transferTarget == nil)
    #expect(!state.isPlaying)
    #expect(state.progressMs == 89783)
    #expect(state.contextURI == "spotify:playlist:FAKEPLAYLIST00000000")
    #expect(state.item?.name == "Fake Track")
    #expect(state.item?.artists == ["Fake Artist"])
    #expect(state.repeatState == "off")
}

@Test func playerDeviceWithIDIsATransferTarget() throws {
    let state = try #require(try PlayerState.parse(Data(APIFixtures.playerPlayingTrack.utf8)))
    #expect(state.device.transferTarget == SpotifyDevice(id: "5ab2a02f06ca58264b2f647d83604f560f741bb7", name: "HH5CYWVCKV", type: "Computer", isActive: true, isRestricted: false, volumePercent: 100))
}
