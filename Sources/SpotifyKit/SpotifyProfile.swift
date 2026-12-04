import Foundation

public struct SpotifyProfile: Sendable, Equatable {
    public let id: String
    public let displayName: String?
    public let product: String?

    public init(id: String, displayName: String?, product: String?) {
        self.id = id
        self.displayName = displayName
        self.product = product
    }

    public var label: String {
        displayName ?? id
    }

    public static func fetch(accessToken: String, transport: HTTPTransport = urlSessionTransport()) async throws -> SpotifyProfile {
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await transport(request)
        guard status == 200 else { throw SpotifyError.apiFailed(status: status) }
        return try parse(data)
    }

    public static func parse(_ data: Data) throws -> SpotifyProfile {
        guard let body = try? JSONDecoder().decode(Body.self, from: data) else { throw SpotifyError.malformedResponse }
        return SpotifyProfile(id: body.id, displayName: body.display_name, product: body.product)
    }

    private struct Body: Decodable {
        let id: String
        let display_name: String?
        let product: String?
    }
}
