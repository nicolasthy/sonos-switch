public enum StateRead: Sendable, Hashable {
    case volume
    case mute
    case transport
    case groupVolume
    case groupMute
}

public struct StateFailure: Sendable {
    public let member: ZoneMember
    public let read: StateRead
    public let message: String
}

public struct RefreshResult: Sendable {
    public let state: SonosState
    public let failures: [StateFailure]
}

public actor StateStore {
    private let reader: StateReader
    private let topology: TopologyClient
    private let topologyHost: String

    private var volumes: [String: Int] = [:]
    private var mutes: [String: Bool] = [:]
    private var transports: [String: PlaybackState] = [:]
    private var groupVolumes: [String: Int] = [:]
    private var groupMutes: [String: Bool] = [:]

    public init(soap: SOAPClient = SOAPClient(), topologyHost: String) {
        self.reader = StateReader(soap: soap)
        self.topology = TopologyClient(soap: soap)
        self.topologyHost = topologyHost
    }

    public func refresh() async throws -> RefreshResult {
        let groups = try await topology.zoneGroups(host: topologyHost)
        let outcomes = await readAll(groups)
        try Task.checkCancellation()

        var failures: [StateFailure] = []
        for outcome in outcomes {
            switch outcome {
            case .volume(let uuid, let value): volumes[uuid] = value
            case .mute(let uuid, let value): mutes[uuid] = value
            case .transport(let uuid, let value): transports[uuid] = value
            case .groupVolume(let uuid, let value): groupVolumes[uuid] = value
            case .groupMute(let uuid, let value): groupMutes[uuid] = value
            case .failed(let failure): failures.append(failure)
            }
        }

        var rooms: [String: RoomState] = [:]
        for member in groups.flatMap(\.members) {
            if let volume = volumes[member.uuid], let muted = mutes[member.uuid], let transport = transports[member.uuid] {
                rooms[member.uuid] = RoomState(uuid: member.uuid, volume: volume, muted: muted, transport: transport)
            }
        }
        var audio: [String: GroupAudio] = [:]
        for group in groups {
            let uuid = group.coordinatorUUID
            if let volume = groupVolumes[uuid], let muted = groupMutes[uuid] {
                audio[uuid] = GroupAudio(coordinatorUUID: uuid, volume: volume, muted: muted)
            }
        }
        return RefreshResult(state: SonosState(groups: groups, rooms: rooms, groupAudio: audio), failures: failures)
    }

    public nonisolated func watch<C: Clock & Sendable>(interval: Duration, clock: C) -> AsyncStream<[StateChange]> where C.Duration == Duration {
        let poller = Poller(store: self, interval: interval, clock: clock)
        return AsyncStream { await poller.next() }
    }

    private func readAll(_ groups: [ZoneGroup]) async -> [Outcome] {
        let reader = reader
        return await withTaskGroup(of: Outcome.self) { tasks in
            for group in groups {
                for member in group.members {
                    tasks.addTask { await Self.attempt(member, .volume) { .volume(member.uuid, try await reader.volume(host: member.host)) } }
                    tasks.addTask { await Self.attempt(member, .mute) { .mute(member.uuid, try await reader.muted(host: member.host)) } }
                    tasks.addTask { await Self.attempt(member, .transport) { .transport(member.uuid, try await reader.transport(host: member.host)) } }
                }
                if let coordinator = group.coordinator {
                    tasks.addTask { await Self.attempt(coordinator, .groupVolume) { .groupVolume(coordinator.uuid, try await reader.groupVolume(coordinatorHost: coordinator.host)) } }
                    tasks.addTask { await Self.attempt(coordinator, .groupMute) { .groupMute(coordinator.uuid, try await reader.groupMuted(coordinatorHost: coordinator.host)) } }
                }
            }
            return await tasks.reduce(into: []) { $0.append($1) }
        }
    }

    private static func attempt(_ member: ZoneMember, _ read: StateRead, _ body: () async throws -> Outcome) async -> Outcome {
        do {
            return try await body()
        } catch {
            return .failed(StateFailure(member: member, read: read, message: "\(error)"))
        }
    }

    private enum Outcome: Sendable {
        case volume(String, Int)
        case mute(String, Bool)
        case transport(String, PlaybackState)
        case groupVolume(String, Int)
        case groupMute(String, Bool)
        case failed(StateFailure)
    }
}

private actor Poller<C: Clock & Sendable> where C.Duration == Duration {
    private let store: StateStore
    private let interval: Duration
    private let clock: C
    private var previous = SonosState.empty
    private var nextTick: C.Instant?

    init(store: StateStore, interval: Duration, clock: C) {
        self.store = store
        self.interval = interval
        self.clock = clock
    }

    func next() async -> [StateChange]? {
        while !Task.isCancelled {
            if let nextTick {
                do { try await clock.sleep(until: nextTick, tolerance: nil) } catch { return nil }
            }
            nextTick = clock.now.advanced(by: interval)
            guard let result = try? await store.refresh() else { continue }
            let changes = StateDiff.changes(from: previous, to: result.state)
            previous = result.state
            if !changes.isEmpty { return changes }
        }
        return nil
    }
}
