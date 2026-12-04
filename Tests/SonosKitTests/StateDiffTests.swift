import Testing
@testable import SonosKit

@Suite struct StateDiffTests {
    private let sejour = ZoneMember(uuid: "S", roomName: "Séjour", host: "10.0.0.1")
    private let bureau = ZoneMember(uuid: "B", roomName: "Bureau", host: "10.0.0.2")

    private func standalone() -> [ZoneGroup] {
        [
            ZoneGroup(id: "S:1", coordinatorUUID: "S", members: [sejour]),
            ZoneGroup(id: "B:1", coordinatorUUID: "B", members: [bureau]),
        ]
    }

    private func state(
        groups: [ZoneGroup]? = nil,
        sejour s: RoomState? = RoomState(uuid: "S", volume: 29, muted: false, transport: .stopped),
        bureau b: RoomState? = RoomState(uuid: "B", volume: 13, muted: false, transport: .stopped),
        audio: [String: GroupAudio] = [
            "S": GroupAudio(coordinatorUUID: "S", volume: 29, muted: false),
            "B": GroupAudio(coordinatorUUID: "B", volume: 13, muted: false),
        ]
    ) -> SonosState {
        var rooms: [String: RoomState] = [:]
        rooms["S"] = s
        rooms["B"] = b
        return SonosState(groups: groups ?? standalone(), rooms: rooms, groupAudio: audio)
    }

    @Test func identicalStatesProduceNoChanges() {
        #expect(StateDiff.changes(from: state(), to: state()).isEmpty)
    }

    @Test func groupOrderAloneIsNotAChange() {
        let reordered = state(groups: standalone().reversed())
        #expect(StateDiff.changes(from: state(), to: reordered).isEmpty)
    }

    @Test func groupingProducesGroupsChanged() {
        let grouped = [ZoneGroup(id: "S:2", coordinatorUUID: "S", members: [sejour, bureau])]
        let new = state(groups: grouped)
        #expect(StateDiff.changes(from: state(), to: new) == [.groupsChanged(grouped)])
    }

    @Test func coordinatorChangeProducesGroupsChanged() {
        let a = [ZoneGroup(id: "S:2", coordinatorUUID: "S", members: [sejour, bureau])]
        let b = [ZoneGroup(id: "S:3", coordinatorUUID: "B", members: [sejour, bureau])]
        #expect(StateDiff.changes(from: state(groups: a), to: state(groups: b)) == [.groupsChanged(b)])
    }

    @Test func roomVolume() {
        let new = state(bureau: RoomState(uuid: "B", volume: 14, muted: false, transport: .stopped))
        #expect(StateDiff.changes(from: state(), to: new) == [.roomVolume(bureau, from: 13, to: 14)])
    }

    @Test func roomMute() {
        let new = state(sejour: RoomState(uuid: "S", volume: 29, muted: true, transport: .stopped))
        #expect(StateDiff.changes(from: state(), to: new) == [.roomMute(sejour, muted: true)])
    }

    @Test func transport() {
        let new = state(sejour: RoomState(uuid: "S", volume: 29, muted: false, transport: .playing))
        #expect(StateDiff.changes(from: state(), to: new) == [.transport(sejour, from: .stopped, to: .playing)])
    }

    @Test func groupVolume() {
        var audio = state().groupAudio
        audio["S"] = GroupAudio(coordinatorUUID: "S", volume: 30, muted: false)
        #expect(StateDiff.changes(from: state(), to: state(audio: audio)) == [.groupVolume(coordinator: sejour, from: 29, to: 30)])
    }

    @Test func groupMute() {
        var audio = state().groupAudio
        audio["B"] = GroupAudio(coordinatorUUID: "B", volume: 13, muted: true)
        #expect(StateDiff.changes(from: state(), to: state(audio: audio)) == [.groupMute(coordinator: bureau, muted: true)])
    }

    @Test func roomAppears() {
        let old = state(groups: [standalone()[0]], bureau: nil, audio: ["S": GroupAudio(coordinatorUUID: "S", volume: 29, muted: false)])
        let new = state()
        let appeared = RoomState(uuid: "B", volume: 13, muted: false, transport: .stopped)
        #expect(StateDiff.changes(from: old, to: new) == [.groupsChanged(new.groups), .roomAppeared(bureau, appeared)])
    }

    @Test func roomDisappears() {
        let old = state()
        let new = state(groups: [standalone()[0]], bureau: nil, audio: ["S": GroupAudio(coordinatorUUID: "S", volume: 29, muted: false)])
        #expect(StateDiff.changes(from: old, to: new) == [.groupsChanged(new.groups), .roomDisappeared(bureau)])
    }

    @Test func initialStateFromEmptyIsAllAppearances() {
        let changes = StateDiff.changes(from: .empty, to: state())
        #expect(changes == [
            .groupsChanged(standalone()),
            .roomAppeared(bureau, RoomState(uuid: "B", volume: 13, muted: false, transport: .stopped)),
            .roomAppeared(sejour, RoomState(uuid: "S", volume: 29, muted: false, transport: .stopped)),
        ])
    }

    @Test func multipleFieldsOnOneRoomAreAllReported() {
        let new = state(bureau: RoomState(uuid: "B", volume: 20, muted: true, transport: .paused))
        #expect(StateDiff.changes(from: state(), to: new) == [
            .roomVolume(bureau, from: 13, to: 20),
            .roomMute(bureau, muted: true),
            .transport(bureau, from: .stopped, to: .paused),
        ])
    }
}
