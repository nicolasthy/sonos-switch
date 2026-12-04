import Foundation

public enum ConnectVerificationResult: Sendable, Equatable {
    case effective(after: Duration)
    case notEffective
}

public struct ConnectVerification: Sendable {
    public static let defaultDeadline = Duration.seconds(4)
    public static let defaultInterval = Duration.milliseconds(250)

    public let target: String
    public let deadline: Duration
    public let clock: @Sendable () -> ContinuousClock.Instant
    private let readPlayer: @Sendable () async throws -> PlayerState?
    private let interval: Duration
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        target: String,
        readPlayer: @escaping @Sendable () async throws -> PlayerState?,
        deadline: Duration = ConnectVerification.defaultDeadline,
        interval: Duration = ConnectVerification.defaultInterval,
        clock: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.target = target
        self.readPlayer = readPlayer
        self.deadline = deadline
        self.interval = interval
        self.clock = clock
        self.sleep = sleep
    }

    public func run() async throws -> ConnectVerificationResult {
        let start = clock()
        while true {
            if try await targetIsActive() { return .effective(after: clock() - start) }
            if clock() - start >= deadline { return .notEffective }
            try await sleep(interval)
        }
    }

    private func targetIsActive() async throws -> Bool {
        do {
            guard let state = try await readPlayer() else { return false }
            return DeviceMapper.isSameName(state.device.name, as: target)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return false
        }
    }
}

public struct VerifiedConnectTransferResult: Sendable, Equatable {
    public let outcome: ConnectTransferOutcome
    public let verifiedAfter: Duration?
    public let verifyDuration: Duration?

    public var speakerTookOver: Bool { verifiedAfter != nil }
}

public struct VerifiedConnectTransfer: Sendable {
    private let transfer: @Sendable () async throws -> ConnectTransferOutcome
    private let verification: ConnectVerification

    public init(transfer: @escaping @Sendable () async throws -> ConnectTransferOutcome, verification: ConnectVerification) {
        self.transfer = transfer
        self.verification = verification
    }

    public func run() async throws -> VerifiedConnectTransferResult {
        let outcome = try await transfer()
        guard outcome.isSuccess else { return VerifiedConnectTransferResult(outcome: outcome, verifiedAfter: nil, verifyDuration: nil) }
        let began = verification.clock()
        let verdict = try await verification.run()
        let duration = verification.clock() - began
        switch verdict {
        case .effective(let after):
            return VerifiedConnectTransferResult(outcome: outcome, verifiedAfter: after, verifyDuration: duration)
        case .notEffective:
            let reason = "\(verification.target) was not the active device after \(verification.deadline)"
            return VerifiedConnectTransferResult(outcome: .notEffective(reason: reason), verifiedAfter: nil, verifyDuration: duration)
        }
    }
}
