import Foundation

public actor SpotifyAuth {
    private let config: SpotifyConfig
    private let store: any TokenStore
    private let transport: HTTPTransport
    private let clock: @Sendable () -> Date
    private var inFlight: Task<SpotifyTokens, any Error>?

    public private(set) var refreshCount = 0

    public init(
        config: SpotifyConfig,
        store: any TokenStore,
        transport: @escaping HTTPTransport = urlSessionTransport(),
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.config = config
        self.store = store
        self.transport = transport
        self.clock = clock
    }

    public func validAccessToken() async throws -> String {
        guard let tokens = try store.load() else { throw SpotifyError.notSignedIn }
        if tokens.expiresAt.timeIntervalSince(clock()) > SpotifyOAuth.expiryMargin {
            return tokens.accessToken
        }
        return try await refresh(from: tokens).accessToken
    }

    public func signIn(code: String, verifier: String) async throws {
        let request = SpotifyOAuth.codeExchangeRequest(
            clientID: config.clientID,
            redirectURI: config.redirectURI,
            code: code,
            verifier: verifier
        )
        let (data, status) = try await transport(request)
        try store.save(try SpotifyOAuth.parseTokens(data: data, status: status, now: clock()))
    }

    public func signOut() throws {
        try store.clear()
    }

    public func expireAccessToken() throws {
        guard let tokens = try store.load() else { throw SpotifyError.notSignedIn }
        try store.save(SpotifyTokens(
            accessToken: tokens.accessToken,
            refreshToken: tokens.refreshToken,
            expiresAt: clock().addingTimeInterval(-3600)
        ))
    }

    private func refresh(from tokens: SpotifyTokens) async throws -> SpotifyTokens {
        if let inFlight { return try await inFlight.value }
        let task = Task { try await performRefresh(tokens) }
        inFlight = task
        return try await task.value
    }

    private func performRefresh(_ tokens: SpotifyTokens) async throws -> SpotifyTokens {
        defer { inFlight = nil }
        let request = SpotifyOAuth.refreshRequest(clientID: config.clientID, refreshToken: tokens.refreshToken)
        let (data, status) = try await transport(request)
        do {
            let refreshed = try SpotifyOAuth.parseTokens(
                data: data,
                status: status,
                now: clock(),
                previousRefreshToken: tokens.refreshToken
            )
            try store.save(refreshed)
            refreshCount += 1
            return refreshed
        } catch SpotifyError.invalidGrant {
            try store.clear()
            throw SpotifyError.notSignedIn
        }
    }
}
