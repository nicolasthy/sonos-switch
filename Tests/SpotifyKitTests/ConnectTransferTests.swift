import Foundation
import Synchronization
import Testing
@testable import SpotifyKit

private let token = try! ConnectToken(pasted: fakeTokenBody)
private let hosts = ["gue1-spclient.spotify.com:443", "gew1-spclient.spotify.com:443"]

private final class Wire: Sendable {
    private let seen = Mutex<[URLRequest]>([])
    private let resolves = Mutex(0)
    private let script: @Sendable (Int, URLRequest) throws -> APIResponse

    init(_ script: @escaping @Sendable (Int, URLRequest) throws -> APIResponse) { self.script = script }

    var requests: [URLRequest] { seen.withLock { $0 } }
    var resolveCount: Int { resolves.withLock { $0 } }

    var transport: APITransport {
        { [self] request in
            let index = seen.withLock { requests -> Int in
                requests.append(request)
                return requests.count - 1
            }
            return try script(index, request)
        }
    }

    var resolve: @Sendable () async throws -> [String] {
        { [self] in
            resolves.withLock { $0 += 1 }
            return hosts
        }
    }
}

private func response(_ status: Int, _ body: String = "", retryAfter: Int? = nil) -> APIResponse {
    APIResponse(data: Data(body.utf8), status: status, retryAfterSeconds: retryAfter)
}

private struct Offline: Error {}

@Suite struct ConnectTransferRequestTests {
    @Test(arguments: [RestorePaused.pause, .resume])
    func buildsRequest(restore: RestorePaused) throws {
        let request = try ConnectTransferRequest.make(host: "gue1-spclient.spotify.com:443", from: "macid", to: "speakerid", restore: restore, token: token)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://gue1-spclient.spotify.com:443/connect-state/v1/connect/transfer/from/macid/to/speakerid")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeTokenBody)")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(request.httpBody)
        #expect(String(decoding: body, as: UTF8.self) == #"{"transfer_options":{"restore_paused":"\#(restore.rawValue)"}}"#)
        #expect(try JSONSerialization.jsonObject(with: body) is [String: Any])
    }

    @Test func escapesDeviceIDsIntoOnePathSegment() throws {
        let request = try ConnectTransferRequest.make(host: "h", from: "a/b", to: "c d", restore: .pause, token: token)
        #expect(request.url?.absoluteString == "https://h/connect-state/v1/connect/transfer/from/a%2Fb/to/c%20d")
    }

    @Test func parsesResolverBody() {
        let body = #"{"spclient":["gew1-spclient.spotify.com:443","guc3-spclient.spotify.com:443"]}"#
        #expect(SpclientHosts.parse(Data(body.utf8)) == ["gew1-spclient.spotify.com:443", "guc3-spclient.spotify.com:443"])
        #expect(SpclientHosts.parse(Data("nope".utf8)).isEmpty)
    }
}

