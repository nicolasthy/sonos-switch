import Foundation
import SonosKit
import SpotifyKit

enum SpotifyProbe {
    static func run(room: String, api: SpotifyAPI) async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard let speaker = await findSpeaker(room) else {
            print("room '\(room)' not found")
            return
        }
        let instance = "sonos" + speaker.uuid
        guard let endpoint = await ConnectEndpointResolver.resolve(instance: instance) else {
            print("no _spotify-connect._tcp record for \(instance) within 3 s")
            return
        }
        print("connect endpoint: \(endpoint.host):\(endpoint.port)\(endpoint.path)")

        let info = try await ConnectInfo.fetch(from: endpoint)
        print("getInfo: deviceID \(info.deviceID.prefix(6))… (\(info.deviceID.count) chars), remoteName \(info.remoteName ?? "?"), activeUser \(info.hasActiveUser ? "present" : "absent"), brand \(info.brandDisplayName ?? "?"), lib \(info.libraryVersion ?? "?")")

        let known = try await api.devices()
        let match = known.contains { $0.id == info.deviceID }
        print("deviceID in /me/player/devices: \(match ? "yes" : "no") (\(known.count) devices listed)")

        let before = (try? await api.playerState())?.device
        print("active before: \(describe(before))")

        let clock = ContinuousClock()
        let start = clock.now
        let result = try await api.transferOnce(to: info.deviceID, play: false)
        let elapsed = clock.now - start
        print("PUT /me/player play=false: HTTP \(result.status), reason \(result.reason ?? "none"), message \(result.message ?? "none"), \(elapsed.formatted)")
        print("outcome: \(result.outcome.verdict)")

        let after = (try? await api.playerState())?.device
        print("active after: \(describe(after))")
        print("active device changed: \(before?.name != after?.name ? "yes" : "no")")
    }

    private static func findSpeaker(_ room: String) async -> SonosSpeaker? {
        for await speaker in SonosDiscovery().speakers() where speaker.roomName.caseInsensitiveCompare(room) == .orderedSame {
            return speaker
        }
        return nil
    }

    private static func describe(_ device: PlayerDevice?) -> String {
        guard let device else { return "none" }
        return "\(device.name) (id \(device.id.map { "\($0.prefix(6))…" } ?? "null"), \(device.isRestricted ? "restricted" : "unrestricted"))"
    }
}
