import Foundation

public struct SonosRoom: Sendable, Hashable {
    public let roomName: String
    public let uuid: String

    public init(roomName: String, uuid: String) {
        self.roomName = roomName
        self.uuid = uuid
    }
}

public enum DeviceMapping: Sendable, Equatable {
    case sonosRoom(SpotifyDevice, uuid: String)
    case thisMac(SpotifyDevice)
    case ambiguous(SpotifyDevice, rooms: [SonosRoom])
    case unmatched(SpotifyDevice)

    public var device: SpotifyDevice {
        switch self {
        case .sonosRoom(let device, _), .thisMac(let device), .ambiguous(let device, _), .unmatched(let device):
            device
        }
    }
}

public struct DeviceMap: Sendable, Equatable {
    public let mappings: [DeviceMapping]
    public let missingRooms: [SonosRoom]
    public let restrictedActiveRooms: [SonosRoom]
}

public enum DeviceMapper {
    private static let sonosSuffixes = [" (sonos)", " - sonos", " – sonos", " — sonos"]

    public static func map(
        devices: [SpotifyDevice],
        rooms: [SonosRoom],
        macName: String? = Host.current().localizedName,
        activePlayerDevice: PlayerDevice? = nil
    ) -> DeviceMap {
        let roomKeys = rooms.map { (room: $0, key: normalize($0.roomName)) }
        let matches: [[SonosRoom]] = devices.map { device in
            guard device.type == "Speaker" else { return [] }
            return matchingRooms(named: device.name, in: roomKeys)
        }
        let claimants = Dictionary(grouping: matches.flatMap { $0 }, by: \.self).mapValues(\.count)
        let macIndex = macDeviceIndex(devices: devices, macName: macName)

        let mappings: [DeviceMapping] = devices.indices.map { index in
            let device = devices[index]
            let matched = matches[index]
            if let room = matched.first, matched.count == 1, claimants[room] == 1 {
                return .sonosRoom(device, uuid: room.uuid)
            }
            if !matched.isEmpty { return .ambiguous(device, rooms: matched) }
            return index == macIndex ? .thisMac(device) : .unmatched(device)
        }
        let missing = rooms.filter { claimants[$0] == nil }
        let restricted = activePlayerDevice
            .flatMap { $0.isActive && $0.isRestricted && $0.type == "Speaker" ? $0 : nil }
            .map { matchingRooms(named: $0.name, in: roomKeys).filter(missing.contains) } ?? []
        return DeviceMap(mappings: mappings, missingRooms: missing, restrictedActiveRooms: restricted)
    }

    public static func isSameName(_ deviceName: String, as roomName: String) -> Bool {
        let room = normalize(roomName)
        return normalize(deviceName) == room || strippingSonosSuffix(deviceName) == room
    }

    private static func matchingRooms(named deviceName: String, in roomKeys: [(room: SonosRoom, key: String)]) -> [SonosRoom] {
        let exact = roomKeys.filter { $0.key == normalize(deviceName) }
        if !exact.isEmpty { return exact.map(\.room) }
        let stripped = strippingSonosSuffix(deviceName)
        return roomKeys.filter { $0.key == stripped }.map(\.room)
    }

    private static func macDeviceIndex(devices: [SpotifyDevice], macName: String?) -> Int? {
        let computers = devices.indices.filter { devices[$0].type == "Computer" }
        let named = macName.map(normalize).map { key in computers.filter { normalize(devices[$0].name) == key } } ?? []
        if named.count == 1 { return named[0] }
        return named.isEmpty && computers.count == 1 ? computers[0] : nil
    }

    private static func strippingSonosSuffix(_ deviceName: String) -> String {
        let name = normalize(deviceName)
        guard let suffix = sonosSuffixes.first(where: name.hasSuffix) else { return name }
        return String(name.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
    }

    private static func normalize(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }
}
