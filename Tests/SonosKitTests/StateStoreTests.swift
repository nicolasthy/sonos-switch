import Foundation
import Synchronization
import Testing
@testable import SonosKit

private let sejourHost = "192.168.1.19"
private let bureauHost = "192.168.1.16"

private func speakers(delay: Duration = .zero) -> FakeSpeakers {
    FakeSpeakers(rooms: [sejourHost: .init(volume: 29), bureauHost: .init(volume: 13)], delay: delay)
}

private final class Batches: Sendable {
    private let storage = Mutex<[[StateChange]]>([])
    var all: [[StateChange]] { storage.withLock { $0 } }
    func append(_ batch: [StateChange]) { storage.withLock { $0.append(batch) } }
}

private func waitUntil(_ condition: @Sendable () -> Bool) async {
    while !condition() { await Task.yield() }
}

@Suite struct StateStoreTests {
    @Test func refreshReadsEveryRoomAndGroup() async throws {
        let fake = speakers()
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        let result = try await store.refresh()

        #expect(result.failures.isEmpty)
        #expect(result.state.rooms["RINCON_38420BF7C4CC01400"] == RoomState(uuid: "RINCON_38420BF7C4CC01400", volume: 29, muted: false, transport: .stopped))
        #expect(result.state.rooms["RINCON_000E58FDC66601400"]?.volume == 13)
        #expect(result.state.groupAudio["RINCON_000E58FDC66601400"] == GroupAudio(coordinatorUUID: "RINCON_000E58FDC66601400", volume: 13, muted: false))
        #expect(fake.requests.count == 11)
        #expect(fake.requests.first == "\(sejourHost) GetZoneGroupState")
    }

    @Test func refreshFansOutConcurrently() async throws {
        let fake = speakers(delay: .milliseconds(30))
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        _ = try await store.refresh()
        #expect(fake.maxInFlight == 10)
    }

    @Test func failingRoomKeepsLastKnownValueAndReportsError() async throws {
        let fake = speakers()
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        _ = try await store.refresh()

        fake.update(host: bureauHost) { $0.volume = 40; $0.failing = true }
        fake.update(host: sejourHost) { $0.volume = 30 }
        let result = try await store.refresh()

        #expect(result.state.rooms["RINCON_000E58FDC66601400"]?.volume == 13)
        #expect(result.state.rooms["RINCON_38420BF7C4CC01400"]?.volume == 30)
        #expect(Set(result.failures.map(\.read)) == [.volume, .mute, .transport, .groupVolume, .groupMute])
        #expect(result.failures.allSatisfy { $0.member.roomName == "Bureau" })
    }

    @Test func roomFailingOnFirstRefreshIsOmitted() async throws {
        let fake = speakers()
        fake.update(host: bureauHost) { $0.failing = true }
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        let result = try await store.refresh()

        #expect(result.state.rooms.keys.sorted() == ["RINCON_38420BF7C4CC01400"])
        #expect(result.state.groups.count == 2)
        #expect(result.failures.count == 5)
    }

    @Test func topologyFailureThrows() async {
        let store = StateStore(soap: SOAPClient { _ in (Data(), 500) }, topologyHost: sejourHost)
        await #expect(throws: SOAPError.httpStatus(500)) { try await store.refresh() }
    }

    @Test func watchEmitsInitialStateThenOnlyDiffs() async throws {
        let fake = speakers()
        let clock = PollClock()
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        let batches = Batches()
        let consumer = Task {
            for await batch in store.watch(interval: .seconds(1.5), clock: clock) { batches.append(batch) }
        }

        await waitUntil { batches.all.count == 1 }
        let initial = try #require(batches.all.first)
        #expect(initial.count == 3)
        #expect(initial.contains { if case .roomAppeared = $0 { true } else { false } })

        await clock.waitForSleeper()
        clock.advance(by: .seconds(1.5))
        await clock.waitForSleeper()
        #expect(batches.all.count == 1)

        fake.update(host: bureauHost) { $0.volume = 14 }
        clock.advance(by: .seconds(1.5))
        await waitUntil { batches.all.count == 2 }
        let bureau = ZoneMember(uuid: "RINCON_000E58FDC66601400", roomName: "Bureau", host: bureauHost)
        #expect(batches.all[1] == [.roomVolume(bureau, from: 13, to: 14)])

        consumer.cancel()
    }

    @Test func watchSeesRegrouping() async throws {
        let fake = speakers()
        let clock = PollClock()
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        let batches = Batches()
        let consumer = Task {
            for await batch in store.watch(interval: .seconds(1), clock: clock) { batches.append(batch) }
        }
        await waitUntil { batches.all.count == 1 }
        await clock.waitForSleeper()

        fake.setTopology(Fixtures.groupedZoneGroupStateOfRealRooms)
        clock.advance(by: .seconds(1))
        await waitUntil { batches.all.count == 2 }
        #expect(batches.all[1].count == 1)
        guard case .groupsChanged(let groups) = batches.all[1][0] else {
            Issue.record("expected groupsChanged")
            return
        }
        #expect(groups.count == 1)
        consumer.cancel()
    }

    @Test func noRequestsBeforeTheStreamIsConsumed() async {
        let fake = speakers()
        let clock = PollClock()
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        let stream = store.watch(interval: .seconds(1), clock: clock)

        clock.advance(by: .seconds(10))
        for _ in 0..<50 { await Task.yield() }
        #expect(fake.requests.isEmpty)
        #expect(clock.sleeperCount == 0)
        _ = stream
    }

    @Test func noRequestsAfterTheStreamTerminates() async {
        let fake = speakers()
        let clock = PollClock()
        let store = StateStore(soap: fake.makeClient(), topologyHost: sejourHost)
        let batches = Batches()
        let consumer = Task {
            for await batch in store.watch(interval: .seconds(1), clock: clock) { batches.append(batch) }
        }
        await waitUntil { batches.all.count == 1 }
        await clock.waitForSleeper()

        consumer.cancel()
        await consumer.value
        let before = fake.requests.count
        #expect(clock.sleeperCount == 0)

        clock.advance(by: .seconds(30))
        for _ in 0..<50 { await Task.yield() }
        #expect(fake.requests.count == before)
    }
}
