public enum StateChange: Sendable, Equatable {
    case groupsChanged([ZoneGroup])
    case roomAppeared(ZoneMember, RoomState)
    case roomDisappeared(ZoneMember)
    case roomVolume(ZoneMember, from: Int, to: Int)
    case roomMute(ZoneMember, muted: Bool)
    case transport(ZoneMember, from: PlaybackState, to: PlaybackState)
    case groupVolume(coordinator: ZoneMember, from: Int, to: Int)
    case groupMute(coordinator: ZoneMember, muted: Bool)
}

public enum StateDiff {
    public static func changes(from old: SonosState, to new: SonosState) -> [StateChange] {
        var result: [StateChange] = []

        if shapes(old) != shapes(new) {
            result.append(.groupsChanged(new.groups))
        }

        let oldRooms = Set(old.rooms.keys)
        let newRooms = Set(new.rooms.keys)

        for member in ordered(newRooms.subtracting(oldRooms), in: new) {
            if let room = new.rooms[member.uuid] { result.append(.roomAppeared(member, room)) }
        }
        for member in ordered(oldRooms.subtracting(newRooms), in: old) {
            result.append(.roomDisappeared(member))
        }
        for member in ordered(oldRooms.intersection(newRooms), in: new) {
            guard let before = old.rooms[member.uuid], let after = new.rooms[member.uuid] else { continue }
            if before.volume != after.volume {
                result.append(.roomVolume(member, from: before.volume, to: after.volume))
            }
            if before.muted != after.muted {
                result.append(.roomMute(member, muted: after.muted))
            }
            if before.transport != after.transport {
                result.append(.transport(member, from: before.transport, to: after.transport))
            }
        }

        let commonAudio = Set(old.groupAudio.keys).intersection(new.groupAudio.keys)
        for coordinator in ordered(commonAudio, in: new) {
            guard let before = old.groupAudio[coordinator.uuid], let after = new.groupAudio[coordinator.uuid] else { continue }
            if before.volume != after.volume {
                result.append(.groupVolume(coordinator: coordinator, from: before.volume, to: after.volume))
            }
            if before.muted != after.muted {
                result.append(.groupMute(coordinator: coordinator, muted: after.muted))
            }
        }

        return result
    }

    private struct GroupShape: Hashable {
        let coordinatorUUID: String
        let members: Set<ZoneMember>
    }

    private static func shapes(_ state: SonosState) -> Set<GroupShape> {
        Set(state.groups.map { GroupShape(coordinatorUUID: $0.coordinatorUUID, members: Set($0.members)) })
    }

    private static func ordered(_ uuids: Set<String>, in state: SonosState) -> [ZoneMember] {
        uuids
            .compactMap { state.member(uuid: $0) }
            .sorted { ($0.roomName, $0.uuid) < ($1.roomName, $1.uuid) }
    }
}
