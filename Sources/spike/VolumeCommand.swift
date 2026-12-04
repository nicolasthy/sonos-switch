import Foundation
import SonosKit

enum VolumeCommand {
    static func run(arguments: [String]) async {
        guard let host = await TopologyOutput.firstSpeakerHost() else {
            print("no speakers found")
            return
        }
        do {
            let groups = try await TopologyClient().zoneGroups(host: host)
            let members = groups.flatMap(\.members)
            let controller = VolumeController()

            switch arguments.count {
            case 0:
                try await printAll(groups, controller: controller)
            case 1 where arguments[0] != "group":
                try await showRoom(arguments[0], in: members, controller: controller)
            case 2 where arguments[0] == "group":
                try await showGroup(arguments[1], in: groups, controller: controller)
            case 2:
                try await setRoom(arguments[0], arguments[1], in: members, controller: controller)
            case 3 where arguments[0] == "group":
                try await setGroup(arguments[1], arguments[2], in: groups, controller: controller)
            default:
                print("usage: spike volume [<room> [<0-100>]] | spike volume group <room> [<0-100>]")
            }
        } catch VolumeError.notAnInteger(let text) {
            print("'\(text)' is not an integer, expected a whole number 0-100")
        } catch {
            print("volume failed: \(error)")
        }
    }

    private static func printAll(_ groups: [ZoneGroup], controller: VolumeController) async throws {
        for group in groups {
            for member in group.members {
                print("\(member.roomName): volume \(try await controller.roomVolume(member).value)")
            }
            if let coordinator = group.coordinator {
                print("group \(coordinator.roomName): volume \(try await controller.groupVolume(group).value)")
            }
        }
    }

    private static func showRoom(_ name: String, in members: [ZoneMember], controller: VolumeController) async throws {
        let member = try room(name, in: members)
        print("\(member.roomName): volume \(try await controller.roomVolume(member).value)")
    }

    private static func showGroup(_ name: String, in groups: [ZoneGroup], controller: VolumeController) async throws {
        let group = try group(containing: name, in: groups)
        print("group \(label(group)): volume \(try await controller.groupVolume(group).value)")
    }

    private static func setRoom(_ name: String, _ text: String, in members: [ZoneMember], controller: VolumeController) async throws {
        let member = try room(name, in: members)
        let volume = try parse(text)
        let elapsed = try await time { try await controller.setRoomVolume(member, volume) }
        let actual = try await controller.roomVolume(member)
        print("\(member.roomName): \(volume.value) -> \(actual.value) (set \(elapsed.formatted))")
    }

    private static func setGroup(_ name: String, _ text: String, in groups: [ZoneGroup], controller: VolumeController) async throws {
        let group = try group(containing: name, in: groups)
        let volume = try parse(text)
        let elapsed = try await time { try await controller.setGroupVolume(group, volume) }
        let actual = try await controller.groupVolume(group)
        print("group \(label(group)): \(volume.value) -> \(actual.value) (set \(elapsed.formatted))")
    }

    private static func parse(_ text: String) throws -> Volume {
        let (volume, requested) = try Volume.parse(text)
        if volume.value != requested {
            print("note: \(requested) is out of range, clamped to \(volume.value)")
        }
        return volume
    }

    private static func time(_ body: () async throws -> Void) async throws -> Duration {
        let clock = ContinuousClock()
        let start = clock.now
        try await body()
        return clock.now - start
    }

    private static func room(_ name: String, in members: [ZoneMember]) throws -> ZoneMember {
        guard let member = TopologyOutput.member(named: name, in: members) else { throw CommandError.unknownRoom(name) }
        return member
    }

    private static func group(containing name: String, in groups: [ZoneGroup]) throws -> ZoneGroup {
        let member = try room(name, in: groups.flatMap(\.members))
        guard let group = groups.first(where: { $0.members.contains(member) }) else { throw CommandError.unknownRoom(name) }
        return group
    }

    private static func label(_ group: ZoneGroup) -> String {
        group.coordinator?.roomName ?? group.id
    }

    private enum CommandError: Error {
        case unknownRoom(String)
    }
}
