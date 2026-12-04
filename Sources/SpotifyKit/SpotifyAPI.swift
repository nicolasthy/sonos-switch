import Foundation

public struct APIResponse: Sendable {
    public let data: Data
    public let status: Int
    public let retryAfterSeconds: Int?

    public init(data: Data, status: Int, retryAfterSeconds: Int? = nil) {
        self.data = data
        self.status = status
        self.retryAfterSeconds = retryAfterSeconds
    }
}

public typealias APITransport = @Sendable (URLRequest) async throws -> APIResponse

public func urlSessionAPITransport(session: URLSession = .shared) -> APITransport {
    { request in
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        return APIResponse(
            data: data,
            status: http?.statusCode ?? 0,
            retryAfterSeconds: http?.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) }
        )
    }
}

public actor SpotifyAPI {
    public static let maxRateLimitRetries = 2
    public static let maxRetryAfterSeconds = 5

    private let auth: SpotifyAuth
    private let transport: APITransport
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        auth: SpotifyAuth,
        transport: @escaping APITransport = urlSessionAPITransport(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.auth = auth
        self.transport = transport
        self.sleep = sleep
    }

    public func devices() async throws -> [SpotifyDevice] {
        let response = try await send(method: "GET", path: "/v1/me/player/devices")
        return try SpotifyDevice.parseList(response.data)
    }

    public func playerState() async throws -> PlayerState? {
        let response = try await send(method: "GET", path: "/v1/me/player?additional_types=track,episode")
        return response.status == 204 ? nil : try PlayerState.parse(response.data)
    }

    public func queue() async throws -> [PlayerItem] {
        let response = try await send(method: "GET", path: "/v1/me/player/queue")
        guard let body = try? JSONDecoder().decode(QueueBody.self, from: response.data) else { throw SpotifyError.malformedResponse }
        return body.queue.compactMap(\.item)
    }

    public func play(on deviceID: String, contextURI: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["context_uri": contextURI])
        _ = try await send(method: "PUT", path: "/v1/me/player/play?device_id=\(deviceID)", body: body)
    }

    public func pause(on deviceID: String) async throws {
        _ = try await send(method: "PUT", path: "/v1/me/player/pause?device_id=\(deviceID)")
    }

    public func transfer(to deviceID: String, play: Bool) async throws {
        _ = try await send(method: "PUT", path: "/v1/me/player", body: try Self.transferBody(deviceID, play: play))
    }

    public func transferOnce(to deviceID: String, play: Bool) async throws -> TransferResponse {
        let body = try Self.transferBody(deviceID, play: play)
        let response = try await transport(try await request(method: "PUT", path: "/v1/me/player", body: body))
        return TransferResponse(status: response.status, body: response.data)
    }

    private static func transferBody(_ deviceID: String, play: Bool) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["device_ids": [deviceID], "play": play])
    }

    private func send(method: String, path: String, body: Data? = nil) async throws -> APIResponse {
        var refreshed = false
        var rateLimitRetries = 0
        while true {
            let response = try await transport(try await request(method: method, path: path, body: body))
            switch response.status {
            case 200, 202, 204:
                return response
            case 401 where !refreshed:
                refreshed = true
                try await auth.expireAccessToken()
            case 429:
                let seconds = response.retryAfterSeconds ?? 1
                guard rateLimitRetries < Self.maxRateLimitRetries, seconds <= Self.maxRetryAfterSeconds else {
                    throw SpotifyError.rateLimited(retryAfterSeconds: seconds)
                }
                rateLimitRetries += 1
                try await sleep(.seconds(seconds))
            case 403 where Self.reason(response.data) == "PREMIUM_REQUIRED":
                throw SpotifyError.premiumRequired
            case 404 where Self.reason(response.data) == "NO_ACTIVE_DEVICE":
                throw SpotifyError.noActiveDevice
            default:
                throw SpotifyError.apiFailed(status: response.status)
            }
        }
    }

    private func request(method: String, path: String, body: Data?) async throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.spotify.com" + path)!)
        request.httpMethod = method
        request.setValue("Bearer \(try await auth.validAccessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private static func reason(_ data: Data) -> String? {
        (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error.reason
    }

    private struct QueueBody: Decodable {
        let queue: [Lossy]

        struct Lossy: Decodable {
            let item: PlayerItem?

            init(from decoder: any Decoder) throws {
                item = try? PlayerItem(from: decoder)
            }
        }
    }

    private struct ErrorBody: Decodable {
        let error: Detail

        struct Detail: Decodable {
            let reason: String?
        }
    }
}
