import Foundation
import SpotifyKit

public enum HandoffStrategy: String, Sendable, Equatable {
    case privateConnect, sonosQueue
}

public enum HandoffRoute: String, Sendable, Equatable {
    case auto, connect, queue
}

public protocol ConnectRoute: Sendable {
    func hasToken() async -> Bool
    func transfer() async throws -> ConnectTransferOutcome
}

public struct HandoffAttempt: Sendable, Equatable {
    public let strategy: HandoffStrategy
    public let duration: Duration
    public let failure: String?
}

public struct MacToSonosResult<QueueResult: Sendable>: Sendable {
    public let strategy: HandoffStrategy
    public let attempts: [HandoffAttempt]
    public let queueResult: QueueResult?
    public let total: Duration
}

public struct ConnectHandoffFailure: Error, Sendable, Equatable, CustomStringConvertible {
    public let reason: String
    public var description: String { reason }
}

public struct MacToSonosHandoff<QueueResult: Sendable>: Sendable {
    private let connect: any ConnectRoute
    private let queue: @Sendable () async throws -> QueueResult

    public init(connect: any ConnectRoute, queue: @escaping @Sendable () async throws -> QueueResult) {
        self.connect = connect
        self.queue = queue
    }

    public func strategyToTry(for route: HandoffRoute) async -> HandoffStrategy {
        switch route {
        case .connect: .privateConnect
        case .queue: .sonosQueue
        case .auto: await connect.hasToken() ? .privateConnect : .sonosQueue
        }
    }

    public func run(route: HandoffRoute, onFallback: @Sendable (String) -> Void = { _ in }) async throws -> MacToSonosResult<QueueResult> {
        let clock = ContinuousClock()
        let start = clock.now
        var attempts: [HandoffAttempt] = []

        if await strategyToTry(for: route) == .privateConnect {
            let began = clock.now
            let failure = try await attemptConnect(rethrowing: route == .connect)
            attempts.append(HandoffAttempt(strategy: .privateConnect, duration: clock.now - began, failure: failure))
            guard let failure else {
                return MacToSonosResult(strategy: .privateConnect, attempts: attempts, queueResult: nil, total: clock.now - start)
            }
            if route == .connect { throw ConnectHandoffFailure(reason: failure) }
            onFallback(failure)
        }

        let began = clock.now
        let result = try await queue()
        attempts.append(HandoffAttempt(strategy: .sonosQueue, duration: clock.now - began, failure: nil))
        return MacToSonosResult(strategy: .sonosQueue, attempts: attempts, queueResult: result, total: clock.now - start)
    }

    private func attemptConnect(rethrowing explicit: Bool) async throws -> String? {
        do {
            return try await connect.transfer().failureMessage
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as WebTokenProviderError where explicit {
            throw error
        } catch {
            return ConnectTransfer.redact("\(error)")
        }
    }
}
