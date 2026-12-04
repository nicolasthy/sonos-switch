import Foundation
import SonosKit
import SpotifyKit

enum SpotifyDevicesOutput {
    static func devices(api: SpotifyAPI) async throws {
        let clock = ContinuousClock()
        async let discovered = discoverRooms()
        let start = clock.now
        let devices = try await api.devices()
        let requestDuration = clock.now - start
        let rooms = await discovered
        let map = DeviceMapper.map(devices: devices, rooms: rooms)

        let rows = map.mappings.map { mapping in
            let device = mapping.device
            return [
                device.name,
                device.type,
                device.isActive ? "active" : "-",
                device.volumePercent.map { "\($0)%" } ?? "-",
                label(mapping),
            ]
        }
        printTable(header: ["DEVICE", "TYPE", "ACTIVE", "VOLUME", "MAPPING"], rows: rows)
        if devices.isEmpty { print("no Spotify devices") }
        if !map.missingRooms.isEmpty {
            print("\nSonos rooms with NO Spotify device:")
            for room in map.missingRooms { print("  \(room.roomName)  \(room.uuid)") }
            print("transfer to these needs the x-sonos-spotify fallback, or the speaker must be woken from the Spotify/Sonos app first")
        }
        print("\n\(devices.count) devices, \(rooms.count) Sonos rooms, GET /me/player/devices in \(requestDuration.formatted)")
    }

    static func player(api: SpotifyAPI) async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let state = try await api.playerState()
        let elapsed = clock.now - start
        guard let state else {
            print("no active player (204)")
            print("GET /me/player in \(elapsed.formatted)")
            return
        }
        print("device: \(state.device.name) (\(state.device.type)\(state.device.isActive ? ", active" : ""))")
        print("playing: \(state.isPlaying ? "yes" : "no")")
        if let item = state.item {
            print("item: \(item.type) \(item.name) \(item.artists.isEmpty ? "" : "- " + item.artists.joined(separator: ", ")) [\(item.uri)]")
            print("position: \(seconds(state.progressMs)) / \(seconds(item.durationMs))")
        } else {
            print("item: none")
            print("position: \(seconds(state.progressMs))")
        }
        print("context: \(state.contextURI ?? "none")")
        print("shuffle: \(state.shuffle ? "on" : "off"), repeat: \(state.repeatState)")
        print("GET /me/player in \(elapsed.formatted)")
    }

    private static func discoverRooms() async -> [SonosRoom] {
        var rooms: [SonosRoom] = []
        for await speaker in SonosDiscovery().speakers() {
            rooms.append(SonosRoom(roomName: speaker.roomName, uuid: speaker.uuid))
        }
        return rooms
    }

    private static func label(_ mapping: DeviceMapping) -> String {
        switch mapping {
        case .sonosRoom(_, let uuid): "room \(uuid)"
        case .thisMac: "this Mac"
        case .ambiguous(_, let rooms): "ambiguous: \(rooms.map(\.roomName).joined(separator: ", "))"
        case .unmatched: "unmatched"
        }
    }

    private static func seconds(_ milliseconds: Int?) -> String {
        guard let milliseconds else { return "?" }
        return String(format: "%.1fs", Double(milliseconds) / 1000)
    }

    private static func printTable(header: [String], rows: [[String]]) {
        let all = [header] + rows
        let widths = header.indices.map { column in all.map { $0[column].count }.max() ?? 0 }
        for row in all {
            let cells = row.indices.map { row[$0].padding(toLength: widths[$0], withPad: " ", startingAt: 0) }
            print(cells.joined(separator: "  "))
        }
    }
}
