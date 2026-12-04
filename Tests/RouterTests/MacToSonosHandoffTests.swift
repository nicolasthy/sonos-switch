import Foundation
import Synchronization
import Testing
@testable import Router
import SpotifyKit

private final class FakeConnect: ConnectRoute {
    private let configured: Bool
    private let result: Result<ConnectTransferOutcome, any Error>
    private let log: Log

    init(configured: Bool, result: Result<ConnectTransferOutcome, any Error>, log: Log) {
        self.configured = configured
        self.result = result
        self.log = log
    }

    func hasToken() async -> Bool { configured }

    func transfer() async throws -> ConnectTransferOutcome {
        log.append("connect")
        return try result.get()
    }
}

private final class Log: Sendable {
    private let events = Mutex<[String]>([])
    var all: [String] { events.withLock { $0 } }
    func append(_ event: String) { events.withLock { $0.append(event) } }
}

private struct QueueBoom: Error {}

private func handoff(
    configured: Bool = true,
    _ result: Result<ConnectTransferOutcome, any Error> = .success(.success(ackID: "1")),
    queueFails: Bool = false,
    log: Log
) -> MacToSonosHandoff<String> {
    MacToSonosHandoff(connect: FakeConnect(configured: configured, result: result, log: log)) {
        log.append("queue")
        if queueFails { throw QueueBoom() }
        return "queued"
    }
}

@Suite struct MacToSonosHandoffTests {
    @Test func tokenConfiguredTriesConnectFirstAndSkipsQueueOnSuccess() async throws {
        let log = Log()
        let result = try await handoff(log: log).run(route: .auto)
        #expect(log.all == ["connect"])
        #expect(result.strategy == .privateConnect)
        #expect(result.queueResult == nil)
        #expect(result.attempts.map(\.strategy) == [.privateConnect])
        #expect(result.attempts[0].failure == nil)
    }

    @Test(arguments: [
        ConnectTransferOutcome.unauthorized, .notFound, .forbidden, .serverError(status: 502),
        .networkError("down"), .rateLimited(retryAfter: 2), .rejected(status: 400), .notEffective(reason: "never active"),
    ])
    func everyFailureFallsBackToQueueExactlyOnce(outcome: ConnectTransferOutcome) async throws {
        let log = Log()
        let reasons = Mutex<[String]>([])
        let result = try await handoff(.success(outcome), log: log).run(route: .auto) { reason in
            reasons.withLock { $0.append(reason) }
        }
        #expect(log.all == ["connect", "queue"])
        #expect(result.strategy == .sonosQueue)
        #expect(result.queueResult == "queued")
        #expect(result.attempts.map(\.strategy) == [.privateConnect, .sonosQueue])
        #expect(result.attempts[0].failure == outcome.failureMessage)
        #expect(reasons.withLock { $0 } == [outcome.failureMessage ?? ""])
    }

    @Test func thrownConnectErrorFallsBackInAutoWithRedactedReason() async throws {
        struct Leaky: Error, CustomStringConvertible { var description: String { "x Bearer \(fakeToken) y" } }
        let log = Log()
        let result = try await handoff(.failure(Leaky()), log: log).run(route: .auto)
        #expect(log.all == ["connect", "queue"])
        let reason = try #require(result.attempts[0].failure)
        #expect(!reason.contains(fakeToken))
        #expect(reason.contains("Bearer <redacted>"))
    }

    @Test func noTokenNeverContactsPrivateEndpoint() async throws {
        let log = Log()
        let flow = handoff(configured: false, log: log)
        #expect(await flow.strategyToTry(for: .auto) == .sonosQueue)
        let result = try await flow.run(route: .auto)
        #expect(log.all == ["queue"])
        #expect(result.strategy == .sonosQueue)
        #expect(result.attempts.map(\.strategy) == [.sonosQueue])
    }

    @Test func viaQueueNeverContactsPrivateEndpointEvenWithToken() async throws {
        let log = Log()
        let flow = handoff(log: log)
        #expect(await flow.strategyToTry(for: .queue) == .sonosQueue)
        _ = try await flow.run(route: .queue)
        #expect(log.all == ["queue"])
    }

    @Test func viaConnectNeverFallsBack() async {
        let log = Log()
        await #expect(throws: ConnectHandoffFailure.self) {
            try await handoff(.success(.unauthorized), log: log).run(route: .connect)
        }
        #expect(log.all == ["connect"])
    }

    @Test func viaConnectNotEffectiveThrowsItsMessageAndNeverQueues() async {
        let log = Log()
        let outcome = ConnectTransferOutcome.notEffective(reason: "never active")
        await #expect(throws: ConnectHandoffFailure(reason: outcome.failureMessage ?? "")) {
            try await handoff(.success(outcome), log: log).run(route: .connect)
        }
        #expect(log.all == ["connect"])
    }

    @Test func viaConnectWithoutTokenSurfacesNotConfiguredAndSendsNothing() async {
        let log = Log()
        let flow = MacToSonosHandoff<String>(connect: NoTokenRoute()) { log.append("queue"); return "queued" }
        await #expect(throws: WebTokenProviderError.notConfigured) { try await flow.run(route: .connect) }
        #expect(log.all.isEmpty)
    }

    @Test func queueFailureAfterConnectFailurePropagatesWithoutRetry() async {
        let log = Log()
        await #expect(throws: QueueBoom.self) {
            try await handoff(.success(.notFound), queueFails: true, log: log).run(route: .auto)
        }
        #expect(log.all == ["connect", "queue"])
    }

    @Test func dryStrategyMatchesRoute() async {
        let log = Log()
        let flow = handoff(log: log)
        #expect(await flow.strategyToTry(for: .auto) == .privateConnect)
        #expect(await flow.strategyToTry(for: .connect) == .privateConnect)
        #expect(log.all.isEmpty)
    }
}

private struct NoTokenRoute: ConnectRoute {
    func hasToken() async -> Bool { false }
    func transfer() async throws -> ConnectTransferOutcome {
        throw WebTokenProviderError.notConfigured
    }
}

private let fakeToken = String(repeating: "fakeRouterToken_", count: 8)