@Suite struct ConnectOutcomeClassifierTests {
    @Test(arguments: [
        (200, #"{"ack_id":"abc-1"}"#, ConnectTransferOutcome.success(ackID: "abc-1")),
        (200, #"{"ack_id":42}"#, .success(ackID: "42")),
        (200, "", .success(ackID: nil)),
        (200, "not json", .success(ackID: nil)),
        (400, #"{"error":"bad"}"#, .rejected(status: 400)),
        (401, "", .unauthorized),
        (401, #"{"error":{"status":401,"message":"The access token expired"}}"#, .unauthorized),
        (403, "", .forbidden),
        (404, "", .notFound),
        (404, #"{"error":"device not found"}"#, .notFound),
        (429, "", .rateLimited(retryAfter: nil)),
        (500, "", .serverError(status: 500)),
        (502, "x", .serverError(status: 502)),
        (503, "", .serverError(status: 503)),
    ])
    func classifies(status: Int, body: String, expected: ConnectTransferOutcome) {
        #expect(ConnectTransferOutcome.classify(status: status, body: Data(body.utf8)) == expected)
    }

    @Test func rateLimitCarriesRetryAfter() {
        #expect(ConnectTransferOutcome.classify(status: 429, body: Data(), retryAfter: 7) == .rateLimited(retryAfter: 7))
    }

    @Test func realUnauthorizedShape() {
        #expect(ConnectTransferOutcome.classify(status: 401, body: Data()) == .unauthorized)
    }

    @Test func onlySuccessIsSuccessAndEveryFailureHasAMessage() {
        let failures: [ConnectTransferOutcome] = [
            .unauthorized, .notFound, .forbidden, .rateLimited(retryAfter: 3), .serverError(status: 500), .rejected(status: 400), .networkError("down"),
        ]
        #expect(ConnectTransferOutcome.success(ackID: nil).failureMessage == nil)
        for failure in failures {
            #expect(!failure.isSuccess)
            #expect(failure.failureMessage?.isEmpty == false)
        }
        #expect(ConnectTransferOutcome.notFound.failureMessage?.contains("select it once in the Spotify app, or use --via queue") == true)
    }
}

@Suite struct ConnectTransferTests {
    @Test func sendsOneRequestToFirstHost() async throws {
        let wire = Wire { _, _ in response(200, #"{"ack_id":"1"}"#) }
        let transfer = ConnectTransfer(tokens: InMemoryWebTokenProvider(token), transport: wire.transport, resolveHosts: wire.resolve)
        #expect(try await transfer.transfer(from: "m", to: "s", restore: .resume) == .success(ackID: "1"))
        #expect(wire.requests.count == 1)
        #expect(wire.requests.first?.url?.host() == "gue1-spclient.spotify.com")
        #expect(String(decoding: wire.requests[0].httpBody ?? Data(), as: UTF8.self).contains(#""restore_paused":"resume""#))
    }

    @Test func failsOverOnNetworkErrorOnly() async throws {
        let wire = Wire { index, _ in
            if index == 0 { throw Offline() }
            return response(200, #"{"ack_id":"2"}"#)
        }
        let transfer = ConnectTransfer(tokens: InMemoryWebTokenProvider(token), transport: wire.transport, resolveHosts: wire.resolve)
        #expect(try await transfer.transfer(from: "m", to: "s", restore: .pause) == .success(ackID: "2"))
        #expect(wire.requests.compactMap { $0.url?.host() } == ["gue1-spclient.spotify.com", "gew1-spclient.spotify.com"])
    }

    @Test(arguments: [400, 401, 403, 404, 429, 500, 503])
    func neverFailsOverOnHTTPStatus(status: Int) async throws {
        let wire = Wire { _, _ in response(status) }
        let transfer = ConnectTransfer(tokens: InMemoryWebTokenProvider(token), transport: wire.transport, resolveHosts: wire.resolve)
        let outcome = try await transfer.transfer(from: "m", to: "s", restore: .pause)
        #expect(outcome == .classify(status: status, body: Data()))
        #expect(wire.requests.count == 1)
    }

    @Test func allHostsDownReportsNetworkErrorWithoutTokenLeak() async throws {
        struct Leaky: Error, LocalizedError { var errorDescription: String? { "failed Bearer \(fakeTokenBody) here" } }
        let wire = Wire { _, _ in throw Leaky() }
        let transfer = ConnectTransfer(tokens: InMemoryWebTokenProvider(token), transport: wire.transport, resolveHosts: wire.resolve)
        let outcome = try await transfer.transfer(from: "m", to: "s", restore: .pause)
        guard case .networkError(let reason) = outcome else { Issue.record("expected networkError"); return }
        #expect(!reason.contains(fakeTokenBody))
        #expect(wire.requests.count == hosts.count)
    }

    @Test func hostListIsCachedAcrossTransfers() async throws {
        let wire = Wire { _, _ in response(200) }
        let transfer = ConnectTransfer(tokens: InMemoryWebTokenProvider(token), transport: wire.transport, resolveHosts: wire.resolve)
        _ = try await transfer.transfer(from: "m", to: "s", restore: .pause)
        _ = try await transfer.transfer(from: "m", to: "s", restore: .pause)
        #expect(wire.resolveCount == 1)
    }

    @Test func resolverFailureIsNetworkError() async throws {
        let wire = Wire { _, _ in response(200) }
        let transfer = ConnectTransfer(tokens: InMemoryWebTokenProvider(token), transport: wire.transport, resolveHosts: { throw Offline() })
        guard case .networkError = try await transfer.transfer(from: "m", to: "s", restore: .pause) else { Issue.record("expected networkError"); return }
        #expect(wire.requests.isEmpty)
    }

    @Test func missingTokenThrowsAndSendsNothing() async {
        let wire = Wire { _, _ in response(200) }
        let transfer = ConnectTransfer(tokens: InMemoryWebTokenProvider(nil), transport: wire.transport, resolveHosts: wire.resolve)
        await #expect(throws: WebTokenProviderError.notConfigured) {
            try await transfer.transfer(from: "m", to: "s", restore: .pause)
        }
        #expect(wire.requests.isEmpty)
        #expect(wire.resolveCount == 0)
    }
}

@Suite struct WebTokenProviderTests {
    @Test func inMemoryProvider() async throws {
        #expect(try await InMemoryWebTokenProvider(token).token() == token)
        await #expect(throws: WebTokenProviderError.notConfigured) { try await InMemoryWebTokenProvider(nil).token() }
    }

    @Test func keychainRoundTripWithUniqueAccount() async throws {
        let provider = KeychainWebTokenProvider(service: "com.nicolasthiry.sonos-switch.tests.\(UUID().uuidString)", account: "spotify-web-token-test")
        defer { try? provider.clear() }

        #expect(try provider.load() == nil)
        await #expect(throws: WebTokenProviderError.notConfigured) { try await provider.token() }

        try provider.save(token)
        #expect(try provider.load() == token)
        #expect(try await provider.token() == token)

        let other = try ConnectToken(pasted: String(repeating: "z", count: 150))
        try provider.save(other)
        #expect(try provider.load() == other)

        try provider.clear()
        #expect(try provider.load() == nil)
        try provider.clear()
    }

    @Test func realItemUsesDedicatedAccount() {
        #expect(KeychainWebTokenProvider.defaultService == KeychainTokenStore.defaultService)
        #expect(KeychainWebTokenProvider.defaultAccount == "spotify-web-token")
        #expect(KeychainWebTokenProvider.defaultAccount != KeychainTokenStore.defaultAccount)
    }
}
