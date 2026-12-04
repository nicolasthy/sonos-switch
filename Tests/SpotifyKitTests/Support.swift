import Foundation
@testable import SpotifyKit

final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: SpotifyTokens?

    init(_ tokens: SpotifyTokens? = nil) {
        self.tokens = tokens
    }

    func load() throws -> SpotifyTokens? {
        lock.withLock { tokens }
    }

    func save(_ tokens: SpotifyTokens) throws {
        lock.withLock { self.tokens = tokens }
    }

    func clear() throws {
        lock.withLock { tokens = nil }
    }
}

final class MockTokenServer: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest] = []
    private let handler: @Sendable () -> (Data, Int)
    private let delay: Duration

    init(delay: Duration = .zero, handler: @escaping @Sendable () -> (Data, Int)) {
        self.delay = delay
        self.handler = handler
    }

    var requestCount: Int { lock.withLock { requests.count } }
    var lastBody: String { lock.withLock { String(decoding: requests.last?.httpBody ?? Data(), as: UTF8.self) } }

    var transport: HTTPTransport {
        { [self] request in
            lock.withLock { requests.append(request) }
            if delay != .zero { try await Task.sleep(for: delay) }
            return handler()
        }
    }

    static func json(_ text: String, status: Int = 200) -> (Data, Int) {
        (Data(text.utf8), status)
    }
}

let testConfig = SpotifyConfig(clientID: "client-123", redirectPort: 8888)
let epoch = Date(timeIntervalSince1970: 1_000_000)

func tokens(access: String = "access", refresh: String = "refresh", expiresIn: TimeInterval) -> SpotifyTokens {
    SpotifyTokens(accessToken: access, refreshToken: refresh, expiresAt: epoch.addingTimeInterval(expiresIn))
}
