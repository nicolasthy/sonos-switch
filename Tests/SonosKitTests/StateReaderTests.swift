import Foundation
import Testing
@testable import SonosKit

@Suite struct StateReaderTests {
    private func reader(returning body: String) -> StateReader {
        StateReader(soap: SOAPClient { _ in (Data(body.utf8), 200) })
    }

    @Test func parsesRealGetVolume() async throws {
        #expect(try await reader(returning: Fixtures.getVolumeResponse).volume(host: "h") == 29)
    }

    @Test func parsesRealGetMute() async throws {
        #expect(try await reader(returning: Fixtures.getMuteResponse).muted(host: "h") == false)
    }

    @Test func parsesRealGetGroupVolume() async throws {
        #expect(try await reader(returning: Fixtures.getGroupVolumeResponse).groupVolume(coordinatorHost: "h") == 13)
    }

    @Test func parsesRealGetGroupMute() async throws {
        #expect(try await reader(returning: Fixtures.getGroupMuteResponse).groupMuted(coordinatorHost: "h") == false)
    }

    @Test func parsesRealGetTransportInfo() async throws {
        #expect(try await reader(returning: Fixtures.getTransportInfoStopped).transport(host: "h") == .stopped)
    }

    @Test(arguments: [
        ("PLAYING", PlaybackState.playing),
        ("PAUSED_PLAYBACK", .paused),
        ("STOPPED", .stopped),
        ("TRANSITIONING", .transitioning),
        ("PAUSED_RECORDING", .other("PAUSED_RECORDING")),
    ])
    func mapsTransportStates(raw: String, expected: PlaybackState) {
        #expect(PlaybackState(soapValue: raw) == expected)
    }

    @Test func missingFieldIsMalformed() async {
        let body = Fixtures.soapResponse(action: "GetVolume", service: SonosService.renderingControl.urn, body: "")
        await #expect(throws: SOAPError.malformedResponse) {
            try await reader(returning: body).volume(host: "h")
        }
    }

    @Test func nonBooleanMuteIsMalformed() async {
        let body = Fixtures.soapResponse(action: "GetMute", service: SonosService.renderingControl.urn, body: "<CurrentMute>x</CurrentMute>")
        await #expect(throws: SOAPError.malformedResponse) {
            try await reader(returning: body).muted(host: "h")
        }
    }
}
