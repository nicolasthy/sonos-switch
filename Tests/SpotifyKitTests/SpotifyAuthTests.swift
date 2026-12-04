import Foundation
import Testing
@testable import SpotifyKit

private let refreshedBody = #"{"access_token":"new","expires_in":3600}"#

private final class FakeClock: @unchecked Sendable {
    func now() -> Date { epoch }
}

private func makeAuth(store: MemoryTokenStore, server: MockTokenServer) -> SpotifyAuth {
    let clock = FakeClock()
    return SpotifyAuth(config: testConfig, store: store, transport: server.transport, clock: { clock.now() })
}

@Test func freshTokenIsReturnedWithoutNetwork() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 600))
    let server = MockTokenServer { MockTokenServer.json(refreshedBody) }
    let token = try await makeAuth(store: store, server: server).validAccessToken()
    #expect(token == "access")
    #expect(server.requestCount == 0)
}

@Test func tokenWithinSixtySecondsRefreshesAndPersists() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 59))
    let server = MockTokenServer { MockTokenServer.json(refreshedBody) }
    let auth = makeAuth(store: store, server: server)
    #expect(try await auth.validAccessToken() == "new")
    #expect(server.requestCount == 1)
    #expect(server.lastBody == "grant_type=refresh_token&refresh_token=refresh&client_id=client-123")
    #expect(try store.load() == tokens(access: "new", refresh: "refresh", expiresIn: 3600))
    #expect(await auth.refreshCount == 1)
}

@Test func tokenExactlySixtySecondsOutRefreshes() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 60))
    let server = MockTokenServer { MockTokenServer.json(refreshedBody) }
    #expect(try await makeAuth(store: store, server: server).validAccessToken() == "new")
}

@Test func rotatedRefreshTokenIsStored() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 0))
    let server = MockTokenServer { MockTokenServer.json(#"{"access_token":"n","refresh_token":"rotated","expires_in":60}"#) }
    _ = try await makeAuth(store: store, server: server).validAccessToken()
    #expect(try store.load()?.refreshToken == "rotated")
}

@Test func concurrentCallersShareOneRefresh() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 0))
    let server = MockTokenServer(delay: .milliseconds(100)) { MockTokenServer.json(refreshedBody) }
    let auth = makeAuth(store: store, server: server)
    let results = try await withThrowingTaskGroup(of: String.self) { group in
        for _ in 0..<10 { group.addTask { try await auth.validAccessToken() } }
        return try await group.reduce(into: []) { $0.append($1) }
    }
    #expect(results == Array(repeating: "new", count: 10))
    #expect(server.requestCount == 1)
}

@Test func invalidGrantClearsStoreAndThrowsNotSignedIn() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 0))
    let server = MockTokenServer { MockTokenServer.json(#"{"error":"invalid_grant"}"#, status: 400) }
    let auth = makeAuth(store: store, server: server)
    await #expect(throws: SpotifyError.notSignedIn) { try await auth.validAccessToken() }
    #expect(try store.load() == nil)
    await #expect(throws: SpotifyError.notSignedIn) { try await auth.validAccessToken() }
    #expect(server.requestCount == 1)
}

@Test func transientRefreshFailureKeepsStoreAndAllowsRetry() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 0))
    let server = MockTokenServer { MockTokenServer.json(#"{"error":"server_error"}"#, status: 503) }
    let auth = makeAuth(store: store, server: server)
    await #expect(throws: SpotifyError.tokenRequestFailed(status: 503, error: "server_error")) { try await auth.validAccessToken() }
    #expect(try store.load() != nil)
    await #expect(throws: SpotifyError.tokenRequestFailed(status: 503, error: "server_error")) { try await auth.validAccessToken() }
    #expect(server.requestCount == 2)
}

@Test func signedOutThrowsNotSignedIn() async {
    let auth = makeAuth(store: MemoryTokenStore(), server: MockTokenServer { MockTokenServer.json("{}") })
    await #expect(throws: SpotifyError.notSignedIn) { try await auth.validAccessToken() }
}

@Test func signInExchangesCodeAndStoresTokens() async throws {
    let store = MemoryTokenStore()
    let server = MockTokenServer { MockTokenServer.json(#"{"access_token":"A","refresh_token":"R","expires_in":3600}"#) }
    try await makeAuth(store: store, server: server).signIn(code: "the-code", verifier: "the-verifier")
    #expect(server.lastBody == "grant_type=authorization_code&code=the-code&redirect_uri=http%3A%2F%2F127.0.0.1%3A8888%2Fcallback&client_id=client-123&code_verifier=the-verifier")
    #expect(try store.load() == tokens(access: "A", refresh: "R", expiresIn: 3600))
}

@Test func signInFailureStoresNothing() async throws {
    let store = MemoryTokenStore()
    let server = MockTokenServer { MockTokenServer.json(#"{"error":"invalid_grant"}"#, status: 400) }
    await #expect(throws: SpotifyError.invalidGrant) {
        try await makeAuth(store: store, server: server).signIn(code: "bad", verifier: "v")
    }
    #expect(try store.load() == nil)
}

@Test func expireKeepsRefreshTokenAndForcesRefresh() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 3000))
    let server = MockTokenServer { MockTokenServer.json(refreshedBody) }
    let auth = makeAuth(store: store, server: server)
    try await auth.expireAccessToken()
    #expect(try store.load()?.refreshToken == "refresh")
    #expect(try await auth.validAccessToken() == "new")
    #expect(server.requestCount == 1)
}

@Test func signOutClearsStore() async throws {
    let store = MemoryTokenStore(tokens(expiresIn: 3000))
    try await makeAuth(store: store, server: MockTokenServer { MockTokenServer.json("{}") }).signOut()
    #expect(try store.load() == nil)
}
