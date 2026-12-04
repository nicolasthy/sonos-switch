import Synchronization

public struct RoomAudio: Sendable, Equatable {
    public let volume: Int
    public let muted: Bool

    public init(volume: Int, muted: Bool) {
        self.volume = volume
        self.muted = muted
    }
}

public enum VolumeGuardAction: Sendable, Equatable {
    case restoredVolume(from: Int, to: Int)
    case restoredMute
    case failed(String)
}

public struct VolumeGuard: Sendable {
    public static let defaultPollInterval = Duration.milliseconds(100)
    public static let defaultSettleWindow = Duration.seconds(3)

    private let controller: VolumeController
    private let member: ZoneMember
    private let pollInterval: Duration
    private let settleTicks: Int
    private let sleep: @Sendable (Duration) async -> Void

    public init(
        controller: VolumeController,
        member: ZoneMember,
        pollInterval: Duration = VolumeGuard.defaultPollInterval,
        settleWindow: Duration = VolumeGuard.defaultSettleWindow,
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.controller = controller
        self.member = member
        self.pollInterval = pollInterval
        self.settleTicks = max(1, Int(settleWindow / pollInterval))
        self.sleep = sleep
    }

    public func capture() async throws -> RoomAudio {
        RoomAudio(volume: try await controller.roomVolume(member).value, muted: try await controller.roomMuted(member))
    }

    public func protect<T: Sendable>(
        saved: RoomAudio,
        during operation: @Sendable () async throws -> T,
        settleAfter takesOver: @Sendable (T) -> Bool
    ) async throws -> (value: T, actions: [VolumeGuardAction]) {
        let phase = Mutex(Phase.running)
        let watcher = Task { await watch(saved, phase: phase) }
        let value: T
        do {
            value = try await operation()
        } catch {
            phase.withLock { $0 = .stopped }
            _ = await watcher.value
            throw error
        }
        phase.withLock { $0 = takesOver(value) ? .settling : .stopped }
        return (value, await watcher.value)
    }

    private enum Phase {
        case running, settling, stopped
    }

    private func watch(_ saved: RoomAudio, phase: borrowing Mutex<Phase>) async -> [VolumeGuardAction] {
        var actions: [VolumeGuardAction] = []
        var needsVolume = saved.volume != 0
        var needsUnmute = !saved.muted
        var ticksAfterFinish = 0
        while needsVolume || needsUnmute {
            do {
                let current = try await capture()
                if needsVolume, current.volume == 0 {
                    try await controller.setRoomVolume(member, Volume(clamping: saved.volume))
                    needsVolume = false
                    actions.append(.restoredVolume(from: 0, to: saved.volume))
                }
                if needsUnmute, current.muted {
                    try await controller.setRoomMuted(member, false)
                    needsUnmute = false
                    actions.append(.restoredMute)
                }
            } catch {
                let failure = VolumeGuardAction.failed("\(error)")
                if actions.last != failure { actions.append(failure) }
            }
            switch phase.withLock({ $0 }) {
            case .running:
                break
            case .settling:
                ticksAfterFinish += 1
                if ticksAfterFinish >= settleTicks { return actions }
            case .stopped:
                return actions
            }
            await sleep(pollInterval)
        }
        return actions
    }
}
